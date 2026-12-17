import test from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';
import {createApp} from '../src/app.js';
import {memorySafety, recordingNotifier} from './helpers.js';

const quick = {mode:'quick'};
const pref = {mode:'preference',languageId:2,level:'any',exchange:'mutual',topics:[1]};
function fixture({relay}={}) {
  const libraries = new Map();
  const store = {
    ...memorySafety(),
    async readLibrary(id){ return structuredClone(libraries.get(id)??{done:[],words:[],notes:{}}); },
    async writeLibrary(id,book){ libraries.set(id,book); },
    async getProfile(id) {
      const reverse = id === 'b';
      return {
        displayName:id,email:'hidden',dateOfBirth:'hidden',status:id==='x'?'suspended':'active',
        onboardingCompleted:true, interests:[{id:1},{id:2}],
        speaks:[{languageId:reverse?2:1,name:reverse?'Malay':'English',level:'native'}],
        learning:[{languageId:reverse?1:2,name:reverse?'English':'Malay',level:'beginner'}],
      };
    },
    async getAccountStatus(){return 'active';},
  };
  const notify=recordingNotifier();
  const api=request(createApp({store,notify,relay,verifyToken:async id=>({id})}));
  const path='/api/v1/match';
  const user=id=>{
    const auth=r=>r.set('Authorization','Bearer '+id);
    return {
      progress:()=>auth(api.get('/api/v1/learn')),
      join:(input=quick)=>auth(api.put(path)).send(input),
      poll:(ticket,since='',after=0)=>auth(api.get(path+'/'+ticket)).query({since,after}),
      send:(ticket,event)=>auth(api.put(path+'/'+ticket+'/events')).send(event),
      accept:ticket=>auth(api.put(path+'/'+ticket+'/accept')),
      leave:ticket=>auth(api.delete(path+'/'+ticket)),
      report:body=>auth(api.post('/api/v1/safety/reports')).send(body),
      block:sessionId=>auth(api.put('/api/v1/safety/blocks')).send({sessionId}),
      blocks:()=>auth(api.get('/api/v1/safety/blocks')),
      unblock:id=>auth(api.delete('/api/v1/safety/blocks/'+id)),
    };
  };
  return {api,path,store,sent:notify.sent,user,a:user('a'),b:user('b'),c:user('c')};
}

test('The member who was waiting is told their partner was found', async()=>{
  const {a,b,sent}=fixture();
  await a.join().expect(200);
  assert.deepEqual(sent,[]);
  await b.join().expect(200);
  assert.equal(sent.length,1);
  const [name,userId,language,ms]=sent[0];
  assert.deepEqual([name,userId,language],['partnerFound','a','Malay']);
  assert.ok(ms>20000 && ms<=24000, 'the notification expires with the chance to accept');
});

test('Quick Match wakes a pending search and needs two distinct approvals', async()=>{
  const {a,b,c}=fixture();
  const {body:first}=await a.join().expect(200);
  assert.equal(first.state,'searching');
  await a.join().expect(409);
  const waiting=a.poll(first.ticket,'searching').then(r=>r.body);
  const {body:second}=await b.join().expect(200);
  assert.equal(second.exchange,'mutual');
  assert.equal(second.partner.email,undefined);
  assert.equal(second.partner.dateOfBirth,undefined);
  assert.equal((await waiting).partner.displayName,'b');
  assert.equal((await c.accept(first.ticket)).body.state,'ended');
  assert.equal((await a.accept(first.ticket)).body.state,'waiting');
  assert.equal((await a.accept(first.ticket)).body.state,'waiting');
  const ready=(await b.accept(second.ticket)).body;
  assert.equal(ready.state,'confirmed');
  assert.ok(ready.sessionId);
  assert.equal((await a.poll(first.ticket)).body.sessionId,ready.sessionId);
  await b.leave(second.ticket).expect(204);
  assert.equal((await a.poll(first.ticket)).body.state,'ended');
});

test('Preference Match enforces level, topic and exchange for both sides',async()=>{
  const {a,b,c,user}=fixture();
  const fellow={...pref,exchange:'fellow',level:'beginner'};
  const first=(await a.join(fellow).expect(200)).body;
  for(const input of [{...fellow,topics:[2]}, {...fellow,level:'advanced'},pref]){
    const other=(await c.join(input)).body;
    assert.equal(other.state,'searching');
    await c.leave(other.ticket);
  }
  assert.equal((await b.join()).body.state,'searching');
  const found=(await user('d').join(fellow)).body;
  assert.equal(found.exchange,'fellow');
  await a.leave(first.ticket);
  assert.equal((await user('d').accept(found.ticket)).body.state,'ended');
});

test('one-way requires an open fluent speaker, stale tickets cannot cancel a new search',async()=>{
  const {a,b,c}=fixture();
  const old=(await a.join()).body;
  await a.leave(old.ticket);
  await a.join({...pref,exchange:'one_way'});
  await a.leave(old.ticket);
  assert.equal((await c.join()).body.state,'searching');
  assert.equal((await b.join()).body.exchange,'one_way');
});

test('requires authentication, active profile and actual profile selections',async()=>{
  const {api,path,a,user}=fixture();
  await api.put(path).send(quick).expect(401);
  await user('x').join().expect(403);
  await a.join({...pref,languageId:4}).expect(422);
  await a.join({...pref,topics:[7]}).expect(422);
  await a.join({...pref,level:'beginner'}).expect(422);
  await a.join({...quick,userId:'b'}).expect(422);
});


test('missed invitations and abandoned searches release both accounts',async t=>{
  t.mock.timers.enable({apis:['Date','setTimeout'],now:Date.now()});
  const {a,b}=fixture();
  const one=(await a.join()).body;
  const two=(await b.join()).body;
  await a.accept(one.ticket);
  t.mock.timers.tick(24002);
  assert.equal((await b.accept(two.ticket)).body.state,'ended');
  await a.join().expect(200);
  t.mock.timers.tick(35002);
  assert.equal((await b.join()).body.state,'searching');
});


test('private live chat, role-checked video negotiation and session cleanup',async()=>{
  const {a,b,c}=fixture();
  const x=(await a.join()).body.ticket;
  const y=(await b.join()).body.ticket;
  const message={type:'chat',text:'  你好 👋  '};
  await a.accept(x);
  await a.send(x,message).expect(409);
  const host=(await b.accept(y)).body;
  assert.equal(host.host,true);
  assert.equal((await a.poll(x)).body.host,false);
  await c.send(y,message).expect(409);
  await a.send(x,{...message,mine:false}).expect(422);
  await a.send(x,{...message,text:'  '}).expect(422);
  const pending=b.poll(y,'confirmed',0).then(r=>r.body);
  await a.send(x,message).expect(204);
  assert.deepEqual((await pending).events,[{type:'chat',text:'你好 👋',mine:false,seq:1}]);
  assert.equal((await a.poll(x)).body.events[0].mine,true);
  const offer={type:'offer',sdp:'v=0'};
  await b.send(y,{type:'ready'}).expect(204);
  await b.send(y,offer).expect(409);
  await a.send(x,{type:'ready'}).expect(204);
  await a.send(x,offer).expect(409);
  await b.send(y,offer).expect(204);
  await a.send(x,{type:'answer',sdp:'v=0'}).expect(204);
  await a.send(x,{type:'ice',candidate:'candidate:1',index:0,mid:'0'}).expect(204);
  assert.deepEqual((await b.poll(y,'',1)).body.events.map(e=>e.type),['ready','answer','ice']);
  assert.deepEqual((await a.poll(x,'',1)).body.events.map(e=>e.type),['ready','offer']);
  await b.leave(y);
  await a.send(x,message).expect(409);
  assert.equal((await a.poll(x)).body.events,undefined);
});


test('practice keeps the selected lesson and excludes conflicting lessons',async()=>{
  const {a,b,c}=fixture();
  await a.join({...quick,lesson:'food'}).expect(200);
  assert.equal((await b.join({...quick,lesson:'directions'})).body.state,'searching');
  const found=(await c.join()).body;
  assert.equal(found.state,'found');
  assert.equal(found.lesson,'food');
});


test('only shared connected intervals count, even with reconnect and local midnight',async t=>{
  t.mock.timers.enable({apis:['Date','setTimeout'],now:Date.parse('2026-12-20T15:59:55Z')});
  const {a,b,c}=fixture();
  const x=(await a.join()).body.ticket;
  const y=(await b.join()).body.ticket;
  await a.accept(x);
  await b.accept(y);
  const media=(sequence,connected=true,offset=480)=>({type:'media',connected,sequence,offset});
  await a.send(x,media(1)).expect(409);
  await a.send(x,{type:'ready'});
  await b.send(y,{type:'ready'});
  await b.send(y,{type:'offer',sdp:'v=0'});
  await a.send(x,{type:'answer',sdp:'v=0'});
  await a.send(x,media(1)).expect(204);
  t.mock.timers.tick(1000);
  await b.send(y,media(1,true,0)).expect(204);
  t.mock.timers.tick(6000);
  await a.send(x,media(2,false)).expect(204);
  await a.send(x,media(1)).expect(204);
  t.mock.timers.tick(3000);
  await a.send(x,media(3)).expect(204);
  t.mock.timers.tick(2000);
  await b.leave(y);
  await a.leave(x);
  const first=(await a.progress()).body;
  assert.deepEqual(first.days,{'2026-12-20':4000,'2026-12-21':4000});
  assert.equal(first.history.length,1);
  assert.equal(first.history[0].ms,8000);
  assert.equal(first.history[0].partner,'b');
  assert.deepEqual((await b.progress()).body.days,{'2026-12-20':8000});
  assert.equal((await c.progress()).body.days,undefined);
});
test('confirmed chat without media does not earn speaking time',async()=>{
 const {a,b}=fixture();
 const x=(await a.join()).body.ticket;
 const y=(await b.join()).body.ticket;
 await a.accept(x);
 await b.accept(y);
 await a.send(x,{type:'chat',text:'hello'});
 await b.leave(y);
 assert.equal((await a.progress()).body.history,undefined);
});

async function confirmedCall(a,b) {
  const first=(await a.join().expect(200)).body;
  const second=(await b.join().expect(200)).body;
  assert.equal(second.state,'found');
  await a.accept(first.ticket);
  const ready=(await b.accept(second.ticket)).body;
  assert.equal(ready.state,'confirmed');
  return {first,second,sessionId:ready.sessionId};
}

test('reports name a real call, and only its two people can file them',async()=>{
  const {a,b,c,store}=fixture();
  const {first,second,sessionId}=await confirmedCall(a,b);
  const session=store.safety.sessions.get(sessionId);
  assert.deepEqual([...session.users].sort(),['a','b']);
  assert.equal(session.exchange,'mutual');

  await c.report({sessionId,reason:'spam'}).expect(404);
  await a.report({sessionId,reason:'rude'}).expect(422);
  await a.report({sessionId:'not-a-call',reason:'spam'}).expect(422);
  await a.report({sessionId,reason:'spam',reportedId:'c'}).expect(422);

  const filed=(await a.report({sessionId,reason:'harassment',details:'  Kept insulting me. '}).expect(201)).body;
  assert.equal(filed.blocked,false);
  const [report]=store.safety.reports;
  assert.equal(report.reporterId,'a');
  assert.equal(report.reportedId,'b');
  assert.equal(report.priority,'high');
  assert.equal(report.details,'Kept insulting me.');
  await a.report({sessionId,reason:'spam'}).expect(409);
  assert.equal((await b.report({sessionId,reason:'promotion'}).expect(201)).body.blocked,false);
  assert.equal(store.safety.reports[1].priority,'medium');

  await a.leave(first.ticket);
  await b.leave(second.ticket);
  await new Promise(r=>setImmediate(r));
  assert.ok(store.safety.sessions.get(sessionId).endedAt);
});

test('blocked people are never matched again, in either direction, until unblocked',async()=>{
  const {a,b,c}=fixture();
  const call=await confirmedCall(a,b);
  await c.block(call.sessionId).expect(404);
  const {blocked}=(await a.report({sessionId:call.sessionId,reason:'unwanted_messages',block:true}).expect(201)).body;
  assert.equal(blocked,true);
  await a.leave(call.first.ticket);
  await b.leave(call.second.ticket);

  // a blocked b: neither finds the other, whoever searches first.
  for (const [first,second] of [[a,b],[b,a]]) {
    const one=(await first.join().expect(200)).body;
    const two=(await second.join().expect(200)).body;
    assert.equal(two.state,'searching');
    await first.leave(one.ticket);
    await second.leave(two.ticket);
  }

  const list=(await a.blocks().expect(200)).body.blocks;
  assert.equal(list.length,1);
  assert.equal(list[0].displayName,'b');
  assert.equal(list[0].id.length,36);
  assert.equal((await b.blocks()).body.blocks.length,0);
  // Blocking twice keeps one block.
  assert.equal((await a.block(call.sessionId).expect(200)).body.id,list[0].id);
  await b.unblock(list[0].id).expect(204);
  assert.equal((await a.blocks()).body.blocks.length,1);
  await a.unblock('nope').expect(422);
  await a.unblock(list[0].id).expect(204);
  assert.equal((await a.blocks()).body.blocks.length,0);
  await confirmedCall(a,b);
});

test('safety routes need a signed-in user',async()=>{
  const {api}=fixture();
  await api.get('/api/v1/safety/blocks').expect(401);
  await api.post('/api/v1/safety/reports').send({}).expect(401);
});

function fakeRelay() {
  const asked=[];
  const released=[];
  let hold;
  return {
    asked, released,
    // Holds the next answer until the test lets it go.
    hold() { let go; hold=new Promise(r=>{go=r;}); return go; },
    async forCall(sessionId) {
      asked.push(sessionId);
      await hold;
      const n=asked.length;
      return {
        servers:[[{urls:'turn:first-'+n}],[{urls:'turn:second-'+n}]],
        release: async()=>{ released.push(sessionId); },
      };
    },
  };
}

test('Each person gets their own relay servers once a call starts, cancelled when it ends',async()=>{
  const relay=fakeRelay();
  const {a,b}=fixture({relay});

  // A declined match never asks for relay passwords.
  const one=(await a.join().expect(200)).body;
  const two=(await b.join().expect(200)).body;
  await b.leave(two.ticket).expect(204);
  await a.leave(one.ticket);
  assert.deepEqual(relay.asked,[]);

  const {first,second,sessionId}=await confirmedCall(a,b);
  assert.deepEqual(relay.asked,[sessionId]);
  // The person who accepted last hosts the call and gets the first set.
  assert.deepEqual((await b.poll(second.ticket)).body.iceServers,[{urls:'turn:first-1'}]);
  assert.deepEqual((await a.poll(first.ticket)).body.iceServers,[{urls:'turn:second-1'}]);
  await a.leave(first.ticket).expect(204);
  await new Promise(r=>setImmediate(r));
  assert.deepEqual(relay.released,[sessionId]);
});

test('If someone leaves while relay passwords are fetched, no call starts and they are cancelled',async()=>{
  const relay=fakeRelay();
  const {a,b}=fixture({relay});
  const one=(await a.join().expect(200)).body;
  const two=(await b.join().expect(200)).body;
  await a.accept(one.ticket).expect(200);
  const go=relay.hold();
  const accepting=b.accept(two.ticket).then(r=>r.body);
  while (!relay.asked.length) await new Promise(r=>setTimeout(r,5));
  await a.leave(one.ticket).expect(204);
  go();
  assert.equal((await accepting).state,'ended');
  await new Promise(r=>setImmediate(r));
  assert.deepEqual(relay.released,relay.asked);
});
