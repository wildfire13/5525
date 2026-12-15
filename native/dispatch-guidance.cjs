'use strict';
// Absolute hours since campaign start. Do not wrap either side at midnight.
function compare(now,quest,remaining,extra,trip){
  if(!quest)return null;
  const deadline=now+quest.deadline-(quest.elapsedHours||0);
  const plan=at=>({at,late:Math.max(0,at-deadline),margin:deadline-at});
  // Keep the original counterfactual after choosing rescue. For old in-flight
  // saves the initial departure time is unknown; never present a moving baseline.
  const directAt=trip?trip.directAt:now+remaining;
  return {deadline,direct:directAt==null?null:plan(directAt),via:plan(now+remaining+extra)};
}
function interruption(r,back){
  const j=r.trip,people=r.people.filter(x=>x.status==='carried');
  if(j?.stage!=='back'||!people.length)return null;
  const grace=people.filter(x=>x.until!==null).map(x=>x.remaining);
  return {hours:back-j.left,count:people.length,grace:grace.length?Math.min(...grace):null};
}
function stages(r,p,t,gold,price){
  const patients=r.people.filter(x=>x.status==='home').length;
  const lodge={patients,available:!r.trip&&patients>0&&gold>=price};
  const reasons=[];
  if(r.trip)reasons.push('救助行程を終える');
  if(r.people.some(x=>x.status==='waiting'))reasons.push('現地の救助を終える');
  if(patients)reasons.push('宿で復帰');
  if(t.activeQuest)reasons.push('自便を精算');
  if(p.order)reasons.push('指示を完了');
  if(t.location!=='astaris')reasons.push('アスタリスに帰還');
  if(p.pending.length)reasons.push('通知を確認');
  return {lodge,reform:!reasons.length,reformReasons:reasons};
}
// Only the inbox is projected. Keep both IDs in the save for old readers.
function inbox(events){
  const deliveries=new Map();
  const key=e=>JSON.stringify([e.partyId,e.tripId,e.at]);
  for(const e of events)if(e.kind==='delivery'&&e.tripId)deliveries.set(key(e),e);
  const paired=new Set();
  for(const e of events)if(e.kind==='arrival'&&deliveries.has(key(e)))paired.add(key(e));
  return events.filter(e=>e.kind!=='arrival'||!paired.has(key(e)))
    .map(e=>e.kind==='delivery'&&paired.has(key(e))?{...e,includesArrival:true}:e);
}
function annotate(v){
  v.inbox=inbox(v.pending);
  const next=v.pending.find(e=>e.id===v.next);
  const trip=v.rescue?.trip;
  v.priority=next?{partyId:next.partyId,eventId:next.id,kind:next.kind,at:next.at,
    simultaneous:v.pending.filter(e=>e.at===next.at&&['road','battle','delivery'].includes(e.kind)).length>1}:null;
  for(const row of v.parties){
    row.arrivalAt=row.order?.kind==='move'?v.now+row.remaining+(trip&&row.id===v.rescue.helper?v.rescue.detour:0):null;
    row.reposition=!!row.order&&row.order.kind==='move'&&!row.quest;
  }
}
module.exports={compare,interruption,stages,annotate,inbox};
