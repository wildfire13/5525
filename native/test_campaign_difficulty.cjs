'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js');
const B=require('./campaign-battle.js');
function campaign(difficulty){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{difficulty,skipTutorial:true}));
  return s;
}
const legacy=JSON.parse(C.serialize(campaign('normal')));
delete legacy.state.difficulty;
assert.equal(C.deserialize(legacy).difficulty,'normal');
for(const level of ['normal','hard']){
  for(const time of [0,6,12,18,23]){
    for(const choice of ['short','safe']){
      const s=C.deserialize(C.serialize(campaign(level)));
      s.worldTime=time;
      assert(C.depart(s,'east'));
      const predicted=C.view(s).roadConditions[choice];
      assert(C.travel(s,choice,()=>0.3));
      const b=s.battle;
      assert.equal(b.arrival,s.worldTime);
      assert.deepEqual([b.arrival,b.weather,b.night,b.difficulty],[predicted.arrival,predicted.weather,predicted.night,level]);
      assert.equal(predicted.elite,level==='hard'&&choice==='short');
      const attacker=b.units.find(u=>u.side==='enemy');
      const porter=b.units.find(u=>u.side==='ally');
      const chance=(level==='hard'?85:95)-({storm:12,fog:15,clear:0}[b.weather])-(b.night?6:0);
      assert.equal(B.attackAccuracy(b,attacker,porter).percent,chance);
      assert.equal(attacker.inventory.potion,predicted.elite?1:0);
      if(predicted.elite)assert.equal(attacker.rank,'strong');
      assert.equal(C.deserialize(C.serialize(s)).battle.weather,b.weather);
    }
  }
}
console.log('PASS legacy NORMAL and 20 saved route/battle condition comparisons');
