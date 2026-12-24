import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';

import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';
import { validOnboarding } from './helpers.js';

const db = await testDatabase();
// From supabase/seed.sql.
await db.script(`
  insert into languages (code, name, native_name, sort_order)
    values ('en', 'English', 'English', 1), ('ms', 'Malay', 'Bahasa Melayu', 2);
  insert into proficiency_levels (code, label, rank, kind)
    values ('advanced', 'Advanced', 3, 'learning'), ('native', 'Native', 5, 'speaking');
  insert into interests (slug, label) values ('travel', 'Travel'), ('food', 'Food'), ('music', 'Music');
  insert into learning_goals (slug, label, sort_order) values ('travel', 'Travel', 1);
`);
const [EN, MS] = [1, 2];

/** The real store, saving profiles in a real database. */
async function fixture() {
  const id = randomUUID();
  await db.addMember(id, 'Aina');
  const user = { user_metadata: { nickname: 'Mochi' } };
  const store = createSupabaseStore(
    { rpc: db.rpc, auth: { admin: { getUserById: async () => ({ data: { user }, error: null }) } }, storage: { from: () => ({}) } },
    { avatarBucket: 'avatars' },
  );
  const both = validOnboarding({
    speaks: [{ languageId: MS, level: 'native' }, { languageId: EN, level: 'native' }],
    learning: [{ languageId: MS, level: 'advanced' }],
  });
  const saved = async () => (await db.query(
    `select language_id, kind, level_code from user_languages where user_id = $1 order by kind, language_id`, [id],
  )).map((r) => Object.values(r).join(' '));
  return { save: (input = both) => store.saveOnboarding(id, input), saved, both };
}

test('A member can learn a language they speak', async () => {
  const { save, saved, both } = await fixture();
  await save();
  assert.deepEqual(await saved(), ['2 learning advanced', '1 speaks native', '2 speaks native']);
  // Saving again replaces both lists, and one can be left without the other.
  await save();
  await save({ ...both, speaks: [{ languageId: EN, level: 'native' }] });
  assert.deepEqual(await saved(), ['2 learning advanced', '1 speaks native']);
});

test('A database without 0016 says so and keeps the profile as it was', async (t) => {
  t.after(() => db.script(migration));
  const migration = readFileSync(new URL('../../supabase/migrations/0016_learn_spoken_languages.sql', import.meta.url), 'utf8');
  const { save, saved, both } = await fixture();
  await db.script(`
    delete from user_languages;
    alter table user_languages drop constraint user_languages_pkey,
      add constraint user_languages_pkey primary key (user_id, language_id);`);
  const before = { ...both, speaks: [{ languageId: EN, level: 'native' }] };
  await save(before);
  await assert.rejects(save(), { status: 503, code: 'database_outdated' });
  assert.deepEqual(await saved(), ['2 learning advanced', '1 speaks native']);

  // Running the file, also twice, keeps what is there.
  await db.script(migration);
  await db.script(migration);
  assert.deepEqual(await saved(), ['2 learning advanced', '1 speaks native']);
  await save();
  assert.equal((await saved()).length, 3);
  // Still not twice in one list.
  await assert.rejects(
    db.query(`insert into user_languages select user_id, language_id, kind, level_code from user_languages`),
    /user_languages_pkey/,
  );
});
