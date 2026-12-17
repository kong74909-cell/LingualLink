import { libraryStore } from './library.js';
import { randomUUID } from 'node:crypto';

import { HttpError } from '../errors.js';

const PROFILE_COLUMNS = `
  id, display_name, date_of_birth, country, bio, avatar_path, role, status,
  weekly_goal_minutes, exchange_type, onboarding_completed_at, created_at,
  user_languages ( kind, level_code, languages ( id, code, name ) ),
  user_interests ( interests ( id, slug, label ) ),
  user_goals ( goal_slug )
`;

function fail(error) {
  throw new Error(`Database error: ${error.message}`);
}

/** Database access for the API, through Supabase with the service-role key. */
export function createSupabaseStore(supabase, { avatarBucket }) {
  const avatarUrl = (path) => supabase.storage.from(avatarBucket).getPublicUrl(path).data.publicUrl;

  function toProfile(row, email) {
    const skills = (kind) =>
      row.user_languages
        .filter((l) => l.kind === kind)
        .map((l) => ({
          languageId: l.languages.id,
          code: l.languages.code,
          name: l.languages.name,
          level: l.level_code,
        }));
    return {
      id: row.id,
      email,
      displayName: row.display_name,
      dateOfBirth: row.date_of_birth,
      country: row.country,
      bio: row.bio ?? '',
      avatarUrl: row.avatar_path ? avatarUrl(row.avatar_path) : null,
      role: row.role,
      status: row.status,
      weeklyGoalMinutes: row.weekly_goal_minutes,
      exchangeType: row.exchange_type,
      onboardingCompleted: row.onboarding_completed_at !== null,
      joinedAt: row.created_at,
      speaks: skills('speaks'),
      learning: skills('learning'),
      interests: row.user_interests.map((i) => i.interests),
      goals: row.user_goals.map((g) => g.goal_slug),
    };
  }

  async function readProfileRow(userId) {
    const { data, error } = await supabase
      .from('profiles')
      .select(PROFILE_COLUMNS)
      .eq('id', userId)
      .maybeSingle();
    if (error) fail(error);
    return data;
  }

  return {
    ...libraryStore(supabase),
    async ping() {
      const { error } = await supabase.from('languages').select('id').limit(1);
      if (error) fail(error);
    },

    async getReference() {
      const [languages, levels, interests, goals] = await Promise.all([
        supabase
          .from('languages')
          .select('id, code, name, nativeName:native_name')
          .eq('is_active', true)
          .order('sort_order'),
        supabase.from('proficiency_levels').select('code, label, rank, kind').order('rank'),
        supabase.from('interests').select('id, slug, label').eq('is_active', true).order('label'),
        supabase.from('learning_goals').select('slug, label').order('sort_order'),
      ]);
      for (const r of [languages, levels, interests, goals]) if (r.error) fail(r.error);
      return {
        languages: languages.data,
        levels: levels.data,
        interests: interests.data,
        goals: goals.data,
      };
    },

    async getAccountStatus(userId) {
      const { data, error } = await supabase
        .from('profiles')
        .select('status')
        .eq('id', userId)
        .maybeSingle();
      if (error) fail(error);
      return data?.status ?? 'active';
    },

    async getProfile(userId, email) {
      let row = await readProfileRow(userId);
      if (!row) {
        // Users created before the sign-up trigger existed have no profile yet.
        const { error } = await supabase
          .from('profiles')
          .upsert({ id: userId }, { onConflict: 'id', ignoreDuplicates: true });
        if (error) fail(error);
        row = await readProfileRow(userId);
      }
      return toProfile(row, email);
    },

    async saveOnboarding(userId, input) {
      const { error } = await supabase.rpc('save_onboarding', { p_user: userId, p: input });
      if (!error) return;
      if (error.code === '23503' || /level_kind_mismatch/.test(error.message)) {
        throw new HttpError(
          422,
          'unknown_reference',
          'Some of your choices are no longer available. Refresh and try again.',
        );
      }
      fail(error);
    },

    async setAvatar(userId, buffer, type) {
      const path = `${userId}/${randomUUID()}.${type === 'png' ? 'png' : 'jpg'}`;
      const bucket = supabase.storage.from(avatarBucket);
      const uploaded = await bucket.upload(path, buffer, {
        contentType: `image/${type}`,
        upsert: false,
      });
      if (uploaded.error) fail(uploaded.error);

      const previous = await supabase
        .from('profiles')
        .select('avatar_path')
        .eq('id', userId)
        .maybeSingle();
      if (previous.error) fail(previous.error);

      const { error } = await supabase
        .from('profiles')
        .update({ avatar_path: path })
        .eq('id', userId);
      if (error) fail(error);

      const old = previous.data?.avatar_path;
      if (old) await bucket.remove([old]); // best effort: a leftover file is harmless
      return avatarUrl(path);
    },

    // Safety: practice sessions, blocks and reports (0003_safety.sql) ------

    async recordSession({ id, userA, userB, exchange, languages, lesson }) {
      const { error } = await supabase.from('practice_sessions').insert({
        id,
        user_a: userA,
        user_b: userB,
        exchange_type: exchange,
        languages,
        lesson: lesson ?? null,
      });
      if (error) fail(error);
    },

    async endSession(id) {
      const { error } = await supabase
        .from('practice_sessions')
        .update({ ended_at: new Date().toISOString() })
        .eq('id', id)
        .is('ended_at', null);
      if (error) fail(error);
    },

    async getSession(id) {
      const { data, error } = await supabase
        .from('practice_sessions')
        .select('id, user_a, user_b')
        .eq('id', id)
        .maybeSingle();
      if (error) fail(error);
      return data && { id: data.id, users: [data.user_a, data.user_b] };
    },

    /** Everyone this user blocked or was blocked by. */
    async blockedWith(userId) {
      const { data, error } = await supabase
        .from('user_blocks')
        .select('blocker_id, blocked_id')
        .or(`blocker_id.eq.${userId},blocked_id.eq.${userId}`);
      if (error) fail(error);
      return new Set(data.map((r) => (r.blocker_id === userId ? r.blocked_id : r.blocker_id)));
    },

    async addBlock(blockerId, blockedId, sessionId) {
      const { data, error } = await supabase
        .from('user_blocks')
        .upsert(
          { blocker_id: blockerId, blocked_id: blockedId, session_id: sessionId },
          { onConflict: 'blocker_id,blocked_id', ignoreDuplicates: true },
        )
        .select('id');
      if (error) fail(error);
      if (data?.length) return data[0].id;
      // Already blocked: return the existing block.
      const existing = await supabase
        .from('user_blocks')
        .select('id')
        .eq('blocker_id', blockerId)
        .eq('blocked_id', blockedId)
        .single();
      if (existing.error) fail(existing.error);
      return existing.data.id;
    },

    async listBlocks(userId) {
      const { data, error } = await supabase
        .from('user_blocks')
        .select('id, created_at, profile:profiles!user_blocks_blocked_id_fkey ( display_name, avatar_path )')
        .eq('blocker_id', userId)
        .order('created_at', { ascending: false });
      if (error) fail(error);
      return data.map((r) => ({
        id: r.id,
        displayName: r.profile?.display_name || 'LinguaLink member',
        avatarUrl: r.profile?.avatar_path ? avatarUrl(r.profile.avatar_path) : null,
        blockedAt: r.created_at,
      }));
    },

    async removeBlock(userId, id) {
      const { error } = await supabase
        .from('user_blocks')
        .delete()
        .eq('blocker_id', userId)
        .eq('id', id);
      if (error) fail(error);
    },

    async addReport({ reporterId, reportedId, sessionId, reason, details, priority }) {
      const { data, error } = await supabase
        .from('reports')
        .insert({
          reporter_id: reporterId,
          reported_id: reportedId,
          session_id: sessionId,
          reason,
          details,
          priority,
        })
        .select('id')
        .single();
      if (error?.code === '23505') {
        throw new HttpError(409, 'already_reported', 'You have already reported this call.');
      }
      if (error) fail(error);
      return data.id;
    },

    async removeAvatar(userId) {
      const { data, error } = await supabase
        .from('profiles')
        .select('avatar_path')
        .eq('id', userId)
        .maybeSingle();
      if (error) fail(error);
      if (!data?.avatar_path) return;
      const update = await supabase.from('profiles').update({ avatar_path: null }).eq('id', userId);
      if (update.error) fail(update.error);
      await supabase.storage.from(avatarBucket).remove([data.avatar_path]);
    },
  };
}
