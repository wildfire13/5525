'use strict';

// The first party owns the existing campaign fields, never a second copy.
// Other parties only store their local fields. Characters and money stay in s.
const first = 'party-1';
const integer = n => Number.isSafeInteger(n) && n >= 0 && n <= 100000000;
const kinds = ['road', 'battle', 'delivery', 'arrival', 'rest', 'linkup'];
const TICK_ORDER = Object.freeze(['train', 'craft', 'delivery']);
const required = kind => !['arrival', 'rest'].includes(kind);

// Deterministic post-elapse resolution order: training -> crafting -> delivery.
function runTickOrder(s, handlers = {}) {
  const ran = [];
  for (const stage of TICK_ORDER) {
    ran.push(stage);
    const fn = stage === 'train' ? handlers.onTrain : stage === 'craft' ? handlers.onCraft : handlers.onDelivery;
    if (typeof fn === 'function') fn(s, stage);
  }
  return ran;
}
const compare = (a,b) => a.at-b.at || a.party-b.party || a.id-b.id;
const local = (s,p) => p.id === first ? s : p;
const blocked = p => p.pending.some(e => required(e.kind));
const pending = s => s.dispatch.parties.flatMap(p => p.pending).sort(compare);
const nextDecision = s => pending(s).find(e => required(e.kind));
const party = (s,id) => s.dispatch.parties.find(p => p.id === id);
const entry = id => ({id, order:null, pending:[], settlement:null});
const initial = () => ({version:1, serial:0, focus:first, parties:[entry(first)]});
const members = s => s.dispatch ? s.dispatch.parties.filter(p=>p.id!==s.dispatch.rescue?.lost).flatMap(p => local(s,p).selected) : s.selected;

// A normal indivisible operation must not silently span a decision. During
// Gate 1 only the internal advance operation can split these segments.
function wouldSkip(s,hours) {
  return !!s.dispatch?.parties.some(p=>{
    const o=p.order;
    return o && boundary(o)<hours && (o.stops.length || (o.kind==='move' && local(s,p).activeQuest?.to===o.to));
  });
}

const tripId=(p,quest)=>quest?p.id+'/'+quest.token:null;
function clearTrip(p,quest,arrival){
  const id=tripId(p,quest);
  p.pending=p.pending.filter(e=>required(e.kind)||!(e.kind==='arrival'&&e.tripId===id||
    (e.tripId===undefined&&e.kind==='arrival'&&e.at===arrival)));
  for(const e of p.pending)if(e.kind==='rest'&&e.tripId===id)e.tripId=null;
}
// Legacy receipts recorded actual arrival. Never infer ownership from a
// town or queue position alone (a separate empty trip can end there too).
function restoreNotices(s){
  if(s.dispatch.parties.length!==2)return;
  for(const p of s.dispatch.parties){
    const arrived=p.settlement?.arrivedAt;
    if(arrived!==undefined)p.pending=p.pending.filter(e=>
      !(e.tripId===undefined&&e.kind==='arrival'&&e.at===arrived));
    const active=local(s,p).activeQuest;
    if(!active)continue;
    const delivery=p.pending.find(e=>e.kind==='delivery');
    for(const e of p.pending){
      if(e.tripId===undefined&&(required(e.kind)||e.kind==='arrival'&&e.at===delivery?.at))
        e.tripId=tripId(p,active);
    }
  }
}
const edgeKey = (a,b) => [a,b].sort().join('<->');
function partyPosition(s,p,doneOverride){
  const o=p.order;
  if(!o||o.kind!=='move'||!o.duration)return null;
  const t=local(s,p);
  const origin=t.location,dest=o.to;
  const [lo,hi]=[origin,dest].sort();
  const done=doneOverride!==undefined?doneOverride:o.done;
  const ratio=Math.max(0,Math.min(1,done/o.duration));
  return {edge:edgeKey(origin,dest),u:origin===lo?ratio:1-ratio,origin,dest,lo,hi};
}
function crossingToken(p,team,tStart){
  const id=tripId(p,team.activeQuest);
  if(id)return id;
  const start=p.order?Math.max(0,tStart-p.order.done):tStart;
  return 'empty:'+p.id+':'+(p.order?.to||team.location)+':'+start;
}
function crossingTime(s){
  const parties=s.dispatch?.parties;
  if(!parties||parties.length!==2)return null;
  const [p1,p2]=parties;
  if(blocked(p1)||blocked(p2))return null;
  const a=partyPosition(s,p1),b=partyPosition(s,p2);
  if(!a||!b||a.edge!==b.edge)return null;
  const tok1=crossingToken(p1,local(s,p1),s.worldTime);
  const tok2=crossingToken(p2,local(s,p2),s.worldTime);
  const meetingId=a.edge+':'+tok1+':'+tok2;
  if(s.dispatch.linkups?.includes(meetingId))return null;
  if(parties.some(p=>p.pending.some(e=>e.kind==='linkup'&&e.meetingId===meetingId)))return null;
  const v1=(a.dest===a.hi?1:-1)/p1.order.duration;
  const v2=(b.dest===b.hi?1:-1)/p2.order.duration;
  if(v1*v2>=0)return null;
  const maxStep=Math.min(p1.order.duration-p1.order.done,p2.order.duration-p2.order.done);
  const d0=a.u-b.u;
  if(d0===0)return null;
  const tRaw=-d0/(v1-v2);
  if(!(tRaw>0&&tRaw<=maxStep+1e-9))return null;
  const step=Math.max(1,Math.min(maxStep,Math.ceil(tRaw-1e-9)));
  return {step,exactAt:tRaw,meetingId,edge:a.edge,parties:[p1.id,p2.id]};
}
function detectRoadCrossing(s,startPositions,tStart,preOrders=null,preTokens=null,preSteps=null){
  const parties=s.dispatch?.parties;
  if(!parties||parties.length!==2)return null;
  const [p1,p2]=parties;
  const a0=startPositions[0],b0=startPositions[1];
  if(!a0||!b0||a0.edge!==b0.edge)return null;
  const o1=preOrders?preOrders[0]:p1.order;
  const o2=preOrders?preOrders[1]:p2.order;
  if(!o1||o1.kind!=='move'||!o2||o2.kind!=='move')return null;
  const posAfter=(idx,aStart,o)=>{
    if(preSteps){
      const done=o.done+preSteps[idx];
      const ratio=Math.max(0,Math.min(1,done/o.duration));
      return {edge:aStart.edge,u:aStart.origin===aStart.lo?ratio:1-ratio,origin:aStart.origin,dest:aStart.dest,lo:aStart.lo,hi:aStart.hi};
    }
    return partyPosition(s,parties[idx]);
  };
  const a1=posAfter(0,a0,o1),b1=posAfter(1,b0,o2);
  if(!a1||!b1||a1.edge!==a0.edge||b1.edge!==b0.edge)return null;
  const d0=a0.u-b0.u,d1=a1.u-b1.u;
  // Require strict crossing or exact rendezvous inside the moved segment (ignore stationary start).
  const crossed=(d0<0&&d1>=0)||(d0>0&&d1<=0)||(d0===0&&d1===0&&a1.u!==a0.u);
  if(!crossed)return null;
  const tok1=preTokens?preTokens[0]:crossingToken(p1,local(s,p1),tStart);
  const tok2=preTokens?preTokens[1]:crossingToken(p2,local(s,p2),tStart);
  const meetingId=a0.edge+':'+tok1+':'+tok2;
  if(s.dispatch.linkups?.includes(meetingId))return null;
  if(parties.some(p=>p.pending.some(e=>e.kind==='linkup'&&e.meetingId===meetingId)))return null;
  return {meetingId,edge:a0.edge,at:s.worldTime,parties:[p1.id,p2.id]};
}
function announce(s,p,kind,at,extra=null) {
  const d=s.dispatch;
  const event={id:++d.serial, party:d.parties.indexOf(p)+1, partyId:p.id, kind, at, tripId:tripId(p,local(s,p).activeQuest)};
  if(extra)Object.assign(event,extra);
  p.pending.push(event);
  return event;
}

function boundary(order) {
  return (order.stops[0]?.after ?? order.duration)-order.done;
}

// Ordinary deliveries stop aging at the destination, even if another battle
// delays handoff. A road decision alone never freezes the deadline.
function ageDelivery(team,p,start,end) {
  if (!team.activeQuest) return;
  const arrived=p.pending.find(e=>e.kind==='delivery');
  const hours=Math.max(0,(arrived?.at ?? end)-start);
  team.activeQuest.elapsedHours=(team.activeQuest.elapsedHours||0)+hours;
}

// A committed battle cannot be split. Keep each other party at its own
// first decision, even though the common clock passes that point.
function elapse(s,hours,onMove) {
  if (!integer(hours) || !integer(s.worldTime+hours)) throw Error('経過時間が不正です');
  const start=s.worldTime;
  const end=s.worldTime+hours;
  const parties=s.dispatch?.parties??[];
  const startPositions=parties.map(p=>!p.order||blocked(p)?null:partyPosition(s,p));
  const preOrders=parties.map(p=>!p.order||blocked(p)?null:{kind:p.order.kind,to:p.order.to,duration:p.order.duration,done:p.order.done});
  const preTokens=parties.map(p=>crossingToken(p,local(s,p),start));
  const preSteps=parties.map(()=>0);
  for (const [idx,p] of parties.entries()) {
    const team=local(s,p);
    const order=p.order;
    if (!order || blocked(p)) continue;
    const step=Math.min(hours,boundary(order)), at=s.worldTime+step;
    // Resolve movement hazards before creating a road, delivery or linkup.
    // A stopped party keeps its origin; the other still takes its own step.
    if(order.kind==='move'&&step&&onMove?.(p,step)){
      startPositions[idx]=null;
      continue;
    }
    preSteps[idx]=step;
    order.done+=step;
    while (order.stops[0]?.after===order.done) {
      announce(s,p,order.stops.shift().kind,at);
    }
    if (order.done===order.duration) {
      p.order=null;
      if (order.kind==='move') {
        team.location=order.to;
        announce(s,p,'arrival',at);
        if (team.activeQuest?.to===order.to) announce(s,p,'delivery',at);
      } else announce(s,p,'rest',at);
    }
  }
  for (const p of parties.slice(1)) ageDelivery(p,p,s.worldTime,end);
  s.worldTime=end;
  const crossing=s.dispatch?detectRoadCrossing(s,startPositions,start,preOrders,preTokens,preSteps):null;
  if(crossing){
    announce(s,s.dispatch.parties[0],'linkup',s.worldTime,{meetingId:crossing.meetingId,edge:crossing.edge});
  }
}

function validate(s,demand,town,validateQuest) {
  const d=s.dispatch;
  if (d===undefined) return; // pre-Gate-1 saves
  demand(d?.version===1 && integer(d.serial) && Array.isArray(d.parties) &&
    d.parties.length>=1 && d.parties.length<=2 && !!party(s,d.focus),'隊一覧');
  if (d.linkups!==undefined) {
    demand(Array.isArray(d.linkups) && d.linkups.length<=200 && new Set(d.linkups).size===d.linkups.length &&
      d.linkups.every(x=>typeof x==='string' && x.length>0 && x.length<=160),'連結記録');
  }
  const people=new Set(), quests=new Set(), ids=new Set();
  for (const [index,p] of d.parties.entries()) {
    const team=local(s,p);
    demand(p.id==='party-'+(index+1) && Array.isArray(team.selected) && (team.selected.length>0 || p.id===d.rescue?.lost) &&
      team.selected.length<=12 && town(team.location),'隊ID・位置');
    for (const id of team.selected) {
      demand(Object.hasOwn(s.characters,id) && !people.has(id),'隊員の重複');
      people.add(id);
    }
    if (team.activeQuest) {
      demand(!quests.has(team.activeQuest.id),'依頼の重複');
      quests.add(team.activeQuest.id);
      if (index) {
        const q=team.activeQuest;
        demand(q.token===p.id+':'+team.revision && team.selected.includes(q.cargoOwnerId) &&
          !q.eventId && q.weight>0 && integer(q.elapsedHours),'別隊の依頼');
        validateQuest({...s,phase:'town',activeQuest:q,sequence:q.token,selected:p.selected});
      }
    }
    if(p.emptyTrips!==undefined)demand(integer(p.emptyTrips),'回送回数');
    if (index) demand(integer(p.revision) && Object.hasOwn(p,'activeQuest'),'別隊の進行');
    const order=p.order;
    demand(index || (!order || s.phase==='town'),'通常旅程と指示の重複');
    demand(order?.legacyBalance===undefined||order.legacyBalance===true&&order.kind==='move'&&s.balanceRevision===1,'旧移動の条件');
    demand(order===null || validOrder(order,town),'進行指示');
    demand(Array.isArray(p.pending),'保留一覧');
    for (const e of p.pending) {
      demand(integer(e.id) && e.id>0 && e.id<=d.serial && !ids.has(e.id) &&
        e.partyId===p.id && e.party===index+1 && integer(e.at) && e.at<=s.worldTime &&
        kinds.includes(e.kind),'保留案件');
      if(e.tripId!=null)demand(e.tripId===tripId(p,team.activeQuest),'通知の便ID');
      if (e.kind==='delivery') demand(team.activeQuest?.to===team.location,'精算対象');
      if (e.kind==='linkup') demand(typeof e.meetingId==='string' && e.meetingId.length>0 && typeof e.edge==='string','連結対象');
      ids.add(e.id);
    }
    demand(p.pending.filter(e=>e.kind==='delivery').length<=1,'精算案件の重複');
    const r=p.settlement;
    demand(r===null || (typeof r.quest==='string' && (integer(r.token)||typeof r.token==='string') &&
      integer(r.at) && r.at<=s.worldTime && integer(r.gold) && integer(r.xp) && integer(r.rp) &&
      (r.arrivedAt===undefined || (integer(r.arrivedAt) && r.arrivedAt<=r.at)) &&
      ['success','late','failed'].includes(r.outcome) && r.token!==team.activeQuest?.token),'精算記録');
  }
}

function validOrder(o,town) {
  return o && (o.kind==='move' ? town(o.to) : o.kind==='rest' && o.to===null) &&
    integer(o.duration) && integer(o.done) && o.done<o.duration &&
    (o.linkupQualityGuard===undefined || typeof o.linkupQualityGuard==='boolean') &&
    Array.isArray(o.stops) && o.stops.length<=2000 && o.stops.every((stop,i) =>
      stop && ['road','battle'].includes(stop.kind) && integer(stop.after) && stop.after>o.done &&
      stop.after<=o.duration && (!i || stop.after>=o.stops[i-1].after));
}

// Internal operations only. There is no dispatch command in the Godot bridge.
function controls({town,loads,tick,canMove,settle,moveLimit=()=>Infinity}) {
  function estimate(s,id,{kind,to=null,duration,stops=[]}) {
    const p=party(s,id);
    const order={kind,to,duration,done:0,stops:structuredClone(stops)};
    if (!p || p.order || blocked(p) || !validOrder(order,town) || !integer(s.worldTime+duration)) return null;
    const team=local(s,p);
    if (p.id===first && s.phase!=='town') return null;
    if (kind==='move' && (team.location===to || !canMove(s,team,to))) return null;
    return {order,arrival:s.worldTime+duration};
  }
  function register(s,id,spec) {
    const quote=estimate(s,id,spec);
    if (!quote) return false;
    party(s,id).order=quote.order;
    return true;
  }
  function cancel(s,id) {
    const p=party(s,id);
    if (!p?.order || p.order.done) return false;
    p.order=null;
    return true;
  }
  function focus(s,id) {
    if (!party(s,id)) return false;
    s.dispatch.focus=id;
    return true;
  }
  function view(s) {
    const d=s.dispatch;
    return structuredClone({now:s.worldTime,focus:d.focus,pending:pending(s),
      parties:d.parties.map(p=>{
        const t=local(s,p);
        return {id:p.id,selected:t.selected,location:t.location,loads:loads(s,t),
          phase:blocked(p)?'decision':p.order?.kind ?? t.phase ?? 'town',
          destination:p.order?.to ?? t.journey?.destination ?? null,
          quest:t.activeQuest,settlement:p.settlement,order:p.order,
          remaining:p.order ? p.order.duration-p.order.done : 0,
          waiting:p.pending.filter(e=>required(e.kind))};
      })});
  }
  function spend(s,hours) {
    if (!integer(hours) || !integer(s.worldTime+hours)) return false;
    const start=s.worldTime;
    tick(s,hours);
    s.hours+=hours;
    ageDelivery(s,s.dispatch.parties[0],start,s.worldTime);
    return true;
  }
  function advance(s,limit=Infinity) {
    if (!['town','road','camp'].includes(s.phase) || nextDecision(s)) return false;
    const orders=s.dispatch.parties.filter(p=>p.order);
    if (!orders.length) return false;
    const cross=crossingTime(s);
    const step=Math.min(limit,moveLimit(s),...orders.map(p=>boundary(p.order)),...(cross?[cross.step]:[]));
    return spend(s,step);
  }
  // Only the oldest mandatory decision can be committed. Acknowledging an
  // optional notice cannot start movement or remove a mandatory sibling.
  function resolve(s,id,eventId,hours=0) {
    const p=party(s,id), e=p?.pending.find(row=>row.id===eventId);
    if (!e || s.phase==='battle') return false;
    if (required(e.kind) && nextDecision(s)!==e) return false;
    if (e.kind==='battle') {
      if (!hours || !spend(s,hours)) return false;
    } else if (hours!==0) return false;
    const quest=local(s,p).activeQuest;
    if (e.kind==='delivery' && !settle(s,p)) return false;
    p.pending.splice(p.pending.indexOf(e),1);
    if(e.kind==='delivery')clearTrip(p,quest,e.at);
    return true;
  }
  return {estimate,register,cancel,focus,view,advance,resolve,spend};
}

module.exports={TICK_ORDER,runTickOrder,restoreNotices,clearTrip,edgeKey,crossingTime,detectRoadCrossing,first,initial,entry,members,blocked,wouldSkip,nextDecision,elapse,validate,controls};
