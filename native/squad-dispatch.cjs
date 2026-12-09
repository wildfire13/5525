'use strict';

const Campaign = require('./campaign.js');
const Battle = require('./campaign-battle.js');
const slots = require('./equipment-slots.js');
const Cargo = require('./quest-cargo.js');

const FORMAT = '5525-two-squad-trial';
const contracts = ['astaris-east-0-0', 'astaris-west-0-1', 'standalone-kiln', 'sluice-bell'];
const hour = n => Number.isSafeInteger(n) && n >= 0;
const phaseNames = {dispatch:'出発指示', road:'街道を選択', crisis:'負傷した護衛の手当てと経路', deployment:'戦闘配置', battle:'戦闘操作', camp:'野営の指示', delivery:'到着・荷物の引き渡し'};
function requireState(test, reason) { if (!test) throw Error(reason); }

function create(source, plans) {
  requireState(Campaign.validate(source).ok && source.phase === 'town' && source.location === 'astaris' && !source.activeQuest, 'アスタリスで受注前に編成してください。');
  requireState(Array.isArray(plans) && plans.length === 2 && new Set(plans.map(p => p.quest)).size === 2, '2隊に異なる依頼を指定してください。');
  const assigned = new Set();
  const squads = plans.map((plan, index) => {
    requireState(contracts.includes(plan.quest) && hour(plan.departAt) && plan.departAt >= source.worldTime, '依頼または出発時刻が不正です。');
    requireState(Array.isArray(plan.members) && plan.members.length > 0 && plan.members.length <= 5, '出場者は1隊1～5名です。');
    for (const id of plan.members) {
      requireState(source.selected.includes(id) && !assigned.has(id), 'その人物と装備・所持品は別隊に所属するか、本部にいません。');
      assigned.add(id);
    }
    const porter = Battle.recruitRoster.find(p => p.id === plan.carrier);
    requireState(plan.members.includes(plan.carrier) && porter?.job === 'job_porter' && source.characters[plan.carrier].hp > 0, '荷物を持つ同行ポーターを選んでください。');
    const campaign = structuredClone(source);
    campaign.selected = [...plan.members];
    campaign.battleSelected = [...plan.members];
    campaign.contractRenewals = Object.fromEntries(plan.members.filter(id => source.contractRenewals?.[id] != null).map(id => [id, source.contractRenewals[id]]));
    // Native saves contain a complete identity roster. Only the assigned people own items in this squad.
    for (const [id, person] of Object.entries(campaign.characters)) {
      if (plan.members.includes(id)) continue;
      person.inventory = {};
      for (const slot of Object.keys(slots.slots)) person[slots.storage(slot)] = 'empty-' + slot;
    }
    campaign.gold = 0;
    campaign.unpaidWages = 0;
    campaign.partyRP = 0;
    campaign.sequence += index;
    campaign.warehouse = {};
    const eligible = Campaign.board(campaign).find(q => q.id === plan.quest);
    requireState(eligible, '本部の掲示板に対象の依頼がありません。');
    return {id:index + 1, quest:plan.quest, carrier:plan.carrier, campaign,
      terms:{name:eligible.name,to:eligible.to,cargo:eligible.cargo,weight:eligible.weight,deadline:eligible.deadline},
      acceptedAt:null, arrivedAt:null, legHours:0, revision:0, wait:null, next:{at:plan.departAt, kind:'dispatch'}, result:null};
  });
  const headquarters = {
    warehouse:structuredClone(source.warehouse || {}),
    characters:Object.fromEntries(Object.entries(source.characters).filter(([id])=>!assigned.has(id)).map(([id,p])=>[id,structuredClone(p)]))
  };
  return {format:FORMAT, version:1, worldTime:source.worldTime, reserveGold:source.gold, reserveRP:source.partyRP || 0, reserveDebt:source.unpaidWages || 0, headquarters, squads};
}

function waitKind(c) {
  if (c.phase === 'arrival') return 'delivery';
  if (c.phase === 'road' && c.activeQuest?.crateGuard && !c.activeQuest.crateChoice) return 'crisis';
  return c.phase;
}
function canPack(state) {
  return state.squads.every(s=>s.acceptedAt==null && (s.wait?.kind==='dispatch' || s.next?.kind==='dispatch'));
}
function pack(state,eastCount) {
  requireState(canPack(state) && hour(eastCount),'薬は2隊とも出発前に配分してください。');
  const [east,west]=state.squads.map(s=>s.campaign);
  const holders=[east.selected[0],state.squads[1].carrier];
  const roster=[...east.selected,...west.selected];
  const combined=structuredClone(east);
  combined.selected=roster;
  for(const id of west.selected) combined.characters[id]=structuredClone(west.characters[id]);
  const counts=holders.map(id=>combined.characters[id].inventory.potion||0);
  requireState(eastCount<=counts[0]+counts[1],'本部の薬が足りません。');
  const n=eastCount-counts[0];
  if(!n)return;
  const args=[holders[n>0?1:0],'potion','transfer',holders[n>0?0:1],Math.abs(n),null];
  const quote=Campaign.inventoryQuote(combined,...args);
  requireState(quote.ok && Campaign.inventoryAction(combined,...args,quote.token),quote.reason||'薬を移せません。');
  for(const [i,s] of state.squads.entries()){
    s.campaign.characters[holders[i]].inventory=combined.characters[holders[i]].inventory;
    s.revision++;
  }
}
function squadTown(s) {
  if (!s) return null;
  if (s.next && s.next.kind !== 'dispatch') return null;
  const c = s.campaign;
  if (!c) return null;
  if (s.wait?.kind === 'delivery') return c.journey?.destination || null;
  if (s.result && c.phase === 'result') return s.result.location || c.location || null;
  if (c.phase === 'town' && !c.journey) return c.location || null;
  return null;
}
function canHandoff(state, fromSquadId, toSquadId) {
  const fromSquad = state?.squads?.find(s => s.id === fromSquadId);
  const toSquad = state?.squads?.find(s => s.id === toSquadId);
  if (!fromSquad || !toSquad || fromSquad.id === toSquad.id) return false;
  const fromTown = squadTown(fromSquad);
  const toTown = squadTown(toSquad);
  return fromTown !== null && fromTown === toTown;
}
function handoff(state, fromSquadId, fromRevision, fromMemberId, toSquadId, toRevision, toMemberId, itemId) {
  const fromSquad = state?.squads?.find(s => s.id === fromSquadId);
  const toSquad = state?.squads?.find(s => s.id === toSquadId);
  requireState(fromSquad && toSquad && fromSquad.id !== toSquad.id, '異なる2つの隊を指定してください。');
  requireState(fromSquad.revision === fromRevision && toSquad.revision === toRevision, 'この操作は処理済みか、隊の状態が変わっています。');
  const fromTown = squadTown(fromSquad);
  const toTown = squadTown(toSquad);
  requireState(fromTown !== null && toTown !== null, '移動中・戦闘中・野営中の隊とは受け渡しできません。');
  requireState(fromTown === toTown, '異なる町にいる隊への遠隔受け渡しはできません。');
  requireState(fromSquad.campaign.selected.includes(fromMemberId) && toSquad.campaign.selected.includes(toMemberId), '指定したメンバーがその隊に所属していません。');
  const questCargoId = fromSquad.campaign.activeQuest?.cargoItemId;
  requireState(itemId && !Cargo.isKey(itemId) && itemId !== questCargoId, '依頼荷物は通常移送できません。');
  const combined = Campaign.create();
  combined.location = fromTown;
  combined.phase = 'town';
  combined.journey = null;
  combined.battle = null;
  combined.result = null;
  combined.activeQuest = null;
  combined.selected = [fromMemberId, toMemberId];
  combined.battleSelected = undefined;
  combined.characters[fromMemberId] = structuredClone(fromSquad.campaign.characters[fromMemberId]);
  combined.characters[toMemberId] = structuredClone(toSquad.campaign.characters[toMemberId]);
  let heldFromCargo = null;
  if (toMemberId === toSquad.campaign.activeQuest?.cargoOwnerId) {
    combined.activeQuest = structuredClone(toSquad.campaign.activeQuest);
    combined.rollback = structuredClone(toSquad.campaign.rollback);
    combined.standaloneEvents = structuredClone(toSquad.campaign.standaloneEvents);
    combined.sequence = Math.max(combined.sequence, combined.activeQuest.token);
    combined.location = combined.activeQuest.from;
    const fromInv = combined.characters[fromMemberId].inventory;
    for (const [k, v] of Object.entries(fromInv)) {
      if (Cargo.isKey(k)) { heldFromCargo = [k, v]; delete fromInv[k]; }
    }
  } else if (fromMemberId === fromSquad.campaign.activeQuest?.cargoOwnerId) {
    combined.activeQuest = structuredClone(fromSquad.campaign.activeQuest);
    combined.rollback = structuredClone(fromSquad.campaign.rollback);
    combined.standaloneEvents = structuredClone(fromSquad.campaign.standaloneEvents);
    combined.sequence = Math.max(combined.sequence, combined.activeQuest.token);
    combined.location = combined.activeQuest.from;
  }
  const args = [fromMemberId, itemId, 'transfer', toMemberId, 1, null];
  const quote = Campaign.inventoryQuote(combined, ...args);
  requireState(quote.ok && Campaign.inventoryAction(combined, ...args, quote.token), quote.reason || 'アイテムを移送できません。');
  if (heldFromCargo) combined.characters[fromMemberId].inventory[heldFromCargo[0]] = heldFromCargo[1];
  fromSquad.campaign.characters[fromMemberId].inventory = combined.characters[fromMemberId].inventory;
  toSquad.campaign.characters[toMemberId].inventory = combined.characters[toMemberId].inventory;
  fromSquad.revision++;
  toSquad.revision++;
  return view(state);
}
function estimate(s,preview,now) {
  if(s.result || s.arrivedAt!=null)return null;
  const c=s.next?.campaign || preview, start=s.next?.at??now;
  if(c.phase==='arrival')return start;
  if(c.phase==='result')return null;
  return start+s.legHours+Campaign.remainingHours(c,Campaign.routeCosts(c));
}
function publish(squad, at) {
  const c = squad.campaign;
  if (c.phase === 'result') {
    squad.result = structuredClone(c.result);
    squad.wait = null;
  } else {
    const kind = waitKind(c);
    requireState(Object.hasOwn(phaseNames, kind), '指示待ちに変換できない状態です。');
    squad.wait = {kind, at};
    if (kind === 'delivery') squad.arrivedAt = at;
  }
}
function advance(state) {
  requireState(!state.squads.some(s => s.wait), '指示待ちの全件を処理すると時計を進められます。');
  const times = state.squads.filter(s => s.next).map(s => s.next.at);
  requireState(times.length, '両隊の旅が終了しました。');
  const at = Math.min(...times);
  requireState(at >= state.worldTime, '予定時刻が共有時計より前です。');
  for (const s of state.squads) {
    if (!s.next || s.next.kind === 'dispatch') {
      const gap = at - s.campaign.worldTime;
      if (gap > 0) Campaign.tickWorld(s.campaign, gap);
    }
    if (s.next?.at !== at) continue;
    if (s.next.kind === 'dispatch') s.wait = {kind:'dispatch', at};
    else { s.campaign = s.next.campaign; publish(s, at); }
    s.next = null;
    s.revision++;
  }
  state.worldTime = at;
  return view(state);
}
function perform(state, id, revision, action, args = [], random = Math.random) {
  const s = state.squads.find(squad => squad.id === id);
  requireState(s?.wait && s.revision === revision, 'この指示は処理済みか、対象の隊が違います。');
  const kind = s.wait.kind;
  const c = structuredClone(s.campaign);
  let departure = null;
  let acceptedAt = s.acceptedAt;
  let legHours = s.legHours;
  if (legHours && ['finishBattle','retreat'].includes(action)) {
    Campaign.tickWorld(c,legHours);
    legHours = 0;
  }
  let ok = false;
  if (kind === 'dispatch' && ['short','safe'].includes(action)) {
    ok = Campaign.accept(c, s.quest, s.carrier) && Campaign.depart(c, c.activeQuest.to);
    if (ok) {
      departure = structuredClone(c);
      ok = Campaign.travel(c, action, random);
    }
    acceptedAt = state.worldTime;
  } else if (kind === 'crisis' && ['short','treat'].includes(action)) {
    // The encounter opens on this decision. Its remaining road time and the native battle hour mature together.
    ok = Campaign.travel(c,action,random,(_campaign,hours)=>{legHours=hours;});
  } else if (['road','crisis'].includes(kind) && ['short','safe','treat'].includes(action)) {
    ok = Campaign.travel(c, action, random);
  } else if (kind === 'deployment' && action === 'deploy') ok = Campaign.deploy(c, ...args);
  else if (kind === 'deployment' && action === 'begin') ok = Campaign.begin(c);
  else if (kind === 'battle' && action === 'act') ok = Campaign.act(c, ...args);
  else if (kind === 'battle' && action === 'finishBattle') ok = Campaign.finishBattle(c);
  else if (['deployment','battle'].includes(kind) && action === 'retreat') ok = Campaign.retreat(c);
  else if (kind === 'camp' && action === 'rest') ok = Campaign.rest(c);
  else if (kind === 'camp' && action === 'onward') ok = Campaign.onward(c);
  else if (kind === 'delivery' && action === 'deliver') {
    ok = Campaign.arrive(c);
    if (ok) {
      // The arrival timestamp is fixed even when the other squad resolves combat first.
      c.activeQuest.elapsedHours = s.arrivedAt - s.acceptedAt;
      ok = Campaign.completeQuest(c);
    }
  }
  requireState(ok, 'この隊の現在の状態・所持品では、その操作はできません。');
  const duration = c.worldTime - s.campaign.worldTime;
  requireState(hour(duration), '行動時間が不正です。');
  s.acceptedAt = acceptedAt;
  s.legHours = legHours;
  s.revision++;
  s.wait = null;
  if (duration) {
    if (departure) s.campaign = departure;
    // Publish travel and battle results only at their due time. Other waits at this hour survive.
    s.next = {kind:'motion', at:state.worldTime + duration, campaign:c};
  } else { s.campaign = c; publish(s, state.worldTime); }
  return view(state);
}
function view(state) {
  const pending = state.squads.filter(s => s.wait).map(s => ({
    squad:s.id, revision:s.revision, ...s.wait, reason:phaseNames[s.wait.kind]
  }));
  const squads = state.squads.map(s => {
    const c = s.campaign;
    const q = c.activeQuest || Campaign.board(c).find(q => q.id === s.quest);
    const terms=s.terms||q;
    let preview = c;
    if (s.acceptedAt == null && q) {
      preview = structuredClone(c);
      Campaign.accept(preview, s.quest, s.carrier);
    }
    const costs=Campaign.routeCosts(preview);
    return {id:s.id, revision:s.revision, quest:s.quest, name:terms?.name ?? s.result?.quest, freight:terms?.cargo, limit:terms?.deadline,
      location:s.wait?.kind==='delivery'?c.journey.destination:c.location, destination:terms?.to ?? s.result?.location, acceptedAt:s.acceptedAt,
      deadline:s.acceptedAt == null || !terms ? null : s.acceptedAt + terms.deadline,
      at:s.next?.at ?? null, arrivedAt:s.arrivedAt, status:s.wait?.kind ?? (s.result ? 'done' : 'scheduled'),
      cargo:c.activeQuest?.cargoItemId && c.characters[s.carrier].inventory[c.activeQuest.cargoItemId] ?
        {name:c.activeQuest.cargo, weight:c.activeQuest.weight, owner:s.carrier} : null,
      members:c.selected.map(id => ({id,name:Battle.recruitRoster.find(x => x.id === id)?.name || id,hp:c.characters[id].hp,
        xp:c.characters[id].xp,inventory:{...c.characters[id].inventory},equipment:Campaign.stats(c.characters[id]).equipment})),
      carrier:s.carrier,costs,estimated:estimate(s,preview,state.worldTime),travelling:!!c.journey && s.arrivedAt==null && !s.result,
      potions:Campaign.inventoryTotals(c).potion,
      result:s.result && {...s.result}, battle:s.wait && c.battle ? {actor:c.battle.actor,result:c.battle.result} : null};
  });
  const balance=state.reserveGold-state.reserveDebt+state.squads.reduce((n,s)=>n+s.campaign.gold-(s.campaign.unpaidWages||0),0);
  return {worldTime:state.worldTime, gold:Math.max(0,balance), unpaidWages:Math.max(0,-balance),
    rp:state.reserveRP+state.squads.reduce((n,s)=>n+(s.campaign.partyRP||0),0),
    stopped:pending.length>0,pending,canPack:canPack(state),canHandoff:canHandoff(state,1,2),canAdvance:pending.length===0 && state.squads.some(s=>s.next),squads};
}
function validate(state) {
  requireState(state?.format === FORMAT && state.version === 1 && hour(state.worldTime) && hour(state.reserveGold) && hour(state.reserveRP), '2隊試験のセーブ形式が不正です。');
  requireState(hour(state.reserveDebt) && state.headquarters?.characters && state.headquarters.warehouse, '本部の記録が不正です。');
  requireState(Array.isArray(state.squads) && state.squads.length === 2 && new Set(state.squads.map(s=>s.quest)).size === 2, '隊または依頼が重複しています。');
  const members = new Set();
  for (const [i,s] of state.squads.entries()) {
    requireState(s.id === i+1 && contracts.includes(s.quest) && hour(s.revision) && hour(s.legHours) && [s.wait,s.next,s.result].filter(Boolean).length===1,'隊の指示状態が不正です。');
    if(s.legHours) requireState([2,4].includes(s.legHours) && ['deployment','battle'].includes(s.wait?.kind) && s.campaign.activeQuest?.crateChoice,'未経過の移動時間が不正です。');
    const c=s.campaign, valid=Campaign.validate(c);
    requireState(valid.ok, valid.error);
    requireState(c.selected.includes(s.carrier) && c.selected.every(id=>!members.has(id) && !Object.hasOwn(state.headquarters.characters,id)), '隊間で人員または荷物が重複しています。');
    for(const id of c.selected) members.add(id);
    requireState(s.acceptedAt==null || hour(s.acceptedAt) && s.acceptedAt<=state.worldTime,'受注時刻が不正です。');
    requireState(s.arrivedAt==null || hour(s.arrivedAt) && s.acceptedAt!==null && s.arrivedAt>=s.acceptedAt && s.arrivedAt<=state.worldTime,'到着時刻が不正です。');
    if(c.activeQuest) requireState(c.activeQuest.id===s.quest && c.activeQuest.cargoOwnerId===s.carrier,'他隊の依頼または荷物です。');
    if(s.wait) requireState(c.worldTime===state.worldTime && s.wait.at===state.worldTime && (s.wait.kind==='dispatch' ? c.phase==='town' && s.acceptedAt===null : s.wait.kind===waitKind(c)),'指示待ちと実際の場面が一致しません。');
    if(s.next){
      requireState(hour(s.next.at) && s.next.at>=state.worldTime && ['dispatch','motion'].includes(s.next.kind),'次の予定時刻が不正です。');
      if(s.next.kind==='motion'){
        const next=s.next.campaign, check=Campaign.validate(next);
        requireState(check.ok,check.error);
        requireState(next.selected.join()===c.selected.join() && next.worldTime===s.next.at,'予定の部隊または時刻が不一致です。');
      }
    }
    if(s.result) requireState(c.phase==='result' && JSON.stringify(s.result)===JSON.stringify(c.result),'精算記録が不一致です。');
  }
  return state;
}
function serialize(state) { return JSON.stringify(validate(state)); }
function deserialize(text) {
  requireState(typeof text==='string' && Buffer.byteLength(text)<=Campaign.MAX_SAVE_BYTES*5,'2隊試験の保存サイズが不正です。');
  return validate(JSON.parse(text));
}
module.exports = {create, advance, perform, pack, canHandoff, handoff, view, serialize, deserialize};
