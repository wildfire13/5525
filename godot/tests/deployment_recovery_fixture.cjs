'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
const s=C.create();s.characters.character_yuno.hp=65;s.characters.character_yuno.roadPoison=true;s.characters.character_mirei.inventory={potion:2};
assert(C.depart(s,'east'));assert(C.travel(s,'short',()=>0));assert(C.validate(s).ok);
// Isolate the board layout from random encounters, including on standalone runs.
process.env.NODE_ENV='test';
process.env.NATIVE5525_TEST_LEGACY_BALANCE='1';
const stone=C.create({returningPlayer:false});
assert(C.createPlayer(stone,{race:'human',sex:'female',job:'job_porter',name:'ユノ',skipTutorial:true}));
assert(C.select(stone,['character_yuno','character_mirei','character_shion','character_rio']));
for(const id of ['character_shion','character_rio'])stone.characters[id].accessory1='invasion-charm-1';
assert(C.depart(stone,'east') && C.travel(stone,'safe',()=>0));
assert(stone.battle.deploymentHint.includes('石切りの狭路・2'));
assert(C.validate(stone).ok);
console.log(JSON.stringify({stone:JSON.parse(C.serialize(stone)),deployment:JSON.parse(C.serialize(s))}).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
