'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js');
const D=C.dispatch;
const [A,B]=['party-1','party-2'];
const reload=s=>C.deserialize(C.serialize(s));
const move=(to,duration,...stops)=>({kind:'move',to,duration,stops});
const stop=(after,kind='road')=>({after,kind});
const rest=duration=>({kind:'rest',duration});
const events=s=>D.view(s).pending;
const brief=s=>events(s).map(e=>[e.at,e.partyId,e.kind]);
const acceptAll=s=>events(s).forEach(e=>assert(D.resolve(s,e.partyId,e.id)));
function pair(){
  const s=C.create();
  assert(C.select(s,['character_yuno','character_teo']));
  assert(D.splitParty(s,['character_teo']));
  return s;
}
function test(name,fn){fn();console.log('PASS',name);}

test('legacy save, including active cargo, is read as one party without rewriting input',()=>{
  const s=C.create();
  assert(C.accept(s,'astaris-east-0-0','character_yuno'));
  const old=JSON.parse(C.serialize(s));
  delete old.state.dispatch;
  delete old.state.rollback.dispatch;
  const original=structuredClone(old);
  const loaded=C.deserialize(old);
  assert.deepEqual(old,original);
  const [first]=D.view(loaded).parties;
  assert.equal(loaded.dispatch.parties.length,1);
  assert.deepEqual(first.selected,s.selected);
  assert.equal(first.quest.cargoOwnerId,'character_yuno');
  assert.equal(first.location,'astaris');
  assert.deepEqual(reload(loaded),loaded);
});

test('stable identity, exclusive membership, no cost for reading, focus, estimate, registration or cancellation',()=>{
  const s=pair(), before=C.serialize(s);
  const view=D.view(s);
  view.parties[0].selected.length=0;
  assert(!D.splitParty(s,['character_yuno']));
  assert(!C.select(s,['character_teo']));
  assert(!D.focus(s,'foreign'));
  assert(D.estimate(s,B,move('west',3)));
  assert.equal(C.serialize(s),before);
  assert(D.focus(s,B));
  assert(D.register(s,A,rest(2)));
  assert(!D.register(s,A,rest(3)));
  assert(D.cancel(s,A));
  assert.equal(s.worldTime,0);
  assert.equal(reload(s).dispatch.focus,B);
  assert(!D.advance(s));
});

test('08:00 rest and move, 09:00 decision, resume remaining hours and keep optional notices',()=>{
  let s=pair();
  C.tickWorld(s,8);
  assert(D.register(s,A,rest(2)));
  assert(D.register(s,B,move('west',3,stop(1))));
  assert(D.advance(s));
  assert.deepEqual(D.view(s).parties.map(p=>p.remaining),[1,2]);
  assert(!D.cancel(s,B));
  assert(!D.advance(s));
  s=reload(s);
  assert.deepEqual(brief(s),[[9,B,'road']]);
  assert(D.resolve(s,B,events(s)[0].id));
  assert(D.advance(s));assert.equal(s.worldTime,10);
  assert(D.advance(s));assert.equal(s.worldTime,11);
  assert.deepEqual(brief(s),[[10,A,'rest'],[11,B,'arrival']]);
});

test('same-hour decisions have stable party order independent of focus and registration order',()=>{
  let s=pair();
  assert(D.focus(s,B));
  assert(D.register(s,B,move('west',4,stop(1),stop(1))));
  assert(D.register(s,A,move('east',3,stop(1))));
  assert(D.advance(s));
  s=reload(s);
  assert.deepEqual(brief(s),[[1,A,'road'],[1,B,'road'],[1,B,'road']]);
  const [a,b,c]=events(s);
  assert(!D.resolve(s,B,b.id));
  assert(D.resolve(s,A,a.id));assert(!D.advance(s));
  assert(!D.resolve(s,B,c.id));assert(D.resolve(s,B,b.id));assert(!D.advance(s));
  assert(D.resolve(s,B,c.id));assert(!D.resolve(s,B,c.id));
  assert(D.advance(s));assert.equal(s.worldTime,3);
});

for(const after of [2,4,5]){
  test('committed battle t=1..4, other party decision t='+after,()=>{
    let s=pair();
    assert(D.register(s,A,move('east',6,stop(1,'battle'))));
    assert(D.register(s,B,move('west',7,stop(after),stop(after+1))));
    assert(D.advance(s));
    const e=events(s)[0];
    s=reload(s);
    assert(!D.resolve(s,A,e.id,0));
    assert(D.resolve(s,A,e.id,3));
    assert.equal(s.worldTime,4);
    assert.equal(s.hours,4);
    assert.equal(D.view(s).parties[0].remaining,5);
    assert.equal(D.view(s).parties[1].remaining,7-Math.min(after,4));
    const saved=C.serialize(s);
    assert(!D.resolve(s,A,e.id,3));
    s=reload(s);
    assert(!D.resolve(s,A,e.id,3));
    assert.equal(C.serialize(s),saved);
    if(after===5)assert(D.advance(s));
    assert.deepEqual(brief(s),[[after,B,'road']]);
    assert(!D.advance(s));
    const now=s.worldTime;
    acceptAll(s);
    assert(D.advance(s));
    assert.deepEqual(brief(s),[[now+1,B,'road']]);
    assert.equal(D.view(s).parties[1].remaining,6-after);
  });
}

test('simultaneous arrivals, two independent deliveries and no duplicate payments or cargo',()=>{
  let s=pair();
  const before=D.view(s).parties.map(p=>Object.values(p.loads)[0].total);
  assert(C.accept(s,'astaris-east-0-0','character_yuno'));
  assert(!D.assignDelivery(s,B,'astaris-east-0-0','character_teo'));
  assert(!D.assignDelivery(s,B,'astaris-west-0-1','character_yuno'));
  assert(D.assignDelivery(s,B,'astaris-west-0-1','character_teo'));
  const loaded=D.view(reload(s)).parties;
  assert.deepEqual(loaded.map((p,i)=>Object.values(p.loads)[0].total-before[i]),[3,5]);
  assert(D.register(s,B,move('west',4)));
  assert(D.register(s,A,move('east',4)));
  assert(D.advance(s));
  s=reload(s);
  assert.deepEqual(brief(s),[[4,A,'arrival'],[4,A,'delivery'],[4,B,'arrival'],[4,B,'delivery']]);
  const [,a,,b]=events(s), gold=s.gold, xp=s.characters.character_teo.xp;
  assert(!C.completeQuest(s));
  assert(D.resolve(s,A,a.id));
  assert.equal(s.gold,gold+180);
  assert(!D.resolve(s,A,a.id));
  s=reload(s);
  assert(!D.resolve(s,A,a.id));
  assert(D.resolve(s,B,b.id));
  assert.equal(s.characters.character_teo.xp,xp+150);
  assert.equal(s.completed,2);
  assert.equal(s.worldTime,4);
  s=reload(s);
  const saved=C.serialize(s);
  assert(!D.resolve(s,B,b.id));
  assert(!C.completeQuest(s));
  assert.equal(C.serialize(s),saved);
  assert.deepEqual(D.view(s).parties.map(p=>p.settlement.quest),['astaris-east-0-0','astaris-west-0-1']);
  assert.deepEqual(D.view(s).parties.map(p=>Object.values(p.loads)[0].total),before);
});

test('reject duplicate members, forged pending identity, invalid remaining time and corrupt decision dates',()=>{
  const s=pair();
  assert(D.register(s,B,move('west',4,stop(1))));
  assert(D.advance(s));
  for(const mutate of [
    p=>p.selected=['character_yuno'],p=>p.pending.push(p.pending[0]),
    p=>p.pending[0].partyId=A,p=>p.pending[0].at=8,p=>p.order.done=4,
    p=>p.order.stops=[stop(0)],p=>p.order.to='missing'
  ]){
    const broken=JSON.parse(C.serialize(s));
    mutate(broken.state.dispatch.parties[1]);
    assert.throws(()=>C.deserialize(broken));
  }
});

test('live campaign battle retains authority, then queues other decision at finish and pays once',()=>{
  let s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.select(s,['character_yuno','character_teo']));
  assert(D.splitParty(s,['character_teo']));
  assert(C.tutorialAction(s,'intro_done'));
  assert(C.accept(s,'astaris-east-0-0','character_yuno'));
  assert(C.depart(s,'east'));assert(C.travel(s,'safe',()=>0));
  assert(C.begin(s));
  assert(D.register(s,B,move('west',3,stop(1))));
  assert(D.focus(s,B));assert.equal(s.phase,'battle');
  assert(!D.advance(s));
  for(const n of [24,26,28,29])assert(C.act(s,'action_move',n));
  const start=s.worldTime,gold=s.gold;
  s=reload(s);
  assert(C.finishBattle(s));
  assert.equal(s.phase,'camp');
  assert.equal(s.worldTime,start+1);assert(s.gold>gold);
  assert.deepEqual(brief(s),[[start+1,B,'road']]);
  const saved=C.serialize(s);
  assert(!C.finishBattle(s));
  s=reload(s);
  assert(!C.finishBattle(s));assert(!C.rest(s));
  assert(!C.focusCare(s,"character_yuno"));assert(!C.onward(s));assert(!C.tickWorld(s,2));
  assert.equal(C.serialize(s),saved);
  acceptAll(s);
  assert(C.rest(s));
  assert.deepEqual(brief(s),[[start+3,B,'arrival']]);
});

test('a second settlement remains paid after the first party retreats',()=>{
  let s=pair();
  assert(C.accept(s,'astaris-west-0-1','character_yuno'));
  assert(D.assignDelivery(s,B,'astaris-east-0-0','character_teo'));
  assert(C.depart(s,'west'));
  assert(D.register(s,B,move('east',1)));
  const before=C.serialize(s);
  assert(!C.travel(s,'safe',()=>0));
  assert.equal(C.serialize(s),before);
  assert(D.advance(s));
  const delivery=events(s).find(e=>e.kind==='delivery');
  assert(!C.tickWorld(s,2));
  assert.equal(s.worldTime,1);
  acceptAll(s);
  const gold=s.gold;
  assert.equal(s.completed,1);
  assert(C.travel(s,'safe',()=>0));
  assert(C.retreat(s));
  s=reload(s);
  assert.equal(s.gold,gold);
  assert.equal(s.completed,1);
  assert.equal(s.boardRound,1);
  assert.equal(s.dispatch.parties[1].location,'east');
  assert.equal(s.dispatch.parties[1].settlement.gold,180);
  assert(!D.resolve(s,B,delivery.id));
});

test('deadline ages while paused, travel does not; settlement uses actual elapsed time',()=>{
  let s=pair();
  assert(D.assignDelivery(s,B,'astaris-east-0-0','character_teo'));
  assert(D.register(s,A,move('west',3,stop(1,'battle'))));
  assert(D.register(s,B,move('east',4,stop(2))));
  assert(D.advance(s));
  assert(D.resolve(s,A,events(s)[0].id,5));
  s=reload(s);
  assert.equal(s.worldTime,6);
  assert.equal(D.view(s).parties[1].remaining,2);
  assert.equal(s.dispatch.parties[1].activeQuest.elapsedHours,6);
  acceptAll(s);
  assert(D.advance(s));
  assert.equal(s.worldTime,8);
  assert.deepEqual(brief(s),[[8,A,'arrival'],[8,B,'arrival'],[8,B,'delivery']]);
  acceptAll(s);
  assert.equal(s.dispatch.parties[1].settlement.gold,117);
});

test('both same-hour notices survive battle completion, suspension and acknowledgements',()=>{
  let s=pair();
  assert(D.register(s,A,move('east',3,stop(1,'battle'))));
  assert(D.register(s,B,move('west',4,stop(2),stop(2,'battle'))));
  assert(D.advance(s));
  const combat=events(s)[0];
  assert(D.resolve(s,A,combat.id,4));
  s=reload(s);
  assert.deepEqual(brief(s),[[2,B,'road'],[2,B,'battle']]);
  const [road,battle]=events(s);
  assert(D.resolve(s,B,road.id));assert(!D.advance(s));
  assert(D.resolve(s,B,battle.id,2));
  assert.equal(s.worldTime,7);
  assert.deepEqual(brief(s),[[7,A,'arrival']]);
  assert.equal(D.view(s).parties[1].remaining,2);
  assert(D.advance(s));assert.equal(s.worldTime,9);
});

for(const [carrier,arrival] of [[B,5],[B,6],[B,7],[A,6]]){
  test(carrier+' delivery at '+arrival+' uses arrival against deadline 6, paid once at 8',()=>{
    let s=pair();
    const fighter=carrier===A?B:A;
    assert(carrier===A ? C.accept(s,'astaris-east-0-0','character_yuno') :
      D.assignDelivery(s,B,'astaris-east-0-0','character_teo'));
    assert(D.register(s,fighter,move('west',4,stop(1,'battle'))));
    assert(D.register(s,carrier,move('east',arrival)));
    assert(D.advance(s));
    assert.equal(s.worldTime,1);
    assert(D.resolve(s,fighter,events(s)[0].id,7));
    const pending=brief(s);
    assert.deepEqual(pending,[[arrival,carrier,'arrival'],[arrival,carrier,'delivery']]);
    s=reload(s);
    assert.deepEqual(brief(s),pending);
    const team=()=>D.view(s).parties.find(p=>p.id===carrier);
    assert.equal(team().quest.deadline,6);
    assert.equal(team().quest.elapsedHours,arrival);
    const [notice,delivery]=events(s), gold=s.gold;
    assert(D.resolve(s,carrier,notice.id));
    s=reload(s);
    assert(D.resolve(s,carrier,delivery.id));
    const receipt=team().settlement;
    assert.equal(receipt.arrivedAt,arrival);
    assert.equal(receipt.at,8);
    assert.equal(receipt.outcome,arrival>6?'late':'success');
    assert.equal(receipt.gold,arrival>6?117:180);
    assert.equal(receipt.rp,arrival>6?60:100);
    assert.equal(s.gold,gold+receipt.gold);
    assert.equal(s.completed,1);
    assert.equal(s.worldTime,8);
    const paid=C.serialize(s);
    assert(!D.resolve(s,carrier,delivery.id));
    s=reload(s);
    assert.deepEqual(team().settlement,receipt);
    assert(!D.resolve(s,carrier,delivery.id));
    assert.equal(C.serialize(s),paid);
  });
}

test('optional notifications cannot be progress stops in orders or saves',()=>{
  const s=pair();
  for(const kind of ['arrival','rest']){
    const spec=move('east',4,stop(2,kind));
    assert.equal(D.estimate(s,B,spec),null);
    assert(!D.register(s,B,spec));
    const data=JSON.parse(C.serialize(s));
    data.state.dispatch.parties[1].order={...spec,done:0};
    assert.throws(()=>C.deserialize(data),/進行指示/);
  }
});
