'use strict';
const assert = require('node:assert/strict');
const C = require('./campaign.js');
const B = require('./campaign-battle.js');

const id = 'old-bridge-defense';
const town = C.create();
assert(!C.board(town).some(q => q.id === id));
town.completed = 1;
assert(C.accept(town, id));
assert.equal(town.activeQuest.cargoItemId, undefined);
assert(!C.depart(town, 'east'));
assert(C.depart(town, 'south'));
assert.equal(C.forecast(town, 'rest'), null);
assert.equal(C.forecast(town, 'safe').reward, 180);
assert(C.travel(town, 'safe', () => .25));
const deployment = C.serialize(town);

function begin(open = false) {
  const s = C.deserialize(deployment);
  if (open) assert(C.deploy(s, 'character_mirei', 14));
  else assert(C.deploy(s, 'character_rio', 25));
  assert(C.begin(s));
  return s;
}

for (const open of [true, false]) {
  let s = begin(open);
  for (let i = 0; i < 100 && !s.battle.result; i++) {
    const turns = s.battle.defense.turnsLeft;
    const actor = s.battle.units.find(u => u.id === s.battle.actor);
    assert(C.act(s, 'action_defend', null));
    assert.equal(s.battle.defense.turnsLeft, turns - Number(actor.job === 'job_porter'));
    s = C.deserialize(C.serialize(s));
  }
  assert.equal(s.battle.resultKind, open ? 'defeat' : 'defense');
  assert(s.battle.units.some(u => u.side === 'enemy' && u.hp > 0));
  if (!open) {
    for (const gold of [0, 3, 180]) {
      const close = C.deserialize(C.serialize(s));
      close.gold = gold;
      close.unpaidWages = 8;
      for (const uid of close.selected) close.contractRenewals[uid] = close.worldTime + 24;
      assert(C.finishBattle(close));
      assert.equal(close.result.wagesPaid, 8);
      assert.equal(close.gold - gold, 172);
      assert.equal(C.deserialize(C.serialize(close)).result.wagesPaid, 8);
      close.result.wagesPaid = -1;
      assert(!C.validate(close).ok);
    }
  }
  const time = s.worldTime;
  assert(C.finishBattle(s));
  assert(!C.finishBattle(s));
  assert.equal(s.result.gold, open ? 0 : 180);
  assert.equal(s.result.rp || 0, open ? 0 : 100);
  assert.equal(s.location, 'astaris');
  assert(s.worldTime >= time);
  assert(C.acknowledge(s));
  const originalSouth = C.deserialize(C.serialize(s));
  originalSouth.location = 'south';
  delete originalSouth.bridgeDefenseCompleted;
  const south = C.deserialize(C.serialize(originalSouth));
  if (!open) south.bridgeDefenseCompleted = true;
  for (const place of C.locations) {
    originalSouth.location = south.location = place.id;
    assert.deepEqual(C.board(south).filter(q => q.id !== id), C.board(originalSouth).filter(q => q.id !== id));
  }
  south.location = 'south';
  const map = C.view(south);
  assert.equal(map.locations.some(p => p.id === 'bridge_outpost'), !open);
  assert.equal(map.routes.south.includes('bridge_outpost'), !open);
  const timeBefore = south.worldTime, round = south.boardRound, cash = south.gold;
  assert.equal(C.depart(south, 'bridge_outpost'), !open);
  if (!open) {
    const resumed = C.deserialize(C.serialize(south));
    assert.deepEqual(C.destinations(resumed).map(p => p.id), ['south']);
    assert.deepEqual(C.board(resumed).map(q => q.id), ['outpost-recon']);
    assert.deepEqual(C.shop(resumed).map(g => g.id), ['bridge-stake-shield','mana-unravel-staff']);
    assert(!C.depart(resumed, 'east'));
    assert(C.depart(resumed, 'south'));
    assert.equal(resumed.phase, 'town');
    assert.equal(resumed.worldTime, timeBefore + 2 * map.bridgeCrossing.hours);
    assert.equal(resumed.boardRound, round);
    assert(resumed.gold <= cash);
  }
  assert.equal(C.accept(C.deserialize(C.serialize(s)), id), open);
}

// Without a second guard the hook clears the pillar. Only the enemy pull is resisted.
for (const boots of [false, true]) {
  const encounter = C.create();
  encounter.completed = 1;
  if (boots) {
    encounter.location = 'west';
    assert(C.buyGear(encounter, 'character_mirei', 'bridge-grip-boots', 'feet'));
    encounter.location = 'astaris';
  }
  assert(C.accept(encounter, id) && C.depart(encounter, 'south') && C.travel(encounter, 'safe', () => .25));
  assert(C.begin(encounter));
  const battle = encounter.battle;
  const guard = battle.units.find(u => u.id === 'character_mirei');
  const scout = battle.units.find(u => u.bridgeHook);
  let approached = false, checkedHook = false;
  for (let turn = 0; turn < 100 && !battle.result; turn++) {
    assert(C.act(encounter, 'action_defend', null));
    if (scout.pos === 26 && guard.pos === 24) approached = true;
    if (boots ? battle.log.some(line => line.includes('踏み靴で鉤引きに耐えた')) : guard.pos === 25) {
      assert(approached);
      checkedHook = true;
    }
  }
  assert(checkedHook);
  assert.equal(battle.resultKind, boots ? 'defense' : 'defeat');
}
const s = begin(), b = s.battle;
const porter = b.units.find(u => u.side === 'ally' && u.job === 'job_porter');
porter.pos = 49;
assert.equal(B.canBreakThrough(b), false);
const enemies = b.units.filter(u => u.side === 'enemy');
for (const u of enemies) u.hp = 0;
assert(C.act(s, 'action_defend', null));
assert.equal(b.resultKind, 'annihilation');
assert(C.finishBattle(s));
assert.equal(s.result.gold, 180);

const solo = C.create({returningPlayer:false});
assert(C.createPlayer(solo, {job:'job_porter', race:'human', sex:'female', name:'ユノ'}));
solo.completed = 1;
solo.location = 'west';
assert(C.buyGear(solo, solo.playerProfile.memberId, 'bridge-grip-boots', 'feet'));
solo.location = 'astaris';
assert(C.accept(solo, id));
assert(C.depart(solo, 'south'));
assert(C.travel(solo, 'short', () => .25));
const retry = C.deserialize(C.serialize(solo));
assert(C.retreat(retry));
assert(C.acknowledge(retry));
assert(C.accept(retry, id));
assert(C.deploy(solo, solo.playerProfile.memberId, 24));
assert(C.begin(solo));
solo.battle.units.find(u => u.id === solo.playerProfile.memberId).hp = 1;
while (!solo.battle.result) assert(C.act(solo, 'action_defend', null));
assert(C.finishBattle(solo));
assert(solo.result.playerDeath);
assert(!C.acknowledge(solo));

const clash = begin(true);
const guard = clash.battle.units.find(u => u.id === 'enemy-guard');
guard.pos = clash.battle.defense.anchor;
clash.battle.defense.turnsLeft = 0;
assert(C.act(clash, 'action_defend', null));
assert.equal(clash.battle.failure, 'bridge');
console.log('Bridge defense: eligibility, cargo, time, actual AI, porter turns, resume, failure priority, retry, both wins and one settlement passed.');
