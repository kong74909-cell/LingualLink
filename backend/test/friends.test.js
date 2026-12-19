import test from 'node:test';
import assert from 'node:assert/strict';
import { friendships } from '../src/routes/friends.js';
import { progressStore } from '../src/store/progress.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';

test('only confirmed contacts see names, including after reloading the service', async ()=>{
  const data = new Map();
  let blocked = false;
  const store = {
    getSession: async ()=>({users:['a','b']}),
    getProfile: async id=>({nickname:'nick'+id,displayName:'private'+id,status:'active',email:'hidden'}),
    canConnect: async ()=>!blocked,
    readLibrary: async (id,key)=>structuredClone(data.get(id+key)??{}),
    writeLibrary: async (id,book,key)=>data.set(id+key,structuredClone(book)),
    openLibrary:async ()=>[], closeLibrary:async (_id,_holder,saved)=>assert.deepEqual(saved,[]),
  };
  const service = ()=>friendships(store,progressStore(store).contacts);
  const f = service();
  await assert.rejects(f.send('c','call'));
  await f.send('b','call');
  await assert.rejects(f.send('a','call'));
  const [r] = await f.list('a');
  assert.deepEqual(r,{id:r.id,state:'received',nickname:'nickb'});
  assert.equal((await f.list('b'))[0].state,'sent');
  await assert.rejects(f.change('b',r.id,'accept'));
  await assert.rejects(f.change('c',r.id,'accept'));
  await f.change('a',r.id,'reject');
  assert.deepEqual(await f.list('b'),[]);
  await f.send('a','call');
  const [next] = await f.list('b');
  await assert.rejects(f.change('b',r.id,'accept'));
  await f.change('b',next.id,'accept');
  const [friend] = await service().list('a');
  assert.equal(friend.name,'privateb');
  assert.equal(friend.email,undefined);
  assert.equal((await f.list('b'))[0].name,'privatea');
  await f.change('a',next.id,'remove');
  assert.deepEqual(await f.list('b'),[]);
  await f.send('a','call');
  await f.change('a',(await f.list('a'))[0].id,'cancel');
  await f.send('a','call');
  blocked = true;
  assert.deepEqual(await f.list('b'),[]);
  await assert.rejects(f.send('a','call'));
  await f.disconnect('b','a');
  blocked = false;
  assert.deepEqual(await f.list('a'),[]);
  assert.ok([...data.keys()].every(k=>k.endsWith('contacts.json')));
});

test('a friend whose account was deleted, suspended or blocked is left out', async ()=>{
  const active = {status:'active',suspended_until:null};
  const connect = (profiles,user_blocks=[])=>{
    const query = data=>({select(){return this;},in(){return this;},limit(){return this;},
      then:(ok,no)=>Promise.resolve({data,error:null}).then(ok,no)});
    const tables = {profiles,user_blocks};
    return createSupabaseStore({from:t=>query(tables[t]),storage:{from:()=>({})}},{avatarBucket:'avatars'}).canConnect('a','b');
  };
  assert.equal(await connect([active,active]),true);
  assert.equal(await connect([active]),false);
  assert.equal(await connect([active,{status:'suspended',suspended_until:null}]),false);
  assert.equal(await connect([active,active],[{id:'block'}]),false);
});
