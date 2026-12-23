import test from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';
import {createApp} from '../src/app.js';
import {libraryStore} from '../src/store/library.js';
import {unsharedLibrary} from './database.js';

function fixture(){
  const saved=new Map();
  const store={
    ...unsharedLibrary,
    async getAccountStatus(id){return id==='blocked'?'suspended':'active';},
    async readLibrary(id){return structuredClone(saved.get(id)??{done:[],words:[],notes:{}});},
    async writeLibrary(id,book){saved.set(id,book);},
    async listMissions(){return {missions:[{id:'food',kind:'mission'}],decks:[]};}
  };
  const api=request(createApp({store,verifyToken:async id=>({id})}));
  const path='/api/v1/learn';
  const read=id=>api.get(path).set('Authorization','Bearer '+id);
  const put=(event,id='a')=>api.put(path).set('Authorization','Bearer '+id).send(event);
  return {api,path,read,put};
}
const word={type:'save',term:'駅',meaning:'station',source:'Live chat',code:'ja',reading:'eki'};
test('authenticated library isolates accounts, upserts and removes cards',async()=>{
 const {api,path,read,put}=fixture();
 await api.get(path).expect(401);
 await read('blocked').expect(403);
 await put(word,'blocked').expect(403);
 await put({...word,id:'b'}).expect(422);
 await put({...word,term:' '}).expect(422);
 await put(word).expect(200);
 await put({...word,meaning:'train station'}).expect(200);
 const a=(await read('a')).body;
 assert.equal(a.words.length,1);
 assert.equal(a.words[0].meaning,'train station');
 assert.equal((await read('b')).body.words.length,0);
 await put({type:'remove',code:'ja',term:'駅'}).expect(200);
 assert.deepEqual((await read('a')).body.words,[]);
});
test('concurrent notes and objective checks persist independently per language',async()=>{
 const {put,read}=fixture();
 const mission='ja:food';
 const goal={type:'objective',mission,index:0,done:true};
 const note={type:'note',mission,text:'My note'};
 await Promise.all([put(note),put(goal),put({...goal,mission:'ms:food'}),put(word)]);
 await put({...goal,index:3}).expect(422);
 await put({...goal,done:false}).expect(200);
 assert.deepEqual((await read('a')).body.done,['ms:food:0']);
 assert.equal((await read('a')).body.notes[mission],note.text);
 assert.equal((await read('b')).body.notes[mission],undefined);
 await put({...note,text:''});
 assert.deepEqual((await read('a')).body.notes,{});
});
test('private storage adapter creates only on save, reloads and refuses public access',async()=>{
 let bucket=null;
 const files=new Map();
 const api=libraryStore({storage:{
   from:()=>({
    async list(id){return {data:files.has(id+'/library.json')?[{name:'library.json'}]:[]};},
    async download(path){return {data:new Blob([files.get(path)])};},
    async upload(path,bytes){files.set(path,bytes);return {};}
   }),
   async getBucket(){return bucket?{data:bucket}:{error:{statusCode:'404'}};},
   async createBucket(name,options){bucket=options;return {};}
 }});
 const book=await api.readLibrary('a');
 assert.equal(bucket,null);
 book.words.push(word);
 await api.writeLibrary('a',book);
 assert.equal(bucket.public,false);
 assert.deepEqual(await api.readLibrary('a'),book);
 assert.deepEqual((await api.readLibrary('b')).words,[]);
 files.set('b/library.json',JSON.stringify({history:[{partner:'Private',ms:500}]}));
 assert.deepEqual((await api.readLibrary('b')).history,[{partner:'LinguaLink member',ms:500}]);
 bucket.public=true;
 await assert.rejects(api.readLibrary('a'),/private/);
});


test('server dates check-ins with the supplied timezone and rejects backdating',async t=>{
 t.mock.timers.enable({apis:['Date'],now:Date.parse('2026-12-31T16:30:00Z')});
 const {api,path,read}=fixture();
 const check=()=>api.put(path+'?offset=480').set('Authorization','Bearer a').send({type:'checkin'});
 await check().expect(200);
 await check().expect(200);
 assert.deepEqual((await read('a')).body.days,{'2027-01-01':0});
 await api.put(path).set('Authorization','Bearer a').send({type:'checkin',day:'2000-01-01'}).expect(422);
 await api.put(path+'?offset=2000').set('Authorization','Bearer a').send({type:'checkin'}).expect(422);
 t.mock.timers.tick(86400000);
 await check();
 assert.deepEqual((await read('a')).body.days,{'2027-01-01':0,'2027-01-02':0});
});


test('what was done offline keeps its day for a week, but a check-in does not',async t=>{
 t.mock.timers.enable({apis:['Date'],now:Date.parse('2026-12-31T16:30:00Z')}); // 1 January in Kuala Lumpur
 const {api,path,read}=fixture();
 const send=(day,event)=>api.put(`${path}?offset=480&day=${day}`).set('Authorization','Bearer a').send(event);
 const days=async()=>Object.keys((await read('a')).body.days);
 await send('2026-12-30',word).expect(200);
 await send('2026-12-25',word).expect(200);
 assert.deepEqual(await days(),['2026-12-30','2026-12-25']);
 // Too old, or still to come: counts for the day it arrives.
 await send('2026-12-24',word).expect(200);
 await send('2027-01-02',word).expect(200);
 assert.deepEqual(await days(),['2026-12-30','2026-12-25','2027-01-01']);
 await send('2026-12-31',{type:'checkin'}).expect(200);
 assert.equal((await days()).includes('2026-12-31'),false);
 await send('2026-02-31',word).expect(422);
});

test('new words and completed objectives check in once without changing speaking time',async t=>{
  t.mock.timers.enable({apis:['Date'],now:Date.parse('2026-12-17T03:00:00Z')});
  const {put,read}=fixture();
  await put(word).expect(200);
  await put({...word,meaning:'train station'}).expect(200);
  assert.deepEqual((await read('a')).body.days,{'2026-12-17':0});
  t.mock.timers.tick(86400000);
  const task={type:'objective',mission:'ja:food',index:1,done:true};
  await put(task).expect(200);
  t.mock.timers.tick(86400000);
  await put({...task,done:false}).expect(200);
  assert.deepEqual((await read('a')).body.days,{'2026-12-17':0,'2026-12-18':0});
  assert.equal((await read('b')).body.days,undefined);
});
test('published missions are served to active accounts, and objectives follow any mission id',async()=>{
 const {api,path,put}=fixture();
 const missions=id=>api.get(path+'/missions').set('Authorization','Bearer '+id);
 await api.get(path+'/missions').expect(401);
 await missions('blocked').expect(403);
 assert.deepEqual((await missions('a').expect(200)).body,{missions:[{id:'food',kind:'mission'}],decks:[]});
 await put({type:'objective',mission:'ja:small-talk-at-work',index:2,done:true}).expect(200);
 await put({type:'objective',mission:'ja:small-talk-at-work',index:3,done:true}).expect(422);
 await put({type:'note',mission:'ja:Small Talk',text:'x'}).expect(422);
});
