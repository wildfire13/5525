'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js');
const {camp,porter,scout,healer}=require('./trials/camp-care-fixtures.cjs');
const seed=C.serialize(C.create());
{
  const first=C.create({returningPlayer:false});
  assert(C.createPlayer(first,{job:'job_porter'}));
  const owner=first.playerProfile.memberId;
  assert.equal(first.characters[owner].inventory.bandage,1);
  assert.equal(C.deserialize(C.serialize(first)).characters[owner].inventory.bandage,1);
  assert(!C.createPlayer(first,{job:'job_porter'}));
  assert.equal(first.characters[owner].inventory.bandage,1);
  assert(C.accept(first,'astaris-east-0-0',owner));
}
const reload=s=>C.deserialize(C.serialize(s));
const care=s=>C.view(s).campCare;
const hp=s=>s.selected.map(id=>s.characters[id].hp);
const mp=s=>s.selected.map(id=>s.characters[id].mp);
const potion=s=>C.useItem(s,'potion',porter,healer,C.inventoryToken(s));
function applyAndReload(s,focus){
  const start=s.worldTime;
  const before=C.serialize(s);
  assert(care(s).rest.ok&&care(s).focus.ok);
  const estimate=focus?care(s).focus:care(s).rest;
  assert.equal(care(s).safeHours,C.forecast(s,'safe').travelRemaining);
  assert(!C.focusCare(s,'absent'));
  assert.equal(C.serialize(reload(s)),before);
  assert(focus?C.focusCare(s,porter):C.rest(s));
  s=reload(reload(s));
  assert.equal(s.worldTime-start,focus?1:2);
  assert.equal(estimate.safeHours,C.forecast(s,'safe').travelRemaining);
  assert.equal(estimate.remainingHours,C.forecast(s,'short').travelRemaining);
  assert.equal(care(s).focus.bandages,focus?0:1);
  const saved=C.serialize(s);
  assert(!C.focusCare(s,porter)&&!C.rest(s));
  assert(care(s).rest.reason&&care(s).focus.reason);
  assert.equal(C.serialize(s),saved);
  return s;
}
{
  const s=camp(seed,true,1),start=s.worldTime;
  assert(C.onward(s));
  assert.equal(reload(s).worldTime,start);
  assert.deepEqual(hp(s),[40,40,40]);
  assert.equal(s.characters[healer].inventory.bandage,1);
  assert(!C.rest(s)&&!C.focusCare(s,porter));
}
{
  const s=camp(seed,true);
  const u=s.journey.party.find(x=>x.id===scout);
  u.hp=s.characters[scout].hp=0;
  s.characters[scout].rescueUntil=s.worldTime+12;
  assert(care(s).focus.ok);
  assert(!C.focusCare(s,scout));
  assert(C.focusCare(s,porter));
  assert.equal(reload(s).characters[scout].hp,0);
}
for(const focus of [false,true]){
  const s=applyAndReload(camp(seed),focus);
  assert.deepEqual(hp(s),[focus?100:90,110,110]);
  assert.deepEqual(mp(s),focus?[2,2,2]:[4,4,4]);
  const group=camp(seed,true,1),start=group.worldTime;
  let g=applyAndReload(group,focus);
  assert.deepEqual(hp(g),focus?[110,40,40]:[100,100,100]);
  assert(C.onward(g));assert(C.travel(g,'short',()=>0.25));assert(C.arrive(g));
  assert.equal(g.worldTime-start,focus?3:4);assert.equal(g.worldTime,focus?18:19);
  g=reload(g);
  if(!focus){
    assert(C.completeQuest(g));assert(C.acknowledge(g));assert(C.depart(g,'astaris'));
    assert(C.travel(g,'short',()=>0.25));assert(C.deploy(g,porter,43));assert(C.begin(g));
    const {battleAction}=require('./trials/two-squad-fixtures.cjs');
    for(let i=0;!g.battle.result&&i<400;i++)assert(C.act(g,...battleAction(g)));
    assert(C.finishBattle(g));assert.equal(g.phase,'camp');assert(C.rest(g));
  }
}
for(const group of [false,true]){
  const s=camp(seed,group,1),t=s.worldTime;
  assert(potion(s));assert.equal(s.worldTime,t);assert.equal(s.characters[porter].hp,group?95:85);
  assert(C.rest(s));assert.deepEqual(hp(reload(s)),group?[110,100,100]:[110,110,110]);assert.equal(s.worldTime-t,2);
}
{
  const s=camp(seed,true);delete s.characters[healer].inventory.bandage;assert(!care(s).focus.ok&&care(s).rest.ok);
  s.characters[healer].inventory.bandage=1;
  const u=s.journey.party.find(x=>x.id===healer);u.hp=s.characters[healer].hp=0;u.mp=s.characters[healer].mp=1;
  s.characters[healer].rescueUntil=s.worldTime+2;
  assert(!care(s).focus.ok&&care(s).rest.ok);assert(C.rest(s));
  assert.equal(reload(s).characters[healer].hp,0);assert.equal(s.characters[healer].mp,3);
}
{
  const s=camp(seed,true);
  s.characters[scout].inventory.potion=1;
  assert(C.routeCosts(s).overloaded && care(s).rest.ok);
  s.characters[scout].inventory={'potion':1,'ether':1,'cloth-feet':1};
  assert(!care(s).rest.ok&&!care(s).focus.ok);
}
console.log('PASS  野営A/B、薬併用、3人の実HP/MP、取消相当の保存比較、確定後の二重読込、重点手当て3h・休息4hで到着、役・包帯・所持枠・Wt境界');

for(const exclusive of [false,true]){
  const s=camp(seed,true),c=s.characters[healer];
  s.journey.party.find(u=>u.id===healer).hp=c.hp=0;
  c.rescueUntil=s.worldTime+2;
  if(exclusive)c.rescueExclusive=true;
  const t=reload(s),before=C.serialize(t),v=care(t);
  assert.equal(v.rescue[0].until,v.hours+v.rest.duration);
  assert.equal(v.rescue[0].rescueExclusive,exclusive);
  assert.equal(C.serialize(t),before);
  assert(C.rest(t));
  const after=reload(t);
  assert.equal(after.worldTime,c.rescueUntil);
  assert.equal(C.view(after).roster.find(u=>u.id===healer).dead,exclusive);
  assert.equal(care(after).rescue.length,exclusive?0:1);
  assert.equal(care(after).remainingHours,v.rest.remainingHours);
  assert.equal(care(after).safeHours,v.rest.safeHours);
  console.log('PASS camp rescue at deadline, exclusive:',exclusive);
}
