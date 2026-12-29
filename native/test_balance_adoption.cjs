'use strict';
// Optional argument: native/ directory of the pre-adoption checkout. CI can
// also produce the same legacy saves with the isolated runner's legacy mode.
const assert=require('node:assert/strict'),path=require('node:path');
const C=require('./campaign'),R=require('./road-encounters.cjs'),defaults=require('./balance-policy.cjs').defaults;
const oldDir=path.resolve(process.argv[2]||__dirname),Old=require(path.join(oldDir,'campaign.js'));
const y='character_yuno',t='character_teo',m='character_mirei',A='party-1',B='party-2';
const north='astaris-north-2-1',south='astaris-south-2-0',xp=defaults.growth;
const shortRate=Number(defaults.road.split('/')[0]);
const reload=s=>C.deserialize(C.serialize(s));
function legacy(fn){
  const prior={...process.env};
  try{
    process.env.NODE_ENV='test';process.env.NATIVE5525_TEST_LEGACY_BALANCE='1';
    return fn();
  }finally{
    for(const k of ['NODE_ENV','NATIVE5525_TEST_LEGACY_BALANCE']){
      if(prior[k]===undefined)delete process.env[k];else process.env[k]=prior[k];
    }
  }
}
function fresh(c,split=false){
  const s=c.create({returningPlayer:false});
  assert(c.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  Object.assign(s,{completed:2,boardRound:2,sequence:2,gold:900});
  assert(c.select(s,[y,m,t]));if(split)assert(c.dispatch.splitParty(s,[t,m]));
  return s;
}
function desk(c,s,cmd,...args){
  assert(c.desk.run(s,cmd,c.desk.view(s).key,...args),cmd+' '+args);
}
function bridge(input){
  return require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:input.map(r=>JSON.stringify(r)).join('\n')+'\n',encoding:'utf8',maxBuffer:32000000
  }).trim().split('\n').map(JSON.parse);
}
assert(!process.env.NATIVE5525_TEST_LEGACY_BALANCE);
const [start,save]=bridge([{op:'campaign_start',returningPlayer:false},{op:'campaign_save'}]);
assert(start.ok&&save.ok);
const production=save.data.state;
assert.equal(production.balanceRevision,1);assert.equal(production.roadTrial.profile,defaults.road);
assert.equal(production.growthTrial,xp);assert(!production.roadChoiceTrial);
assert.notEqual(C.create().roadTrial.seed,production.roadTrial.seed);
const oldTown=legacy(()=>Old.serialize(fresh(Old)));
const migrated=C.deserialize(oldTown);
assert(!JSON.parse(oldTown).state.roadTrial);
assert.equal(migrated.characters[y].xp,0);
assert.deepEqual(migrated.roadTrial,reload(migrated).roadTrial);
const [load,second]=bridge([{op:'campaign_load',data:JSON.parse(oldTown)},{op:'campaign_save'}]);
assert(load.ok&&second.ok);assert.deepEqual(second.data.state.roadTrial,migrated.roadTrial);
assert.equal(load.campaign.board.find(q=>q.id===north).rewards.characterXp.onTime,xp);
for(const options of [{growthTrial:'60'},{roadTrial:'80/40'},{growthTrial:'40',roadTrial:'40/10'},{roadChoiceTrial:'north-v1'}]){
  const data=legacy(()=>Old.serialize(Old.create(options)));
  assert.deepEqual(JSON.parse(C.serialize(C.deserialize(data))),JSON.parse(data));
}
console.log('PASS production bridge, stable old file, trial profiles, no backfill');
function finish(c,s){
  if(s.phase==='deployment')assert(c.begin(s));
  for(const u of s.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
  assert(c.act(s,'action_defend',null)&&c.finishBattle(s));
}
function outcome(c,s){
  const out=[];
  for(let i=0;i<12&&s.phase!=='result';i++){
    out.push([s.phase,s.worldTime,s.journey?.hours,c.forecast(s,'safe'),s.characters[m].hp]);
    if(s.phase==='town'){if(s.location==='north')assert(c.completeQuest(s));else assert(c.depart(s,'north'));}
    else if(s.phase==='road')assert(c.travel(s,'safe',()=>.3));
    else if(s.phase==='deployment'||s.phase==='battle')finish(c,s);
    else if(s.phase==='camp')assert(c.onward(s));
    else if(s.phase==='arrival')assert(c.arrive(s));
    else assert.fail(s.phase);
  }
  assert.equal(s.phase,'result');out.push([s.result,s.worldTime,s.gold,s.partyRP,s.characters[y].xp]);return out;
}
const files=legacy(()=>{
  const s=fresh(Old),data={};
  assert(Old.accept(s,north,y));data.accept=Old.serialize(s);
  assert(Old.depart(s,'north'));data.road=Old.serialize(s);
  assert(Old.travel(s,'safe',()=>.3));data.deploy=Old.serialize(s);
  assert(Old.begin(s));data.battle=Old.serialize(s);
  finish(Old,s);data.camp=Old.serialize(s);
  const back=Old.deserialize(data.camp);assert(Old.turnBack(back,()=>.3));data.back=Old.serialize(back);
  assert(Old.onward(s));data.leg2=Old.serialize(s);
  assert(Old.travel(s,'safe',()=>.3));finish(Old,s);data.arrival=Old.serialize(s);
  assert(Old.arrive(s));data.unpaid=Old.serialize(s);
  assert(Old.completeQuest(s));data.paid=Old.serialize(s);
  return data;
});
for(const [name,file] of Object.entries(files)){
  const old=legacy(()=>outcome(Old,Old.deserialize(file)));
  const s=reload(C.deserialize(file));
  if(s.activeQuest)assert(!C.view(s).activeQuest.rewards.characterXp);
  assert.deepEqual(outcome(C,s),old,name);
  assert(!C.completeQuest(reload(s)));
}
console.log('PASS old vs resumed',Object.keys(files));
{
  const s=C.deserialize(files.deploy),seed=s.roadTrial.seed;
  assert(C.retreat(s)&&C.acknowledge(s));assert.equal(s.roadTrial.seed,seed);
  assert(C.accept(s,north,y)&&C.depart(s,'north'));
  assert.equal(C.view(s).activeQuest.rewards.characterXp.onTime,xp);
  assert.equal(C.forecast(s,'short').encounterPercent,shortRate);
  const copy=reload(s);assert(C.travel(s,'short')&&C.travel(copy,'short'));
  assert.equal(s.phase,copy.phase);assert.equal(copy.roadTrial.seed,seed);
}
for(const late of [false,true])for(const exp of [false,true]){
  const s=C.create(),q=C.board(s).find(o=>!o.eventId&&o.rewardType===(exp?'experience':'money'));
  assert(C.accept(s,q.id,y));s.location=q.to;s.activeQuest.elapsedHours=q.deadline+Number(late);
  Object.assign(s.characters[m],{hp:0,rescueUntil:s.worldTime+10});
  const amount=q.rewards.characterXp[late?'late':'onTime'];
  assert(C.completeQuest(s));assert.equal(s.result.xp,amount);
  assert.equal(s.characters[y].xp,exp?(late?97:150):xp);
  assert.equal(s.characters[m].xp,exp?amount:0);
  if(!exp){assert(s.result.xpRecipients.includes(y)&&!s.result.xpRecipients.includes(m));assert.deepEqual(reload(s).result.xpRecipients,s.result.xpRecipients);}
  else assert(!s.result.xpRecipients);
  assert(!C.completeQuest(reload(s)));
}
console.log('PASS rollback, same seed, subsequent contract, late, EXP-only, living recipients');
function splitFile(id,empty=false){
  return legacy(()=>{
    const s=fresh(Old,true);
    desk(Old,s,'focus',id);
    if(!empty)desk(Old,s,'accept',id===B?north:south);
    desk(Old,s,'move',id===B?'north':'south');
    Object.assign(s.characters[m],{hp:130,roadPoison:true});
    return Old.serialize(s);
  });
}
function answer(c,s,choice){
  const e=c.desk.view(s).priority;
  desk(c,s,'respond',e.partyId,e.eventId,choice);
}
function trace(c,s){
  const steps=[];
  for(let i=0;i<15;i++){
    const v=c.desk.view(s);
    steps.push([s.worldTime,s.characters[m].hp,s.characters[t].xp,s.gold,s.partyRP,
      v.parties.map(p=>[p.remaining,p.arrivalAt,p.roadChoices,p.settlement]),v.pending]);
    if(v.priority)answer(c,s,'short');
    else if(s.dispatch.parties.some(p=>p.order))desk(c,s,'advance');
    else return steps;
  }
  assert.fail('dispatch stalled');
}
for(const empty of [true,false]){
  const data=splitFile(B,empty);
  const before=legacy(()=>trace(Old,Old.deserialize(data)));
  const s=C.deserialize(data);
  assert.deepEqual(trace(C,reload(s)),before);
  desk(C,s,'advance');
  const pending=reload(s);
  assert(!C.desk.view(pending).parties[1].roadChoices.short.encounterPercent);
  answer(C,pending,'fight');
  assert(reload(pending).dispatch.encounter);
  if(empty){
    const copy=C.deserialize(data);
    desk(C,copy,'cancel');desk(C,copy,'move','north');desk(C,copy,'advance');
    assert(C.desk.view(copy).parties[1].roadChoices.short.encounterPercent>0);
  }
}
{
  const empty=legacy(()=>{
    const s=fresh(Old);assert(Old.depart(s,'north'));return Old.serialize(s);
  });
  const s=C.deserialize(empty);assert(!C.forecast(s,'short').encounterPercent);
  assert(C.travel(s,'safe'));assert.equal(s.phase,'deployment');
  assert(C.retreat(s)&&C.acknowledge(s)&&C.depart(s,'north'));
  assert(C.forecast(s,'short').encounterPercent>0);
}
console.log('PASS legacy empty move, cancelled order, pending fight, poison, delivery, timing and payouts');
for(const oldId of [A,B]){
  const s=C.deserialize(splitFile(oldId)),id=oldId===A?B:A;
  const index=id===A?0:1,who=id===A?y:t;
  desk(C,s,'focus',id);
  const offer=C.desk.view(s).parties[index].offers.find(o=>o.id===(id===A?south:north));
  assert.equal(offer.rewards.characterXp.onTime,xp);
  desk(C,s,'accept',offer.id);desk(C,s,'move',offer.to);
  const v=C.desk.view(s).parties;
  assert.equal(v[index].quest.rewards.characterXp.onTime,xp);
  assert(!v[1-index].quest.rewards.characterXp);
  // Pin the non-encounter side of the new team's comparison.
  for(let i=0;i<500;i++){
    s.roadTrial.seed=String(i).padStart(36,'0');
    if(R.roll(s.roadTrial,id,v[index].quest.token,'astaris',offer.to,0)*100>=shortRate)break;
  }
  if(s.rollback)s.rollback.roadTrial.seed=s.roadTrial.seed;
  const resumed=reload(s);
  const rows=trace(C,resumed);
  assert(rows.some(r=>r[5][index][2]?.short.encounterPercent===shortRate));
  assert.equal(resumed.characters[who].xp,xp);
  assert.equal(resumed.characters[id===A?t:y].xp,0);
  const after=reload(resumed);
  assert.deepEqual(after.dispatch.parties.map(p=>p.settlement.xp),index?[0,xp]:[xp,0]);
  console.log('PASS mixed old',oldId,'new',id,'settlements',after.worldTime);
}
{
  // Legacy B and new empty A meet halfway. Elided distance must not add poison.
  const s=C.deserialize(splitFile(B));
  s.location='north';desk(C,s,'focus',A);desk(C,s,'move','astaris');
  for(const p of s.dispatch.parties){p.order.duration=10;p.order.stops=[];}
  for(const id of [y,t])Object.assign(s.characters[id],{roadPoison:true,hp:110});
  desk(C,s,'advance');assert.equal(s.worldTime,5);
  const after=reload(s);answer(C,after,'link');desk(C,after,'advance');
  assert.equal(after.worldTime,9);assert.equal(after.dispatch.linkups.length,1);
  for(const id of [y,t])assert.equal(after.characters[id].hp,110-9*Math.floor(C.stats(s.characters[id]).max/10));
  assert.equal(reload(after).dispatch.linkups.length,1);
  console.log('PASS one crossing at 5h, arrival 9h and 9 poison ticks');
}
// A stray QA variable alone cannot change a normal bridge start.
process.env.NATIVE5525_TEST_LEGACY_BALANCE='1';
try{assert.equal(C.create().balanceRevision,1);}finally{delete process.env.NATIVE5525_TEST_LEGACY_BALANCE;}
{
  const s=C.deserialize(files.accept);
  assert(!C.view(s).activeQuest.rewards.characterXp);
  const original=s.roadTrial.seed;
  assert.equal(s.rollback.roadTrial.seed,original);
  const q=s.activeQuest;
  assert.equal(R.rates(s,q),null);
  assert.equal(s.characters[y].xp,0);
  s.location='north';q.elapsedHours=q.deadline+1;
  assert(C.completeQuest(s));assert.equal(s.result.xp,0);
  assert.equal(reload(s).characters[y].xp,0);
}
{
  // Same input file presented with different object key order, before autosave.
  const original=JSON.parse(files.camp),reordered=structuredClone(original);
  reordered.state=Object.fromEntries(Object.entries(reordered.state).reverse());
  assert.deepEqual(C.deserialize(original).roadTrial,C.deserialize(reordered).roadTrial);
}
console.log('PASS environment isolation, late legacy payout, rollback seed and pre-save repeat');
