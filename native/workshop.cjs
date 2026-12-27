'use strict';
const {availableMember}=require('./member-availability.cjs');
// Gate 4A-1 / 4A-3 standalone pure module (NO edits to existing repo files yet).
// Numbers marked PROVISIONAL are placeholders for Gate 4B balance checks — NOT AI Studio ports.

const MASTER_CACHE = { gear: null };
function defaultGearCatalog() {
  if (!MASTER_CACHE.gear) {
    MASTER_CACHE.gear = require('./master-data.cjs').getMaster().gear;
  }
  return MASTER_CACHE.gear;
}

const clone = value => JSON.parse(JSON.stringify(value));
const isInt = (n, min = 0) => Number.isSafeInteger(n) && n >= min;
const creditOf = (s, town) => (isInt(s?.townCredit?.[town]) ? s.townCredit[town] : 0);
const warehouseCount = (s, itemId) => (isInt(s?.warehouse?.[itemId]) ? s.warehouse[itemId] : 0);

// Minimal 1-item vertical slice (V017-51 simultaneous crafting stays HOLD).
const RECIPES = Object.freeze({
  'armor-silver-1': Object.freeze({
    id: 'armor-silver-1',
    outputItemId: 'armor-silver-1',
    label: '銀製の軽鎧＋1',
    materials: Object.freeze({ 'north-silver': 1 }),
    baseCost: 90,          // PROVISIONAL
    baseHours: 8,          // PROVISIONAL
    strThreshold: 14,      // PROVISIONAL: lowers work time
    strHoursBonus: 2,      // PROVISIONAL: -2h
    intThreshold: 12,      // PROVISIONAL: lowers refining waste/cost
    intCostBonus: 15,      // PROVISIONAL: -15G
  }),
});

// Stock-based local credit recovery (works even when the quest board is empty).
// Keeps townCredit strictly separate from partyRP.
const STOCK_OFFERS = Object.freeze({
  'north-silver': Object.freeze({ itemId: 'north-silver', creditGain: 2, label: '北の銀を町へ納品' }),
  bandage: Object.freeze({ itemId: 'bandage', creditGain: 1, label: '包帯を町の救護所へ納品' }),
});

// Founding aspiration (1 set before first voyage; unselected routes stay reachable later).
const ASPIRATIONS = Object.freeze({
  steady: Object.freeze({
    id: 'steady',
    label: '堅実な運搬屋',
    summary: '初便の荷造り・備えを厚く始める（他方針の要素も通常進行で到達可）。',
    grant: Object.freeze({ warehouse: Object.freeze({ bandage: 1 }) }),
  }),
  speed: Object.freeze({
    id: 'speed',
    label: '俊足の急便',
    summary: '初動の移動確認を重視して始める（他方針の要素も通常進行で到達可）。',
    grant: Object.freeze({ warehouse: Object.freeze({ potion: 1 }) }),
  }),
  trust: Object.freeze({
    id: 'trust',
    label: '地域の信頼',
    summary: '地元アスタリスの信用を先に積んで始める（他方針の要素も通常進行で到達可）。',
    grant: Object.freeze({ townCredit: Object.freeze({ astaris: 1 }) }),
  }),
});

const TRAINING_DEFAULTS = Object.freeze({
  cost: 40,       // PROVISIONAL
  duration: 6,    // PROVISIONAL (hours)
  delta: 1,
  stats: Object.freeze(['str', 'int', 'agi']),
});

function initial() {
  return { active: null, completed: [], seq: 0 };
}

function getWorkshop(s) {
  return s?.workshop && typeof s.workshop === 'object'
    ? {
        active: s.workshop.active ? clone(s.workshop.active) : null,
        completed: Array.isArray(s.workshop.completed) ? clone(s.workshop.completed) : [],
        seq: isInt(s.workshop.seq) ? s.workshop.seq : 0,
      }
    : initial();
}

function defaultStatsOf(c) {
  const base = c?.stats || c?.allocations || {};
  const trained = c?.trained || {};
  const get = k => (Number.isFinite(base[k]) ? base[k] : 0) + (Number.isFinite(trained[k]) ? trained[k] : 0);
  return {
    str: get('str'),
    int: get('int'),
    agi: get('agi'),
    speed: Number.isFinite(base.speed) ? base.speed : get('agi'),
    def: Number.isFinite(base.def) ? base.def : 0,
    atk: Number.isFinite(base.atk) ? base.atk : 0,
  };
}

function findGear(itemId, gearCatalog) {
  if (!itemId) return null;
  const list = gearCatalog || defaultGearCatalog();
  return list.find(g => g.id === itemId) || null;
}

function allActiveSquadMemberIds(s) {
  const ids = new Set(Array.isArray(s?.selected) ? s.selected : []);
  if (Array.isArray(s?.dispatch?.parties)) {
    for (const p of s.dispatch.parties) {
      if (Array.isArray(p?.selected)) {
        for (const id of p.selected) ids.add(id);
      }
    }
  }
  return ids;
}

function isMemberBusy(s, memberId) {
  const w = s?.workshop;
  if (w?.active && w.active.assistantId === memberId) {
    return {
      busy: true,
      kind: 'workshop',
      until: w.active.finishAt,
      reason: `工房の補佐で拘束中（${w.active.finishAt}時まで出発不可）`,
    };
  }
  const t = s?.reserveTraining?.[memberId];
  if (t && isInt(t.finishAt)) {
    return {
      busy: true,
      kind: 'training',
      until: t.finishAt,
      reason: `短期訓練中（${t.finishAt}時まで出発不可）`,
    };
  }
  return { busy: false, kind: null, until: null, reason: '' };
}

function assistantCheck(s, memberId) {
  if (!memberId || !s?.characters?.[memberId]) {
    return { ok: false, reason: '補佐する隊員が見つかりません' };
  }
  const c = s.characters[memberId];
  if (c.hp <= 0 || !availableMember(s,memberId)) {
    return { ok: false, reason: '戦闘不能または埋葬済みの隊員は補佐できません' };
  }
  if (allActiveSquadMemberIds(s).has(memberId)) {
    return { ok: false, reason: '編成中の隊員は工房補佐に入れません（控えから選択）' };
  }
  const busy = isMemberBusy(s, memberId);
  if (busy.busy) return { ok: false, reason: busy.reason };
  return { ok: true, reason: '' };
}

function provenance(row) {
  return row?.sourceOfferId ? {sourceOfferId:row.sourceOfferId, sourceQuestToken:row.sourceQuestToken} : {};
}
function previewCraft(s, { targetItemId, recipeId = targetItemId ?? 'armor-silver-1', assistantId, gearCatalog = null, statsOf = defaultStatsOf, targetId = null, eligible = null } = {}) {
  const recipe = Object.hasOwn(RECIPES, recipeId) && (!targetItemId || targetItemId === recipeId) ? RECIPES[recipeId] : null;
  if (!recipe) {
    return { ok: false, canStart: false, reason: '未対応のレシピです', recipeId };
  }
  const ws = getWorkshop(s);
  const now = isInt(s?.worldTime) ? s.worldTime : 0;
  const outputGear = findGear(recipe.outputItemId, gearCatalog);
  const materials = Object.entries(recipe.materials).map(([itemId, need]) => {
    const have = warehouseCount(s, itemId);
    const creditOffer = STOCK_OFFERS[itemId];
    return {
      itemId,
      need,
      have,
      enough: have >= need,
      creditOpportunityCost: creditOffer ? creditOffer.creditGain * need : 0,
    };
  });
  const source = s.silverLots?.find(l => l.ownerId === 'warehouse' && recipe.materials[l.itemId]);
  const missingMat = materials.find(m => !m.enough);
  const aCheck = assistantCheck(s, assistantId);
  const assistant = aCheck.ok ? s.characters[assistantId] : null;
  const astStats = assistant ? statsOf(assistant) : { str: 0, int: 0 };
  const strApplied = !!assistant && astStats.str >= recipe.strThreshold;
  const intApplied = !!assistant && astStats.int >= recipe.intThreshold;
  const duration = Math.max(1, recipe.baseHours - (strApplied ? recipe.strHoursBonus : 0));
  const cost = Math.max(0, recipe.baseCost - (intApplied ? recipe.intCostBonus : 0));
  const bonusTag = strApplied && intApplied
    ? '均衡仕上げ'
    : strApplied
      ? '迅速鍛造（STR寄与）'
      : intApplied
        ? '精錬節約（INT寄与）'
        : '標準仕上げ';
  let reason = '';
  if (ws.active) reason = '工房では同時に1品までしか制作できません';
  else if (!aCheck.ok) reason = aCheck.reason;
  else if (missingMat) reason = `素材不足：${missingMat.itemId} があと ${missingMat.need - missingMat.have} 個必要`;
  else if ((s?.gold ?? 0) < cost) reason = `資金不足：${cost} G 必要`;

  const comparison = targetId && s?.characters?.[targetId]
    ? compareHandDown(s, { itemId: recipe.outputItemId, targetId, gearCatalog, statsOf, eligible })
    : null;

  return {
    ok: true,
    canStart: reason === '',
    reason,
    ...(source ? {sourceOfferId:source.offerId, sourceQuestToken:source.questToken} : {}),
    assistantReason: ws.active || !aCheck.ok ? reason : null,
    recipeId: recipe.id,
    label: recipe.label,
    outputItemId: recipe.outputItemId,
    outputGear: outputGear ? { id: outputGear.id, name: outputGear.name, def: outputGear.def ?? 0, atk: outputGear.atk ?? 0, weight: outputGear.weight ?? 0, slot: outputGear.slot } : null,
    materials,
    cost,
    baseCost: recipe.baseCost,
    duration,
    baseHours: recipe.baseHours,
    busyUntil: now + duration,
    contributions: {
      str: { value: astStats.str, threshold: recipe.strThreshold, applied: strApplied, effect: strApplied ? `工期-${recipe.strHoursBonus}h` : 'なし' },
      int: { value: astStats.int, threshold: recipe.intThreshold, applied: intApplied, effect: intApplied ? `費用-${recipe.intCostBonus}G` : 'なし' },
    },
    bonusTag,
    existingWarehouseCount: warehouseCount(s, recipe.outputItemId),
    comparison,
  };
}

function startCraft(s, options = {}) {
  const pre = previewCraft(s, options);
  if (!pre.ok || !pre.canStart) {
    return { ok: false, reason: pre.reason, craft: null, state: clone(s) };
  }
  const next = clone(s);
  const ws = getWorkshop(next);
  const now = isInt(next.worldTime) ? next.worldTime : 0;
  next.warehouse = next.warehouse || {};
  for (const m of pre.materials) {
    const left = warehouseCount(next, m.itemId) - m.need;
    if (left > 0) next.warehouse[m.itemId] = left;
    else delete next.warehouse[m.itemId];
  }
  next.gold -= pre.cost;
  const craftId = `craft-${++ws.seq}`;
  ws.active = {
    id: craftId,
    ...provenance(pre),
    recipeId: pre.recipeId,
    itemId: pre.outputItemId,
    assistantId: options.assistantId,
    startedAt: now,
    finishAt: now + pre.duration,
    costPaid: pre.cost,
    bonusTag: pre.bonusTag,
  };
  next.workshop = ws;
  return { ok: true, reason: '', craft: clone(ws.active), state: next };
}

function resolveWorkshopTick(s, now = s?.worldTime ?? 0) {
  const next = clone(s);
  const ws = getWorkshop(next);
  if (!ws.active || !isInt(now) || now < ws.active.finishAt) {
    return { ok: true, completedIds: [], state: next };
  }
  const done = ws.active;
  ws.active = null;
  if (!ws.completed.some(e => e.id === done.id)) {
    ws.completed.push({
      id: done.id,
      ...provenance(done),
      recipeId: done.recipeId,
      itemId: done.itemId,
      assistantId: done.assistantId,
      finishedAt: done.finishAt,
      bonusTag: done.bonusTag,
      claimed: false,
    });
  }
  next.workshop = ws;
  return { ok: true, completedIds: [done.id], state: next };
}

function claimCraft(s, craftId) {
  const next = clone(s);
  const ws = getWorkshop(next);
  const entry = ws.completed.find(e => e.id === craftId);
  if (!entry) return { ok: false, reason: '該当する完成品がありません', itemId: null, assistantId: null, returnCandidates: [], state: clone(s) };
  if (entry.claimed) return { ok: false, reason: 'この完成品は受け取り済みです', itemId: entry.itemId, assistantId: entry.assistantId, returnCandidates: [], state: clone(s) };
  entry.claimed = true;
  next.warehouse = next.warehouse || {};
  next.warehouse[entry.itemId] = warehouseCount(next, entry.itemId) + 1;
  next.workshop = ws;
  // Never auto-assign assistant back to a squad; expose optional destinations instead.
  const returnCandidates = [{ kind: 'reserve', label: '控えのまま待機' }];
  if (Array.isArray(next.dispatch?.parties)) {
    for (const p of next.dispatch.parties) {
      returnCandidates.push({ kind: 'party', partyId: p.id, label: `${p.id} へ編成候補として表示` });
    }
  } else {
    returnCandidates.push({ kind: 'party', partyId: 'party-1', label: '第1隊へ編成候補として表示' });
  }
  return {
    ok: true,
    reason: '',
    ...provenance(entry),
    itemId: entry.itemId,
    assistantId: entry.assistantId,
    autoAssigned: false,
    returnCandidates,
    state: next,
  };
}

function compareHandDown(s, { itemId, targetId, gearCatalog = null, statsOf = defaultStatsOf, eligible = null } = {}) {
  const gear = findGear(itemId, gearCatalog);
  const target = s?.characters?.[targetId];
  if (!gear || !target) return { ok: false, reason: '比較対象が見つかりません' };
  const slotKey = gear.slot === 'weapon' ? 'weapon' : gear.slot === 'armor' ? 'armor' : gear.slot;
  const currentId = target[slotKey] || null;
  const currentGear = findGear(currentId, gearCatalog);
  const canWear = typeof eligible === 'function' ? !!eligible(s, targetId, itemId) : true;
  const deltaDef = (gear.def ?? 0) - (currentGear?.def ?? 0);
  const deltaAtk = (gear.atk ?? 0) - (currentGear?.atk ?? 0);
  const deltaWeight = (gear.weight ?? 0) - (currentGear?.weight ?? 0);
  const st = statsOf(target);
  const inheritCandidates = currentGear && currentGear.id !== itemId
    ? Object.keys(s.characters).filter(id => {
        if (id === targetId) return false;
        const c = s.characters[id];
        if (!c || c.hp <= 0 || !availableMember(s,id)) return false;
        if (typeof eligible === 'function' && !eligible(s, id, currentGear.id)) return false;
        const other = findGear(c[slotKey], gearCatalog);
        return (currentGear.def ?? 0) > (other?.def ?? 0) || (currentGear.atk ?? 0) > (other?.atk ?? 0);
      })
    : [];
  return {
    ok: true,
    targetId,
    slotKey,
    canWear,
    newItem: { id: gear.id, name: gear.name, def: gear.def ?? 0, atk: gear.atk ?? 0, weight: gear.weight ?? 0 },
    currentItem: currentGear ? { id: currentGear.id, name: currentGear.name, def: currentGear.def ?? 0, atk: currentGear.atk ?? 0, weight: currentGear.weight ?? 0 } : null,
    displacedGearId: currentGear?.id || null,
    deltas: { def: deltaDef, atk: deltaAtk, weight: deltaWeight },
    targetStrLimit: st.str,
    inheritCandidates,
  };
}

function chooseAspiration(s, aspirationId) {
  const spec = ASPIRATIONS[aspirationId];
  if (!spec) return { ok: false, reason: '不明な創設抱負です', state: clone(s) };
  if (s?.playerProfile?.returningPlayer) {
    return { ok: false, reason: '創設抱負は初代ギルド設立時のみ選択できます', state: clone(s) };
  }
  if (s?.playerProfile?.aspiration) {
    return { ok: false, reason: '創設抱負はすでに選択済みです', state: clone(s) };
  }
  if ((s?.completed ?? 0) > 0 || s?.activeQuest) {
    return { ok: false, reason: '初便の出発前のみ選択できます', state: clone(s) };
  }
  const next = clone(s);
  next.playerProfile = { ...(next.playerProfile || {}), aspiration: spec.id };
  if (spec.grant.warehouse) {
    next.warehouse = next.warehouse || {};
    for (const [itemId, count] of Object.entries(spec.grant.warehouse)) {
      next.warehouse[itemId] = warehouseCount(next, itemId) + count;
    }
  }
  if (spec.grant.townCredit) {
    next.townCredit = next.townCredit || {};
    for (const [town, add] of Object.entries(spec.grant.townCredit)) {
      next.townCredit[town] = creditOf(next, town) + add;
    }
  }
  const reachableLater = Object.keys(ASPIRATIONS).filter(id => id !== spec.id);
  return { ok: true, reason: '', applied: spec.id, reachableLater, state: next };
}

function previewTraining(s, { memberId, stat, cost = TRAINING_DEFAULTS.cost, duration = TRAINING_DEFAULTS.duration, restRemainingHours = null } = {}) {
  const validStat = TRAINING_DEFAULTS.stats.includes(stat);
  const now = isInt(s?.worldTime) ? s.worldTime : 0;
  const c = memberId ? s?.characters?.[memberId] : null;
  let reason = '';
  if (!validStat) reason = '上昇能力は str / int / agi のいずれかを指定してください';
  else if (!c) reason = '訓練対象の隊員が見つかりません';
  else if (c.hp <= 0 || !availableMember(s,memberId)) reason = '戦闘不能または埋葬済みの隊員は訓練できません';
  else if (allActiveSquadMemberIds(s).has(memberId)) reason = '編成中の隊員は短期訓練に入れません';
  else if (isMemberBusy(s, memberId).busy) reason = isMemberBusy(s, memberId).reason;
  else if ((s?.gold ?? 0) < cost) reason = `資金不足：${cost} G 必要`;
  return {
    ok: true,
    canStart: reason === '',
    reason,
    memberId,
    stat,
    cost,
    duration,
    delta: TRAINING_DEFAULTS.delta,
    finishAt: now + duration,
    restRemainingHours,
    fitsInRest: restRemainingHours === null ? null : duration <= restRemainingHours,
  };
}

function startTraining(s, options = {}) {
  const pre = previewTraining(s, options);
  if (!pre.ok || !pre.canStart) {
    return { ok: false, reason: pre.reason, training: null, state: clone(s) };
  }
  const next = clone(s);
  const now = isInt(next.worldTime) ? next.worldTime : 0;
  const seq = isInt(next.trainingSeq) ? next.trainingSeq + 1 : 1;
  next.trainingSeq = seq;
  next.gold -= pre.cost;
  next.reserveTraining = next.reserveTraining || {};
  const entry = {
    token: `train-${seq}-${options.memberId}`,
    memberId: options.memberId,
    stat: options.stat,
    startedAt: now,
    finishAt: now + pre.duration,
    cost: pre.cost,
    delta: pre.delta,
  };
  next.reserveTraining[options.memberId] = entry;
  return { ok: true, reason: '', training: clone(entry), state: next };
}

function resolveTrainingTick(s, now = s?.worldTime ?? 0) {
  const next = clone(s);
  const map = next.reserveTraining || {};
  const doneSet = new Set(Array.isArray(next.trainingDoneTokens) ? next.trainingDoneTokens : []);
  const completed = [];
  for (const [memberId, entry] of Object.entries(map)) {
    if (!entry || !isInt(now) || now < entry.finishAt) continue;
    if (!doneSet.has(entry.token)) {
      const c = next.characters?.[memberId];
      if (c) {
        // Store training bonuses OUTSIDE `allocations` / `earnedPoints` to preserve campaign.js:2547.
        c.trained = c.trained || { str: 0, int: 0, agi: 0 };
        c.trained[entry.stat] = (c.trained[entry.stat] || 0) + entry.delta;
      }
      doneSet.add(entry.token);
      completed.push({ memberId, stat: entry.stat, delta: entry.delta, token: entry.token });
    }
    delete map[memberId];
  }
  next.trainingDoneTokens = [...doneSet];
  next.reserveTraining = map;
  return { ok: true, completed, state: next };
}

function cancelTraining(s, memberId) {
  const active = s?.reserveTraining?.[memberId];
  if (!active) {
    return { ok: false, reason: '進行中の訓練がありません', refunded: 0, state: clone(s) };
  }
  const now = isInt(s?.worldTime) ? s.worldTime : 0;
  if (now >= active.finishAt) {
    return { ok: false, reason: 'すでに完了時刻に達しているため取消できません', refunded: 0, state: clone(s) };
  }
  const next = clone(s);
  next.gold = (next.gold ?? 0) + active.cost;
  delete next.reserveTraining[memberId];
  return { ok: true, reason: '', refunded: active.cost, state: next };
}

function deliverStock(s, { town, itemId, count = 1, recipeId = 'armor-silver-1' } = {}) {
  const offer = STOCK_OFFERS[itemId];
  if (!town || !offer) {
    return { ok: false, reason: 'この品目は在庫納品に対応していません', creditGain: 0, state: clone(s) };
  }
  if (!isInt(count, 1)) {
    return { ok: false, reason: '納品数量が不正です', creditGain: 0, state: clone(s) };
  }
  const have = warehouseCount(s, itemId);
  if (have < count) {
    return { ok: false, reason: `倉庫在庫不足（所持 ${have} / 必要 ${count}）`, creditGain: 0, state: clone(s) };
  }
  const next = clone(s);
  const left = have - count;
  if (left > 0) next.warehouse[itemId] = left;
  else delete next.warehouse[itemId];
  const gain = offer.creditGain * count;
  next.townCredit = next.townCredit || {};
  next.townCredit[town] = creditOf(next, town) + gain;
  const recipeNeed = RECIPES[recipeId]?.materials?.[itemId] ?? 0;
  return {
    ok: true,
    reason: '',
    town,
    itemId,
    count,
    creditGain: gain,
    newCredit: next.townCredit[town],
    partyRPUnchanged: (next.partyRP ?? 0) === (s?.partyRP ?? 0),
    remainingMaterial: left,
    enoughForRecipe: recipeNeed > 0 ? left >= recipeNeed : null,
    state: next,
  };
}

function validateWorkshopState(s) {
  const errors = [];
  if (s?.workshop !== undefined) {
    const w = s.workshop;
    if (!w || typeof w !== 'object') errors.push('workshop形式が不正');
    else {
      if (w.active !== null && w.active !== undefined) {
        if (!RECIPES[w.active.recipeId] || !isInt(w.active.finishAt) || !w.active.assistantId) {
          errors.push('workshop.activeが不正');
        }
      }
      if (!Array.isArray(w.completed)) errors.push('workshop.completedが配列でない');
    }
  }
  if (s?.reserveTraining !== undefined) {
    if (!s.reserveTraining || typeof s.reserveTraining !== 'object') errors.push('reserveTraining形式が不正');
    else {
      for (const [id, e] of Object.entries(s.reserveTraining)) {
        if (!TRAINING_DEFAULTS.stats.includes(e?.stat) || !isInt(e?.finishAt) || !e?.token) {
          errors.push(`reserveTraining[${id}]が不正`);
        }
      }
    }
  }
  if (s?.playerProfile?.aspiration !== undefined && !ASPIRATIONS[s.playerProfile.aspiration]) {
    errors.push('playerProfile.aspirationが不正');
  }
  if (s?.townCredit !== undefined) {
    if (!s.townCredit || typeof s.townCredit !== 'object') errors.push('townCredit形式が不正');
    else {
      for (const [town, v] of Object.entries(s.townCredit)) {
        if (!isInt(v)) errors.push(`townCredit[${town}]が不正`);
      }
    }
  }
  return { ok: errors.length === 0, errors };
}

module.exports = {
  RECIPES,
  STOCK_OFFERS,
  ASPIRATIONS,
  TRAINING_DEFAULTS,
  initial,
  isMemberBusy,
  previewCraft,
  startCraft,
  resolveWorkshopTick,
  claimCraft,
  compareHandDown,
  chooseAspiration,
  previewTraining,
  startTraining,
  resolveTrainingTick,
  cancelTraining,
  deliverStock,
  validateWorkshopState,
};
