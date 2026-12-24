import { HttpError } from '../errors.js';

// Errors raised by the match_* functions in 0007_match_queue.sql, by
// library_open in 0015_account_deletion.sql and by the pause in
// 0017_matching_pause.sql.
const MATCH_ERRORS = {
  match_busy: ['busy', 'Already matching. Close the other search or retry in 35 seconds.'],
  no_session: ['no_session', 'This conversation is not active.'],
  invalid_signal: ['invalid_signal', 'Both partners must join video first.'],
  duplicate: ['duplicate', 'Already negotiated.'],
  not_negotiated: ['not_negotiated', 'Both partners must join first.'],
  account_deleted: ['account_deleted', 'This account no longer exists.'],
  matching_paused: ['matching_paused', 'Matching is paused.'],
};

/**
 * Searches, live matches and finished calls, shared by every API server. Each
 * method is one database function, so it either happens completely or not at
 * all. `fail` turns any other database error into the API's error.
 */
export function matchQueueStore(supabase, fail) {
  async function call(name, args) {
    const { data, error } = await supabase.rpc(name, args);
    if (!error) return data;
    const known = MATCH_ERRORS[error.message];
    if (known) throw new HttpError(409, ...known);
    return fail(error);
  }

  return {
    /** Starts a search. Resolves to { candidates, ended }. */
    joinMatch: (userId, ticket, entry) =>
      call('match_join', {
        p_user: userId,
        p_ticket: ticket,
        // Existing SQL copies displayName into pending results. Tag new aliases
        // so results waiting from before the privacy change stay anonymous.
        p_entry: {...entry, partner: {...entry.partner, displayName: 'nick:v1:' + entry.partner.nickname}},
        // The database only narrows the queue down; planFor decides. An open
        // search has no single language: 0 finds every other open search, and
        // the list everyone who wants a language they speak or learn.
        p_target: entry.open ? 0 : entry.target.languageId,
        p_speaks: [...entry.partner.speaks, ...(entry.open ? entry.partner.learning : [])]
          .map((s) => s.languageId),
      }),
    /** Pairs you with the first of `choices` still free. Resolves to their id, or null. */
    pairMatch: (userId, ticket, choices) =>
      call('match_pair', {
        p_user: userId,
        p_ticket: ticket,
        p_choices: choices.map((c) => ({ userId: c.userId, ticket: c.ticket, plan: c.plan })),
      }),
    readMatch: (userId, ticket, after = 0) =>
      call('match_read', { p_user: userId, p_ticket: ticket, p_after: after }),
    watchMatches: (userIds) => call('match_watch', { p_users: userIds }),
    acceptMatch: (userId, ticket) => call('match_accept', { p_user: userId, p_ticket: ticket }),
    startMatch: (userId, ticket, { sessionId, servers, partnerServers, relay }) =>
      call('match_start', {
        p_user: userId, p_ticket: ticket, p_session: sessionId,
        p_servers: servers, p_partner_servers: partnerServers, p_relay: relay,
      }),
    leaveMatch: (userId, ticket) => call('match_leave', { p_user: userId, p_ticket: ticket }),
    /** Resolves to the ids of the people it was sent to. */
    publishMatch: (userId, ticket, { type, body, own = null }) =>
      call('match_publish', { p_user: userId, p_ticket: ticket, p_type: type, p_body: body, p_own: own }),
    matchMedia: (userId, ticket, { connected, sequence, offset }) =>
      call('match_media', {
        p_user: userId, p_ticket: ticket, p_connected: connected, p_sequence: sequence, p_offset: offset,
      }),
    sweepMatches: () => call('match_sweep', {}),

    /** Whether admins paused matching, and their message, which may be null. */
    async matchingStatus() {
      try {
        return await call('matching_status', {});
      } catch (error) {
        // Before 0017 has been run, matching cannot be paused.
        if (error.code === 'database_outdated') return { paused: false, message: null };
        throw error;
      }
    },

    /** Finished calls to add to the member's file, or null while it is in use. */
    async openLibrary(userId, holder) {
      const calls = await call('library_open', { p_user: userId, p_holder: holder });
      return calls?.map(c => ({...c, partner: c.partner?.startsWith('nick:v1:')
        ? c.partner.slice(8) : 'LinguaLink member'})) ?? null;
    },
    closeLibrary: (userId, holder, saved) =>
      call('library_close', { p_user: userId, p_holder: holder, p_saved: saved }),
    hasUnsavedCalls: (userId) => call('library_unsaved', { p_user: userId }),
  };
}
