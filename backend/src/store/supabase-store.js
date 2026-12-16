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
