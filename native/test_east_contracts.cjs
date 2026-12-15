'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),B=require('./campaign-battle');
const carrier='character_yuno',fast='astaris-east-0-0',parts='astaris-east-0-2';
const restore=s=>C.deserialize(C.serialize(s));
function journey(id){
  let seed=2;
  const draw=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  Math.random=draw;
  let s=C.create(),battles=0,earned=0,hotel=0;
  const start=s.gold;
  for(const leg of [id,'east-astaris-1-1']){
    const offer=C.board(s).find(q=>q.id===leg);
    assert(offer);
    if(leg!==id)assert.equal(offer.reward,id===fast?120:240);
    assert(C.accept(s,leg,carrier)&&C.depart(s,offer.to));
    s=restore(s);
    for(let stage=0;stage<2;stage++){
      assert(C.travel(s,stage===0&&leg===parts?'brace':'short',draw));
      if(s.phase==='arrival')break;
      assert(C.begin(s));battles++;
      for(let n=0;n<220&&!s.battle.result;n++){
        const b=structuredClone(s.battle),a=b.units.find(u=>u.id===b.actor);
        const {kind,target}=B.chooseAction(b,a);
        assert(C.act(s,kind,target));
      }
      assert(C.finishBattle(s)&&!s.result);
      if(!stage){assert(C.rest(s));assert(C.onward(s));}
    }
    assert(C.arrive(s)&&C.completeQuest(s));
    earned+=s.result.gold;
    assert.match(s.result.workDetail,/品質/);
    s=restore(s);
    assert(C.acknowledge(s));
    if(leg!==id&&C.view(s).inn.needsRecovery){assert(C.inn(s));hotel=30;}
  }
  console.log('PASS',id,{hours:s.worldTime,battles,earned,hotel,combat:battles*8,wages:start+earned+battles*8-hotel-s.gold,net:s.gold-start});
  return s.gold;
}
assert(journey(fast)<journey(parts));
for(const option of ['short','safe','brace']){
  let s=C.create();assert(C.accept(s,parts,carrier)&&C.depart(s,'east'));
  const event=C.view(s).roadPassage;
  assert(event.guide&&event.requirement.includes('15'));
  const hp=s.characters[carrier].hp;
  assert(C.travel(s,option,()=>0.1));
  assert.equal(s.characters[carrier].hp,hp-(option==='short'?5:0));
  assert(!C.travel(s,option));restore(s);
  console.log('PASS crossing',option);
}
for(const hours of [6,7]){
  let s=C.create();assert(C.accept(s,fast,carrier));s.location='east';s.activeQuest.elapsedHours=hours;
  assert(C.completeQuest(s));assert.match(s.result.workDetail,/品質S/);
  assert.equal(s.result.outcome,hours===6?'success':'late');
  assert(C.acknowledge(s));s=restore(s);
  const line=s.eastThanks;assert(line);
  s.location='astaris';assert(C.depart(s,'east'));
  s.phase='arrival';s.journey.stage=2;s.journey.phase='delivery';
  assert(C.arrive(s)&&C.acknowledge(s));s=restore(s);
  assert(!s.eastThanks&&s.history.filter(t=>t===line).length===1);
  console.log('PASS reaction',hours);
}
