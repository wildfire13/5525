'use strict';
const assert = require('node:assert/strict');
const C = require('./campaign');
const B = require('./campaign-battle');
const boots = 'outpost-recon-boots', shield = 'bridge-stake-shield', hero = 'character_mirei';
for (const [footwear, gloves, first, second] of [
  ['empty-feet', false, 2, 2],
  [boots, false, 3, 2],
  ['empty-feet', true, 3, 2],
  [boots, true, 3, 2],
  ['swift-boots', true, 4, 3],
]) {
  const s = C.create();
  s.bridgeDefenseCompleted = true;
  s.location = 'bridge_outpost';
  assert(!C.buyGear(s, hero, boots, 'feet'));
  s.outpostReconCompleted = s.outpostReconFull = true;
  for (const town of C.locations) {
    s.location = town.id;
    assert(!C.shop(s).some(g => g.id === boots));
  }
  s.location = 'bridge_outpost';
  const item = C.shop(s).find(g => g.id === boots);
  assert.deepEqual([item.allowedSlots,item.price,item.weight,item.def,item.hp],[['feet'],110,1,0,0]);
  const c = s.characters[hero];
  c.feet = 'empty-feet';
  const before = C.stats(c);
  if (footwear === boots) {
    const money = s.gold;
    assert(C.buyGear(s, hero, boots, 'feet'));
    assert.equal(s.gold, money-110);
    const equipped = C.stats(s.characters[hero]);
    assert.deepEqual([equipped.def,equipped.max],[before.def,before.max]);
  } else c.feet = footwear;
  if (gloves) s.characters[hero].accessory1 = 'pioneer-gloves-1';
  s.characters[hero].leftHand = shield;
  const resumed = C.deserialize(C.serialize(s));
  assert.equal(resumed.characters[hero].feet,footwear);
  assert(C.depart(resumed,'south'));assert(C.depart(resumed,'astaris'));assert(C.travel(resumed,'safe',()=>.25));assert(C.begin(resumed));
  const b = resumed.battle, u = b.units.find(a=>a.id===hero);
  assert.equal(B.moveReach(u),first);
  assert(u.activeSkills.includes('skill_brace'));
  if (footwear===boots) assert(u.skillSources.some(x=>x.slot==='feet' && x.id==='skill_first_stride'));
  for (let i=0; b.actor!==hero && i<50; i++) assert(C.act(resumed,'action_defend',null));
  assert.equal(b.actor,hero);
  const cell=[...B.paths(b,u,first).keys()].find(p=>p!==u.pos && B.legal(b,'action_move',p));
  assert(C.act(resumed,'action_move',cell));
  assert.equal(B.moveReach(u),second);
  const restored=C.deserialize(C.serialize(resumed));
  assert.equal(B.moveReach(restored.battle.units.find(a=>a.id===hero)),second);
}
console.log('Boots: outpost stock, purchase, gear, normal/first/second move, duplicate grants, swift and resume passed.');
