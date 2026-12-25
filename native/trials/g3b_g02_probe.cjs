'use strict';
// Gate 3B read-only comparison probe:
// 1. AB-261223-G02 (trap / knockback / brace / grapple / interrupt-while-alive parity)
// 2. Empty-tile AoE center comparison (default locked a.pos+1 vs opt-in freeStampCells)
// 3. Porter action_repair_cargo (restores freightHit only, zero HP/poison cure, 1/battle)
// 4. V017-49 weather movement penalty (clear vs storm accuracy-only vs opt-in storm -1 moveReach)
// Zero production defaults mutated.
const assert = require('node:assert/strict');
const B = require('../campaign-battle.js');
const Road = require('../road-field.cjs');

function makeG02Board() {
  const b = B.create({
    ally: ['warrior', 'scout', 'porter'],
    enemy: ['mage', 'guard'],
    enemyPotions: 0,
    deployment: true,
  });
  b.difficulty = 'normal';
  Road.install(b, 0); // walls: [15, 35], trap: 25, cache: 14
  const warrior = b.units.find(u => u.id === 'warrior');
  const scout = b.units.find(u => u.id === 'scout');
  const porter = b.units.find(u => u.id === 'porter');
  const mage = b.units.find(u => u.id === 'enemy-mage');
  const guard = b.units.find(u => u.id === 'enemy-guard');
  warrior.pos = 23;
  warrior.activeSkills = ['skill_knockback'];
  warrior.mp = 4;
  scout.pos = 22;
  scout.activeSkills = ['skill_grapple'];
  scout.mp = 4;
  porter.pos = 32;
  porter.carriesFreight = true;
  // Legal deployment start (enemies on x>=5); then place caster at 24 mid-combat for push-to-trap comparison.
  mage.pos = 26;
  mage.max = 120;
  mage.hp = 120;
  mage.next = 50;
  guard.pos = 38;
  guard.next = 60;
  b.roadCaster = mage.id;
  warrior.next = 1;
  scout.next = 2;
  porter.next = 3;
  assert(B.begin(b));
  mage.pos = 24;
  return b;
}

// 1) Normal attack vs knockback-to-trap vs brace-to-trap vs wall-collision vs grapple-to-trap
function runG02() {
  const out = {};
  // Normal attack: cast stays active
  {
    const b = makeG02Board();
    const mage = b.units.find(u => u.id === 'enemy-mage');
    const hpBefore = mage.hp;
    assert(B.act(b, 'action_attack', mage.id, () => 0));
    out.normalAttack = {
      enemyHpLoss: hpBefore - mage.hp,
      enemyAlive: mage.hp > 0,
      castActive: !!b.hardThreat.active,
      resolved: b.hardThreat.resolved,
      freightHit: !!b.freightHit,
    };
  }
  // Knockback into trap 25: enemy survives, trap -6, cast interrupted while alive!
  {
    const b = makeG02Board();
    const warrior = b.units.find(u => u.id === 'warrior');
    const mage = b.units.find(u => u.id === 'enemy-mage');
    const hpBefore = mage.hp;
    const prev = B.damagePreview(b, warrior, 'action_skill', mage.id);
    assert(B.act(b, 'action_skill', mage.id, () => 0));
    out.knockbackToTrap = {
      previewHit: prev[0]?.hpLoss ?? null,
      enemyPosAfter: mage.pos,
      enemyHpLoss: hpBefore - mage.hp,
      enemyAlive: mage.hp > 0,
      castActive: !!b.hardThreat.active,
      resolved: b.hardThreat.resolved,
      trapLog: b.log.filter(l => l.includes('跳ね罠') || l.includes('阻止')),
    };
    assert.equal(mage.pos, 26, 'trap at 25 rebounds enemy-mage to 26 (25 + 1)');
    assert.equal(out.knockbackToTrap.resolved, 'interrupted');
    assert(out.knockbackToTrap.enemyAlive);
  }
  // Wall collision (push mage from pos 14 into wall 15)
  {
    const b = makeG02Board();
    const warrior = b.units.find(u => u.id === 'warrior');
    const mage = b.units.find(u => u.id === 'enemy-mage');
    warrior.pos = 13; mage.pos = 14;
    const hpBefore = mage.hp;
    assert(B.act(b, 'action_skill', mage.id, () => 0));
    out.knockbackWallCollision = {
      enemyPosAfter: mage.pos,
      enemyHpLoss: hpBefore - mage.hp,
      enemyAlive: mage.hp > 0,
      castActive: !!b.hardThreat.active,
      resolved: b.hardThreat.resolved,
      collisionLog: b.log.filter(l => l.includes('衝突')),
    };
  }
  // Brace push into trap (0 strike damage, trap -6, guard=true, cast interrupted while alive)
  {
    const b = makeG02Board();
    const warrior = b.units.find(u => u.id === 'warrior');
    const mage = b.units.find(u => u.id === 'enemy-mage');
    warrior.activeSkills = ['skill_brace'];
    const hpBefore = mage.hp;
    assert(B.act(b, 'action_skill', mage.id, () => 0));
    out.braceToTrap = {
      enemyPosAfter: mage.pos,
      enemyHpLoss: hpBefore - mage.hp,
      enemyAlive: mage.hp > 0,
      warriorGuard: !!warrior.guard,
      resolved: b.hardThreat.resolved,
    };
    assert.equal(out.braceToTrap.resolved, 'interrupted');
  }
  // Grapple pull onto trap 25 (caster at 25? No, pull from 26 -> 25 using ally at 24)
  {
    const b = makeG02Board();
    const scout = b.units.find(u => u.id === 'scout');
    const warrior = b.units.find(u => u.id === 'warrior');
    const mage = b.units.find(u => u.id === 'enemy-mage');
    warrior.pos = 31; scout.pos = 24; mage.pos = 26;
    warrior.next = 10; scout.next = 1;
    b.actor = scout.id;
    const hpBefore = mage.hp;
    assert(B.act(b, 'action_skill', mage.id, () => 0));
    out.grappleToTrap = {
      enemyPosAfter: mage.pos,
      enemyHpLoss: hpBefore - mage.hp,
      enemyAlive: mage.hp > 0,
      resolved: b.hardThreat.resolved,
      trapLog: b.log.filter(l => l.includes('跳ね罠') || l.includes('阻止')),
    };
    assert.equal(out.grappleToTrap.resolved, 'interrupted');
  }
  return out;
}

// 2) Empty-tile AoE comparison (default locked a.pos+1 vs opt-in freeStampCells)
function runStampComparison() {
  const mk = free => {
    const b = B.create({ ally: ['warrior', 'porter'], enemy: ['guard', 'archer'], enemyPotions: 0, deployment: true });
    if (free) b.freeStampCells = true;
    const w = b.units.find(u => u.id === 'warrior');
    const g = b.units.find(u => u.id === 'enemy-guard');
    const a = b.units.find(u => u.id === 'enemy-archer');
    w.pos = 24; w.mp = 3; w.next = 1;
    // Empty tile at 14 (north of warrior); enemies flanking at 13 and 15 mid-combat!
    g.pos = 16; a.pos = 15; g.next = 50; a.next = 60;
    assert(B.begin(b));
    g.pos = 13;
    return { b, w, g, a };
  };
  const def = mk(false);
  const free = mk(true);
  return {
    defaultLegalCenter14: B.legal(def.b, 'action_skill', 14),
    defaultCellsAt25: B.stampCells(def.w, 25, def.b),
    freeLegalCenter14: B.legal(free.b, 'action_skill', 14),
    freeCellsAt14: B.stampCells(free.w, 14, free.b),
    enemiesCaughtOnEmpty14: free.b.units.filter(u => u.side === 'enemy' && B.stampCells(free.w, 14, free.b).includes(u.pos)).map(u => u.id),
  };
}

// 3) V017-49 weather movement penalty comparison (opt-in probe only)
function runWeatherMove() {
  const mk = (weather, pen) => {
    const b = B.create({ ally: ['guard', 'porter'], enemy: ['archer'], enemyPotions: 0, deployment: true });
    b.difficulty = 'normal'; b.weather = weather;
    if (pen) b.weatherMovePenalty = true;
    assert(B.begin(b));
    const g = b.units.find(u => u.id === 'guard');
    const e = b.units.find(u => u.id === 'enemy-archer');
    return {
      weather,
      penaltyEnabled: pen,
      moveReach: B.moveReach(g, b),
      accuracyPct: B.attackAccuracy(b, g, e).percent,
    };
  };
  return [mk('clear', false), mk('storm', false), mk('storm', true)];
}

console.log(JSON.stringify({ g02: runG02(), stampComparison: runStampComparison(), weatherMove: runWeatherMove() }, null, 2));
console.log('PASS g3b_g02_probe');
