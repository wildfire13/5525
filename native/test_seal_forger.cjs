'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign'), B=require('./campaign-battle');
const id='seal-forger';
Math.random=()=>.25;
const resume=s=>C.deserialize(C.serialize(s));
for(const ending of ['capture','kill','escape','occupied','lethal']){
  const s=C.create();
  s.location='east';
  assert(!C.board(s).some(q=>q.id===id));
  s.completed=1;
  const hammer=['capture','lethal','occupied'].includes(ending);
  if(hammer)assert(C.buyGear(s,'character_merina','breaker-hammer','rightHand'));
  assert(C.accept(s,id));assert(C.depart(s,'astaris'));assert(C.travel(s,'short',()=>.25));
  const b=s.battle, runner=b.units.find(u=>u.id===b.bounty.targetId);
  const [openLane,exit]=B.fugitiveRoute(b);
  assert.equal(B.grappleCell({pos:b.bounty.net-1},{pos:openLane,hp:runner.hp}),b.bounty.net);
  assert.equal(exit,b.bounty.exit);
  if(ending==='capture'){
    assert(C.deploy(s,'character_rio',openLane));
    assert(C.deploy(s,'character_shion',runner.pos+1));
    assert.equal(B.fugitiveRoute(b)[0],b.bounty.net+10);
  }
  if(ending==='occupied')assert(C.deploy(s,'character_shion',17));
  assert(C.begin(s));
  // Exercise the actual skill at the net boundary; the FHD playthrough covers getting here.
  if(hammer){
    const actor=b.units.find(u=>u.id==='character_merina');
    runner.pos=27;actor.pos=37;b.actor=actor.id;
    if(ending==='lethal')runner.hp=1;
    assert(B.selectSkill(b,'skill_knockback'));
    assert(C.act(s,'action_skill',runner.id));
    if(ending==='occupied'){assert.notEqual(runner.pos,17);assert(runner.hp>0&&runner.hp<runner.max);assert(!b.result);continue;}
  }else if(ending==='kill'){
    const actor=b.units.find(u=>u.id==='character_mirei');
    runner.pos=25;actor.pos=24;b.actor=actor.id;runner.hp=1;
    assert(C.act(s,'action_attack',runner.id));
  }else{
    for(let turn=0;turn<80&&!b.result;turn++)assert(C.act(s,'action_defend',null));
    assert.equal(runner.pos,b.bounty.exit);
  }
  const expected=ending==='lethal'?'kill':ending;
  assert.equal(b.resultKind,'bounty_'+expected);
  const restored=resume(s);
  assert(C.finishBattle(restored));assert.equal(restored.result.gold,{capture:120,kill:60,escape:0}[expected]);
  const after=resume(restored);
  assert(!C.finishBattle(after));assert(C.acknowledge(after));
  assert.equal(C.board(after).some(q=>q.id===id),ending==='escape');
}
console.log('Seal forger: release, escape route, live net, occupied net, lethal hit and single payment passed.');
