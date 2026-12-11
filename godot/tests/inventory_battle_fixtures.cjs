'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
const guardId='character_mirei',scoutId='character_shion',porterId='character_yuno';
function make(actor,tactical=false){
 const s=C.create();s.characters[guardId].inventory={potion:3,ether:1};s.characters[guardId].leftHand='empty-leftHand';assert(C.inventoryAction(s,guardId,'ether','transfer',porterId,1,null,C.inventoryToken(s)));
 // The archer case compares another owner's stock. Keep it one-handed so
 // the empty off-hand grants item-use while the bow remains correctly two-handed.
 if(actor===scoutId){s.characters[scoutId].weapon='dagger-wood';s.characters[scoutId].leftHand='empty-leftHand';}
 if(tactical)s.characters[actor].inventory={'stun-grenade':1};
 assert(C.depart(s,'east'));assert(C.travel(s,'safe',()=>0));assert(C.begin(s));
 const b=s.battle;for(const u of b.units)u.next=1000;
 const a=b.units.find(u=>u.id===actor);a.next=1;b.actor=actor;
 const guard=b.units.find(u=>u.id===guardId);guard.hp=20;guard.mp=0;
 function place(unit,pos){const other=b.units.find(u=>u!==unit&&u.pos===pos);if(other)other.pos=unit.pos;unit.pos=pos;}
 const archer=b.units.find(u=>u.id===scoutId);place(archer,24);
 const enemy=b.units.find(u=>u.side==='enemy');place(enemy,25);
 if(tactical){s.journey.stage=1;b.campaignStage=1;b.roadCaster=enemy.id;b.commandGauge=3;b.hardThreat={campaign:true,active:true,caster:enemy.id,cells:[24,25],interrupts:0,delayUsed:false,resolved:null};}
 assert(C.validate(s).ok,C.validate(s).error);return JSON.parse(C.serialize(s));
}
// OS.execute decodes through the Windows console code page; keep transport ASCII.
console.log(JSON.stringify({tactical:make(scoutId,true),archer:make(scoutId),guard:make(guardId),porter:make(porterId)}).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
