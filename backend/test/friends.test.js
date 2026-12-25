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
  const plain = ({at,...r})=>{ assert.ok(Date.now()-Date.parse(at) < 60000); return r; };
  const f = service();
  await assert.rejects(f.send('c','call'));
  assert.equal(await f.send('b','call'),'sent');
  await assert.rejects(f.send('b','call'),/already sent/);
  const [r] = await f.list('a');
  assert.deepEqual(plain(r),{id:r.id,state:'received',nickname:'nickb'});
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

/** Members a, b and c, who all had a call with each other: 'ab', 'ac', 'bc'. */
function people() {
  const data = new Map(), blocked = new Set(), told = [];
  const store = {
    getSession: async id=>({users:[...id]}),
    getProfile: async id=>({nickname:'nick'+id,displayName:'private'+id,status:'active'}),
    canConnect: async (a,b)=>!blocked.has([a,b].sort().join('')),
    readLibrary: async (id,key)=>structuredClone(data.get(id+key)??{}),
    writeLibrary: async (id,book,key)=>data.set(id+key,structuredClone(book)),
    openLibrary:async ()=>[], closeLibrary:async ()=>{},
  };
  const notify = {friendRequested:id=>told.push('asked '+id), friendAccepted:id=>told.push('accepted '+id)};
  return {f:friendships(store,progressStore(store).contacts,undefined,notify), told, blocked, data};
}

test('the one who is asked is told, and so is the one who asked once it is accepted', async ()=>{
  const {f,told} = people();
  await f.send('a','ab');
  assert.deepEqual(told,['asked b']);
  assert.deepEqual(await f.news('b'),{requests:1,accepted:0});
  assert.deepEqual(await f.news('a'),{requests:0,accepted:0});
  const [{id}] = await f.list('b');
  await assert.rejects(f.change('b',id,'seen'));
  await f.change('b',id,'accept');
  assert.deepEqual(told,['asked b','accepted a']);
  await assert.rejects(f.change('b',id,'accept'));
  assert.equal(told.length,2,'nothing changed, so nobody is told');

  // Kept until the one who asked has looked, and only for them.
  assert.deepEqual(await f.news('a'),{requests:0,accepted:1});
  assert.deepEqual(await f.news('b'),{requests:0,accepted:0});
  assert.equal((await f.list('a'))[0].new,true);
  assert.equal('new' in (await f.list('b'))[0],false);
  await f.change('b',id,'seen');
  assert.equal((await f.news('a')).accepted,1);
  await f.change('a',id,'seen');
  await f.change('a',id,'seen');
  assert.equal((await f.news('a')).accepted,0);
  assert.equal('new' in (await f.list('a'))[0],false);
  await assert.rejects(f.send('a','ab'),/already friends/);
});

test('two people who both ask are friends at once', async ()=>{
  const {f,told} = people();
  assert.deepEqual(await f.after('b','ab'),{state:'none'});
  assert.equal(await f.send('a','ab'),'sent');
  const {id,...mine} = await f.after('a','ab');
  assert.deepEqual(mine,{state:'sent'});
  assert.deepEqual(await f.after('b','ab'),{id,state:'received'});
  assert.equal(await f.send('b','ab'),'friends');
  assert.deepEqual(told,['asked b','accepted a']);
  assert.deepEqual(await f.after('b','ab'),{id,state:'friends'});
  assert.equal((await f.list('b'))[0].name,'privatea');
  await assert.rejects(f.after('c','ab'),/Call not found/);
});

test('a refused, repeated or blocked request rings no phone', async ()=>{
  const {f,told,blocked} = people();
  for (const [who,action] of [['b','reject'],['a','cancel'],['b','reject']]) {
    await f.send('a','ab');
    await f.change(who,(await f.list(who))[0].id,action);
  }
  assert.deepEqual(told,['asked b'],'told once an hour at most, and never of a refusal');
  await f.send('a','ab');
  assert.deepEqual(await f.news('b'),{requests:1,accepted:0},'the badge still shows it');
  await f.send('c','bc');
  assert.deepEqual(told,['asked b','asked b'],'someone else is news');
  assert.deepEqual(await f.news('b'),{requests:2,accepted:0});
  blocked.add('ab');
  assert.deepEqual(await f.news('b'),{requests:1,accepted:0});
  assert.deepEqual(await f.after('b','ab'),{state:'none'});
  await assert.rejects(f.send('b','ab'));
  assert.equal(told.length,2);
});

test('requests from before this version are still listed and answered', async ()=>{
  const {f,told,data} = people();
  const old = {id:'old', sender:'a', accepted:false};
  data.set('acontacts.json',{contacts:{b:old,c:{...old,id:'friend',accepted:true}}});
  data.set('bcontacts.json',{contactIndex:{a:true}});
  assert.deepEqual(await f.list('b'),[{id:'old',state:'received',nickname:'nicka'}]);
  assert.deepEqual(await f.news('a'),{requests:0,accepted:0});
  await f.change('b','old','accept');
  assert.deepEqual(told,['accepted a']);
  assert.deepEqual(await f.news('a'),{requests:0,accepted:1});
});
