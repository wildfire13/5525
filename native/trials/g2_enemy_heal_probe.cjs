'use strict';
// Gate 2-7 empirical probe: AB-261220-02 (enemy-mage heal stall).
// Separate from G01. No production template edits; hypothetical mp=3 runs on a detached clone only.
const assert = require('node:assert/strict');
const C = require('../campaign.js');
const B = require('../campaign-battle.js');

function pickBestAllyAction(b, actor) {
  // Deterministic simple player policy: focus fire injured non-mage or enemy-guard first to expose heal loop,
  // or focus mage if reachable. Report both policies!
  const enemies = b.units.filter(u => u.side === 'enemy' && u.hp > 0);
  if (actor.job === 'job_porter') {
    if (B.legal(b, 'action_skill', actor.id)) return ['action_skill', actor.id];
    const right = actor.pos + 1;
    if (right % 10 < 10 && B.legal(b, 'action_move', right)) return ['action_move', right];
    return ['action_defend', null];
  }
  const attackable = enemies.filter(e => B.legal(b, 'action_attack', e.id));
  if (attackable.length) {
    // Sort by lowest HP (or guard first in stall policy)
    return ['action_attack', attackable[0].id];
  }
  const moves = [];
  for (let p = 0; p < 50; p++) if (B.legal(b, 'action_move', p)) moves.push(p);
  if (moves.length && enemies.length) {
    const goal = enemies[0];
    moves.sort((a, z) => B.range({ pos: a }, goal) - B.range({ pos: z }, goal));
    return ['action_move', moves[0]];
  }
  return ['action_defend', null];
}

function buildShortRouteBattle({ targetPolicy, mpOverride }) {
  const s = C.create();
  // Give Yuno a legal combat escort squad similar to an early-mid short route encounter.
  assert(C.depart(s, 'east'));
  assert(C.travel(s, 'short', () => 0));
  const b = s.battle;
  // Ensure enemy-mage is present in a standard short route composition (guard, archer, scout, mage).
  let mage = b.units.find(u => u.side === 'enemy' && u.job === 'job_mage');
  if (!mage) {
    const fresh = B.create({
      ally: ['guard', 'archer', 'mage', 'porter'],
      enemy: ['guard', 'archer', 'scout', 'mage'],
      enemyPotions: 0,
      deployment: true,
    });
    fresh.difficulty = 'normal';
    mage = fresh.units.find(u => u.side === 'enemy' && u.job === 'job_mage');
    if (typeof mpOverride === 'number') { mage.mp = mpOverride; mage.maxMp = mpOverride; }
    assert(B.begin(fresh));
    return { b: fresh, targetPolicy, label: `short-4v4-mp${mage.mp}` };
  }
  if (typeof mpOverride === 'number') { mage.mp = mpOverride; mage.maxMp = mpOverride; }
  assert(B.begin(b));
  return { b, targetPolicy, label: `campaign-short-mp${mage.mp}` };
}

function buildReconBattle() {
  const b = B.create({
    ally: ['guard', 'archer', 'mage', 'porter'],
    enemy: ['guard', 'archer', 'scout', 'mage'],
    enemyPotions: 0,
    deployment: true,
  });
  b.difficulty = 'normal';
  const medic = b.units.find(u => u.id === 'enemy-mage');
  b.reconMedicId = medic.id;
  medic.mp = B.skillCost(medic); // 1 heal cap as in campaign.js:1245-1248
  assert(B.begin(b));
  return { b, targetPolicy: 'front-first', label: 'recon-medic-cap-mp1' };
}

function simulate({ b, targetPolicy, label }) {
  const mageStart = b.units.find(u => u.side === 'enemy' && u.job === 'job_mage');
  const startMp = mageStart ? mageStart.mp : 0;
  let heals = 0;
  let totalTurns = 0;
  let allyHits = 0;
  for (let step = 0; step < 120 && !b.result; step++) {
    const actor = b.units.find(u => u.id === b.actor);
    if (!actor) break;
    const beforeLog = b.log.length;
    if (actor.side === 'ally') {
      totalTurns++;
      const enemies = b.units.filter(u => u.side === 'enemy' && u.hp > 0);
      let chosen;
      if (targetPolicy === 'mage-first') {
        const mage = enemies.find(e => e.job === 'job_mage' && B.legal(b, 'action_attack', e.id));
        chosen = mage ? ['action_attack', mage.id] : pickBestAllyAction(b, actor);
      } else {
        const front = enemies.find(e => e.job !== 'job_mage' && B.legal(b, 'action_attack', e.id));
        chosen = front ? ['action_attack', front.id] : pickBestAllyAction(b, actor);
      }
      assert(B.act(b, chosen[0], chosen[1], () => 0), `failed ${chosen[0]} for ${actor.id}`);
      if (chosen[0] === 'action_attack') allyHits++;
    }
    const newLogs = b.log.slice(beforeLog);
    for (const line of newLogs) if (line.includes('のヒール：')) heals++;
  }
  const mageEnd = b.units.find(u => u.side === 'enemy' && u.job === 'job_mage');
  const allies = b.units.filter(u => u.side === 'ally');
  return {
    label,
    targetPolicy,
    startMp,
    endMp: mageEnd ? mageEnd.mp : null,
    enemyHeals: heals,
    allyTurns: totalTurns,
    totalActions: b.actions,
    allyAttacks: allyHits,
    resultKind: b.resultKind || 'timeout',
    freightHit: !!b.freightHit,
    alliesAlive: allies.filter(u => u.hp > 0).length,
    allyHpTotal: allies.reduce((n, u) => n + u.hp, 0),
    allyMaxTotal: allies.reduce((n, u) => n + u.max, 0),
  };
}

// Run baseline (mp:8), recon cap (mp:1), and 1-variable hypothetical cap (mp:3) on identical 4v4 short-route board.
// Also run a stronger realistic mid-game 4-member campaign-style battle where allies actually win,
// so enemy heal count & turn stall are measured to annihilation (not cut short by porter defeat).
function makeShort4v4(mpValue, { strongerAllies = false, reconCap = false } = {}) {
  const b = B.create({
    ally: strongerAllies ? ['guard', 'archer', 'scout', 'porter'] : ['guard', 'archer', 'mage', 'porter'],
    enemy: ['guard', 'archer', 'scout', 'mage'],
    enemyPotions: 0,
    deployment: true,
  });
  b.difficulty = 'normal';
  if (strongerAllies) {
    // Realistic modest Lv2-3 gear boost (e.g. +8 ATK on fighters, +20 HP) so party clears the fight.
    for (const u of b.units.filter(u => u.side === 'ally' && u.job !== 'job_porter')) {
      u.atk += 10; u.max += 20; u.hp = u.max;
    }
    const porter = b.units.find(u => u.side === 'ally' && u.job === 'job_porter');
    porter.pos = 20; // keep porter safely behind front line
    porter.max += 20; porter.hp = porter.max;
  }
  const mage = b.units.find(u => u.id === 'enemy-mage');
  mage.mp = mpValue; mage.maxMp = mpValue;
  if (reconCap) b.reconMedicId = mage.id;
  assert(B.begin(b));
  return b;
}

const rows = [
  simulate({ b: makeShort4v4(8), targetPolicy: 'front-first', label: 'short-4v4-baseline-mp8' }),
  simulate({ b: makeShort4v4(8), targetPolicy: 'mage-first', label: 'short-4v4-baseline-mp8' }),
  simulate(buildReconBattle()),
  simulate({ b: makeShort4v4(3), targetPolicy: 'front-first', label: 'short-4v4-hypothetical-mp3' }),
  simulate({ b: makeShort4v4(3), targetPolicy: 'mage-first', label: 'short-4v4-hypothetical-mp3' }),
  simulate({ b: makeShort4v4(8, { strongerAllies: true }), targetPolicy: 'front-first', label: 'short-4v4-winnable-mp8' }),
  simulate({ b: makeShort4v4(8, { strongerAllies: true }), targetPolicy: 'mage-first', label: 'short-4v4-winnable-mp8' }),
  simulate({ b: makeShort4v4(3, { strongerAllies: true }), targetPolicy: 'front-first', label: 'short-4v4-winnable-mp3' }),
  simulate({ b: makeShort4v4(1, { strongerAllies: true, reconCap: true }), targetPolicy: 'front-first', label: 'short-4v4-winnable-recon-mp1' }),
];

console.log(JSON.stringify({ rows }, null, 2));
console.log('PASS g2_enemy_heal_probe');
