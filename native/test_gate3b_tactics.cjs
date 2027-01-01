'use strict';
const assert = require('node:assert/strict');
const B = require('./campaign-battle.js');
const Road = require('./road-field.cjs');

// 1. Placement hover summary (no elevation, zero mutation)
{
  const b = B.create({ ally: ['guard', 'archer', 'porter'], enemy: ['guard', 'archer'], enemyPotions: 0, deployment: true });
  const before = JSON.stringify(b);
  const s = B.deploymentHoverSummary(b, 'archer', 13);
  assert(s && s.turnRank >= 1 && s.enemyFirstRank >= 1);
  assert.equal(typeof s.inEnemyRange, 'boolean');
  assert.equal(s.isBlindSpot, !s.inEnemyRange);
  assert.equal(JSON.stringify(b), before, 'deploymentHoverSummary must be side-effect free');
  console.log('PASS placement hover summary: zero mutation, rank/range/blind-spot');
}

// 2. Campaign roadCaster escapePreview (safe cells & cancel check, zero mutation)
{
  const b = B.create({ ally: ['warrior', 'porter'], enemy: ['mage', 'guard'], enemyPotions: 0, deployment: true });
  Road.install(b, 0);
  const w = b.units.find(u => u.id === 'warrior');
  const m = b.units.find(u => u.id === 'enemy-mage');
  w.pos = 23; w.activeSkills = ['skill_knockback']; w.mp = 2; w.next = 1;
  m.pos = 26; m.next = 50;
  b.roadCaster = m.id;
  assert(B.begin(b));
  // Mid-combat: enemy-mage stepped forward to pos 24 adjacent to warrior at 23.
  m.pos = 24;
  b.hardThreat.cells = [23, 24, 33];
  const before = JSON.stringify(b);
  const esc = B.escapePreview(b, w);
  assert(esc && esc.actorBeforeCast && esc.canEscape && esc.safeCells.length > 0 && esc.canCancel);
  assert.equal(JSON.stringify(b), before, 'escapePreview must be side-effect free');
  console.log('PASS campaign roadCaster escapePreview: safeCells, canCancel, zero mutation');
}

// 3. stampCells: default stays locked to a.pos+1; opt-in freeStampCells enables empty-tile centering
{
  const b = B.create({ ally: ['warrior', 'porter'], enemy: ['guard', 'archer'], enemyPotions: 0, deployment: true });
  const w = b.units.find(u => u.id === 'warrior');
  const g = b.units.find(u => u.id === 'enemy-guard');
  const a = b.units.find(u => u.id === 'enemy-archer');
  w.pos = 24; w.mp = 3; w.next = 1; g.pos = 16; a.pos = 15; g.next = 50; a.next = 60;
  assert(B.begin(b));
  g.pos = 13; // mid-combat enemy flanking warrior's north cell 14
  assert.equal(B.legal(b, 'action_skill', 14), false, 'default stamp stays locked to a.pos+1');
  b.freeStampCells = true;
  assert.equal(B.legal(b, 'action_skill', 14), true, 'freeStampCells allows empty tile north center');
  assert.deepEqual(B.stampCells(w, 14, b).sort((x, y) => x - y), [13, 14, 15]);
  console.log('PASS stampCells: default locked parity + freeStampCells empty-tile AoE');
}

// 4. Porter 1/battle action_repair_cargo (restores freightHit only, zero HP/poison cure)
{
  const b = B.create({ ally: ['porter', 'guard'], enemy: ['archer'], enemyPotions: 0, deployment: true });
  const p = b.units.find(u => u.id === 'porter');
  const g = b.units.find(u => u.id === 'guard');
  const e = b.units.find(u => u.id === 'enemy-archer');
  p.next = 1; g.next = 50; e.next = 60;
  p.hp = 45; p.roadPoison = true; p.carriesFreight = true;
  b.freightHit = true;
  assert(B.begin(b));
  // Guard cannot repair cargo; only porter can.
  assert.equal(B.legalFor(b, g, 'action_repair_cargo', null), false);
  assert.equal(B.legal(b, 'action_repair_cargo', null), true);
  assert(B.effectPreview(b, p, 'action_repair_cargo', null)[0].repairCargo);
  const hpBeforeAct = p.hp;
  const {capture} = require('./battle-presentation.cjs');
  const result = capture(b, B, () => B.act(b, 'action_repair_cargo', null, () => 0));
  assert(result.ok);
  const repair = result.frames.find(f => f.phase === 'action' && f.kind === 'action_repair_cargo');
  assert.equal(repair.label, p.name + '：荷守り補修');
  assert.equal(b.freightHit, false, 'freightHit restored');
  assert.equal(b.freightRepaired, true, '1/battle flag set');
  assert.equal(p.roadPoison, true, 'must NOT cure roadPoison');
  assert(p.hp <= hpBeforeAct, 'must NOT heal HP');
  // Cannot repair a second time even if hit again.
  b.freightHit = true;
  assert.equal(B.legalFor(b, p, 'action_repair_cargo', null), false, 'only once per battle');
  console.log('PASS action_repair_cargo: restores freightHit only, no HP/poison cure, once/battle');
}

// 5. V017-49 weather movement penalty (default off, opt-in -1 on storm, clamped >= 1)
{
  const b = B.create({ ally: ['guard', 'porter'], enemy: ['archer'], enemyPotions: 0, deployment: true });
  const g = b.units.find(u => u.id === 'guard');
  b.weather = 'storm';
  assert.equal(B.moveReach(g, b), 2, 'default storm does not change moveReach');
  b.weatherMovePenalty = true;
  assert.equal(B.moveReach(g, b), 1, 'opt-in storm reduces moveReach by 1');
  console.log('PASS V017-49 weatherMovePenalty: default off, opt-in storm -1 (min 1)');
}
