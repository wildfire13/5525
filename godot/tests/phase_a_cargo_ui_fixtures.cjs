const C=require('../../native/campaign.js'),B=require('../../native/campaign-battle.js');
const assert=require('node:assert/strict'),fresh=require('../../native/test-current-fixture.cjs');
const first='character_yuno',owner='character_marina',guard='character_mirei';
function setup(gate,cargo=true){
 const s=fresh();assert(C.select(s,[first,owner,guard]));
 if(cargo)assert(C.accept(s,gate?'sluice-bell':'astaris-west-0-1',owner));
 assert(C.depart(s,gate?'east':'west'));assert(C.travel(s,gate?'short':'safe',()=>.2));return s;
}
function save(s){const raw=C.serialize(s);assert(C.deserialize(raw));return JSON.parse(raw);}
function play(gate,who,cargo=true){
 const s=setup(gate,cargo);assert(C.begin(s));const b=s.battle;
 const actor=b.units.find(u=>u.id===who);
 let exit;
 if(gate){
   exit=b.sluice.exit; b.sluice.open=true;
   const operator=b.units.find(u=>u.id===guard);const at=b.units.find(u=>u.pos===b.sluice.lever&&u!==operator);if(at)at.pos=operator.pos;operator.pos=b.sluice.lever;
 }else exit=[9,19,29,39,49].find(p=>!b.units.some(u=>u.pos===p||u.pos===p-1));
 for(const u of b.units)u.next=u===actor?1:10000;
 const occupant=b.units.find(u=>u.pos===exit-1&&u!==actor);if(occupant)occupant.pos=actor.pos;actor.pos=exit-1;b.actor=who;
 assert(B.legal(b,'action_move',exit),JSON.stringify({gate,who,exit,positions:b.units.map(u=>[u.id,u.pos])}));
 assert.equal(B.moveOptions(b,actor,[exit])[exit].breakthrough,who===(cargo?owner:first));
 return {save:save(s),exit,actor:who,breakthrough:who===(cargo?owner:first),gate,cargo};
}
const deployment=save(setup(false));
const receipt=fresh();assert(C.accept(receipt,'astaris-west-0-1',first));
receipt.location='west';receipt.activeQuest.elapsedHours=receipt.activeQuest.deadline+1;
receipt.activeQuest.freightHits=1;receipt.activeQuest.freightRepairs=1;
assert(C.completeQuest(receipt));assert.equal(receipt.result.quality,'S');assert.equal(receipt.result.outcome,'late');
module.exports={deployment,receipt:save(receipt),plain_owner:play(false,owner),plain_other:play(false,first),gate_owner:play(true,owner),gate_other:play(true,first),no_cargo:play(false,first,false)};
