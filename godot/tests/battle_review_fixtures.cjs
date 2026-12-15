"use strict";
const C=require('../../native/campaign.js'),B=require('../../native/campaign-battle.js'),assert=require('assert/strict');
const MAGE='character_merina',WARRIOR='character_mirei',SCOUT='character_rio';
function fixture(selfHeal){
 const s=require('../../native/test-current-fixture.cjs')();assert(C.depart(s,'east'));assert(C.travel(s,'short',()=>.5));assert(C.begin(s));
 const b=s.battle, mage=b.units.find(u=>u.id===MAGE), guard=b.units.find(u=>u.id===WARRIOR);
 b.units.forEach(u=>{u.next=10000;u.hp=u.max;});mage.next=1;mage.hp=70;guard.pos=32;guard.hp=selfHeal?guard.max:60;b.actor=mage.id;
 const enemy=b.units.find(u=>u.side==='enemy'&&u.job==='job_warrior');assert(enemy);enemy.next=2;
 const target=selfHeal?mage:guard;target.hp=Math.max(1,target.max-70);
 const action=B.chooseAction(b,mage);
 assert.equal(action.kind,'action_skill');assert.equal(action.target,target.id);
 assert(C.validate(s).ok,C.validate(s).error);return JSON.parse(C.serialize(s));
}
function finish(){
 const f=fixture(true),b=f.state.battle;
 b.units.forEach(u=>{u.next=10000;if(u.side==='enemy')u.hp=0;});
  const archer=b.units.find(u=>u.id===SCOUT),enemy=b.units.find(u=>u.side==='enemy'&&u.job==='job_warrior');
  archer.pos=24;archer.next=1;b.actor=archer.id;enemy.hp=1;enemy.pos=34;enemy.next=2;
  assert(B.legal(b,'action_attack',enemy.id),'final attack has a reachable enemy');
 assert(C.validate(f.state).ok,C.validate(f.state).error);return f;
}
// #444: exercise both outcomes through the real campaign bridge, without
// letting the normal 89% night-time forecast make a one-hit QA flaky.
function focusOutcome(expectedHit){
 const save=finish(), battle=save.state.battle;
 battle.accuracyTrial={policy:'situational',weather:'clear',seed:expectedHit?1:15,last:[]};
 const loaded=C.deserialize(save), b=loaded.battle;
 const target=b.units.find(u=>u.side==='enemy'&&u.hp>0).id;
 assert(B.act(b,'action_attack',target));
 assert.equal(b.accuracyTrial.last[0].hit,expectedHit);
 assert.equal(b.units.find(u=>u.id===target).hp,expectedHit?0:1);
 assert.equal(Boolean(b.result),expectedHit);
 return save;
}
// Keep Unicode intact through Windows OS.execute text decoding.
console.log(JSON.stringify({self:fixture(true),other:fixture(false),finish:finish(),focusWin:focusOutcome(true),focusMiss:focusOutcome(false),woundedCamp:JSON.parse(C.serialize(require("../../native/trials/camp-care-fixtures.cjs").camp(C.serialize(C.create()))))}).replace(/[^\x00-\x7f]/g,c=>"\\u"+c.charCodeAt(0).toString(16).padStart(4,"0")));
