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
// River changes initial position only. Old deployments load without repositioning.
for (const difficulty of ['normal','hard']) {
  const road = C.create();
  road.difficulty = difficulty;
  road.completed = 1;
  assert(C.accept(road,id) && C.depart(road,'north'));
  const view = C.view(road);
  assert.equal(!!view.rescueDetour,difficulty==='normal');
  assert.deepEqual(view.routeEnemies,{short:3,safe:3});
  for(const route of ['short','safe']){
    const trial=C.deserialize(C.serialize(road));
    assert(C.travel(trial,route));
    assert.equal(trial.worldTime-road.worldTime,view.travelTiming[route]);
    const archer=s=>s.battle.units.find(u=>u.id==='enemy-archer');
    const shifted=difficulty==='normal'&&route==='safe';
    assert.equal(archer(trial).pos,shifted?9:16);
    assert.equal(new Set(trial.battle.units.map(u=>u.pos)).size,trial.battle.units.length);
    const resumed=C.deserialize(C.serialize(trial));
    assert(C.begin(resumed));
    if(shifted){
      archer(trial).pos=16;
      assert.equal(archer(C.deserialize(C.serialize(trial))).pos,16);
    }
  }
}
const town = C.create();
const initial=C.serialize(town);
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

for(const [early,trained] of [[true,false],[false,true],[false,false]]){
  const plan=C.deserialize(initial);
  plan.completed=1;
  const uid='character_yuno',member=plan.characters[uid];
  for(const slot of ['upperBody','lowerBody','feet','accessory1']){
    const item=member[slot==='upperBody'?'armor':slot];
    assert(C.inventoryAction(plan,uid,item,'depositEquipped',null,1,slot,C.inventoryToken(plan)));
  }
  Object.assign(member,{level:3,xp:200,statPoints:4,skillPoints:2});
  const delta={str:3,int:0,agi:0},token=C.allocationToken(plan,uid);
  const untouched=C.serialize(plan);
  const draft=C.growthPreview(plan,uid,delta,token,id);
  assert.equal(C.serialize(plan),untouched);
  if(trained)assert(C.allocateBatch(plan,uid,delta,token));
  const forecast=C.view(plan).board.find(q=>q.id===id).transport.find(u=>u.id===uid);
  if(trained)assert.deepEqual(draft.transport,forecast);
  assert.deepEqual([forecast.weight,forecast.carrying,forecast.speed,forecast.returnSpeed],[11,17,12,trained?12:6]);
  assert(C.accept(plan,id));assert(C.depart(plan,'north'));assert(C.travel(plan,'short',()=>0.25));
  let s=C.deserialize(C.serialize(plan));
  const carrier=s.battle.units.find(u=>u.side==='ally'&&u.job==='job_porter');
  if(early)assert(C.deploy(s,carrier.id,44));
  assert(C.begin(s));
  let pickedUp = false, inputs = 0, waits = 0;
  for(let turn=0; turn<250 && !s.battle.result; turn++){
    const b=s.battle, a=b.units.find(u=>u.id===b.actor);
    const enemies=b.units.filter(u=>u.side==='enemy'&&u.hp>0);
    const porter=b.units.find(u=>u.side==='ally'&&u.job==='job_porter');
    const wasCarried=b.rescue.carried, beforeWeight=porter.carriedWeight;
    const hit=enemies.filter(e=>B.legal(b,'action_attack',e.id)).sort((x,y)=>x.hp-y.hp)[0];
    let kind='action_defend',target=null;
    if(hit&&(a.job!=='job_porter'||!early||b.rescue.carried)){kind='action_attack';target=hit.id;}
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
      if(a.job!=='job_porter'||early||!enemies.length){
        cells.sort((p,q)=>distance(p)-distance(q));
        if(cells.length&&distance(cells[0])<distance(a.pos)){kind='action_move';target=cells[0];}
      }
    }
    const before=b.actions;
    assert(C.act(s,kind,target));
    inputs++;
    if(b.actions>before+1){
      assert(b.rescue.carried&&!b.units.some(u=>u.side==='enemy'&&u.hp>0));
      assert.equal(b.actor,porter.id);
      waits+=b.actions-before-1;
    }
    if(!wasCarried&&b.rescue.carried){
      assert.equal(enemies.length>0,early);
      assert.equal(porter.carriedWeight,beforeWeight+6);
      assert.equal(porter.carriedWeight,forecast.carrying);
      assert.equal(porter.agi,forecast.returnSpeed);
      assert.equal(porter.overburdened,!trained);
      pickedUp=true;
    }else assert.equal(porter.carriedWeight,beforeWeight);
    s=C.deserialize(C.serialize(s));
  }
  if(!early&&!trained){
    assert(waits>0);
    assert.equal(s.battle.actions,inputs+waits);
    console.log('PASS late pickup under load:',inputs,'inputs,',waits,'automatic defenses,',s.battle.actions,'actions');
  }
  assert(pickedUp,'porter must pick up the courier');
  assert.equal(s.battle.resultKind,'breakthrough');
  assert(C.finishBattle(s));
  assert(!C.finishBattle(s));
  assert.equal(s.result.gold,180);
  assert.equal(s.result.rp,100);
  assert.equal(s.result.xp,0);
  const settled=C.deserialize(C.serialize(s));
  assert(!C.finishBattle(settled));
  assert.equal(C.serialize(settled),C.serialize(s));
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
