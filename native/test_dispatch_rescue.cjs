'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js'),D=C.desk;
const A='party-1',B='party-2',a='character_yuno',b='character_teo';
const fresh=()=>{
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.tutorialAction(s,'intro_done'));
  return s;
};
const test=(name,fn)=>{fn();console.log('PASS',name);};
const run=(s,cmd,...args)=>assert(D.run(s,cmd,D.view(s).key,...args),cmd);
const reload=s=>C.deserialize(C.serialize(s));
function battle(hero=false,swap=false,west=true,light=false){
  let s=fresh();
  if(light){
    // Level-2 fixture, then normal allocation, deposits and one handoff.
    Object.assign(s.characters[a],{xp:100,level:2,statPoints:2,skillPoints:1});
    assert(C.allocate(s,a,'str',2));
    for(const slot of ['upperBody','lowerBody','feet','accessory1']){
      const item=C.equipment(s.characters[a])[slot];
      assert(C.inventoryAction(s,a,item,'depositEquipped',null,1,slot,C.inventoryToken(s)));
    }
  }
  run(s,'split',b);
  if(light){
    const q=D.handoff(s,a,b,'bandage');
    assert(D.run(s,'handoff',q.key,a,b,'bandage'));
  }
  if(swap){s.selected=[b];s.battleSelected=[b];s.dispatch.parties[1].selected=[a];}
  if(west)run(s,'accept','astaris-west-0-1');
  run(s,'focus',B);
  run(s,'accept','astaris-east-0-0');
  if(hero!==swap)run(s,'focus',A);
  const id=s.dispatch.focus;
  run(s,'move',id===B?'east':'west');
  run(s,'advance');
  run(s,'respond',id,1,'fight');
  s=reload(s);
  C.view(D.field(s));
  assert(C.begin(D.field(s)));
  for(let i=0;i<60&&!D.field(s).battle.result;i++)assert(C.act(D.field(s),'action_defend',null));
  assert.equal(D.field(s).battle.resultKind,'defeat');
  return reload(s);
}
function finish(s){
  assert(D.finish(s));s=reload(s);
  assert(!D.finish(s));
  return s;
}
const defeated=finish(battle());
// Old slots stored only the rescue-party deadline for a downed porter.
const loss=()=>{
  const s=reload(defeated);
  delete s.characters[b].rescueExclusive;delete s.characters[b].rescueUntil;
  s.dispatch.rescue.people[0].until=18;
  return reload(s);
};
const rescue=s=>s.dispatch.rescue;
const patient=s=>rescue(s).people[0];
const until=(s,h)=>{while(s.worldTime<h)run(s,'wait');};
function arrive(s,h){
  until(s,h-D.view(s).rescue.out);
  run(s,'rescue');run(s,'advance');assert.equal(s.worldTime,h);
}
function home(s){
  run(s,'return');
  while(rescue(s).trip)run(s,'advance');
}
test('natural guard defeat closes only east, one combat hour, no pay or cargo after restart',()=>{
  const s=reload(defeated),p=s.dispatch.parties[1];
  assert.equal(s.worldTime,6);assert.equal(s.gold,178);
  assert.equal(s.activeQuest.to,'west');assert.equal(p.activeQuest,null);
  assert.equal(p.settlement.gold,0);assert.equal(p.settlement.outcome,'failed');
  assert.equal(s.characters[a].inventory[s.activeQuest.cargoItemId],1);
  assert(!Object.keys(s.characters[b].inventory).some(id=>id.startsWith('quest-cargo:')));
  assert.equal(patient(s).until,30);
});
for(const h of [17,18,19])test('arrival at '+h+' vs deadline 18',()=>{
  let s=loss();arrive(s,h);s=reload(s);
  if(h>18){
    assert.equal(patient(s).status,'lost');assert.deepEqual(s.characters[b].inventory,{});
    assert(!D.run(s,'pickup',D.view(s).key,b,a));return;
  }
  const before=D.view(s).rescue.carriers[0].total,key=D.view(s).key;
  run(s,'pickup',b,a);s=reload(s);
  assert(!D.run(s,'pickup',key,b,a));
  assert.equal(D.view(s).rescue.carriers[0].total,before+6+D.view(s).parties[1].loads[b].own.total);
  assert.equal(patient(s).remaining,18-h);
  home(s);s=reload(s);assert.equal(s.characters[b].hp,0);
  const gold=s.gold;run(s,'lodge');s=reload(s);
  assert(s.characters[b].hp>0);assert.equal(s.gold,gold-30);
  assert(!D.run(s,'lodge',D.view(s).key));assert.equal(s.gold,gold-30);
});
test('interrupt at halfway resumes remaining grace only on release',()=>{
  let s=loss();arrive(s,17);run(s,'pickup',b,a);run(s,'return');run(s,'advance');
  s=reload(s);assert.equal(patient(s).remaining,1);run(s,'interrupt');s=reload(s);
  assert.equal(patient(s).until,s.worldTime+1);
  run(s,'skipRescue');while(rescue(s).trip)run(s,'advance');
  assert.equal(patient(s).status,'lost');
});
for(const swap of [false,true])test('player wipe keeps existing game over, swapped='+swap,()=>{
  const s=finish(battle(true,swap));assert(s.result.playerDeath&&s.result.firstDeath);assert(!rescue(s));
});
test('party one without player is rescuable',()=>{
  const s=finish(battle(false,true));assert.equal(rescue(s).lost,A);assert.equal(s.dispatch.focus,B);
});
// Additional escort fixtures are applied before confirmation, not to the UI run.
const down='character_mirei',walker='character_erne';
function escort(){
  const s=battle();
  s.dispatch.parties[1].selected.push(down,walker);
  s.characters[down].hp=0;s.characters[down].rescueUntil=11;
  s.characters[down].inventory.bandage=1;
  s.characters[walker].inventory.bandage=1;
  return finish(s);
}
test('prior deadline retained, partial pickup only, walking survivor keeps gear and no timeout',()=>{
  let s=escort();
  assert.deepEqual(rescue(s).people.map(x=>x.until),[30,11,null]);
  arrive(s,10);run(s,'pickup',b,a);home(s);
  s=reload(s);assert.deepEqual(rescue(s).people.map(x=>x.status),['home','lost','waiting']);
  assert.equal(s.characters[down].inventory.bandage,undefined);
  assert.equal(s.characters[walker].inventory.bandage,1);
  assert.equal(s.characters[walker].rescueUntil,undefined);
  run(s,'lodge');until(s,20);run(s,'rescue');run(s,'advance');
  const before=D.view(s).rescue.carriers[0].total;
  run(s,'pickup',walker,a);assert.equal(D.view(s).rescue.carriers[0].total,before);
  home(s);assert.equal(s.characters[walker].inventory.bandage,1);
  assert.equal(rescue(s).people[2].status,'ready');
});
test('arbitrary carrier, duplicate pickup, stale inn and broken save rejected',()=>{
  let s=loss();arrive(s,10);
  const key=D.view(s).key;
  assert(!D.run(s,'pickup',key,b,b));
  run(s,'pickup',b,a);
  assert(!D.run(s,'pickup',D.view(s).key,b,a));
  const broken=structuredClone(s);patient(broken).carrier=b;
  assert.throws(()=>C.serialize(broken));
  home(s);const before=D.view(s).key;
  s=reload(s);assert(!D.run(s,'lodge',before));assert.equal(s.gold,178);
});
function deliver(s,to){
  run(s,'move',to);
  for(let i=0;i<6;i++){
    run(s,'advance');
    for(const e of D.view(s).pending)run(s,'respond',e.partyId,e.id);
    if(!D.view(s).parties[0].order)return;
  }
  assert.fail('arrival');
}
test('decline rescue, complete original job, expiry removes equipment, re-form once',()=>{
  let s=loss();deliver(s,'west');s=reload(s);
  assert.equal(s.completed,1);assert.equal(s.dispatch.parties[0].settlement.at,16);
  deliver(s,'astaris');s=reload(s);
  assert.equal(patient(s).status,'lost');assert.equal(s.characters[b].armor,'empty-upperBody');
  run(s,'reform');s=reload(s);assert.deepEqual(s.selected,[a]);assert.equal(s.completed,1);
  assert(!D.run(s,'reform',D.view(s).key));
});
test('rescued items, gear and roster appear exactly once after reform',()=>{
  let s=battle();const c=s.characters[b];
  c.inventory.bandage=1;s.dispatch.encounter.battle.itemInventories[b].bandage=1;
  s=finish(s);arrive(s,10);run(s,'pickup',b,a);home(s);run(s,'lodge');
  deliver(s,'west');deliver(s,'astaris');run(s,'reform');s=reload(s);
  assert.deepEqual(s.selected,[a,b]);assert.equal(s.characters[b].inventory.bandage,1);
  assert.equal(s.characters[b].armor,c.armor);assert.equal(s.activeQuest,null);assert.equal(s.completed,1);
});
test('normal bridge refuses a rescue save without replacing its single-party game',()=>{
  const {handle}=require('./bridge.cjs');
  assert(handle({op:'campaign_start'}).ok);
  const original=handle({op:'campaign_save'}).data;
  const response=handle({op:'campaign_load',data:JSON.parse(C.serialize(loss()))});
  assert(!response.ok);assert.match(response.error,/救助試遊/);
  assert.deepEqual(handle({op:'campaign_save'}).data,original);
});
test('arrival during defeat stays settled once after reloading and rescue',()=>{
  let s=battle();
  assert(C.dispatch.register(s,A,{kind:'move',to:'west',duration:1,stops:[]}));
  s=finish(s);
  const events=D.view(s).pending;
  assert.equal(events[1].kind,'delivery');assert.equal(events[1].at,6);
  assert(!D.run(s,'rescue',D.view(s).key));
  for(const e of events)run(s,'respond',A,e.id);
  s=reload(s);
  const receipt=s.dispatch.parties[0].settlement;
  assert.equal(receipt.arrivedAt,6);assert.equal(s.completed,1);
  assert(!D.run(s,'respond',D.view(s).key,A,events[1].id));
  run(s,'rescue');run(s,'advance');run(s,'pickup',b,a);home(s);
  assert.deepEqual(reload(s).dispatch.parties[0].settlement,receipt);assert.equal(s.completed,1);
});
test('direct delivery exactly on deadline vs rescue detour, same fresh contract',()=>{
  const s=finish(battle(false,false,false));
  run(s,'accept','astaris-west-0-1');
  const q=D.view(s).rescue;
  assert.equal(q.slack,0);assert.equal(q.detour,8);
  const direct=reload(s);
  deliver(direct,'west');
  assert.equal(direct.dispatch.parties[0].settlement.outcome,'success');
  arrive(s,10);run(s,'pickup',b,a);home(s);run(s,'lodge');deliver(s,'west');
  assert.equal(s.dispatch.parties[0].settlement.outcome,'late');
  assert.equal(s.dispatch.parties[0].settlement.arrivedAt-direct.dispatch.parties[0].settlement.arrivedAt,q.detour);
});
test('player party porter falls with surviving reserve, no game over and no other team rollback',()=>{
  const s=battle(true);
  s.selected.push(walker);
  const other=structuredClone(s.dispatch.parties[1]);
  const restored=finish(s);
  assert(!rescue(restored));assert(!restored.result);
  assert.equal(restored.characters[a].hp,0);assert.equal(restored.characters[a].rescueUntil,restored.worldTime+24);assert.equal(restored.activeQuest,null);
  assert.deepEqual(restored.dispatch.parties[1],other);
});

function threshold(survivor){
  const s=battle(false,false,false,true);
  if(survivor)s.dispatch.parties[1].selected.push(survivor);
  const t=finish(s);
  run(t,'accept','astaris-west-0-1');
  return t;
}
function compareSettlement(s,expected,outcome){
  const before=s.worldTime;
  const q=D.view(s).rescue;
  const arrival=before+q.detour+q.remaining;
  assert.equal(arrival,expected);
  home(s);
  assert.equal(s.worldTime,before+q.detour);
  deliver(s,'west');
  const receipt=reload(s).dispatch.parties[0].settlement;
  assert.equal(receipt.arrivedAt,arrival);assert.equal(receipt.outcome,outcome);
}
test('exact capacity outbound, projected loaded return crosses the deadline and matches settlement',()=>{
  let s=threshold();
  const saved=C.serialize(s);
  const q=D.view(s).rescue;
  assert.equal(C.serialize(s),saved);
  assert.equal(q.carriers[0].total,16);assert.equal(q.carriers[0].limit,16);
  assert.equal(q.example.total,41);assert.equal(q.example.back,4);
  assert.equal(q.out,2);assert.equal(q.slack,4);assert.equal(q.detour,6);
  const delivery=s.worldTime+q.remaining+q.detour;
  assert.equal(delivery,18);
  arrive(s,q.eta);
  run(s,'pickup',q.example.id,q.example.carrier);
  s=reload(s);
  assert.equal(D.view(s).rescue.example,null);
  assert.equal(D.view(s).rescue.back,q.example.back);
  compareSettlement(s,delivery,'late');
});
for(const [id,back] of [[down,2],[walker,4]])test('walking survivor carries own gear, partial return '+back+' hours',()=>{
  const s=threshold(id),q=D.view(s).rescue;
  assert.equal(q.example.id,b);
  arrive(s,q.eta);
  run(s,'pickup',id,a);
  const partial=D.view(s).rescue;
  assert.equal(partial.example,null);assert.equal(partial.carriers[0].total,16);
  assert.equal(partial.back,back);
  assert.equal(partial.carriers[0].options[0].back,4);
  run(s,'pickup',b,a);assert.equal(D.view(s).rescue.back,4);
  run(s,'drop',b);assert.equal(D.view(s).rescue.back,back);
  compareSettlement(s,14+back,back===2?'success':'late');
});
test('unreachable casualty excluded from example, walking gear does not inherit fallen share',()=>{
  const s=threshold(down);
  until(s,28);
  const q=D.view(s).rescue;
  assert.equal(q.eta,30);assert.equal(q.example.id,down);
  assert.equal(q.example.walking,true);assert.equal(q.example.back,2);
  assert.equal(q.example.total,14);
  arrive(s,q.eta);run(s,'pickup',down,a);
  assert.equal(D.view(s).rescue.back,2);
});
test('comparison retains the direct alternative in transit, across midnight and payment',()=>{
  let s=loss();
  until(s,8);
  const {comparison:c}=D.view(s).rescue;
  assert.equal(c.deadline,10);
  assert.equal(c.direct.at,18);assert.equal(c.via.at,26);assert.equal(c.via.late,16);
  arrive(s,12);run(s,'pickup',b,a);run(s,'return');run(s,'advance');
  s=reload(s);
  assert.deepEqual(D.view(s).rescue.comparison,c);
  const old=reload(s);delete old.dispatch.rescue.trip.directAt;
  const legacy=D.view(reload(old)).rescue.comparison;
  assert.equal(legacy.direct,null);assert.deepEqual(legacy.via,c.via);
  run(s,'advance');deliver(s,'west');
  assert.equal(s.dispatch.parties[0].settlement.arrivedAt,c.via.at);
  assert.equal(s.dispatch.parties[0].settlement.outcome,'late');
});
test('direct exactly due, overload adds two hours late; drop and reselect never bill',()=>{
  const normal=finish(battle(false,false,false));run(normal,'accept','astaris-west-0-1');
  const exact=D.view(normal).rescue.comparison;
  assert.equal(exact.direct.margin,0);assert.equal(exact.direct.late,0);
  deliver(normal,'west');assert.equal(normal.dispatch.parties[0].settlement.outcome,'success');
  let s=threshold();
  const c=D.view(s).rescue.comparison;
  assert.deepEqual(c.direct,{at:12,margin:4,late:0});
  assert.deepEqual(c.via,{at:18,margin:-2,late:2});
  arrive(s,8);run(s,'pickup',b,a);
  const before=C.serialize(s);
  run(s,'drop',b);
  assert.equal(patient(s).until,30);
  run(s,'pickup',b,a);assert.equal(C.serialize(s),before);
  run(s,'return');run(s,'advance');s=reload(s);
  assert.deepEqual(D.view(s).rescue.comparison,c);
  run(s,'advance');s=reload(s);
  const q=D.view(s).rescue;
  assert(q.lodge.available&&!q.reform);
  assert(q.reformReasons.includes('宿で復帰')&&q.reformReasons.includes('自便を精算'));
  const key=D.view(s).key;
  run(s,'lodge');s=reload(s);
  assert(!D.run(s,'lodge',key));assert(!D.run(s,'lodge',D.view(s).key));
  assert.equal(s.gold,148);
  assert(!D.view(s).rescue.lodge.available&&!D.view(s).rescue.reform);
  deliver(s,'west');assert.equal(s.dispatch.parties[0].settlement.arrivedAt,c.via.at);
});
test('interrupt quote matches elapsed hours, two releases and shortest frozen grace',()=>{
  let s=escort();arrive(s,10);run(s,'pickup',b,a);run(s,'pickup',down,a);run(s,'return');
  assert.equal(D.view(s).rescue.interruption.hours,0);
  run(s,'advance');s=reload(s);
  const before=C.serialize(s),cost=D.view(s).rescue.interruption;
  assert.deepEqual(cost,{hours:2,count:2,grace:1});
  assert.equal(C.serialize(s),before);
  const now=s.worldTime;
  run(s,'interrupt');s=reload(s);
  assert.equal(s.worldTime,now+cost.hours);
  const patients=rescue(s).people.filter(x=>x.status==='waiting'&&x.until!==null);
  assert.equal(patients.length,cost.count);
  assert.equal(Math.min(...patients.map(x=>x.until-s.worldTime)),cost.grace);
  assert(!D.run(s,'interrupt',D.view(s).key));
});
for(const h of [29,30,31])test('new casualty at +'+(h-6)+' vs exclusive 24h',()=>{
  let s=reload(defeated);
  until(s,h);s=reload(s);
  assert.equal(patient(s).status,h<30?'waiting':'lost');
  assert.equal(!!s.characters[b].buried,h>=30);
});
