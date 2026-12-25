'use strict';
// Gate 4B deterministic multi-trial balance simulation (READ-ONLY against production engine).
// Follows game-balance-check: seeded PRNG, 1 variable per comparison, full distribution (mean/median/p5/p95/p1 tail).
// Simulation model ONLY — distinct from real human play observations.
const B = require('../campaign-battle.js');
const Road = require('../road-field.cjs');

// Fast deterministic PRNG (Mulberry32)
function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a |= 0; a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function stats(arr) {
  if (!arr.length) return { mean: 0, median: 0, p5: 0, p95: 0, p1: 0 };
  const s = [...arr].sort((a, b) => a - b);
  const sum = s.reduce((n, x) => n + x, 0);
  const q = p => s[Math.min(s.length - 1, Math.max(0, Math.floor((s.length - 1) * p)))];
  return {
    mean: Number((sum / s.length).toFixed(2)),
    median: Number(q(0.5).toFixed(2)),
    p5: Number(q(0.05).toFixed(2)),
    p95: Number(q(0.95).toFixed(2)),
    p1: Number(q(0.01).toFixed(2)),
  };
}

// Fast simple ally policy representing a competent general player (no omniscient exploits).
function chooseAllyAction(b, actor, policy) {
  const enemies = b.units.filter(u => u.side === 'enemy' && u.hp > 0);
  const allies = b.units.filter(u => u.side === 'ally' && u.hp > 0);
  if (actor.job === 'job_porter') {
    if (B.legal(b, 'action_skill', actor.id)) return ['action_skill', actor.id];
    // Push right toward breakthrough only if front line clear, else defend safely behind line
    if (actor.pos % 10 < 2 && B.legal(b, 'action_move', actor.pos + 1)) return ['action_move', actor.pos + 1];
    return ['action_defend', null];
  }
  // Heal critically hurt ally if mage has MP
  if (B.activeSkill(actor) === 'skill_heal') {
    const hurt = allies.filter(u => u.max - u.hp >= 40 && B.legal(b, 'action_skill', u.id)).sort((a, z) => a.hp - z.hp)[0];
    if (hurt) return ['action_skill', hurt.id];
  }
  // Prefer attacking mage if mage-first policy, else lowest HP in range
  const attackable = enemies.filter(e => B.legal(b, 'action_attack', e.id));
  if (attackable.length) {
    if (policy === 'mage-first') {
      const mage = attackable.find(e => e.job === 'job_mage');
      if (mage) return ['action_attack', mage.id];
    }
    attackable.sort((a, z) => a.hp - z.hp);
    return ['action_attack', attackable[0].id];
  }
  // Advance toward goal
  const goal = (policy === 'mage-first' && enemies.find(e => e.job === 'job_mage')) || enemies[0];
  if (goal) {
    const moves = [];
    for (let p = 0; p < 50; p++) if (B.legal(b, 'action_move', p)) moves.push(p);
    if (moves.length) {
      moves.sort((a, z) => B.range({ pos: a }, goal) - B.range({ pos: z }, goal));
      return ['action_move', moves[0]];
    }
  }
  return ['action_defend', null];
}

// Experiment 1: AB-261220-02 enemy-mage MP cap (1 variable: mp)
function runHealExp(mp, difficulty, policy, trials) {
  let wins = 0, defeats = 0, timeouts = 0;
  const actionsList = [], healsList = [], hpPctList = [];
  let maxHeals = 0, longestWin = 0;
  for (let i = 0; i < trials; i++) {
    const rng = mulberry32(100000 + i * 7919 + mp * 13 + (difficulty === 'hard' ? 1 : 0));
    const b = B.create({
      ally: ['guard', 'archer', 'scout', 'porter'],
      enemy: ['guard', 'archer', 'scout', 'mage'],
      enemyPotions: 0,
      deployment: true,
    });
    b.difficulty = difficulty;
    // Standard mid-early gear level so party reliably engages & wins against lower MP caps
    for (const u of b.units.filter(u => u.side === 'ally' && u.job !== 'job_porter')) {
      u.atk += 10; u.max += 20; u.hp = u.max;
    }
    const porter = b.units.find(u => u.side === 'ally' && u.job === 'job_porter');
    porter.pos = 20; porter.max += 20; porter.hp = porter.max;
    const mage = b.units.find(u => u.id === 'enemy-mage');
    mage.mp = mp; mage.maxMp = mp;
    B.begin(b);
    let heals = 0;
    for (let step = 0; step < 80 && !b.result; step++) {
      const actor = b.units.find(u => u.id === b.actor);
      if (!actor) break;
      const before = b.log.length;
      const [kind, target] = chooseAllyAction(b, actor, policy);
      B.act(b, kind, target, rng);
      for (let k = before; k < b.log.length; k++) if (b.log[k].includes('のヒール：')) heals++;
    }
    const allies = b.units.filter(u => u.side === 'ally');
    const hpPct = (allies.reduce((n, u) => n + u.hp, 0) / allies.reduce((n, u) => n + u.max, 0)) * 100;
    if (b.resultKind === 'annihilation' || b.resultKind === 'breakthrough') {
      wins++;
      if (b.actions > longestWin) longestWin = b.actions;
    } else if (b.resultKind === 'defeat') defeats++;
    else timeouts++;
    if (heals > maxHeals) maxHeals = heals;
    actionsList.push(b.actions);
    healsList.push(heals);
    hpPctList.push(hpPct);
  }
  return {
    mp, difficulty, policy, trials,
    winRatePct: Number(((wins / trials) * 100).toFixed(2)),
    defeatRatePct: Number(((defeats / trials) * 100).toFixed(2)),
    timeoutRatePct: Number(((timeouts / trials) * 100).toFixed(2)),
    actions: stats(actionsList),
    heals: stats(healsList),
    maxHeals,
    longestWin,
    remHpPct: stats(hpPctList),
  };
}

// Experiment 2: Wall-slam interrupt parity (no interrupt vs hypothetical interrupt on wall collision)
function runWallSlamExp(interruptOnWall, trials) {
  let wins = 0, defeats = 0, interrupts = 0, castsLanded = 0;
  const actionsList = [], hpPctList = [];
  for (let i = 0; i < trials; i++) {
    const rng = mulberry32(200000 + i * 6271);
    const b = B.create({
      ally: ['warrior', 'scout', 'porter'],
      enemy: ['mage', 'guard'],
      enemyPotions: 0,
      deployment: true,
    });
    b.difficulty = 'normal';
    Road.install(b, 0); // walls: [15, 35], trap: 25
    const w = b.units.find(u => u.id === 'warrior');
    const m = b.units.find(u => u.id === 'enemy-mage');
    const g = b.units.find(u => u.id === 'enemy-guard');
    w.pos = 13; w.activeSkills = ['skill_knockback']; w.mp = 3; w.next = 1;
    m.pos = 16; m.max = 120; m.hp = 120; m.next = 15;
    g.pos = 38; g.next = 25;
    b.roadCaster = m.id;
    B.begin(b);
    // Position caster flush against wall 15 on ally side so knockback causes wall collision.
    m.pos = 14;
    b.hardThreat.cells = [13, 14, 23];
    let didInterrupt = false;
    for (let step = 0; step < 50 && !b.result; step++) {
      const actor = b.units.find(u => u.id === b.actor);
      if (!actor) break;
      const prevLen = b.log.length;
      if (actor.id === 'warrior' && B.legal(b, 'action_skill', m.id) && b.hardThreat?.active) {
        B.act(b, 'action_skill', m.id, rng);
        if (interruptOnWall && b.hardThreat?.active && b.log.slice(prevLen).some(l => l.includes('衝突'))) {
          b.hardThreat.active = false;
          b.hardThreat.resolved = 'interrupted';
          didInterrupt = true;
        }
      } else {
        const [kind, target] = chooseAllyAction(b, actor, 'front-first');
        B.act(b, kind, target, rng);
      }
      if (b.hardThreat?.resolved === 'interrupted') didInterrupt = true;
    }
    if (didInterrupt) interrupts++;
    if (b.hardThreat?.resolved === 'landed') castsLanded++;
    const allies = b.units.filter(u => u.side === 'ally');
    const hpPct = (allies.reduce((n, u) => n + u.hp, 0) / allies.reduce((n, u) => n + u.max, 0)) * 100;
    if (b.resultKind === 'annihilation' || b.resultKind === 'breakthrough') wins++;
    else defeats++;
    actionsList.push(b.actions);
    hpPctList.push(hpPct);
  }
  return {
    interruptOnWall, trials,
    winRatePct: Number(((wins / trials) * 100).toFixed(2)),
    defeatRatePct: Number(((defeats / trials) * 100).toFixed(2)),
    interruptRatePct: Number(((interrupts / trials) * 100).toFixed(2)),
    castLandedRatePct: Number(((castsLanded / trials) * 100).toFixed(2)),
    actions: stats(actionsList),
    remHpPct: stats(hpPctList),
  };
}

// Experiment 3: V017-49 weather movement penalty (clear vs storm baseline vs storm -1 moveReach)
function runWeatherExp(weather, movePenalty, trials) {
  let wins = 0, defeats = 0, timeouts = 0;
  const actionsList = [], hpPctList = [];
  for (let i = 0; i < trials; i++) {
    const rng = mulberry32(300000 + i * 9157);
    const b = B.create({
      ally: ['guard', 'scout', 'archer', 'porter'],
      enemy: ['guard', 'scout', 'archer'],
      enemyPotions: 0,
      deployment: true,
    });
    b.difficulty = 'normal';
    b.weather = weather;
    if (movePenalty) b.weatherMovePenalty = true;
    for (const u of b.units.filter(u => u.side === 'ally' && u.job !== 'job_porter')) {
      u.atk += 6; u.max += 15; u.hp = u.max;
    }
    const porter = b.units.find(u => u.side === 'ally' && u.job === 'job_porter');
    porter.pos = 20; porter.max += 15; porter.hp = porter.max;
    B.begin(b);
    for (let step = 0; step < 80 && !b.result; step++) {
      const actor = b.units.find(u => u.id === b.actor);
      if (!actor) break;
      const [kind, target] = chooseAllyAction(b, actor, 'front-first');
      B.act(b, kind, target, rng);
    }
    const allies = b.units.filter(u => u.side === 'ally');
    const hpPct = (allies.reduce((n, u) => n + u.hp, 0) / allies.reduce((n, u) => n + u.max, 0)) * 100;
    if (b.resultKind === 'annihilation' || b.resultKind === 'breakthrough') wins++;
    else if (b.resultKind === 'defeat') defeats++;
    else timeouts++;
    actionsList.push(b.actions);
    hpPctList.push(hpPct);
  }
  return {
    weather, movePenalty, trials,
    winRatePct: Number(((wins / trials) * 100).toFixed(2)),
    defeatRatePct: Number(((defeats / trials) * 100).toFixed(2)),
    timeoutRatePct: Number(((timeouts / trials) * 100).toFixed(2)),
    actions: stats(actionsList),
    remHpPct: stats(hpPctList),
  };
}

const TRIALS = Number(process.env.G4B_TRIALS || 2000);
const t0 = Date.now();
const healNormal = [8, 4, 3, 2, 1].map(mp => runHealExp(mp, 'normal', 'front-first', TRIALS));
const healHard = [8, 4, 3, 2, 1].map(mp => runHealExp(mp, 'hard', 'front-first', TRIALS));
const healMageFirst = [8, 3, 1].map(mp => runHealExp(mp, 'normal', 'mage-first', TRIALS));
const wallSlam = [runWallSlamExp(false, TRIALS), runWallSlamExp(true, TRIALS)];
const weather = [runWeatherExp('clear', false, TRIALS), runWeatherExp('storm', false, TRIALS), runWeatherExp('storm', true, TRIALS)];
const elapsedMs = Date.now() - t0;

console.log(JSON.stringify({ trials: TRIALS, elapsedMs, healNormal, healHard, healMageFirst, wallSlam, weather }, null, 2));
console.log(`PASS g4b_enemy_heal_sim (${TRIALS} trials/cond, ${elapsedMs}ms)`);
