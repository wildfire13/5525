'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
function seed(stock){
 const s=C.create({returningPlayer:false});
 assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'UI検収'}));
 assert(C.tutorialAction(s,'intro_done'));const P=s.selected[0];
 Object.assign(s,{gold:900,selected:[P,'character_mirei','character_teo'],completed:2,sequence:2,boardRound:0});
 s.characters[P].inventory={};s.dispatch.permit={quest:'astaris-east-0-0',token:1};
 if(stock)s.warehouse={'armor-silver-1':1};
 return s;
}
function save(s){const data=C.serialize(s);assert(C.deserialize(data));return JSON.parse(data);}
const single=seed(false);
assert(C.accept(single,'astaris-west-0-1',single.selected[0]));
single.location='west';single.activeQuest.elapsedHours=9;
assert(C.completeQuest(single));const result=save(single);assert(C.acknowledge(single));single.location='astaris';
const available=save(single);
assert(C.accept(single,'astaris-west-emma',single.selected[0]));
single.location='west';single.activeQuest.elapsedHours=10;
assert(C.completeQuest(single));assert(C.acknowledge(single));
module.exports={stock:save(seed(true)),buy:save(seed(false)),craft:save(seed(false)),single:available,result,restored:save(single)};
