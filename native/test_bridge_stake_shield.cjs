'use strict';
const assert = require('node:assert/strict');
const C = require('./campaign');
const B = require('./campaign-battle');
const shield = 'bridge-stake-shield', skill = 'skill_brace', hero = 'character_mirei';

function buyAtOutpost() {
  const s = C.create();
  s.bridgeDefenseCompleted = true;
  for (const place of C.locations) {
    s.location = place.id;
    assert(!C.shop(s).some(item => item.id === shield));
  }
  s.location = 'south';
  assert(C.depart(s, 'bridge_outpost'));
  const [item] = C.shop(s);
  assert.deepEqual([item.price, item.weight, item.allowedSlots], [120, 6, ['leftHand']]);
  assert(!C.quote(s, hero, shield, 'rightHand'));
  const bag = C.deserialize(C.serialize(s));
  const carrier = bag.selected.find(id => C.purchaseQuote(bag, shield, id).ok);
  const offer = C.purchaseQuote(bag, shield, carrier);
  const unchanged=C.serialize(bag);
  const bagLoad=C.inventoryPurchasePreview(bag,shield,carrier).loads[carrier];
  assert.equal(C.serialize(bag),unchanged);
  assert(carrier && offer.ok && C.buyInventory(bag, carrier, shield, offer.token));
  assert.equal(bag.characters[carrier].inventory[shield], 1);
  assert.equal(bag.gold, s.gold - 120);
  assert.equal(bagLoad.after.total,C.inventoryView(bag,carrier).weight.total);
  assert.equal(bagLoad.after.fallenShare,0);
  const withFallen=C.deserialize(unchanged),fallen=withFallen.selected.find(id=>id!==hero);
  withFallen.characters[fallen].hp=0;
  const share=C.inventoryView(withFallen,fallen).weight.total/(withFallen.selected.length-1);
  const own=C.inventoryView(withFallen,hero).weight.total;
  const load=C.previewGear(withFallen,hero,shield,'leftHand',true).load;
  assert(share>0);
  assert.deepEqual([load.before.own,load.after.own,load.after.fallenShare,load.after.total],[own,own+item.weight,share,own+item.weight+share]);
  const c = s.characters[hero], old = c.weapon, gold = s.gold;
  c.weapon = 'greatsword-wood';
  assert(!C.buyGear(s, hero, shield, 'leftHand'));
  c.weapon = old;
  const equipLoad=C.previewGear(s,hero,shield,'leftHand',true).load;
  assert.equal(equipLoad.after.total,equipLoad.before.total+item.weight);
  assert(C.buyGear(s, hero, shield, 'leftHand'));
  assert.equal(equipLoad.after.total,C.inventoryView(s,hero).weight.total);
  assert.equal(s.gold, gold - 120);
  assert.equal(s.characters[hero].leftHand, shield);
  return C.deserialize(C.serialize(s));
}

for (const extra of [0, 1]) {
  const s = buyAtOutpost(), c = s.characters[hero];
  c.inventory = {};
  const spare = C.stats(c).str - C.inventoryView(s,hero).weight.total;
  assert(spare >= 0);
  c.inventory.potion = spare + extra;
  assert(C.depart(s, 'south'));assert(C.depart(s, 'astaris'));assert(C.travel(s, 'short', () => .25));
  const b = s.battle, a = b.units.find(u => u.id === hero);
  assert.equal(a.overburdened, extra === 1);
  assert.equal(a.agi, a.baseAgi * (extra ? .5 : 1));
}

const b = B.create({ally:[hero,'character_shion'],enemy:['guard'],deployment:true});
const [a, friend, e] = b.units;
a.activeSkills=[skill];a.skillSources=[{id:skill,slot:'leftHand',itemId:shield,grantSlot:1,classification:'active'}];
a.pos=24;e.pos=25;friend.pos=26;a.mp=4;b.deploying=false;b.actor=a.id;b.skillCooldownVersion=1;
for(const u of b.units)u.next=1000;
a.next=1;friend.next=2;
assert(!B.legal(b,'action_skill',e.id));assert(B.legal(b,'action_defend',null));
const blocked=JSON.stringify(b);assert(!B.act(b,'action_skill',e.id));assert.equal(JSON.stringify(b),blocked);
friend.pos=22;e.pos=27;assert(!B.legal(b,'action_skill',e.id));
a.pos=28;e.pos=29;assert(!B.legal(b,'action_skill',e.id));
a.pos=24;e.pos=25;a.mp=1;assert(!B.legal(b,'action_skill',e.id));a.mp=4;
assert(B.legal(b,'action_skill',e.id));assert.deepEqual(B.damagePreview(b,a,'action_skill',e.id),[]);
const hp=e.hp;assert(B.act(b,'action_skill',e.id));assert.deepEqual([e.pos,e.hp,a.mp,a.guard],[26,hp,2,true]);
assert.equal(b.actor,friend.id);
const before=a.hp;B.receive(b,a,20+(a.def||0),false);assert.equal(before-a.hp,10);
while(b.actor!==a.id)assert(B.act(b,'action_defend',null));
assert(!a.guard);
e.pos=25;assert(!B.legal(b,'action_skill',e.id));assert(B.act(b,'action_defend',null));assert.equal(a.mp,2);
while(b.actor!==a.id)assert(B.act(b,'action_defend',null));
assert(B.legal(b,'action_skill',e.id));
console.log('Outpost stock, both hands, payment, reload, STR threshold, push legality, guard and personal cooldown passed');
