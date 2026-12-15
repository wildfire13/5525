'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js'),D=C.desk;
const A='party-1',B='party-2',a='character_yuno',b='character_teo';
const test=(name,fn)=>{fn();console.log('PASS',name);};
const save=s=>C.serialize(s);
const reload=s=>C.deserialize(save(s));
function view(s){
  const before=save(s),v=D.view(s);assert.equal(save(s),before);
  return v;
}
const run=(s,cmd,...args)=>assert(D.run(s,cmd,view(s).key,...args),cmd);
function pair(){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.tutorialAction(s,'intro_done'));
  run(s,'split',b);return s;
}
function jobs(){
  const s=pair();
  run(s,'accept','astaris-east-0-0');run(s,'move','east');
  run(s,'focus',B);run(s,'accept','astaris-west-0-1');run(s,'move','west');
  run(s,'advance');return reload(s);
}
function respond(s,choice){
  const e=view(s).priority;
  run(s,'respond',e.partyId,e.eventId,choice);
}
test('stable priority and ETA, no auto focus, wrong party cannot unblock',()=>{
  const s=jobs(),v=view(s);
  assert.equal(v.focus,B);assert.equal(v.priority.partyId,A);
  assert(v.priority.simultaneous);assert.equal(v.now,5);
  assert.deepEqual(v.parties.map(p=>[p.remaining,p.arrivalAt]),[[5,10],[5,10]]);
  assert.notEqual(v.pending[0].tripId,v.pending[1].tripId);
  const copy=save(s);
  assert(!D.run(s,'respond',v.key,B,v.pending[1].id,'short'));
  assert(!D.run(s,'advance',v.key));assert.equal(save(s),copy);
  respond(s,'safe');assert.equal(view(s).priority.partyId,B);
  assert.equal(view(s).parties[0].arrivalAt,14);assert.equal(view(s).focus,B);
  respond(s,'short');assert.equal(view(s).priority,null);
  run(s,'advance');assert.equal(s.worldTime,10);
  assert.equal(view(s).parties[0].remaining,4);
});
test('legacy pending arrivals and already paid receipts; reject mismatched trip',()=>{
  const s=jobs();respond(s,'short');respond(s,'short');run(s,'advance');
  const data=JSON.parse(save(s)),parties=data.state.dispatch.parties;
  parties[0].pending[0].tripId=parties[1].pending[0].tripId;
  assert.throws(()=>C.deserialize(JSON.stringify(data)));
  for(const p of parties)for(const e of p.pending)delete e.tripId;
  const old=C.deserialize(JSON.stringify(data)),notice=view(old).pending[0];
  assert(notice.tripId);respond(old);
  assert.deepEqual(view(reload(old)).pending.map(e=>e.partyId),[B,B]);
  old.dispatch.parties[0].pending.push(parties[0].pending[0]);
  assert.deepEqual(view(reload(old)).pending.map(e=>e.partyId),[B,B]);
});
test('rest before contract retained; contract notices retired once',()=>{
  const s=pair();run(s,'rest');run(s,'advance');
  run(s,'accept','astaris-east-0-0');run(s,'rest');run(s,'advance');
  run(s,'move','east');run(s,'advance');respond(s,'short');run(s,'advance');
  const notices=view(s).pending;
  assert.equal(notices[0].tripId,null);assert.equal(notices[1].tripId,notices[3].tripId);
  respond(s);assert.deepEqual(view(reload(s)).pending,[notices[0],{...notices[1],tripId:null}]);
  assert.equal(s.completed,1);
});
function rendezvous(change){
  let s=jobs();
  // Fixed policy: tolerate the existing late penalty and take the safe road,
  // unless it will delay a planned rendezvous with the westbound team.
  const [own,other]=view(s).parties;
  const divert=change&&own.arrivalAt+own.detour>other.arrivalAt;
  respond(s,divert?'short':'safe');respond(s,'short');
  while(s.completed<2){
    run(s,'advance');
    while(view(s).priority)respond(s);
  }
  assert.equal(view(s).pending.length,0);assert.equal(view(s).focus,B);
  run(s,'move','astaris');run(s,'focus',A);run(s,'move','astaris');
  assert(view(s).parties.every(p=>p.reposition));
  run(s,'advance');respond(s,'short');respond(s,'short');run(s,'advance');
  s=reload(s);assert(view(s).together);
  const events=view(s).pending;
  const confirmations=events.filter(e=>e.partyId!==view(s).focus&&e.kind==='arrival');
  for(const e of events)run(s,'respond',e.partyId,e.id);
  const q=D.handoff(s,a,b,'bandage');
  assert.equal(q.sourceLeft,0);assert.equal(q.targetCount,1);
  const give=x=>D.run(x,'handoff',q.key,a,b,'bandage');
  const now=s.worldTime;assert(give(s));
  const fixed=save(s);assert(!give(s));assert.equal(save(s),fixed);
  s=reload(s);assert(!give(s));assert.equal(s.worldTime,now);
  const [left,right]=view(s).parties;
  assert.equal(left.loads[a].total,q.sourceAfter.total);
  assert.equal(right.loads[b].total,q.after.total);
  assert.equal(s.characters[b].inventory.bandage,1);
  assert(!s.characters[a].inventory.bandage);
  assert.equal(s.completed,2);
  return {now,changed:Number(divert),confirmations:confirmations.length};
}
test('two deliveries, empty return, face-to-face handoff; scripted interruption counts',()=>{
  assert.deepEqual(rendezvous(false),{now:24,changed:0,confirmations:1});
  assert.deepEqual(rendezvous(true),{now:20,changed:1,confirmations:1});
});
test('inbox after reading, restarting and re-clicking simultaneous deliveries',()=>{
  let s=jobs();respond(s,'short');respond(s,'short');run(s,'advance');
  const initial=view(s);
  assert.deepEqual(initial.inbox.map(e=>e.kind),['delivery','delivery']);
  const read=initial.pending.find(e=>e.kind==='arrival'&&e.partyId===A);
  run(s,'respond',A,read.id);s=reload(s);
  const v=view(s);
  assert.deepEqual(v.inbox.map(e=>!!e.includesArrival),[false,true]);
  assert.equal(v.inbox[0].at,10);assert.equal(v.parties[0].quality,'品質S（無傷）');
  const e=v.inbox[0];respond(s);
  const after=save(s);assert(!D.run(s,'respond',v.key,A,e.id));assert.equal(save(s),after);
  s=reload(s);assert.equal(view(s).inbox.length,1);
  assert.equal(view(s).inbox[0].partyId,B);assert.equal(s.completed,1);
  assert.equal(view(s).parties[0].settlement.outcome,'late');
  assert(!D.run(s,'respond',view(s).key,A,e.id));respond(s);
  s=reload(s);assert.equal(view(s).inbox.length,0);assert.equal(s.completed,2);
  assert.equal(s.partyRP,160);
});
