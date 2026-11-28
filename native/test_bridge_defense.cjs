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
  const time = s.worldTime;
  assert(C.finishBattle(s));
  assert(!C.finishBattle(s));
  assert.equal(s.result.gold, open ? 0 : 180);
  assert.equal(s.result.rp || 0, open ? 0 : 100);
  assert.equal(s.location, 'astaris');
  assert(s.worldTime >= time);
  assert(C.acknowledge(s));
  assert.equal(C.accept(C.deserialize(C.serialize(s)), id), open);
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
