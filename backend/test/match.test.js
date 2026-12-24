import nodeTest from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import request from 'supertest';
import {createApp} from '../src/app.js';
import {createSealer} from '../src/sealer.js';
import {testDatabase} from './database.js';
import {recordingNotifier} from './helpers.js';

const db = await testDatabase();
const quick = {mode:'quick'};
const pref = {mode:'preference',languageId:2,level:'any',exchange:'mutual',topics:[1]};

// The same id for the same name in every test.
function idOf(name) {
  const h=createHash('sha256').update(name).digest('hex');
  return [h.slice(0,8),h.slice(8,12),'4'+h.slice(13,16),'8'+h.slice(17,20),h.slice(20,32)].join('-');
}

// Every test runs on one API server, then again on two that share only the
// database, with each request going to the other server than the one before.
let servers = 1;
function test(name, run) {
  for (const count of [1,2]) {
    nodeTest(`${name} (${count} server${count>1?'s':''})`, async t=>{ servers=count; await run(t); });
  }
}

async function fixture({relay,skills={}}={}) {
  await db.reset();
  for (const name of ['a','b','c','d','x']) await db.addMember(idOf(name),name);
  const libraries = new Map();
  const names = new Map();
  const store = {
    ...db.store,
    async readLibrary(id){ return structuredClone(libraries.get(id)??{done:[],words:[],notes:{}}); },
    async writeLibrary(id,book){ libraries.set(id,structuredClone(book)); },
    async getProfile(id) {
      const name = names.get(id);
      const reverse = name.startsWith('b');
      return {
        nickname:name,displayName:'private-'+name,email:'hidden',dateOfBirth:'hidden',status:name==='x'?'suspended':'active',
        onboardingCompleted:true, interests:[{id:1},{id:2}],
        speaks:[{languageId:reverse?2:1,name:reverse?'Malay':'English',level:'native'}],
        learning:[{languageId:reverse?1:2,name:reverse?'English':'Malay',level:'beginner'}],
        ...skills[name],
      };
    },
    async getAccountStatus(){return 'active';},
  };
  const notify=recordingNotifier();
  const sealer=createSealer('a secret every server has');
  const start=()=>createApp({store,notify,relay,sealer,watch:{everyMs:20},
    verifyToken:async name=>{ names.set(idOf(name),name); return {id:idOf(name)}; }});
  const apps=Array.from({length:servers},start);
  let turn=0;
  const api={};
  for (const method of ['get','put','post','delete']) {
    api[method]=url=>request(apps[turn++%apps.length])[method](url);
  }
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
  return {api,path,store,apps,sent:notify.sent,user,a:user('a'),b:user('b'),c:user('c'),
    // Swaps every server for a new one, as a deploy does.
    restart(){ apps.splice(0,apps.length,...apps.map(start)); },
    sweep:()=>apps[0].locals.matching.sweep()};
}

test('The member who was waiting is told their partner was found', async()=>{
  const {a,b,sent}=await fixture();
  await a.join().expect(200);
  assert.deepEqual(sent,[]);
  await b.join().expect(200);
  assert.equal(sent.length,1);
  const [name,userId,language,ms]=sent[0];
  assert.deepEqual([name,userId,language],['partnerFound',idOf('a'),'Malay']);
  assert.ok(ms>20000 && ms<=24000, 'the notification expires with the chance to accept');
});

test('Both people see where the other one is, as far as each chose to show it', async()=>{
  const location={city:'Kuala Lumpur',country:'Malaysia',lat:3.1,lon:101.7,updatedAt:'2026-12-23T00:00:00Z'};
  const {a,b}=await fixture({skills:{a:{country:'Malaysia',location},b:{country:'Japan',location:null}}});
  const {body:first}=await a.join().expect(200);
  const {body:second}=await b.join().expect(200);
  // Not when it was last updated: that says when they were there.
  assert.deepEqual(second.partner.location,{city:'Kuala Lumpur',country:'Malaysia',lat:3.1,lon:101.7});
  assert.equal(second.partner.country,'Malaysia');
  const {partner}=(await a.poll(first.ticket)).body;
  assert.deepEqual([partner.country,partner.location],['Japan',undefined]);
});

test('Quick Match wakes a pending search and needs two distinct approvals', async()=>{
  const {a,b,c}=await fixture();
  const {body:first}=await a.join().expect(200);
  assert.equal(first.state,'searching');
  await a.join().expect(409);
  const waiting=a.poll(first.ticket,'searching').then(r=>r.body);
  const {body:second}=await b.join().expect(200);
  assert.equal(second.exchange,'mutual');
  assert.equal(second.partner.email,undefined);
  assert.equal(second.partner.dateOfBirth,undefined);
  const offer = await waiting;
  assert.equal(offer.partner.nickname,'b');
  assert.equal(offer.partner.displayName,'b');
  assert.ok(!JSON.stringify(offer).includes('private-'));
  assert.equal((await c.accept(first.ticket)).body.state,'ended');
  assert.equal((await a.accept(first.ticket)).body.state,'waiting');
  assert.equal((await a.accept(first.ticket)).body.state,'waiting');
  const ready=(await b.accept(second.ticket)).body;
  assert.equal(ready.state,'confirmed');
  assert.ok(ready.sessionId);
  assert.equal((await a.poll(first.ticket)).body.sessionId,ready.sessionId);
  await b.leave(second.ticket).expect(204);
  assert.equal((await a.poll(first.ticket)).body.state,'left');
  assert.equal((await a.poll(randomUUID())).body.state,'ended');
  await a.poll('not-a-ticket').expect(422);
});

test('Preference Match enforces level, topic and exchange for both sides',async()=>{
  const {a,b,c,user}=await fixture();
  const fellow={...pref,exchange:'fellow',level:'beginner'};
  const first=(await a.join(fellow).expect(200)).body;
  for(const input of [{...fellow,topics:[2]}, {...fellow,level:'advanced'},{...pref,level:'fluent'}]){
    const other=(await c.join(input)).body;
    assert.equal(other.state,'searching');
    await c.leave(other.ticket);
  }
  assert.equal((await b.join()).body.state,'searching');
  const found=(await user('d').join(fellow)).body;
  assert.equal(found.exchange,'fellow');
  await a.leave(first.ticket);
  assert.equal((await user('d').accept(found.ticket)).body.state,'declined');
});

test('one-way requires an open fluent speaker, stale tickets cannot cancel a new search',async()=>{
  const {a,b,c}=await fixture();
  const old=(await a.join()).body;
  await a.leave(old.ticket);
  await a.join({...pref,exchange:'one_way',level:'fluent'});
  await a.leave(old.ticket);
  assert.equal((await c.join()).body.state,'searching');
  assert.equal((await b.join()).body.exchange,'one_way');
});

const skill=(languageId,name,level='beginner')=>({languageId,name,level});
const [english,malay,mandarin,tamil,japanese]=
  ['English','Malay','Mandarin','Tamil','Japanese'].map((name,i)=>skill(i+1,name));
const native=s=>({...s,level:'native'});

test('two people who choose the same language are matched, whatever exchange they prefer',async()=>{
  const {a,c}=await fixture();
  const kinds=['mutual','one_way','fellow'];
  for (const mine of kinds) for (const theirs of kinds) {
    const search=exchange=>({...pref,exchange,topics:[]});
    const first=(await a.join(search(mine))).body;
    const {body}=await c.join(search(theirs));
    assert.deepEqual([body.state,body.exchange,body.languages],['found','fellow',['Malay']],`${mine} and ${theirs}`);
    await c.leave(body.ticket);
    await a.leave(first.ticket);
  }
});

test('Quick Match looks in every language a member is learning',async()=>{
  // Malay is not the first language of either.
  const {a,c,sent}=await fixture({skills:{
    a:{speaks:[native(english)],learning:[japanese,mandarin,malay]},
    c:{speaks:[native(english)],learning:[tamil,malay]},
  }});
  await a.join({...quick,languageId:5});
  const {body}=await c.join({...quick,languageId:4});
  assert.deepEqual([body.state,body.exchange,body.languages],['found','fellow',['Malay']]);
  assert.equal(sent[0][2],'Malay');
});

test('Quick Match lets a speaker help a learner who is also open',async()=>{
  const {a,c,user}=await fixture({skills:{
    a:{speaks:[native(mandarin)],learning:[malay]},
    c:{speaks:[native(english)],learning:[japanese,mandarin]},
    d:{speaks:[native(tamil)],learning:[japanese]},
  }});
  await a.join();
  // Nothing in common with a: neither speaks what the other learns.
  assert.equal((await user('d').join()).body.state,'searching');
  // c could be a fellow learner of Japanese or be helped with Mandarin; a has
  // waited longer.
  const {body}=await c.join();
  assert.deepEqual([body.state,body.exchange,body.languages,body.partner.nickname],
    ['found','one_way',['Mandarin'],'a']);
});

test('a partner who is exactly what both asked for comes before one who only fits',async()=>{
  const {a,b,c}=await fixture({skills:{c:{speaks:[native(tamil)],learning:[malay]}}});
  const mutual={...pref,topics:[]};
  // c also learns Malay and has waited longer, but b makes it a real exchange.
  await c.join(mutual);
  assert.equal((await b.join({...mutual,languageId:1})).body.state,'searching');
  const {body}=await a.join(mutual);
  assert.deepEqual([body.exchange,body.partner.nickname],['mutual','b']);
});

test('people who speak the language they learn practise it together, and are fluent partners',async()=>{
  const both={speaks:[native(malay)],learning:[skill(2,'Malay','advanced')]};
  const {a,b,c,user}=await fixture({skills:{a:both,b:both}});
  // Not an exchange of Malay for Malay.
  const first=(await a.join()).body;
  const second=(await b.join()).body;
  assert.deepEqual([second.exchange,second.languages],['fellow',['Malay']]);
  await b.leave(second.ticket);
  await a.leave(first.ticket);
  // c learns Malay and speaks only English, d asks for someone fluent.
  await c.join({...pref,topics:[]});
  await a.join({...pref,topics:[]}).then(r=>assert.deepEqual([r.body.exchange,r.body.partner.nickname],['fellow','c']));
  await b.join({...pref,topics:[]});
  const {body}=await user('d').join({...pref,topics:[],level:'fluent'});
  assert.deepEqual([body.state,body.partner.nickname],['found','b']);
});

test('Quick Match looks first for the partner chosen in the profile',async()=>{
  // Waiting, from the longest: c learns Malay too, b speaks Malay and learns
  // English. Their missions differ, so they do not take each other.
  const partnerOf=async(wish,theirs={})=>{
    const {a,b,c}=await fixture({skills:{a:{exchangeType:wish},...theirs}});
    await c.join({...quick,lesson:'food'});
    assert.equal((await b.join({...quick,lesson:'directions'})).body.state,'searching');
    const {body}=await a.join();
    return [body.partner.nickname,body.exchange];
  };
  assert.deepEqual(await partnerOf('mutual'),['b','mutual']);
  assert.deepEqual(await partnerOf('fellow'),['c','fellow']);
  // Whoever has waited longest.
  assert.deepEqual(await partnerOf('any'),['c','fellow']);
  assert.deepEqual(await partnerOf(undefined),['c','fellow']);
  // What the partner wants counts too.
  assert.deepEqual(await partnerOf('any',{c:{exchangeType:'mutual'},b:{exchangeType:'mutual'}}),['b','mutual']);
});

test('a wish decides how two people practise, but never keeps them apart',async()=>{
  const both=async(mine,theirs,input=quick)=>{
    const {a,b}=await fixture({skills:{a:{exchangeType:mine},b:{exchangeType:theirs}}});
    await b.join();
    const {body}=await a.join(input);
    return [body.exchange,...body.languages??[]];
  };
  // a speaks English and learns Malay, b the reverse.
  assert.deepEqual(await both('one_way','any'),['one_way','Malay']);
  assert.deepEqual(await both('any','one_way'),['one_way','English']);
  // Nobody who wants to practise only helps when both can practise.
  assert.deepEqual(await both('one_way','one_way'),['mutual','Malay','English']);
  assert.deepEqual(await both('one_way','mutual'),['mutual','Malay','English']);
  assert.deepEqual(await both('mutual','one_way'),['mutual','Malay','English']);
  // There is no fellow learner, which only a search for one insists on.
  assert.deepEqual(await both('fellow','mutual'),['mutual','Malay','English']);
  assert.deepEqual(await both('fellow','fellow',{...pref,topics:[],exchange:'fellow'}),[undefined]);
  // A choice for this search counts more than both profiles.
  const search=exchange=>({...pref,topics:[],exchange});
  assert.deepEqual(await both('mutual','mutual',search('one_way')),['one_way','Malay']);
  assert.deepEqual(await both('one_way','any',search('mutual')),['mutual','Malay','English']);
  assert.deepEqual(await both('one_way','any',search('any')),['mutual','Malay','English']);
});

test('Open to all can be searched for, with or without a fluent partner',async()=>{
  const {a,b,c}=await fixture();
  const all={...pref,exchange:'any',topics:[]};
  await a.join({...all,level:'beginner'}).expect(422);
  const waiting=(await c.join()).body;
  assert.equal((await a.join({...all,level:'fluent'})).body.state,'searching');
  assert.equal((await b.join()).body.exchange,'mutual');
  await c.leave(waiting.ticket);
});

test('requires authentication, active profile and actual profile selections',async()=>{
  const {api,path,a,user}=await fixture();
  await api.put(path).send(quick).expect(401);
  await user('x').join().expect(403);
  await a.join({...pref,languageId:4}).expect(422);
  await a.join({...pref,topics:[7]}).expect(422);
  await a.join({...pref,level:'beginner'}).expect(422);
  await a.join({...quick,userId:'b'}).expect(422);
});


test('missed invitations and abandoned searches release both accounts',async()=>{
  const {a,b,sweep}=await fixture();
  const one=(await a.join()).body;
  const two=(await b.join()).body;
  await a.accept(one.ticket);
  // The one who is waiting hears about it without asking again.
  const waiting=a.poll(one.ticket,'waiting').then(r=>r.body);
  await db.pass(24002);
  assert.equal((await b.accept(two.ticket)).body.state,'timeout');
  assert.equal((await waiting).state,'timeout');
  const search=(await a.join().expect(200)).body;
  await db.pass(35002);
  assert.equal((await b.join()).body.state,'searching');
  assert.equal((await a.poll(search.ticket)).body.state,'ended');
  assert.equal((await a.join()).body.state,'found');
  // Once both are gone, the match ends and a minute later nothing is left.
  for (let i=0;i<2;i++) {
    await db.pass(60002);
    await sweep();
  }
  assert.deepEqual(await db.query('select * from match_tickets'),[]);
});


test('private live chat, role-checked video negotiation and session cleanup',async()=>{
  const {a,b,c}=await fixture();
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
  assert.equal((await a.poll(x)).body.state,'left');
});


test('practice keeps the selected lesson and excludes conflicting lessons',async()=>{
  const {a,b,c}=await fixture();
  await a.join({...quick,lesson:'food'}).expect(200);
  assert.equal((await b.join({...quick,lesson:'directions'})).body.state,'searching');
  const found=(await c.join()).body;
  assert.equal(found.state,'found');
  assert.equal(found.lesson,'food');
});


async function joinVideo(a,x,b,y) {
  // b accepted last, so b makes the offer.
  await a.send(x,{type:'ready'}).expect(204);
  await b.send(y,{type:'ready'}).expect(204);
  await b.send(y,{type:'offer',sdp:'v=0'}).expect(204);
  await a.send(x,{type:'answer',sdp:'v=0'}).expect(204);
}
const media=(sequence,connected=true,offset=480)=>({type:'media',connected,sequence,offset});
const near=(actual,expected)=>assert.ok(actual>=expected && actual<expected+3000,`${actual} is about ${expected}`);

// Both apps stay in touch while time goes by.
async function talk(a,x,b,y,ms) {
  await a.poll(x).expect(200);
  await b.poll(y).expect(200);
  await db.pass(ms);
}

test('only shared connected intervals count, even with reconnect',async()=>{
  const {a,b,c}=await fixture();
  const {first:{ticket:x},second:{ticket:y},sessionId}=await confirmedCall(a,b);
  await a.send(x,media(1)).expect(409);
  await joinVideo(a,x,b,y);
  await a.send(x,media(1)).expect(204);
  await talk(a,x,b,y,10000); // only a is connected
  await b.send(y,media(1,true,0)).expect(204);
  await talk(a,x,b,y,30000);
  await a.send(x,media(2,false)).expect(204);
  await a.send(x,media(1)).expect(204); // arrives late, changes nothing
  await talk(a,x,b,y,20000);
  await a.send(x,media(3)).expect(204);
  await talk(a,x,b,y,12000);
  await b.leave(y);
  await a.leave(x);
  for (const [member,partner] of [[a,'b'],[b,'a']]) {
    const {history,days}=(await member.progress()).body;
    assert.equal(history.length,1);
    assert.equal(history[0].id,sessionId);
    assert.equal(history[0].partner,partner);
    near(history[0].ms,42000);
    assert.equal(Object.values(days).reduce((sum,ms)=>sum+ms),history[0].ms);
  }
  assert.equal((await c.progress()).body.days,undefined);
  assert.deepEqual(await db.query('select * from practice_results'),[]);
});

test('a call both people drop out of ends when they were last heard of',async()=>{
  const released=[];
  const relay={...fakeRelay(),release:async p=>{released.push(...p);}};
  const {a,b,sweep}=await fixture({relay});
  const {first:{ticket:x},second:{ticket:y},sessionId}=await confirmedCall(a,b);
  await joinVideo(a,x,b,y);
  await a.send(x,media(1));
  await b.send(y,media(1));
  await talk(a,x,b,y,20000);
  await talk(a,x,b,y,40000); // nobody polls for these 40 seconds
  await Promise.all([sweep(),sweep()]);
  assert.deepEqual(released,['pass-1-1','pass-1-2']);
  near((await a.progress()).body.history[0].ms,20000);
  near((await b.progress()).body.history[0].ms,20000);
  const [session]=await db.query('select ended_at from practice_sessions where id=$1',[sessionId]);
  assert.ok(session.ended_at);
});

test('confirmed chat without media does not earn speaking time',async()=>{
 const {a,b}=await fixture();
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
  const {a,b,c}=await fixture();
  const {first,second,sessionId}=await confirmedCall(a,b);
  const session=async()=>(await db.query('select * from practice_sessions where id=$1',[sessionId]))[0];
  const {user_a,user_b,exchange_type,languages}=await session();
  assert.deepEqual([user_a,user_b],[idOf('a'),idOf('b')]);
  assert.equal(exchange_type,'mutual');
  assert.deepEqual([...languages].sort(),['English','Malay']);

  await c.report({sessionId,reason:'spam'}).expect(404);
  await a.report({sessionId,reason:'rude'}).expect(422);
  await a.report({sessionId:'not-a-call',reason:'spam'}).expect(422);
  await a.report({sessionId,reason:'spam',reportedId:'c'}).expect(422);

  const filed=(await a.report({sessionId,reason:'harassment',details:'  Kept insulting me. '}).expect(201)).body;
  assert.equal(filed.blocked,false);
  const [report]=db.reports;
  assert.equal(report.reporterId,idOf('a'));
  assert.equal(report.reportedId,idOf('b'));
  assert.equal(report.priority,'high');
  assert.equal(report.details,'Kept insulting me.');
  await a.report({sessionId,reason:'spam'}).expect(409);
  assert.equal((await b.report({sessionId,reason:'promotion'}).expect(201)).body.blocked,false);
  assert.equal(db.reports[1].priority,'medium');

  await a.leave(first.ticket);
  await b.leave(second.ticket);
  assert.ok((await session()).ended_at);
});

test('blocked people are never matched again, in either direction, until unblocked',async()=>{
  const {a,b,c}=await fixture();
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
  const {api}=await fixture();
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
      const n=asked.length;
      await hold;
      return {
        servers:[[{urls:'turn:first-'+n}],[{urls:'turn:second-'+n}]],
        passwords:[`pass-${n}-1`,`pass-${n}-2`],
      };
    },
    async release(passwords) { released.push(...passwords); },
  };
}

test('Each person gets their own relay servers once a call starts, cancelled when it ends',async()=>{
  const relay=fakeRelay();
  const {a,b}=await fixture({relay});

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
  await b.leave(second.ticket).expect(204);
  assert.deepEqual(relay.released,['pass-1-1','pass-1-2']);
});

test('If someone leaves while relay passwords are fetched, no call starts and they are cancelled',async()=>{
  const relay=fakeRelay();
  const {a,b}=await fixture({relay});
  const one=(await a.join().expect(200)).body;
  const two=(await b.join().expect(200)).body;
  await a.accept(one.ticket).expect(200);
  const go=relay.hold();
  const accepting=b.accept(two.ticket).then(r=>r.body);
  while (!relay.asked.length) await new Promise(r=>setTimeout(r,5));
  await a.leave(one.ticket).expect(204);
  go();
  assert.equal((await accepting).state,'left');
  assert.deepEqual(relay.released,['pass-1-1','pass-1-2']);
});

test('people who search at the same moment each get exactly one partner',async()=>{
  const {user,sent,store}=await fixture();
  let pairings=0;
  const {pairMatch}=store;
  store.pairMatch=(...args)=>{ pairings++; return pairMatch(...args); };
  const members=[];
  for (let i=0;i<12;i++) for (const kind of ['a','b']) {
    const name=kind+'-'+i;
    await db.addMember(idOf(name),name);
    members.push({name,me:user(name)});
  }
  await Promise.all(members.map(async m=>{ m.ticket=(await m.me.join().expect(200)).body.ticket; }));
  const partnerOf={};
  for (const m of members) {
    const {state,partner}=(await m.me.poll(m.ticket)).body;
    assert.equal(state,'found');
    partnerOf[m.name]=partner.displayName;
  }
  for (const [name,partner] of Object.entries(partnerOf)) assert.equal(partnerOf[partner],name);
  assert.equal((await db.query('select * from live_matches')).length,12);
  assert.equal(sent.length,12);
  // One attempt each, however many of the people they saw were taken meanwhile.
  assert.ok(pairings<=members.length,`${pairings} attempts`);

  // Everyone accepts at once: each pair gets one call, not two.
  await Promise.all(members.map(m=>m.me.accept(m.ticket).expect(200)));
  const calls=new Map();
  for (const m of members) {
    const {state,sessionId,host}=(await m.me.poll(m.ticket)).body;
    assert.equal(state,'confirmed');
    calls.set(sessionId,[...(calls.get(sessionId)??[]),host]);
  }
  assert.equal(calls.size,12);
  for (const hosts of calls.values()) assert.deepEqual(hosts.sort(),[false,true]);
});

test('a search and a call go on when every API server is replaced',async()=>{
  const {a,b,restart}=await fixture();
  const x=(await a.join()).body.ticket;
  restart();
  const y=(await b.join()).body.ticket;
  restart();
  await a.accept(x).expect(200);
  restart();
  assert.equal((await b.accept(y)).body.state,'confirmed');
  await joinVideo(a,x,b,y);
  await a.send(x,{type:'chat',text:'before'}).expect(204);
  restart();
  await b.send(y,{type:'chat',text:'after'}).expect(204);
  const events=(await a.poll(x,'',0)).body.events;
  assert.deepEqual(events.map(e=>e.text ?? e.type),['ready','offer','before','after']);
});

test('what passes through the database is unreadable, and gone once received',async()=>{
  const relay=fakeRelay();
  const {a,b}=await fixture({relay});
  const {first:{ticket:x},second:{ticket:y}}=await confirmedCall(a,b);
  await a.send(x,{type:'chat',text:'meet me at the station'}).expect(204);
  const everything=async()=>JSON.stringify([
    await db.query('select * from live_matches'),
    await db.query('select * from match_tickets'),
    await db.query('select * from match_events'),
  ]);
  const kept=await everything();
  for (const secret of ['station','chat','turn:','pass-1']) assert.ok(!kept.includes(secret),secret);

  // Received: the next poll says so, and the message is deleted.
  const {version,events}=(await b.poll(y,'',0)).body;
  assert.equal(events[0].text,'meet me at the station');
  await b.poll(y,'',version).expect(200);
  const left=id=>db.query('select * from match_events where user_id=$1',[idOf(id)]);
  assert.equal((await left('b')).length,0);
  assert.equal((await left('a')).length,1);
  // Never received: deleted when the call ends.
  await b.leave(y).expect(204);
  assert.equal((await left('a')).length,0);
  assert.deepEqual(await db.query('select * from live_matches'),[]);
});

test('an app that asks again while waiting is answered, and the older request sent back',async()=>{
  const {a,b}=await fixture();
  const {ticket}=(await a.join()).body;
  const older=a.poll(ticket,'searching').then(r=>r.body);
  await new Promise(r=>setTimeout(r,50));
  if (servers===2) await a.poll(ticket); // the next one reaches the same server again
  const newer=a.poll(ticket,'searching').then(r=>r.body);
  assert.equal((await older).state,'searching');
  await b.join().expect(200);
  if (servers===2) await b.blocks();
  assert.equal((await newer).state,'found');
});

nodeTest('only the API can use the live tables and functions',async()=>{
  const {a}=await fixture();
  await a.join().expect(200);
  const functions=await db.query(`select proname as name,
      has_function_privilege('anon',oid,'execute') or has_function_privilege('authenticated',oid,'execute') as open,
      has_function_privilege('service_role',oid,'execute') as api
    from pg_proc where pronamespace='public'::regnamespace and proname ~ '^(match|library)_'`);
  assert.equal(functions.length,21);
  assert.deepEqual(functions.filter(f=>f.open || !f.api),[]);
  assert.equal((await db.rpc('match_sweep',{},'anon')).error.code,'42501');
  const tables=await db.query(`select relname, relrowsecurity, relpersistence,
      has_table_privilege('anon',oid,'select') or has_table_privilege('authenticated',oid,'select') as open
    from pg_class where relname in ('live_matches','match_tickets','match_events','library_locks','practice_results')
    order by relname`);
  assert.deepEqual(tables.map(t=>[t.relname,t.relrowsecurity,t.open]),
    ['library_locks','live_matches','match_events','match_tickets','practice_results'].map(n=>[n,true,false]));
  // Encrypted chat stays out of the change log and backups.
  for (const t of tables) assert.equal(t.relpersistence,t.relname==='practice_results'?'p':'u');
});

nodeTest('running the migration again keeps searches and calls going',async()=>{
  const {a,b}=await fixture();
  const x=(await a.join()).body.ticket;
  await db.script(readFileSync(new URL('../../supabase/migrations/0007_match_queue.sql',import.meta.url),'utf8'));
  assert.equal((await b.join()).body.state,'found');
  assert.equal((await a.poll(x)).body.state,'found');
});
