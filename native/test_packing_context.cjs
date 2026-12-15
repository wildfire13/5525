'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),P=require('./packing-context.cjs');
const save=C.serialize,load=s=>C.deserialize(save(s)),rush='astaris-east-0-0',owner='character_yuno',guard='character_mirei';
function check(label,fn){fn();console.log('PASS',label);}
for(const action of ['transfer','deposit','transferEquipped','depositEquipped'])check(action,()=>{
  const s=C.create(),gear=action.endsWith('Equipped'),to=action.startsWith('transfer')?guard:null;
  s.characters[owner].inventory.potion=1;
  const before=save(s),args=[owner,gear?'armor-cloth':'potion',action,to,1,gear?'upperBody':null];
  const q=C.inventoryQuote(s,...args,true,rush);
  assert(q.ok,q.reason);assert.equal(save(s),before);
  const {after,before:b}=q.loadPreview;
  assert.equal(b.sender.total,19);assert.equal(after.sender.total,gear?16:18);
  assert.equal(after.sender.def,gear?2:7);assert.equal(after.sender.spd,6);
  assert.equal(after.hours,10);assert.equal(after.receiver===null,!to);
  assert(!C.inventoryQuote(s,...args,true,'unknown').ok);
  assert.equal(save(s),before);
  assert(!C.inventoryAction(load(s),...args,q.token));
  if(action==='deposit'){
    assert(q.previewOnly);assert(!C.inventoryAction(s,...args,q.token));assert.equal(save(s),before);
    assert(C.warehouseAction(s,owner,'potion','deposit',1,q.token));
  }else assert(C.inventoryAction(s,...args,q.token));
  assert(!C.inventoryAction(s,...args,q.token));
  assert.equal(C.inventoryView(s,owner).weight.total,after.sender.total);
  if(to)assert.equal(C.inventoryView(s,to).weight.total,after.receiver.total);
});
check('speed boundary and stale quote',()=>{
  const s=C.create();s.characters[guard].inventory.potion=3;
  const args=[guard,'potion','deposit',null,1,null];
  const q=C.inventoryQuote(s,...args,true,null);
  assert.equal(q.loadPreview.before.sender.spd,5);assert.equal(q.loadPreview.after.sender.spd,10);
  assert.equal(q.loadPreview.before.hours,null);
  C.tickWorld(s,1);assert(!C.warehouseAction(s,guard,'potion','deposit',1,q.token));
});
function opening(late){
  const s=C.create({returningPlayer:false});assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true}));
  assert(C.accept(s,rush,s.playerProfile.memberId));
  s.location='east';s.activeQuest.elapsedHours=late?7:6;
  assert(C.completeQuest(s));assert(C.acknowledge(s));return load(s);
}
function back(s,hours){
  const q=C.board(s).find(q=>q.to==='astaris'&&q.deadline===6);
  assert(C.accept(s,q.id,s.playerProfile.memberId));assert(C.depart(s,'astaris'));
  // Isolate arrival and settlement from encounter RNG.
  s.journey.stage=2;s.journey.hours=hours;s.journey.phase='delivery';s.phase='arrival';
  assert(C.arrive(s));assert(C.completeQuest(s));assert(!C.completeQuest(s));
  assert(C.acknowledge(s));return load(s);
}
const points=s=>C.view(s).roster.find(u=>u.id===s.playerProfile.memberId).practicePoints;
for(const legacy of [false,true])check('paid backhaul / legacy '+legacy,()=>{
  const s=opening(true);
  if(legacy){delete s.practiceVisit;delete s.missedBook;}
  const home=back(load(s),6),id=home.playerProfile.memberId;
  assert(home.registrationBook);assert.equal(points(home),3);
  const token=C.allocationToken(home,id);
  assert(C.allocateBatch(home,id,{str:3,int:0,agi:0},token,true));
  assert.equal(points(load(home)),0);assert(!C.allocateBatch(home,id,{str:3,int:0,agi:0},token,true));
  assert(C.view(home).board.find(q=>q.id==='north-rescue').packingHelp);
});
check('late twice and normal growth',()=>{
  const s=back(opening(true),7);assert(!s.registrationBook);
  Object.assign(s.characters[s.playerProfile.memberId],{level:2,xp:100,statPoints:2,skillPoints:1});
  assert.equal(points(load(s)),1);
  s.difficulty='hard';assert.equal(points(s),0);
});
check('held, used and removed',()=>{
  const s=back(opening(false),6);assert(s.registrationBook);
  assert(C.registerMember(s,{name:'ウミ',race:'human',job:'job_scout',sex:'female',voiceKey:'recruit-guard-human-male'}));
  assert(C.deleteRegisteredMember(s,s.registeredMember.id));
  const old=load(s);P.book(old,{id:'east-astaris-3-1',deadline:6,weight:3},false);
  assert(!old.registrationBook&&old.bookUsed);
});
check('MVP, KO versus expiry',()=>{
  const s=C.create(),c=s.characters[guard];c.hp=0;c.rescueUntil=12;s.worldTime=12;
  assert.deepEqual(C.view(s).memorial,[]);s.worldTime++;assert.equal(C.view(s).memorial[0].id,guard);
  const unit={id:owner,job:'job_porter',hp:1,max:100,pos:29,side:'ally'};
  assert.equal(P.highlights({result:'ok',resultKind:'breakthrough',units:[unit]}).id,owner);
  assert.equal(P.highlights({result:'ok',failure:true,units:[unit]}),null);
});
