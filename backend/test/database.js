import { readdirSync, readFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';

import { HttpError } from '../src/errors.js';
import { friendChatStore } from '../src/store/friend-chat.js';
import { matchQueueStore } from '../src/store/match-queue.js';
import { databaseError } from '../src/store/supabase-store.js';

const MIGRATIONS = new URL('../../supabase/migrations/', import.meta.url);

// What a Supabase project has before the first migration.
const SUPABASE = `
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (
    id uuid primary key, email text, raw_user_meta_data jsonb default '{}',
    last_sign_in_at timestamptz, created_at timestamptz default now());
  create schema storage;
  create table storage.buckets (
    id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
`;

/**
 * Postgres inside this process with every file in supabase/migrations, so
 * tests run the same SQL as the live project.
 */
export async function testDatabase() {
  const pg = new PGlite();
  await pg.exec(SUPABASE);
  for (const file of readdirSync(MIGRATIONS).filter((f) => f.endsWith('.sql')).sort()) {
    await pg.exec(readFileSync(new URL(file, MIGRATIONS), 'utf8'));
  }

  const signatures = new Map();
  /** Two functions may share a name; the arguments say which one is meant. */
  async function signature(name, args) {
    if (!signatures.has(name)) {
      const { rows } = await pg.query(
        `select p.proargnames as names, array(select format_type(t, null) from unnest(p.proargtypes) t) as types
           from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = $1`,
        [name],
      );
      signatures.set(name, rows.sort((a, b) => a.types.length - b.types.length));
    }
    const all = signatures.get(name);
    return all.find(({ names }) => Object.keys(args).every((arg) => names?.includes(arg))) ?? all[0];
  }

  /** Calls a function as Supabase's REST API does: JSON in, JSON out, as a role. */
  async function rpc(name, args = {}, role = 'service_role') {
    const { names, types } = await signature(name, args);
    const given = (names ?? []).map((n, i) => [n, types[i]]).filter(([n]) => args[n] !== undefined);
    const from = given.length
      ? `from json_to_record($1::json) as a(${given.map(([n, t]) => `${n} ${t}`).join(', ')})`
      : 'where $1::json is not null';
    const call = `select public.${name}(${given.map(([n]) => `${n} => a.${n}`).join(', ')}) as result ${from}`;
    try {
      return await pg.transaction(async (tx) => {
        await tx.exec(`set local role ${role}`);
        const { rows } = await tx.query(call, [JSON.stringify(args)]);
        return { data: rows[0].result, error: null };
      });
    } catch (error) {
      return { data: null, error: { code: error.code, message: error.message } };
    }
  }

  const reports = [];
  const query = async (sql, values) => (await pg.query(sql, values)).rows;

  return {
    query,
    script: (sql) => pg.exec(sql),
    rpc,
    reports,

    /** The parts of the API's store that matching, safety and friend chat use. */
    store: {
      ...friendChatStore({ rpc }, (error) => { throw databaseError(error); }),
      ...matchQueueStore({ rpc }, (error) => { throw databaseError(error); }),
      async getSession(id) {
        const [s] = await query('select user_a, user_b from practice_sessions where id = $1', [id]);
        return s && { id, users: [s.user_a, s.user_b] };
      },
      async addBlock(blocker, blocked, session) {
        const [row] = await query(
          `insert into user_blocks (blocker_id, blocked_id, session_id) values ($1, $2, $3)
           on conflict (blocker_id, blocked_id) do update set blocker_id = excluded.blocker_id returning id`,
          [blocker, blocked, session]);
        return row.id;
      },
      listBlocks: (id) => query(
        `select b.id, p.display_name as "displayName" from user_blocks b
           join profiles p on p.id = b.blocked_id where b.blocker_id = $1`, [id]),
      async removeBlock(blocker, id) {
        await query('delete from user_blocks where id = $1 and blocker_id = $2', [id, blocker]);
      },
      async addReport(report) {
        if (reports.some((r) => r.reporterId === report.reporterId && r.sessionId === report.sessionId)) {
          throw new HttpError(409, 'already_reported', 'You have already reported this call.');
        }
        const id = randomUUID();
        reports.push({ id, ...report });
        return id;
      },
    },

    async addMember(id, name) {
      await query(
        `insert into auth.users (id, raw_user_meta_data) values ($1, jsonb_build_object('display_name', $2::text))
         on conflict do nothing`, [id, name]);
    },

    /** Lets time pass for everything in the live tables. */
    async pass(ms) {
      const past = `- $1 * interval '1 millisecond'`;
      await query(`update live_matches set accept_by = accept_by ${past}, start_by = start_by ${past},
                     talking_since = talking_since ${past}`, [ms]);
      await query(`update match_tickets set expires_at = expires_at ${past}, joined_at = joined_at ${past}`, [ms]);
      await query(`update library_locks set until = until ${past}`, [ms]);
      await query(`update practice_results set created_at = created_at ${past}`, [ms]);
    },

    async reset() {
      reports.length = 0;
      await pg.exec(`truncate live_matches, match_tickets, match_events, library_locks,
                       practice_results, user_blocks, practice_sessions, friend_chats cascade`);
    },
  };
}

/** A member's file that no other server ever has open. */
export const unsharedLibrary = {
  async openLibrary() { return []; },
  async closeLibrary() {},
  async hasUnsavedCalls() { return false; },
};
