'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js'),D=C.desk,R=require('./road-encounters.cjs');
const A='party-1',B='party-2',teo='character_teo',hero='character_yuno',guard='character_mirei';
const offer='astaris-north-2-1';
const reload=s=>C.deserialize(C.serialize(s));
function run(s,cmd,...args){assert(D.run(s,cmd,D.view(s).key,...args),cmd);}
function make(hit,split=true){
  const s=C.create({returningPlayer:false,roadTrial:'60/20',growthTrial:'40'});
  assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
  assert(C.select(s,[hero,guard,teo]));
  if(split){
    assert(C.dispatch.splitParty(s,[teo,guard]));
    run(s,'focus',B);run(s,'accept',offer);run(s,'move','north');
  }else assert(C.accept(s,offer,teo)&&C.depart(s,'north'));
  const token=split?s.dispatch.parties[1].activeQuest.token:s.journey.token;
  for(let i=0;i<1000;i++){
    s.roadTrial.seed=String(i).padStart(36,'0');
    if((R.roll(s.roadTrial,split?B:A,token,'astaris','north',0)<.6)===hit)return s;
  }
  assert.fail('seed');
}
function poison(s,id,hp){Object.assign(s.characters[id],{roadPoison:true,hp});}
const rate=(s,id)=>Math.max(1,Math.floor(C.stats(s.characters[id]).max/10));
function respond(s,id,kind,choice){
  const e=D.view(s).pending.find(e=>e.partyId===id&&e.kind===kind);assert(e,kind);
  run(s,'respond',id,e.id,choice);return e;
}
for(const hit of [false,true]){
  for(const split of [false,true]){
    let s=make(hit,split);poison(s,teo,1);
    const before=s.gold;
    if(split)run(s,'advance');else assert(C.travel(s,'short',()=>.1));
    s=reload(s);const r=split?s.dispatch.parties[1].settlement:s.result;
    assert(r.freightFailed&&!s.dispatch.encounter&&!s.battle);
    assert.deepEqual([s.characters[teo].rescueUntil,r.gold,r.xp,s.characters[teo].xp,s.gold],[25,0,0,0,before]);
    if(split){
      assert.equal(s.worldTime,1);assert.equal(r.at,1);
      assert(!s.dispatch.parties[1].order&&!s.dispatch.parties[1].pending.length);
      assert(!D.run(s,'advance',D.view(s).key));
    }
    console.log('PASS HP1 carrier, split/roll',split,hit);
  }
  let s=make(hit),tick=rate(s,teo);
  poison(s,teo,100);poison(s,hero,100);
  run(s,'focus',A);run(s,'rest');run(s,'advance');
  assert.equal(s.worldTime,2);assert.equal(s.characters[teo].hp,100-2*tick);
  assert.equal(s.characters[hero].hp,Math.min(160,C.stats(s.characters[hero]).max));
  s=reload(s);run(s,'advance');s=reload(s);
  const mid=s.worldTime,hp=100-mid*tick;
  assert.equal(s.characters[teo].hp,hp);
  respond(s,B,'road','short');s=reload(s);
  assert.equal(!!s.dispatch.encounter,hit);
  assert.equal(s.characters[teo].hp,hp);
  if(hit){
    const f=D.field(s);assert(C.begin(f));
    f.battle.actor=guard;
    for(const u of f.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
    assert(C.act(f,'action_defend',null));assert(D.finish(s));
    s=reload(s);assert(!D.finish(s));assert.equal(s.characters[teo].hp,hp);
  }
  const xp=hit?20:0;
  assert.equal(s.characters[teo].xp,xp);
  run(s,'advance');s=reload(s);
  const failed=s.dispatch.parties[1].settlement;
  assert.equal(s.worldTime,Math.ceil(100/tick)+Number(hit));
  assert.equal(failed.at,s.worldTime);assert(failed.freightFailed);
  assert.equal(s.characters[teo].rescueUntil,s.worldTime+24);
  assert.equal(s.characters[teo].xp,xp);
  assert(!s.dispatch.parties[1].pending.some(e=>e.kind==='delivery'||e.kind==='arrival'));
  console.log('PASS split rest, reload, no extra deployment/battle tick, KO on final step',hit);
}
// The first team delivers despite the second team's failure. The second
// team's unclaimed trip must never consume the other's notice or XP.
{
  let s=make(false);poison(s,teo,1);
  run(s,'focus',A);run(s,'accept','astaris-south-2-0');run(s,'move','south');
  const a=s.dispatch.parties[0],token=s.activeQuest.token;
  for(let i=0;i<1000;i++){
    const seed=String(i).padStart(36,'0');
    if(R.roll({seed},A,token,'astaris','south',0)>=.6){s.roadTrial.seed=seed;break;}
  }
  const duration=a.order.duration;
  run(s,'advance');s=reload(s);
  assert.equal(s.worldTime,1);assert.equal(s.dispatch.parties[0].order.done,1);
  assert.equal(s.activeQuest.elapsedHours,1);
  const failed=structuredClone(s.dispatch.parties[1].settlement);
  assert(failed.freightFailed);
  run(s,'advance');respond(s,A,'road','short');run(s,'advance');
  s=reload(s);assert.equal(s.worldTime,duration);
  const gold=s.gold,rp=s.partyRP,ev=respond(s,A,'delivery');
  s=reload(s);const paid=s.dispatch.parties[0].settlement;
  assert.equal(paid.arrivedAt,duration);assert(paid.gold>0&&paid.rp>0);
  assert.equal(s.gold,gold+paid.gold);assert.equal(s.partyRP,rp+paid.rp);
  assert.deepEqual([s.characters[hero].xp,s.characters[teo].xp],[40,0]);
  assert.deepEqual(s.dispatch.parties[1].settlement,failed);
  const final=C.serialize(s);assert(!D.run(s,'respond',D.view(s).key,A,ev.id));assert.equal(C.serialize(s),final);
  console.log('PASS other delivery, actual clock, credit/XP exactly once');
}
// A real crossing shortens both active jobs. Charge only hours actually moved.
{
  let s=make(false);const [a,b]=s.dispatch.parties;
  s.location='north';a.order={kind:'move',to:'astaris',duration:10,done:0,stops:[]};
  b.order.stops=[];b.order.duration=10;
  poison(s,teo,110);poison(s,hero,110);
  run(s,'advance');s=reload(s);assert.equal(s.worldTime,5);
  respond(s,A,'linkup','link');s=reload(s);
  for(const id of [teo,hero])assert.equal(s.characters[id].hp,110-5*rate(s,id));
  run(s,'advance');s=reload(s);assert.equal(s.worldTime,9);
  for(const id of [teo,hero])assert.equal(s.characters[id].hp,110-9*rate(s,id));
  assert.equal(s.dispatch.linkups.length,1);
  respond(s,B,'delivery');assert.equal(s.characters[teo].xp,40);
  console.log('PASS linkup discount omits only skipped movement');
}
// While B fights, A moves exactly one additional hour. Its KO can end
// only its own contract (or the run if the protagonist's whole team fell).
for(const wipe of [false,true]){
  let s=make(true);
  if(!wipe){
    run(s,'focus',A);
    // Fixture: a healthy escort travels with the first carrier.
    s.selected.push('character_shion');s.battleSelected=s.selected.slice();
  }
  run(s,'focus',A);run(s,'accept','astaris-south-2-0');run(s,'move','south');
  const a=s.dispatch.parties[0],mid=s.dispatch.parties[1].order.stops[0].after;
  a.order.stops=[];a.order.duration=mid+3;
  poison(s,hero,rate(s,hero)*mid+1);
  run(s,'advance');assert.equal(s.characters[hero].hp,1);
  respond(s,B,'road','short');s=reload(s);
  const f=D.field(s);assert(C.begin(f));
  f.battle.actor=guard;
  for(const u of f.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
  assert(C.act(f,'action_defend',null));assert(D.finish(s));
  s=reload(s);assert(!D.finish(s));assert.equal(s.worldTime,mid+1);
  assert.equal(s.characters[hero].rescueUntil,s.worldTime+24);
  assert(!s.dispatch.encounter);
  if(wipe)assert(s.result.playerDeath);
  else{
    assert(s.dispatch.parties[0].settlement.freightFailed);
    assert.equal(s.dispatch.parties[1].order.done,mid);
    assert.equal(s.characters[teo].xp,20);
  }
  console.log('PASS moving party KO during other battle, wipe',wipe);
}
{
  let s=make(false);
  run(s,'focus',A);run(s,'accept','astaris-south-2-0');run(s,'move','south');
  for(const id of [teo,hero,guard])poison(s,id,1);
  run(s,'advance');s=reload(s);
  assert.equal(s.worldTime,1);assert(s.result.playerDeath);
  assert(s.dispatch.parties[1].settlement.freightFailed);
  assert.equal(s.dispatch.rescue.destination,'north');
  console.log('PASS simultaneous poison wipes at same tick');
}
