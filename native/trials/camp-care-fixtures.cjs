'use strict';
const assert=require('node:assert/strict');
const C=require('../campaign.js');
const {battleAction}=require('./two-squad-fixtures.cjs');

const porter='character_yuno',scout='character_rio',healer='character_merina';
function camp(seed,group=false,potions=0){
  const s=C.deserialize(seed);
  assert(C.select(s,[porter,scout,healer]));
  const p=s.characters[porter],m=s.characters[healer];
  for(const [field,slot] of [['armor','upperBody'],['feet','feet'],['lowerBody','lowerBody']])p[field]='empty-'+slot;
  s.characters[scout].lowerBody='kungfu-pants';
  m.accessory1='pouch-belt-1';
  assert(C.accept(s,'standalone-kiln',porter));assert(C.depart(s,'east'));
  assert(C.travel(s,'short',()=>0.25));assert(C.deploy(s,porter,43));assert(C.begin(s));
  for(let i=0;!s.battle.result&&i<400;i++)assert(C.act(s,...battleAction(s)));
  assert(C.finishBattle(s));assert.equal(s.phase,'camp');
  // Only the timed comparison has a clear final leg. Normal encounters keep their own rules.
  if(group){
    s.journey.campCareTrial=true;
    C.tickWorld(s,s.activeQuest.deadline-5-(s.worldTime-s.activeQuest.eventEpoch));
  }
  for(const u of s.journey.party){
    const c=s.characters[u.id];
    assert.equal(C.stats(c).max,110);
    c.hp=u.hp=group?40:u.id===porter?30:110;
    c.mp=u.mp=2;
  }
  s.characters[healer].inventory.bandage=1;
  if(potions)s.characters[healer].inventory.potion=potions;
  s.journey.potions=potions;
  return C.deserialize(C.serialize(s));
}
module.exports={camp,porter,scout,healer};
