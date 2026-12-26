'use strict';
// Gate 4A-2 / 4A-3 / 4C standalone pure module (NO edits to existing repo files yet).
// NOTE: V017-69 worldline inheritance stays HOLD pending Aki's separate approval.
//       Only clear-record & continue-world preservation are included here.

const clone = value => JSON.parse(JSON.stringify(value));

function defaultStatsOf(c) {
  const base = c?.stats || c?.allocations || {};
  const trained = c?.trained || {};
  const get = k => (Number.isFinite(base[k]) ? base[k] : 0) + (Number.isFinite(trained[k]) ? trained[k] : 0);
  return {
    str: get('str'),
    int: get('int'),
    agi: get('agi'),
    speed: Number.isFinite(base.speed) ? base.speed : get('agi'),
  };
}

function isAliveUnburied(c, buriedIds = []) {
  return !!c && (c.hp ?? 0) > 0 && !c.buried && !buriedIds.includes(c.id);
}

// 1) Offer dialogue capability branch (strictly same-squad only; never leaks other squads/reserves).
function evaluateOfferBranch(s, { squadMemberIds = null, requirement = null, statsOf = defaultStatsOf, branchTag = 'special' } = {}) {
  const members = Array.isArray(squadMemberIds) ? squadMemberIds : (Array.isArray(s?.selected) ? s.selected : []);
  if (!requirement || !requirement.stat || !Number.isFinite(requirement.min)) {
    return { ok: false, matched: false, branchTag: null, matchedMemberId: null, sameSquadOnly: true, reason: '条件定義が不正です' };
  }
  const hit = members.find(id => {
    const c = s?.characters?.[id];
    if (!isAliveUnburied(c, s?.buriedRecruitIds)) return false;
    const st = statsOf(c);
    if (requirement.job && c.job !== requirement.job) return false;
    return (st[requirement.stat] ?? -Infinity) >= requirement.min;
  });
  return {
    ok: true,
    matched: !!hit,
    branchTag: hit ? branchTag : null,
    matchedMemberId: hit || null,
    sameSquadOnly: true,
    reason: hit ? '' : `同隊に ${requirement.stat.toUpperCase()} ${requirement.min}以上${requirement.job ? `（${requirement.job}）` : ''} の生存者がいません（通常契約で進行可）`,
  };
}

// 2) Road "speed vs growth" 2-choice + fog/job visual clue (same-squad only, never soft-locks).
function roadChoiceEvent({ weather = 'clear', squadMemberIds = [], characters = {}, buriedIds = [], clueJob = 'job_scout', eventId = 'road-fork-1' } = {}) {
  const clueHolder = squadMemberIds.find(id => {
    const c = characters[id];
    return isAliveUnburied(c, buriedIds) && c.job === clueJob;
  }) || null;
  const fogClue = weather === 'fog' && clueHolder
    ? { active: true, holderId: clueHolder, job: clueJob, text: '霧の先に古い道標の傷が見つかった（安全な脇道が読める）。' }
    : { active: false, holderId: null, job: clueJob, text: '' };
  return {
    eventId,
    weather,
    canSoftLock: false,
    choices: [
      { id: 'speed', label: '急いで抜ける（納期優先）', hoursDelta: -1, bondDelta: 0, xpBonus: 0 },
      { id: 'growth', label: '隊を整えて進む（育成・絆）', hoursDelta: 0, bondDelta: 1, xpBonus: 15 },
    ],
    fogClue,
    fallbackRoutes: ['short', 'safe'],
  };
}

// 3) Named follow-up quest descriptor (only when source completed AND person is alive & unburied).
function namedFollowUpQuest({ sourceMemberId, sourceName, sourceRole, sourceEventId, completedEventIds = [], characters = {}, buriedIds = [], destination = 'east' } = {}) {
  if (!sourceEventId || !completedEventIds.includes(sourceEventId)) return null;
  const c = characters[sourceMemberId];
  if (sourceMemberId && c && !isAliveUnburied(c, buriedIds)) return null;
  return {
    id: `followup-${sourceEventId}`,
    sourceEventId,
    namedPersonId: sourceMemberId || null,
    namedPersonName: sourceName || sourceMemberId || '',
    namedRole: sourceRole || '',
    destination,
    briefingShownBeforeAccept: true,
    title: `${sourceName || '依頼主'}からの名指し便`,
  };
}

// 4) In-party bonds (no fight penalties; eventId deduped).
function pairKey(idA, idB) {
  if (!idA || !idB || idA === idB) return null;
  return [String(idA), String(idB)].sort().join('|');
}

function recordBondEvent(s, { idA, idB, eventId, label, at = s?.worldTime ?? 0 } = {}) {
  const key = pairKey(idA, idB);
  if (!key || !eventId || !label) {
    return { ok: false, added: false, key: null, state: clone(s) };
  }
  const existing = s?.bonds?.[key];
  if (existing?.events?.some(e => e.eventId === eventId)) {
    return { ok: true, added: false, key, state: clone(s) };
  }
  const next = clone(s);
  next.bonds = next.bonds || {};
  const row = next.bonds[key] || { count: 0, events: [] };
  row.count += 1;
  row.events.push({ eventId, label, at });
  next.bonds[key] = row;
  return { ok: true, added: true, key, state: next };
}

function bondSummaryForSquad(s, squadIds = []) {
  const bonds = s?.bonds || {};
  const out = [];
  for (let i = 0; i < squadIds.length; i++) {
    for (let j = i + 1; j < squadIds.length; j++) {
      const key = pairKey(squadIds[i], squadIds[j]);
      const row = key ? bonds[key] : null;
      if (!row || !row.events?.length) continue;
      out.push({
        pair: key,
        ids: key.split('|'),
        count: row.count,
        latestEvent: clone(row.events[row.events.length - 1]),
      });
    }
  }
  return out;
}

// 5) Target job link + same-job skill proposal (1 optional dialogue).
function targetJobLink(member, targetJob, requirements = {}) {
  if (!member || !targetJob) return { ok: false, reason: '対象または目標職が未指定です' };
  const req = requirements[targetJob] || {};
  const st = defaultStatsOf(member);
  const unmet = [];
  for (const [key, min] of Object.entries(req)) {
    if ((st[key] ?? 0) < min) unmet.push({ stat: key, have: st[key] ?? 0, need: min });
  }
  return {
    ok: true,
    memberId: member.id,
    targetJob,
    achieved: unmet.length === 0,
    unmet,
    nextActionHint: unmet.length === 0
      ? '条件達成済み（次便で目標職の運用を試せます）'
      : `次便または控え訓練で ${unmet.map(u => `${u.stat.toUpperCase()}あと+${u.need - u.have}`).join(' / ')}`,
  };
}

function sameJobProposal({ memberA, memberB, buriedIds = [] } = {}) {
  if (!isAliveUnburied(memberA, buriedIds) || !isAliveUnburied(memberB, buriedIds)) return null;
  if (!memberA.job || memberA.id === memberB.id || memberA.job !== memberB.job) return null;
  return {
    id: `skill-proposal-${[memberA.id, memberB.id].sort().join('-')}`,
    job: memberA.job,
    speakers: [memberA.id, memberB.id],
    optional: true,
    summary: `同職（${memberA.job}）の術式相談：次技能の選択肢を見直せる。`,
  };
}

// 6) Cross-squad inn optional dialogue (mirrors dispatch-desk.cjs !paused && stationary && sameTown).
function innTalkPair({ paused = false, parties = [], characters = {}, buriedIds = [] } = {}) {
  if (paused || !Array.isArray(parties) || parties.length < 2) {
    return { available: false, pair: null, town: null, dismissRestoresFocus: true };
  }
  for (let i = 0; i < parties.length; i++) {
    for (let j = i + 1; j < parties.length; j++) {
      const a = parties[i], b = parties[j];
      const stationaryA = !a.order && a.phase === 'town';
      const stationaryB = !b.order && b.phase === 'town';
      if (!stationaryA || !stationaryB || !a.location || a.location !== b.location) continue;
      const aliveA = (a.selected || []).find(id => isAliveUnburied(characters[id], buriedIds));
      const aliveB = (b.selected || []).find(id => isAliveUnburied(characters[id], buriedIds));
      if (!aliveA || !aliveB) continue;
      return {
        available: true,
        town: a.location,
        pair: [aliveA, aliveB],
        parties: [a.id, b.id],
        optional: true,
        dismissRestoresFocus: true,
        dialogue: [
          { speakerId: aliveA, line: '次の便まで、少し息を抜けるな。' },
          { speakerId: aliveB, line: '街道の混み具合、あとで情報だけ交換しておこう。' },
        ],
      };
    }
  }
  return { available: false, pair: null, town: null, dismissRestoresFocus: true };
}

// 7) Post-delivery return vs detour (confirmed result stays strictly immutable!).
function postDeliveryChoice({ result, returnHours = 0, detourOffer = null, detourExtraHours = 0, detourRisk = 'low' } = {}) {
  if (!result || typeof result !== 'object') {
    return { ok: false, reason: '確定済みの納品結果が必要です' };
  }
  const lockedResult = Object.freeze({
    outcome: result.outcome,
    quality: result.quality ?? null,
    gold: result.gold ?? 0,
    rp: result.rp ?? 0,
  });
  return {
    ok: true,
    lockedResult,
    options: [
      { id: 'return', label: 'そのまま帰還する', extraHours: returnHours, risk: 'standard', mutatesResult: false },
      ...(detourOffer ? [{ id: 'detour', label: '寄り道して帰り荷を確認', offerId: detourOffer, extraHours: detourExtraHours, risk: detourRisk, mutatesResult: false }] : []),
    ],
  };
}

// 8) Dialogue consistency check (alive vs dead/buried).
function checkDialogueConsistency({ speakers = [], characters = {}, buriedIds = [] } = {}) {
  const violations = [];
  for (const sp of speakers) {
    const c = characters[sp.id];
    const dead = !c || (c.hp ?? 0) <= 0 || !!c.buried || buriedIds.includes(sp.id);
    if (dead && !sp.flashback) {
      violations.push({ id: sp.id, reason: '故人または戦闘不能者が現役台詞枠に配置されています（flashback:trueが必要）' });
    }
  }
  return { ok: violations.length === 0, violations };
}

// 9) Gate 4C minimal endgame summary & idempotent clear-record (V017-69 worldline inheritance stays HOLD).
// Rule: clearRecordId is derived strictly from the fixed finalDeliveryId (NEVER from current clock).
function clearRecordIdFor(s) {
  const id = (typeof s?.finalDeliveryId === 'string' && s.finalDeliveryId.trim())
    ? s.finalDeliveryId.trim()
    : (typeof s?.finalDeliveryResult?.id === 'string' && s.finalDeliveryResult.id.trim())
      ? s.finalDeliveryResult.id.trim()
      : (typeof s?.finalDeliveryResult?.quest === 'string' && s.finalDeliveryResult.quest.trim())
        ? s.finalDeliveryResult.quest.trim()
        : '';
  return id ? `clear:${id}` : null;
}

function buildEndgameSummary(s, {
  finalBattleWon = false,
  finalDelivery = null,
  facilitiesUnlocked = [],
  rescuedCount = 0,
  townCredit = s?.townCredit || { astaris: 0, east: 0, north: 0 },
  characters = s?.characters || {},
  buriedIds = s?.buriedRecruitIds || [],
} = {}) {
  const delivered = !!finalDelivery && ['success', 'late'].includes(finalDelivery.outcome);
  const finalDeliveryId = delivered
    ? (finalDelivery.id || (typeof s?.finalDeliveryId === 'string' && s.finalDeliveryId.trim() ? s.finalDeliveryId.trim() : (finalDelivery.quest || null)))
    : null;
  const clearRecordId = delivered && finalDeliveryId ? `clear:${finalDeliveryId}` : null;
  const phase = !finalBattleWon ? 'in_progress' : !delivered ? 'delivery_pending' : 'cleared';
  const alive = [];
  const flashbacks = [];
  for (const [id, c] of Object.entries(characters)) {
    const dead = (c?.hp ?? 0) <= 0 || !!c?.buried || buriedIds.includes(id);
    if (dead) flashbacks.push({ id, name: c?.name || id, flashback: true });
    else alive.push({ id, name: c?.name || id, flashback: false });
  }
  const achievements = {
    completedDeliveries: s?.completed ?? 0,
    qualitySCount: s?.qualitySCount ?? 0,
    facilitiesUnlocked: [...facilitiesUnlocked],
    rescuedCount,
    townCredit: clone(townCredit),
  };
  return {
    phase,
    finalBattleWon,
    finalDeliveryCompleted: delivered,
    finalDeliveryId,
    clearRecordId,
    finalDelivery: delivered ? {
      id: finalDeliveryId,
      outcome: finalDelivery.outcome,
      quality: finalDelivery.quality ?? null,
      hours: finalDelivery.hours ?? null,
      deadline: finalDelivery.deadline ?? null,
    } : null,
    achievements,
    cast: { alive, flashbacks },
    memorial: flashbacks.map(f => ({ id: f.id, name: f.name })),
    continueWorld: phase === 'cleared',
    worldlineInheritance: 'HOLD', // V017-69 awaits Aki's separate approval.
  };
}

function commitClearRecord(s, { recordId, summary } = {}) {
  const derivedId = clearRecordIdFor(s) || (typeof summary?.clearRecordId === 'string' ? summary.clearRecordId.trim() : '');
  const finalRecordId = derivedId || (typeof recordId === 'string' ? recordId.trim() : '');
  if (!finalRecordId || !summary || summary.phase !== 'cleared') {
    return { ok: false, added: false, state: clone(s) };
  }
  const existing = Array.isArray(s?.clearRecords) ? s.clearRecords : [];
  if (existing.some(r => r.recordId === finalRecordId)) {
    return { ok: true, added: false, recordId: finalRecordId, state: clone(s) };
  }
  const next = clone(s);
  next.clearRecords = [...existing, { recordId: finalRecordId, at: next.worldTime ?? 0, summary: clone(summary) }];
  // Never increment gold / partyRP / completed when recording or re-reading clear status.
  return { ok: true, added: true, recordId: finalRecordId, state: next };
}

module.exports = {
  evaluateOfferBranch,
  roadChoiceEvent,
  namedFollowUpQuest,
  pairKey,
  recordBondEvent,
  bondSummaryForSquad,
  targetJobLink,
  sameJobProposal,
  innTalkPair,
  postDeliveryChoice,
  checkDialogueConsistency,
  clearRecordIdFor,
  buildEndgameSummary,
  commitClearRecord,
};
