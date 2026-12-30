'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
const hero='character_yuno',second='character_teo';
const pack=s=>{assert(C.validate(s).ok,C.validate(s).error);return JSON.parse(C.serialize(s))};
const reload=s=>C.deserialize(C.serialize(s));
function create(difficulty='normal',skipTutorial=false){const s=C.create({returningPlayer:false});assert(C.createPlayer(s,{job:'job_porter',difficulty,skipTutorial}));return s}
function first(difficulty='normal',late=false){
 let s=create(difficulty);assert(C.tutorialAction(s,'intro_done'));
 assert(C.accept(s,'astaris-east-0-0',hero));s.location='east';s.activeQuest.elapsedHours=s.activeQuest.deadline+Number(late);
 assert(C.completeQuest(s)&&C.acknowledge(s)&&C.tutorialAction(s,'complete'));
 return s;
}
function home(difficulty='normal',late=false){
 let s=first(difficulty,late);assert(C.depart(s,'astaris'));
 s.phase='arrival';s.journey.stage=2;s.journey.phase='delivery';assert(C.arrive(s)&&C.acknowledge(s));return s;
}
let initial=create();assert(C.tutorialAction(initial,'intro_done'));
let h=home(),hard=home('hard',true),ready=reload(h);assert(C.select(ready,[...ready.selected,second]));
const offer=C.dispatchAccess(ready).offer;
const full=reload(ready);
for(const id of [hero,second]){let c=full.characters[id];c.accessory1='empty-accessory1';c.accessory2='empty-accessory2';c.inventory={potion:1}}
let delivered=reload(ready);assert(C.acceptIntro(delivered,offer,hero));const depart=pack(delivered);delivered.location=delivered.activeQuest.to;delivered.activeQuest.elapsedHours=delivered.activeQuest.deadline;assert(C.completeQuest(delivered)&&C.acknowledge(delivered));
module.exports={initial:pack(initial),returnLoad:pack(first()),home:pack(h),hard:pack(hard),ready:pack(ready),full:pack(full),depart,done:pack(delivered),skip:pack(create('normal',true)),legacy:pack(C.createLegacy())};

// First trip checkpoints. The shop arrival isolates the handoff from combat.
const trip=reload(initial);
assert(C.accept(trip,'astaris-east-0-0',hero));
trip.location='east';
module.exports.shopArrival=pack(trip);
