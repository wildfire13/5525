'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js'),B=require('./campaign-battle.js');
const {battleAction}=require('./trials/two-squad-fixtures.cjs');
const porter='character_yuno';
Math.random=()=>0.25;
const town=C.create(),p=town.characters[porter];
town.completed=1;
p.accessory2='empty-accessory2';p.inventory.potion=4;
Object.assign(p,{xp:100,level:2,skillPoints:1,statPoints:2});
const snapshot=C.serialize(town);
const offer=C.board(town)[0].id;
const estimate=C.growthPreview(town,porter,{str:1,agi:0,int:0},C.allocationToken(town,porter),offer);
assert.deepEqual([estimate.hours,estimate.nextHours],[10,6]);
assert.equal(estimate.transport.carrying,18);
assert.equal(C.serialize(town),snapshot);
assert.equal(C.growthPreview(town,porter,{str:3,agi:0,int:0},C.allocationToken(town,porter),offer),null);

function playBattle(s){
  assert(C.deploy(s,porter,43));assert(C.begin(s));
  const b=s.battle;
  if(b.bankVolley)assert.deepEqual(b.hardThreat.cells,b.bankVolley);
  let attacks=0,escapes=0;
  for(let i=0;!b.result&&i<300;i++){
    const actor=b.units.find(u=>u.id===b.actor);
    const steps=[...B.paths(b,actor,B.moveReach(actor)).keys()].filter(pos=>B.legal(b,'action_move',pos));
    const before=JSON.stringify(b),options=B.moveOptions(b,actor,steps);
    assert.equal(JSON.stringify(b),before);
    for(const option of Object.values(options)){
      attacks+=option.targets.length;
      if(option.breakthrough)escapes++;
    }
    const [action,target]=battleAction(s);
    assert(C.act(s,action,target));
    if(action==='action_move'&&options[target]?.breakthrough)assert.equal(b.resultKind,'breakthrough');
  }
  assert(C.finishBattle(s));
  return {attacks,escapes};
}
for(const round of [0,2]){
  const s=C.create();s.completed=1;s.boardRound=round;
  const q=C.board(s)[0];
  assert(C.accept(s,q.id,porter));assert(C.depart(s,q.to));assert(C.travel(s,'short'));
  playBattle(s);
  assert(C.onward(s));assert(C.travel(s,'short'));
  assert.equal(s.journey.destination,round===2?'south':'east');
  assert.deepEqual(s.battle.bankVolley,round===2?[43,44,45]:undefined);
  C.deserialize(C.serialize(s));
  const options=playBattle(s);
  assert(options.attacks>0&&options.escapes>0);
  assert(C.arrive(s));assert(C.completeQuest(s));
  assert.match(C.deserialize(C.serialize(s)).result.crewLine,/ユノ/);
  assert(C.acknowledge(s));
  s.location='astaris';
  assert.equal(C.view(s).board.find(q=>q.suggested).id,'old-bridge-defense');
  assert.equal(s.activeQuest,null);
}
