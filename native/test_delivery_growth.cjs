'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js'),D=C.desk;
const reload=s=>C.deserialize(C.serialize(s));
const porter='character_yuno',other='character_teo',guard='character_mirei';
for(const growthTrial of ['40','60']){
  for(const late of [false,true])for(const experience of [false,true]){
    let s=C.create({growthTrial});
    const q=C.board(s).find(o=>o.rewardType===(experience?'experience':'money')&&!o.eventId);
    assert(C.accept(s,q.id,porter));
    const xp=experience?(late?97:150):Number(growthTrial);
    assert.equal(q.rewards.characterXp[late?'late':'onTime'],xp);
    s.location=q.to;s.activeQuest.elapsedHours=q.deadline+Number(late);
    s=reload(s);assert(C.completeQuest(s));s=reload(s);
    assert.equal(s.result.xp,xp);assert.equal(s.result.rp,late?60:100);
    assert.equal(s.result.gold,experience?0:late?117:180);
    assert(!C.completeQuest(s));assert.equal(s.characters[other].xp,0);
    for(const id of s.selected)assert.equal(s.characters[id].xp,xp);
    assert.equal(C.view(s).roster.find(u=>u.id===porter).nextLevelXp,100-xp%100);
    console.log('PASS money/EXP, late and reload',growthTrial,experience,late);
  }
  const s=C.create({growthTrial});s.completed=1;
  const id='old-bridge-defense';
  assert(C.accept(s,id)&&C.depart(s,'south')&&C.travel(s,'safe',()=>.25));
  assert(C.deploy(s,'character_rio',25)&&C.begin(s));
  for(let i=0;i<100&&!s.battle.result;i++)assert(C.act(s,'action_defend',null));
  assert(C.finishBattle(s));assert.equal(s.result.xp,Number(growthTrial));
  assert.equal(reload(s).characters[porter].xp,Number(growthTrial));assert(!C.finishBattle(s));
  console.log('PASS special defense, no duplicate',growthTrial);
}
function run(s,cmd,...args){assert(D.run(s,cmd,D.view(s).key,...args),cmd);}
{
  let s=C.create({returningPlayer:false,growthTrial:'40'});
  assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
  assert(C.select(s,[porter,guard,other])&&C.dispatch.splitParty(s,[other,guard]));
  const id='party-2';run(s,'focus',id);
  const offer=D.view(s).parties[1].offers.find(o=>o.id==='astaris-north-2-1');
  assert.equal(offer.rewards.characterXp.onTime,40);
  run(s,'accept',offer.id);run(s,'move','north');run(s,'advance');
  run(s,'respond',id,D.view(s).pending[0].id,'short');run(s,'advance');
  const args=[id,D.view(s).pending.find(e=>e.kind==='delivery').id];
  run(s,'respond',...args);s=reload(s);
  assert(!D.run(s,'respond',D.view(s).key,...args));
  assert.equal(s.characters[porter].xp,0);
  for(const who of [other,guard])assert.equal(s.characters[who].xp,40);
  assert.equal(s.dispatch.parties[1].settlement.xp,40);
  console.log('PASS second team only, settlement once');
}
{
  const s=C.create({growthTrial:'60'});
  assert(C.accept(s,'astaris-east-0-0',porter));
  assert(C.depart(s,'east')&&C.travel(s,'short',()=>.25)&&C.begin(s));
  assert(C.retreat(s));assert.equal(reload(s).characters[porter].xp,0);
  console.log('PASS retreat no delivery XP');
}
{
  const s=C.create({growthTrial:'60'});
  assert(C.accept(s,'astaris-east-0-0',porter));
  delete s.activeQuest.rewardRevision;delete s.activeQuest.rewardType;
  s.location='east';s.activeQuest.elapsedHours=6;
  const old=reload(s);assert(C.completeQuest(old));assert.equal(old.result.xp,100);assert.equal(old.result.rp,0);
  console.log('PASS legacy contract retains original XP');
}
{
  const rows=[{op:'campaign_start',returningPlayer:false},{op:'campaign_save'}];
  const run=(input,growth)=>require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    env:{...process.env,NATIVE5525_GROWTH_TRIAL:growth},input:input.map(JSON.stringify).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000}).trim().split('\n').map(JSON.parse);
  const [,slot]=run(rows,'40');
  assert.equal(slot.data.state.growthTrial,40);
  const [,same]=run([{op:'campaign_load',data:slot.data},rows[1]],'60');
  assert.deepEqual(same.data.state,slot.data.state);
  const old=C.create();old.completed=3;
  const [,legacy]=run([{op:'campaign_load',data:JSON.parse(C.serialize(old))},rows[1]],'60');
  assert.equal(legacy.data.state.growthTrial,undefined);
  assert.equal(legacy.data.state.characters[porter].xp,0);
  console.log('PASS bridge fixed growth, no backfill on old slot');
}
