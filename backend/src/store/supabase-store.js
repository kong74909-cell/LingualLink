import { nicknameSchema } from '../validation.js';
import { friendChatStore } from './friend-chat.js';
import { emptyFolder, libraryStore } from './library.js';
import { matchQueueStore } from './match-queue.js';
import { randomUUID } from 'node:crypto';

import { HttpError } from '../errors.js';

const PROFILE_COLUMNS = `
  id, display_name, date_of_birth, country, bio, avatar_path, role, status, suspended_until,
  weekly_goal_minutes, exchange_type, onboarding_completed_at, created_at,
  user_languages ( kind, level_code, languages ( id, code, name ) ),
  user_interests ( interests ( id, slug, label ) ),
  user_goals ( goal_slug )
`;

// Postgres and PostgREST codes for a column, table or function that does not
// exist: the database is missing a migration from supabase/migrations.
const MISSING_SCHEMA = new Set(['42703', '42P01', '42883', 'PGRST202', 'PGRST204', 'PGRST205']);
// Before 0016 a language could not be both spoken and learned. validation.js
// refuses a language twice in one list, so nothing else can break this rule.
const ONE_LIST_ONLY = /user_languages_pkey/;

/** Turns a Supabase error into the error the API sends back. */
export function databaseError(error) {
  if (MISSING_SCHEMA.has(error.code) || ONE_LIST_ONLY.test(error.message)) {
    console.error(`The database is missing a migration: ${error.message}`);
    return new HttpError(
      503,
      'database_outdated',
      'The LinguaLink database needs an update. Run the newest file in supabase/migrations in the Supabase SQL Editor.',
    );
  }
  return new Error(`Database error: ${error.message}`);
}

/** Only sent when a column is chosen, so the lists work before 0019 has been run. */
const sorting = ({ sort, dir }) => (sort ? { p_sort: sort, p_desc: dir === 'desc' } : {});

function fail(error) {
  throw databaseError(error);
}

/** A timed suspension ends by itself once suspended_until has passed. */
export function effectiveStatus(row, now = new Date()) {
  if (row.status !== 'suspended') return row.status;
  if (row.suspended_until && new Date(row.suspended_until) <= now) return 'active';
  return 'suspended';
}

// Errors raised by the admin_* functions in 0004, 0005, 0010, 0013, 0014 and 0018, by member_appeal,
// member_acknowledge_warning and member_deletion_start.
const ADMIN_ERRORS = {
  user_not_found: [404, 'This account no longer exists.'],
  report_not_found: [404, 'This report no longer exists.'],
  cannot_suspend_admin: [409, 'Admin accounts cannot be suspended.'],
  cannot_suspend_self: [409, 'You cannot suspend your own account.'],
  not_suspended: [409, 'This account is not suspended.'],
  cannot_warn_admin: [409, 'Admin accounts cannot be warned.'],
  cannot_warn_self: [409, 'You cannot warn your own account.'],
  cannot_warn_suspended: [409, 'This account is already suspended.'],
  warning_not_found: [404, 'This warning no longer exists.'],
  appeal_not_found: [404, 'This appeal no longer exists.'],
  appeal_decided: [409, 'This appeal has already been decided.'],
  appeal_closed: [409, 'This suspension is already over, so the appeal needs no decision.'],
  already_appealed: [409, 'You have already appealed this suspension.'],
  cannot_appeal: [409, 'This suspension cannot be appealed in the app.'],
  announcement_not_found: [404, 'This announcement no longer exists.'],
  announcement_withdrawn: [409, 'This announcement has already been withdrawn.'],
  mission_not_found: [404, 'This mission no longer exists.'],
  content_not_found: [404, 'This text no longer exists.'],
  content_changed: [409, 'Someone else has just changed this. Load it again to see the new text.'],
  mission_kind_locked: [409, 'A mission cannot be turned into a vocabulary deck, or a deck into a mission.'],
  mission_published: [409, 'This has been published before, so learners may have progress on it. Unpublish it instead.'],
  cannot_delete_admin: [409, 'This is an admin account. Its admin role has to be removed before it can be deleted.'],
  last_mission: [409, 'Keep at least one mission published, so learners always have one to practise.'],
};

/** Database access for the API, through Supabase with the service-role key. */
export function createSupabaseStore(supabase, { avatarBucket }) {
  const library = libraryStore(supabase);
  const avatarUrl = (path) => supabase.storage.from(avatarBucket).getPublicUrl(path).data.publicUrl;

  async function readNickname(userId) {
    const {data, error} = await supabase.auth.admin.getUserById(userId);
    if (error) fail(error);
    const parsed = nicknameSchema.safeParse(data.user.user_metadata?.nickname);
    return parsed.success ? parsed.data : '';
  }

  async function readLocation(userId) {
    const { data, error } = await supabase.rpc('member_location', { p_user: userId });
    if (!error) return data;
    // Before 0012 has been run, nobody shows a city.
    if (MISSING_SCHEMA.has(error.code)) return null;
    return fail(error);
  }

  /** What a 0014 function answers, or null before that file has been run. */
  async function readWarnings(name, args) {
    const { data, error } = await supabase.rpc(name, args);
    if (!error) return data;
    if (MISSING_SCHEMA.has(error.code)) return null;
    return fail(error);
  }

  /** Adds `warnings`, how many each member has had, or null before 0014. */
  async function withWarnings(members) {
    if (!members.length) return members;
    const counts = await readWarnings('admin_warning_counts', { p_users: members.map((m) => m.id) });
    return members.map((m) => ({ ...m, warnings: counts && (counts[m.id] ?? 0) }));
  }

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
      status: effectiveStatus(row),
      suspendedUntil: effectiveStatus(row) === 'suspended' ? row.suspended_until : null,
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

  /** The admin functions return avatar paths; the panel needs URLs. */
  function withAvatarUrls(value) {
    if (Array.isArray(value)) return value.map(withAvatarUrls);
    if (!value || typeof value !== 'object') return value;
    const out = {};
    for (const [key, v] of Object.entries(value)) {
      if (key === 'avatarPath') out.avatarUrl = v ? avatarUrl(v) : null;
      else out[key] = withAvatarUrls(v);
    }
    return out;
  }

  async function rpc(name, args) {
    const { data, error } = await supabase.rpc(name, args);
    if (error) {
      const known = ADMIN_ERRORS[error.message];
      if (known) throw new HttpError(known[0], error.message, known[1]);
      fail(error);
    }
    return withAvatarUrls(data);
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
    ...library,
    ...matchQueueStore(supabase, fail),
    ...friendChatStore(supabase, fail),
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

    /** The ids of the languages with these codes. */
    async listLanguageIds(codes) {
      const { data, error } = await supabase.from('languages').select('id').in('code', codes);
      if (error) fail(error);
      return data.map((row) => row.id);
    },

    /** 'active', 'suspended', or 'deleted' while an old access token still works. */
    async getAccountStatus(userId) {
      const { data, error } = await supabase
        .from('profiles')
        .select('status, suspended_until')
        .eq('id', userId)
        .maybeSingle();
      if (error) fail(error);
      return data ? effectiveStatus(data) : 'deleted';
    },

    /** Why and until when a member is suspended and their appeal, or null. */
    getSuspension(userId) {
      return rpc('member_suspension', { p_user: userId });
    },

    /** Appeals the running suspension and returns it with the appeal. */
    appealSuspension(userId, message) {
      return rpc('member_appeal', { p_user: userId, p_message: message });
    },

    /** Warnings the member has not confirmed, the oldest first. */
    listWarnings(userId) {
      return rpc('member_warnings', { p_user: userId });
    },

    async acknowledgeWarning(userId, id) {
      await rpc('member_acknowledge_warning', { p_user: userId, p_id: id });
    },

    async getProfile(userId, email) {
      let row = await readProfileRow(userId);
      if (!row) {
        // Users created before the sign-up trigger existed have no profile yet.
        const { error } = await supabase
          .from('profiles')
          .upsert({ id: userId }, { onConflict: 'id', ignoreDuplicates: true });
        // No sign-in with this id either: the account was deleted, and this is
        // an access token from before.
        if (error?.code === '23503') {
          throw new HttpError(401, 'account_deleted', 'This account no longer exists.');
        }
        if (error) fail(error);
        row = await readProfileRow(userId);
      }
      const profile = toProfile(row, email);
      const [nickname, location] = await Promise.all([readNickname(userId), readLocation(userId)]);
      profile.nickname = nickname || (profile.onboardingCompleted ? 'LinguaLink member' : '');
      profile.location = location;
      return profile;
    },

    /** The city this member shows to partners. */
    saveLocation(userId, { city, country, lat, lon }) {
      return rpc('member_location_save', { p_user: userId, p_city: city, p_country: country, p_lat: lat, p_lon: lon });
    },

    removeLocation(userId) {
      return rpc('member_location_remove', { p_user: userId });
    },

    async saveOnboarding(userId, input) {
      const { error } = await supabase.rpc('save_onboarding', { p_user: userId, p: input });
      if (!error) {
        if (await readNickname(userId) !== input.nickname) {
          const updated = await supabase.auth.admin.updateUserById(userId, {
            user_metadata: { nickname: input.nickname },
          });
          if (updated.error) fail(updated.error);
        }
        return;
      }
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

    /** Both accounts still exist, are active, and neither blocked the other. */
    async canConnect(a,b) {
      const [members,blocks] = await Promise.all([
        supabase.from('profiles').select('status, suspended_until').in('id',[a,b]),
        supabase.from('user_blocks').select('id')
          .in('blocker_id',[a,b]).in('blocked_id',[a,b]).limit(1),
      ]);
      if (members.error) fail(members.error);
      if (blocks.error) fail(blocks.error);
      return members.data.length === 2 && !blocks.data.length
        && members.data.every((m) => effectiveStatus(m) === 'active');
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
        .select('id, created_at, blocked_id')
        .eq('blocker_id', userId)
        .order('created_at', { ascending: false });
      if (error) fail(error);
      return Promise.all(data.map(async (r) => {
        const nickname = await readNickname(r.blocked_id) || 'LinguaLink member';
        return {id: r.id, nickname, displayName: nickname, avatarUrl: null, blockedAt: r.created_at};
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

    // Admin panel (0004_admin.sql) -------------------------------------------

    /** The signed-in admin, or null if this account may not use the panel. */
    async getAdmin(userId) {
      const { data, error } = await supabase
        .from('profiles')
        .select('id, display_name, avatar_path, role, status, suspended_until')
        .eq('id', userId)
        .maybeSingle();
      if (error) fail(error);
      if (!data || data.role !== 'admin' || effectiveStatus(data) !== 'active') return null;
      return {
        id: data.id,
        displayName: data.display_name,
        avatarUrl: data.avatar_path ? avatarUrl(data.avatar_path) : null,
      };
    },

    adminOverview() {
      return rpc('admin_overview');
    },

    async adminListUsers({ query, filter, limit, offset, ...order }) {
      const list = await rpc('admin_list_users', {
        p_query: query, p_filter: filter, p_limit: limit, p_offset: offset, ...sorting(order),
      });
      return { ...list, users: await withWarnings(list.users) };
    },

    /** `warnings` is their history here, or null before 0014 has been run. */
    async adminGetUser(userId) {
      const [user, warnings] = await Promise.all([
        rpc('admin_get_user', { p_user: userId }),
        readWarnings('admin_member_warnings', { p_user: userId }),
      ]);
      return user && { ...user, warnings };
    },

    /** True when it was sent now, false when this id was sent before. */
    adminWarn({ adminId, userId, id, reason, message, reportId }) {
      return rpc('admin_warn', {
        p_admin: adminId,
        p_user: userId,
        p_id: id,
        p_reason: reason,
        p_message: message,
        p_report: reportId ?? null,
      });
    },

    adminListReports({ status, priority, limit, offset, ...order }) {
      return rpc('admin_list_reports', {
        p_status: status,
        p_priority: priority ?? null,
        p_limit: limit,
        p_offset: offset,
        ...sorting(order),
      });
    },

    async adminGetReport(reportId) {
      const report = await rpc('admin_get_report', { p_report: reportId });
      if (!report) return report;
      const [reported] = await withWarnings([report.reported]);
      return { ...report, reported };
    },

    adminListSanctions({ filter, limit, offset, ...order }) {
      return rpc('admin_list_sanctions', { p_filter: filter, p_limit: limit, p_offset: offset, ...sorting(order) });
    },

    adminSuspend({ adminId, userId, reason, duration, note, reportId }) {
      return rpc('admin_suspend', {
        p_admin: adminId,
        p_user: userId,
        p_reason: reason,
        p_duration: duration,
        p_note: note ?? null,
        p_report: reportId ?? null,
      });
    },

    async adminLiftSuspension({ adminId, userId, note }) {
      await rpc('admin_lift_suspension', { p_admin: adminId, p_user: userId, p_note: note ?? null });
    },

    /** `onlyNew` keeps numbers the member's own lesson has written meanwhile. */
    async saveLearningStats(userId, { lessons, days }, { onlyNew = false } = {}) {
      await rpc('learning_stats_save', { p_user: userId, p_lessons: lessons, p_days: days, p_only_new: onlyNew });
    },

    /** Members whose learning file has not been counted yet: `total` and up to `limit` ids. */
    listMissingStats(limit) {
      return rpc('learning_stats_missing', { p_limit: limit });
    },

    adminStatistics({ days, offset, codes, lessonsPerUnit }) {
      return rpc('admin_statistics', {
        p_days: days,
        p_offset: offset,
        p_codes: codes,
        p_per_unit: lessonsPerUnit,
      });
    },

    adminListAppeals({ filter, limit, offset, ...order }) {
      return rpc('admin_list_appeals', { p_filter: filter, p_limit: limit, p_offset: offset, ...sorting(order) });
    },

    adminGetAppeal(appealId) {
      return rpc('admin_get_appeal', { p_appeal: appealId });
    },

    /** Approving also lifts the suspension. Returns whose appeal it was. */
    adminDecideAppeal({ adminId, appealId, decision, reply }) {
      return rpc('admin_decide_appeal', {
        p_admin: adminId,
        p_appeal: appealId,
        p_decision: decision,
        p_reply: reply ?? null,
      });
    },

    listAnnouncements() {
      return rpc('member_announcements');
    },

    /** What the admins did that concerns this member, for the bell. */
    listNotifications(userId) {
      return rpc('member_notifications', { p_user: userId });
    },

    async seeNotifications(userId, at) {
      await rpc('member_notifications_seen', { p_user: userId, p_at: at });
    },

    async dismissNotifications(userId, items) {
      await rpc('member_notifications_dismiss', { p_user: userId, p_items: items });
    },

    adminListAnnouncements({ limit, offset }) {
      return rpc('admin_list_announcements', { p_limit: limit, p_offset: offset });
    },

    /** True when it was sent now, false when this id was sent before. */
    adminSendAnnouncement({ adminId, id, title, body }) {
      return rpc('admin_send_announcement', {
        p_admin: adminId,
        p_id: id,
        p_title: title,
        p_body: body,
      });
    },

    async adminWithdrawAnnouncement({ adminId, id }) {
      await rpc('admin_withdraw_announcement', { p_admin: adminId, p_id: id });
    },

    adminMatching() {
      return rpc('admin_matching');
    },

    async adminSetMatching({ adminId, paused, message }) {
      await rpc('admin_set_matching', { p_admin: adminId, p_paused: paused, p_message: message ?? null });
    },

    /** Every text learners can read, and who checked it (0018). */
    adminContent() {
      return rpc('admin_content');
    },

    adminContentHistory({ kind, id }) {
      return rpc('admin_content_history', { p_kind: kind, p_item: id });
    },

    /** Marks items as checked in one language; without a status takes the mark away. */
    adminReviewContent({ adminId, language, status, note, items }) {
      return rpc('admin_review_content', {
        p_admin: adminId, p_language: language, p_status: status, p_note: note || null, p_items: items,
      });
    },

    /** `before` is the whole unit as it was read; if it is different by now, nothing is saved. */
    adminSaveCourseText({ adminId, kind, unit, position, before, after }) {
      return rpc('admin_save_course_text', {
        p_admin: adminId, p_kind: kind, p_unit: unit, p_position: position, p_before: before, p_after: after,
      });
    },

    /** Published missions and decks for the app, in their admin-set order. */
    async listMissions() {
      const { data, error } = await supabase
        .from('missions')
        .select('id, kind, title, level, minutes, objectives, questions, vocabulary')
        .eq('status', 'published')
        .order('position');
      if (error) fail(error);
      return {
        missions: data.filter((m) => m.kind === 'mission'),
        decks: data.filter((m) => m.kind === 'deck'),
      };
    },

    /** Every unit of the course in order, with its words and sentences. */
    async getCourse() {
      const { data, error } = await supabase
        .from('course_units')
        .select(`id, level, title, emoji,
          course_words ( position, emoji, en, zh, zh_reading, ms, ja, ja_reading ),
          course_sentences ( position, question, en, zh, zh_reading, ms, ja, ja_reading )`)
        .order('position');
      if (error) fail(error);
      const list = (rows) =>
        rows.sort((a, b) => a.position - b.position).map(({ position, ...row }) => row);
      return data.map(({ course_words, course_sentences, ...unit }) => ({
        ...unit,
        words: list(course_words),
        sentences: list(course_sentences),
      }));
    },

    /** The units alone, to check which lessons are open. */
    async listCourseUnits() {
      const { data, error } = await supabase.from('course_units').select('id, level').order('position');
      if (error) fail(error);
      return data;
    },

    /** A unit's words in one course language ("en", "zh", "ms" or "ja"). */
    async listUnitWords(unitId, code) {
      const { data, error } = await supabase
        .from('course_words')
        .select(code)
        .eq('unit_id', unitId)
        .order('position');
      if (error) fail(error);
      return data.map((row) => row[code]);
    },

    /** The member's level in a language they are learning, or null. */
    async getLearningLevel(userId, code) {
      const { data, error } = await supabase
        .from('user_languages')
        .select('level_code, languages!inner ( code )')
        .eq('user_id', userId)
        .eq('kind', 'learning')
        .eq('languages.code', code)
        .maybeSingle();
      if (error) fail(error);
      return data?.level_code ?? null;
    },

    adminListMissions() {
      return rpc('admin_list_missions');
    },

    adminGetMission(id) {
      return rpc('admin_get_mission', { p_id: id });
    },

    /** Creates a draft when id is null. Returns the mission's id. */
    adminSaveMission({ adminId, id, mission }) {
      return rpc('admin_save_mission', { p_admin: adminId, p_id: id, p_mission: mission });
    },

    async adminSetMissionStatus({ adminId, id, status }) {
      await rpc('admin_set_mission_status', { p_admin: adminId, p_id: id, p_status: status });
    },

    async adminDeleteMission({ adminId, id }) {
      await rpc('admin_delete_mission', { p_admin: adminId, p_id: id });
    },

    async adminSetReportStatus({ adminId, reportId, status, note }) {
      await rpc('admin_set_report_status', {
        p_admin: adminId,
        p_report: reportId,
        p_status: status,
        p_note: note ?? null,
      });
    },

    // Push notification tokens (0006_push_tokens.sql).
    async registerPushToken(userId, token, platform) {
      const { error } = await supabase.rpc('register_push_token', {
        p_user: userId,
        p_token: token,
        p_platform: platform,
      });
      if (error) fail(error);
    },

    /** Removes a member's own phone (sign out, notifications off). */
    async removePushToken(userId, token) {
      const { error } = await supabase.from('push_tokens').delete().eq('token', token).eq('user_id', userId);
      if (error) fail(error);
    },

    /** Removes a token Firebase no longer recognises. */
    async forgetPushToken(token) {
      const { error } = await supabase.from('push_tokens').delete().eq('token', token);
      if (error) fail(error);
    },

    async listPushTokens(userId) {
      const { data, error } = await supabase.from('push_tokens').select('token').eq('user_id', userId);
      if (error) fail(error);
      return data.map((row) => row.token);
    },

    /** Who made a report and whether it is still open, for notifications. */
    async getReportParties(reportId) {
      const { data, error } = await supabase
        .from('reports')
        .select('reporter_id, status')
        .eq('id', reportId)
        .maybeSingle();
      if (error) fail(error);
      return data && { reporterId: data.reporter_id, status: data.status };
    },

    /** Whether a mission was ever published, for the "new mission" notification. */
    async getMissionPublication(id) {
      const { data, error } = await supabase
        .from('missions')
        .select('kind, title, first_published_at')
        .eq('id', id)
        .maybeSingle();
      if (error) fail(error);
      return data && { kind: data.kind, title: data.title, firstPublishedAt: data.first_published_at };
    },

    // Account deletion (0015_account_deletion.sql) ---------------------------

    /** Throws if this account cannot be deleted. Resolves to their match ticket, or null. */
    startDeletion(userId) {
      return rpc('member_deletion_start', { p_user: userId });
    },

    /** Everything kept as files, which the database cannot delete by itself. */
    async removeFiles(userId) {
      await emptyFolder(supabase.storage.from(avatarBucket), userId);
      await library.removeLibrary(userId);
    },

    /** Deletes the sign-in, and with it everything the database keeps. */
    async deleteUser(userId) {
      const { error } = await supabase.auth.admin.deleteUser(userId);
      if (error && error.status !== 404) fail(error);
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
