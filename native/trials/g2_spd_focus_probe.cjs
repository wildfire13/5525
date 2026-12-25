'use strict';
// Gate 2-5 empirical probe: AB-261221-G01 (High SPD x consecutive focus).
// Read-only against production formulas; no numeric tuning applied.
const assert = require('node:assert/strict');
const C = require('../campaign.js');
const B = require('../campaign-battle.js');
const Road = require('../road-field.cjs');
const Slots = require('../equipment-slots.js');

const Y = 'character_yuno';
const M = 'character_mirei';

function equip(s, charId, gearId) {
  const g = C.gear.find(x => x.id === gearId);
  assert(g, `gear not found: ${gearId}`);
  const slot = g.slot === 'weapon' ? 'rightHand' : g.slot;
  s.characters[charId][Slots.storage(slot)] = gearId;
}

function buildScenario({ highSpeed, name }) {
  const s = C.create();
  // Ensure Mirei uses a bow (reach 3) so distance 3 attacks hit cleanly.
  equip(s, M, 'bow-wood');
  if (highSpeed) {
    // Actual legal speed-boosting gear read by campaign.js:294,304:
    // elf-hair-ornament grants skill_speed_up (+10 SPD).
    // (Note: master-source.json 'spd' on wind-wrap/bow-silver-2 is NOT read by campaign.js stats().)
    equip(s, M, 'elf-hair-ornament');
  }
  const mireiStats = C.stats(s.characters[M]);
  assert(C.depart(s, 'east'));
  assert(C.travel(s, 'short', () => 0));
  const b = s.battle;
  // Install standard field layout for focus/chain mechanics (same board for all runs).
  Road.install(b, 0);
  const target = b.units.find(u => u.side === 'enemy' && u.job === 'job_warrior') || b.units.find(u => u.side === 'enemy');
  assert(target, 'enemy target must exist');
  target.pos = 27;
  // Put Mirei at pos 24 (distance 3 from enemy at 27) cleanly via B.deploy (swapping occupant).
  assert(B.deploy(b, M, 24));
  // Make target durable enough to observe 3 hits without dying on hit 1.
  target.max = 250;
  target.hp = 250;
  assert(B.begin(b));
  return { name, s, b, mireiStats, targetId: target.id };
}

function runSequence(opts, useDefendGap) {
  const { name, b, mireiStats, targetId } = buildScenario(opts);
  const forecast = B.queue(b, 12).map(t => `${t.id}@${t.side}`);
  const actualOrder = [];
  const hitLog = [];
  let actorActionsBeforeFirstEnemy = 0;
  let firstEnemySeen = false;
  let mireiAttacks = 0;
  let enemyDefeatedBeforeEnemyTurn = false;
  for (let step = 0; step < 30 && !b.result; step++) {
    const actor = b.units.find(u => u.id === b.actor);
    if (!actor) break;
    actualOrder.push(`${actor.id}@${actor.side}`);
    if (actor.id === M && !firstEnemySeen) actorActionsBeforeFirstEnemy++;
    const target = b.units.find(u => u.id === targetId);
    const chainBefore = Road.chain(actor, target);
    let tookAttack = false;
    let actionRec = null;
    if (actor.id === M) {
      if (useDefendGap && mireiAttacks === 1) {
        assert(B.act(b, 'action_defend', null, () => 0));
        actionRec = { step, action: 'defend', chainBefore, chainAfter: Road.chain(actor, target), damage: 0 };
        mireiAttacks++;
      } else if (B.legal(b, 'action_attack', targetId)) {
        const preview = B.attackPreview(b, actor, target);
        const hpBefore = target.hp;
        const logStart = b.log.length;
        assert(B.act(b, 'action_attack', targetId, () => 0));
        const shotLog = b.log.slice(logStart).find(line => line.startsWith(`${preview.recipientName}に`) && line.includes('ダメージ')) || '';
        const dmgMatch = shotLog.match(/に(\d+)ダメージ/);
        const actualShotDmg = dmgMatch ? Number(dmgMatch[1]) : (hpBefore - b.units.find(u => u.id === targetId).hp);
        const hpAfter = b.units.find(u => u.id === targetId).hp;
        const chainAfter = Road.chain(b.units.find(u => u.id === M), b.units.find(u => u.id === targetId));
        actionRec = {
          step,
          action: 'attack',
          chainBefore,
          chainAfter,
          previewDmg: preview.damage,
          previewAcc: preview.accuracy.percent,
          damage: actualShotDmg,
          otherHpLossDuringAdvance: (hpBefore - hpAfter) - actualShotDmg,
          hpRemaining: hpAfter,
        };
        mireiAttacks++;
        tookAttack = true;
      } else {
        assert(B.act(b, 'action_defend', null, () => 0));
      }
    } else {
      // Non-Mirei allies defend to keep the board stable and isolate Mirei's SPD/focus effect.
      assert(B.act(b, 'action_defend', null, () => 0));
    }
    if (actionRec) hitLog.push(actionRec);
    // Record enemy turns executed automatically inside advance() after this ally action.
    for (const e of b.recentEnemies || []) {
      firstEnemySeen = true;
      actualOrder.push(`${e.name}@enemy`);
    }
    if (tookAttack && b.result && !firstEnemySeen) enemyDefeatedBeforeEnemyTurn = true;
    if (hitLog.filter(h => h.action === 'attack').length >= 3) break;
  }

  // Compare forecast sides vs actual sides for the prefix where no unit died / no slow occurred.
  const forecastSides = forecast.map(x => x.split('@')[1]);
  const actualSides = actualOrder.map(x => x.split('@')[1]);
  const firstEnemyIdxActual = actualSides.indexOf('enemy');
  const firstEnemyIdxForecast = forecastSides.indexOf('enemy');
  const prefixLen = Math.min(forecastSides.length, actualSides.length);
  const prefixMatch = forecastSides.slice(0, prefixLen).every((v, i) => v === actualSides[i]);
  return {
    name,
    mode: useDefendGap ? 'attack-defend-attack' : '3-consecutive',
    mireiSpeed: mireiStats.speed,
    mireiOverburdened: b.units.find(u => u.id === M).overburdened,
    turnCost: Number((100 / b.units.find(u => u.id === M).agi).toFixed(3)),
    enemyFirstSpeed: Math.max(...b.units.filter(u => u.side === 'enemy').map(u => u.agi)),
    forecastFirst12: forecast,
    actualPrefix: actualOrder,
    forecastSidesMatchActualPrefix: prefixMatch,
    firstEnemyIdxForecast,
    firstEnemyIdxActual,
    mireiActionsBeforeFirstEnemy: actorActionsBeforeFirstEnemy,
    enemyFirstTurnDisappeared: enemyDefeatedBeforeEnemyTurn || firstEnemyIdxActual === -1,
    hitLog,
    cumulativeDamage: hitLog.reduce((n, h) => n + h.damage, 0),
    cargoHit: !!b.freightHit,
  };
}

// Also run an unmodified-HP normal encounter to check if high-SPD kills enemy #1 before it acts.
function killCheck(highSpeed) {
  const { b, mireiStats, targetId } = buildScenario({ highSpeed, name: highSpeed ? 'high-spd-killcheck' : 'normal-spd-killcheck' });
  const target = b.units.find(u => u.id === targetId);
  target.max = 180; target.hp = 180; // restore real guard HP
  const mirei = b.units.find(u => u.id === M);
  let mireiActions = 0, firstEnemyActed = false;
  const order = [];
  for (let i = 0; i < 20 && !b.result; i++) {
    const a = b.units.find(u => u.id === b.actor);
    if (!a) break;
    order.push(a.id);
    if (a.id === M && B.legal(b, 'action_attack', targetId)) {
      mireiActions++;
      assert(B.act(b, 'action_attack', targetId, () => 0));
    } else {
      assert(B.act(b, 'action_defend', null, () => 0));
    }
    if ((b.recentEnemies || []).length > 0) {
      firstEnemyActed = true;
      order.push(...b.recentEnemies.map(e => `ENEMY:${e.name}`));
      break;
    }
  }
  return {
    highSpeed,
    targetId,
    mireiSpeed: mireiStats.speed,
    effectiveAgi: mirei.agi,
    mireiActionsBeforeEnemy: mireiActions,
    firstEnemyActed,
    enemyGuardHpAfter: b.units.find(u => u.id === targetId).hp,
    orderBeforeEnemy: order,
  };
}

const results = [
  runSequence({ highSpeed: false, name: 'normal-bow' }, false),
  runSequence({ highSpeed: false, name: 'normal-bow' }, true),
  runSequence({ highSpeed: true, name: 'high-spd-elf-hair-ornament' }, false),
  runSequence({ highSpeed: true, name: 'high-spd-elf-hair-ornament' }, true),
];
const killChecks = [killCheck(false), killCheck(true)];

// Print output before sanity assertions so any forecast divergence is fully visible.
console.log(JSON.stringify({ results, killChecks }, null, 2));
for (const r of results) {
  assert(r.forecastSidesMatchActualPrefix, `forecast side mismatch in ${r.name} (${r.mode})`);
}
assert.equal(results[0].hitLog[0].chainBefore, 0);
assert.equal(results[0].hitLog[1].chainBefore, 1);
assert.equal(results[0].hitLog[2].chainBefore, 2);
assert.equal(results[1].hitLog[2].chainBefore, 0, 'defend gap must reset focus chain');
assert(results[0].hitLog[2].damage > results[0].hitLog[0].damage, '2C focus must add physical damage');
console.log('PASS g2_spd_focus_probe');
