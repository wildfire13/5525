'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js'),R=require('./road-encounters.cjs');
const y='character_yuno',m='character_mirei',t='character_teo';
const reload=s=>C.deserialize(C.serialize(s)),event=s=>C.view(s).roadChoiceEvent;
function fixture(battle=false,trial='north-v1'){
  const s=C.create({returningPlayer:false,roadTrial:'60/20',growthTrial:'40',roadChoiceTrial:trial});
  assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
  assert(C.select(s,[y,m,t]));
  Object.assign(s.characters[y],{xp:100,level:2,statPoints:2,skillPoints:1});assert(C.allocate(s,y,'str',2));
  for(const id of [y,t])for(const slot of ['upperBody','lowerBody','feet','accessory1'])
    assert(C.inventoryAction(s,id,C.equipment(s.characters[id])[slot],'depositEquipped',null,1,slot,C.inventoryToken(s)));
  for(let i=0;i<500;i++){
    s.roadTrial.seed=String(i).padStart(36,'0');
    const roll=n=>R.roll(s.roadTrial,'party-1',3,'astaris','north',n);
    if(roll(0)>=.2&&(battle?roll(1)<.2:roll(1)>=.6))break;
  }
  assert(C.accept(s,'astaris-north-2-1',y)&&C.depart(s,'north'));
  assert(!event(s));assert(C.travel(s,'safe')&&s.phase==='camp');
  assert(C.rest(s)&&C.onward(s));return s;
}
function commit(s,id,route='safe'){
  const initial=C.serialize(s),v=event(s),q=v.choices.find(c=>c.id===id).routes[route];
  assert.deepEqual(v,event(s));assert.equal(C.serialize(s),initial);
  assert(!C.travelWithChoice(s,v.key,id,'treat'));assert(!C.travelWithChoice(s,v.key,'bad',route));
  assert(!C.travelWithChoice(reload(s),v.key,id,route));
  assert.equal(C.serialize(s),initial);
  const time=s.worldTime;
  assert(C.travelWithChoice(s,v.key,id,route));assert.equal(s.worldTime,time+q.moveHours);
  assert.equal(s.worldTime,q.conditions.arrival);
  assert(!C.travelWithChoice(s,v.key,id,route));return q;
}
for(const battle of [false,true])for(const id of ['speed','growth']){
  let s=fixture(battle);
  const deliveryXp=event(s).deliveryXp;
  const q=commit(s,id),f=battle?q.withBattle:q.withoutBattle;
  assert.equal(s.phase,battle?'deployment':'arrival');
  s=reload(s);
  if(battle){
    const retreat=reload(s);assert(C.retreat(retreat));assert(!retreat.activeQuest&&!retreat.result.roadDecision);
    assert(C.begin(s));
    // Isolate settlement from combat tactics, preserve the actual finish and clock.
    for(const u of s.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
    assert(C.act(s,'action_defend',null)&&C.finishBattle(s));
  }
  assert(C.arrive(s));s=reload(s);
  const xp=s.characters[m].xp;
  assert(C.completeQuest(s));
  const r=s.result,d=r.roadDecision;
  assert.deepEqual([r.hours,r.gold,r.rp,r.quality],[f.hours,f.reward,f.rp,'S']);
  assert.equal(r.xp,deliveryXp);assert.equal(r.hours,9+Number(battle)+Number(id==='growth'));
  assert.equal(d.choice,id);assert.equal(d.xpEach,id==='speed'?0:15);
  assert.equal(s.characters[m].xp-xp,r.xp+d.xpEach);
  assert.equal(Object.values(s.bonds).flatMap(row=>row.events.filter(e=>e.eventId===d.eventId)).length,d.bondPairs);
  assert.equal(d.bondPairs,id==='speed'?0:3);
  const next=reload(s),saved=C.serialize(next);
  assert(!C.completeQuest(next));assert.equal(C.serialize(next),saved);
  console.log('PASS',battle,id,r.hours,r.gold,r.rp,r.xp,d.xpEach,d.bondPairs);
}
{
  const s=fixture(false,null);assert(!event(s)&&!event(reload(s)));
  assert(!C.travelWithChoice(s,'fake','growth','short'));assert(C.travel(s,'short'));
  assert(!s.activeQuest.roadDecision);
  const v=fixture();
  for(const changed of [
    {tutorial:{active:true}},{activeQuest:{...v.activeQuest,dispatchIntro:true}},
    {activeQuest:{...v.activeQuest,scenario:true}},{activeQuest:{...v.activeQuest,eventId:'wheel'}},
    {journey:{...v.journey,returning:true}},{journey:{...v.journey,campCareTrial:true}}
  ])assert(!C.travelWithChoice({...v,...changed},event(v).key,'speed','short'));
  assert(!C.travelWithChoice({...v,dispatch:{...v.dispatch,parties:[{},{}]}},event(v).key,'growth','short'));
  console.log('PASS old slots, ordinary travel, tutorial/special/return and dispatch excluded');
}
{
  let s=fixture();
  // The same poisoned carrier survives a one-hour shortcut, not two hours.
  s.characters[y].hp=12;s.characters[y].roadPoison=true;
  let risk=reload(s);
  commit(s,'speed','short');assert.equal(s.characters[y].hp,1);assert.equal(s.phase,'arrival');
  commit(risk,'growth','short');assert(risk.result.freightFailed);assert(!risk.result.roadDecision);
  assert.equal(risk.characters[y].rescueUntil,risk.worldTime+24);
  assert(!reload(risk).activeQuest);
  console.log('PASS actual road poison time, failure, rescue deadline');
}
{
  let s=fixture();
  s.characters[m].hp=1;s.characters[m].roadPoison=true;
  commit(s,'growth');s=reload(s);assert(C.arrive(s)&&C.completeQuest(s));
  const d=s.result.roadDecision;
  assert(d.members.includes(m));assert.deepEqual(d.recipients,[y,t]);assert.equal(d.bondPairs,1);
  assert(!Object.values(s.bonds).some(row=>row.events.filter(e=>e.eventId===d.eventId).length>1));
  console.log('PASS KO filtered by fixed travelling IDs');
}
{
  const s=fixture(),key=event(s).key;
  // A new quote cannot change either the seed or the pre-existing encounter outcome.
  const baseline=reload(s);assert(C.travel(baseline,'safe'));commit(s,'growth');
  assert.equal(baseline.phase,s.phase);assert.equal(baseline.worldTime,s.worldTime);
  assert(!C.travelWithChoice(reload(s),key,'speed','safe'));
  const bad=structuredClone(s);bad.activeQuest.roadDecision.questToken++;
  assert.throws(()=>reload(bad));
  const duplicate=structuredClone(s);duplicate.activeQuest.roadDecision.members.push(y);
  assert.throws(()=>reload(duplicate));
}
// Same campaign and combat RNG. Use real turns, no forced result or enemy HP edits.
function playBoth(){
  const B=require('./campaign-battle.js');
  const origin=fixture(true);
  for(const id of ['speed','growth']){
    let seed=102;Math.random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
    let s=reload(origin);const q=commit(s,id).withBattle;
    assert(C.begin(s));let actions=0;
    while(!s.battle.result&&actions++<150){
      const b=s.battle,a=b.units.find(u=>u.id===b.actor);
      let {kind,target}=B.chooseAction(b,a);
      if(a.id===y){
        const pos=[...B.paths(b,a).keys()].filter(p=>p%10>a.pos%10&&B.legal(b,'action_move',p)).sort((l,r)=>r%10-l%10)[0];
        if(pos!==undefined){kind='action_move';target=pos;}
      }
      assert(C.act(s,kind,target));
      if(actions===1)s=reload(s);
    }
    assert.equal(s.battle.resultKind,'breakthrough');assert(C.finishBattle(s));
    assert(C.arrive(s)&&C.completeQuest(s));s=reload(s);
    assert.equal(s.result.gold,q.reward);assert.equal(s.result.hours,q.hours);
    assert.equal(s.result.roadDecision.xpEach,id==='growth'?15:0);
    console.log('PASS real battle',id,actions,s.result.outcome,s.result.quality,s.result.gold);
  }
}
const random=Math.random;
try{playBoth();}finally{Math.random=random;}

// Take the same consignment home before handing it in. No second prompt or grant.
{
  let s=fixture();commit(s,'growth');assert(C.arrive(s));
  for(const dest of ['astaris','north']){
    assert(C.depart(s,dest));
    for(let stage=0;stage<2;stage++){
      assert(!event(s));assert(C.travel(s,'safe'));
      if(s.phase==='deployment'){
        assert(C.begin(s));
        for(const u of s.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
        assert(C.act(s,'action_defend',null)&&C.finishBattle(s));
      }
      if(stage===0)assert(C.onward(s));
    }
    assert(C.arrive(s));s=reload(s);
  }
  const xp=s.characters[m].xp;
  assert(C.completeQuest(s));assert.equal(s.characters[m].xp-xp,s.result.xp+15);
  assert.equal(s.result.roadDecision.bondPairs,3);
}
async function bridgeTest(){
  const p=require('node:child_process').spawn(process.execPath,[require.resolve('./bridge.cjs')],{
    env:{...process.env,NATIVE5525_ROAD_CHOICE_TRIAL:'north-v1'},stdio:['pipe','pipe','inherit']});
  const lines=require('node:readline').createInterface({input:p.stdout})[Symbol.asyncIterator]();
  const send=async r=>{
    p.stdin.write(JSON.stringify(r)+'\n');
    return JSON.parse((await lines.next()).value);
  };
  try{
    assert((await send({op:'campaign_start',returningPlayer:false})).ok);
    const saved=await send({op:'campaign_save'});
    assert.equal(saved.data.state.roadChoiceTrial,'north-v1');
    const load=s=>send({op:'campaign_load',data:JSON.parse(C.serialize(s))});
    assert(!(await load(fixture(false,null))).campaign.roadChoiceEvent);
    const v=await load(fixture()),fork=v.campaign.roadChoiceEvent;
    const action={op:'campaign',action:'travelWithChoice',args:[fork.key,'growth','safe']};
    assert((await send(action)).ok);
    assert(!(await send(action)).ok);
    const data=(await send({op:'campaign_save'})).data;
    const resumed=await send({op:'campaign_load',data});
    assert.equal(resumed.campaign.phase,'arrival');assert(!resumed.campaign.roadChoiceEvent);
    assert((await send({op:'campaign',action:'arrive'})).ok);
    const settle={op:'campaign',action:'completeQuest'};
    const done=await send(settle);
    assert.equal(done.campaign.result.roadDecision.xpEach,15);
    assert(!(await send(settle)).ok);
    console.log('PASS bridge campaign_start/load, opt-in, single commit, settlement, stale input');
  }finally{p.stdin.end();}
}
bridgeTest().catch(e=>{console.error(e);process.exitCode=1;});
