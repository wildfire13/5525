'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js');
const owner='character_yuno',backup='character_teo',guard='character_mirei';
const reload=s=>C.deserialize(C.serialize(s));
function start(carrier=owner){
  const s=C.create();
  assert(C.select(s,[guard,owner,backup]));
  assert(C.accept(s,'astaris-west-0-1',carrier)&&C.depart(s,'west')&&C.travel(s,'short',()=>.25)&&C.begin(s));
  return s;
}
function knockOut(s,id){
  const b=s.battle;
  b.units.find(u=>u.id===id).hp=0;
  b.actor=guard;
  assert(C.act(s,'action_defend',null));
  assert(!b.result);
  return reload(s);
}
function win(s){
  const b=s.battle;
  for(const u of b.units.filter(u=>u.side==='enemy'))u.hp=0;
  assert(C.act(s,'action_defend',null));
  assert.equal(b.resultKind,'annihilation');
  s=reload(s);assert(C.finishBattle(s));s=reload(s);assert(!C.finishBattle(s));return s;
}
for(const id of [owner,backup]){
  const s=knockOut(start(id),id);
  assert(s.battle.freightFailed);
  const done=win(s),r=done.result;
  assert.deepEqual([r.outcome,r.freightFailed,r.battleWon,r.gold,r.xp,r.rp,r.battleGold,r.battleXp],['failed',true,true,0,0,0,8,20]);
  assert.equal(done.gold,s.gold+8);assert.equal(done.characters[guard].xp,s.characters[guard].xp+20);
  assert(!done.activeQuest);assert(!done.characters[id].inventory[s.activeQuest.cargoItemId]);
  assert(C.acknowledge(done));
  for(const hours of [23,24,25]){
    const t=reload(done);t.worldTime+=hours;
    const c=reload(t);
    assert.equal(C.view(c).roster.find(u=>u.id===id).dead,hours>=24);
    C.inn(c);assert.equal(reload(c).characters[id].hp>0,hours<24);
  }
  const other=knockOut(start(id),id===owner?backup:owner);
  assert(!other.battle.freightFailed);assert.equal(win(other).phase,'camp');
  console.log('PASS carrier and non-carrier',id,'reload, battle only, inn 23/24/25');
}
for(const poisoned of [owner,backup]){
  let s=C.create();assert(C.select(s,[owner,backup,guard]));
  Object.assign(s.characters[poisoned],{hp:1,roadPoison:true});
  assert(C.accept(s,'astaris-east-0-0',owner)&&C.depart(s,'east'));
  const due=s.worldTime+1+24;
  assert(C.travel(s,'short',()=>.1));s=reload(s);
  assert.equal(s.characters[poisoned].rescueUntil,due);
  if(poisoned===owner){
    assert(s.result.freightFailed&&!s.activeQuest);assert.equal(s.result.battleGold,0);
  }else{
    assert.equal(s.activeQuest.cargoOwnerId,owner);assert(C.begin(s));
    assert(!s.battle.freightFailed&&!s.battle.result);
    s=win(s);assert.equal(s.phase,'camp');assert.equal(s.characters[poisoned].rescueUntil,due);
  }
  console.log('PASS poison tick before battle',poisoned);
}
