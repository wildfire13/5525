'use strict';
const assert = require('node:assert/strict');
const C = require('./campaign.js');
const B = require('./campaign-battle.js');
Math.random = () => 0.25;
const id = 'north-rescue';
for(const [potions,weight,speed,carryingSpeed] of [[null,18,6,6],[6,14,12,6],[0,8,12,12]]){
  const trial=C.create(), porter=trial.characters.character_yuno;
  trial.completed=1;
  if(potions!==null)porter.accessory2='empty-accessory2';
  if(potions)porter.inventory.potion=potions;
  assert.equal(C.view(trial).rescuePorters,undefined);
  const offer=C.view(trial).board.find(q=>q.id===id);
  const projection=offer.transport.find(p=>p.id===porter.id);
  assert.equal(projection.returnSpeed,carryingSpeed);
  assert.equal(projection.carrying,weight+6);
  assert(C.accept(trial,id));
  const preview=C.view(trial);
  assert.equal(preview.rescueBurden,6);
  assert.deepEqual(preview.rescuePorters,[{name:'ユノ',weight,limit:14,currentSpeed:speed,carryingSpeed}]);
  assert(C.depart(trial,'north'));assert(C.travel(trial,'short'));
  const unit=trial.battle.units.find(u=>u.id===porter.id);
  assert.equal(unit.agi,speed);
  B.setCarriedWeight(unit,unit.carriedWeight+trial.battle.rescue.burden);
  assert.equal(unit.agi,carryingSpeed);
}
const town = C.create();
assert(!C.accept(town,id));
town.characters.character_yuno.accessory2 = 'empty-accessory2';
town.characters.character_yuno.inventory.potion = 1;
town.completed = 1;
assert(C.accept(town,id));
assert(!C.depart(town,'south'));
assert(C.depart(town,'north'));
assert(C.travel(town,'short',()=>0.25));
const start = C.serialize(town);
const edge = C.deserialize(start);
assert(C.begin(edge));
const edgePorter=edge.battle.units.find(u=>u.side==='ally'&&u.job==='job_porter');
edgePorter.pos=49;
assert(!B.canBreakThrough(edge.battle));
Object.assign(edge.battle.rescue,{carried:true,carrierId:edgePorter.id});
assert(!B.canBreakThrough(edge.battle));
const retry = C.deserialize(start);
assert(C.retreat(retry));
assert(C.acknowledge(retry));
assert(C.accept(retry,id));

for(const early of [true,false]){
  let s = C.deserialize(start);
  const carrier=s.battle.units.find(u=>u.side==='ally'&&u.job==='job_porter');
  if(early)assert(C.deploy(s,carrier.id,44));
  assert(C.begin(s));
  let pickedUp = false;
  for(let turn=0; turn<250 && !s.battle.result; turn++){
    const b=s.battle, a=b.units.find(u=>u.id===b.actor);
    const enemies=b.units.filter(u=>u.side==='enemy'&&u.hp>0);
    const porter=b.units.find(u=>u.side==='ally'&&u.job==='job_porter');
    const wasCarried=b.rescue.carried, beforeWeight=porter.carriedWeight;
    const hit=enemies.filter(e=>B.legal(b,'action_attack',e.id)).sort((x,y)=>x.hp-y.hp)[0];
    let kind='action_defend',target=null;
    if(hit&&(!early||b.rescue.carried)){kind='action_attack';target=hit.id;}
    else {
      const cells=[...B.paths(b,a,B.moveReach(a)).keys()].filter(p=>B.legal(b,'action_move',p));
      const goals=b.rescue.carried?[0,10,20,30,40]:[b.rescue.pickup];
      const blocked=new Set(b.units.filter(u=>u.hp>0&&u!==a).map(u=>u.pos));
      const distances=new Map(goals.filter(p=>!blocked.has(p)).map(p=>[p,0]));
      for(const [p,d] of distances){
        for(const n of [p-10,p+10,p-1,p+1]){
          if(n>=0&&n<50&&Math.abs(n%10-p%10)<=1&&!blocked.has(n)&&!distances.has(n))distances.set(n,d+1);
        }
      }
      const distance=p=>a.job==='job_porter'?(distances.get(p)??Infinity):Math.min(...enemies.map(e=>B.range({pos:p},e)));
      if(a.job==='job_porter'?(early||!enemies.length):(!early||b.rescue.carried)){
        cells.sort((p,q)=>distance(p)-distance(q));
        if(cells.length&&distance(cells[0])<distance(a.pos)){kind='action_move';target=cells[0];}
      }
    }
    assert(C.act(s,kind,target));
    if(!wasCarried&&b.rescue.carried){
      assert.equal(enemies.length>0,early);
      assert.equal(porter.carriedWeight,beforeWeight+6);
      assert(beforeWeight<=porter.weightLimit&&porter.overburdened);
      assert.equal(porter.agi,porter.baseAgi/2);
      pickedUp=true;
    }else assert.equal(porter.carriedWeight,beforeWeight);
    s=C.deserialize(C.serialize(s));
  }
  assert(pickedUp,'porter must pick up the courier');
  assert.equal(s.battle.resultKind,'breakthrough');
  assert(C.finishBattle(s));
  assert(!C.finishBattle(s));
  assert.equal(s.result.gold,180);
  assert.equal(s.result.rp,100);
  assert.equal(s.location,'astaris');
  assert(C.acknowledge(s));
  assert(!C.accept(s,id));
}
const solo=C.create({returningPlayer:false});
assert(C.createPlayer(solo,{job:'job_porter',name:'ユノ',race:'human',sex:'female'}));
solo.completed=1;
assert(C.accept(solo,id));
assert(C.depart(solo,'north'));
assert(C.travel(solo,'safe'));
assert(C.deploy(solo,solo.playerProfile.memberId,24));
assert(C.begin(solo));
for(let turn=0;turn<200&&!solo.battle.result;turn++)assert(C.act(solo,'action_defend',null));
assert.equal(solo.battle.resultKind,'defeat');
assert.match(solo.battle.result,/運び屋を連れ帰れなかった/);
assert(C.finishBattle(solo));
assert(solo.result.playerDeath);
console.log('North rescue: both evacuation routes, weight, resume, retreat and settlement passed.');
