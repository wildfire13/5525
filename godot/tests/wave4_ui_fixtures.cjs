'use strict';
const assert=require('node:assert/strict'),C=require('../../native/campaign.js'),R=require('../../native/road-encounters.cjs');
const y='character_yuno',m='character_mirei',t='character_teo';
const event=s=>C.view(s).roadChoiceEvent;
function fixture(battle=false,trial='north-v1'){
  const s=C.create({returningPlayer:false,roadTrial:'60/20',growthTrial:'40',roadChoiceTrial:trial});
  assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
  assert(C.select(s,[y,m,t]));
  Object.assign(s.characters[y],{xp:100,level:2,statPoints:2,skillPoints:1});assert(C.allocate(s,y,'str',2));
  for(const id of [y,t])for(const slot of ['upperBody','lowerBody','feet','accessory1'])
    assert(C.inventoryAction(s,id,C.equipment(s.characters[id])[slot],'depositEquipped',null,1,slot,C.inventoryToken(s)));
  for(let i=0;i<500;i++){
    s.roadTrial.seed=String(i).padStart(36,'0');
    const roll=n=>R.roll(s.roadTrial,'party-1',3,'astaris','north',n);
    if(roll(0)>=.2&&(battle?roll(1)<.2:roll(1)>=.6))break;
  }
  assert(C.accept(s,'astaris-north-2-1',y)&&C.depart(s,'north'));
  assert(!event(s));assert(C.travel(s,'safe')&&s.phase==='camp');
  assert(C.rest(s)&&C.onward(s));return s;
}
module.exports={fork:JSON.parse(C.serialize(fixture())),legacy:JSON.parse(C.serialize(fixture(false,null)))};
