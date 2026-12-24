'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
const s=C.create();s.characters.character_yuno.hp=65;s.characters.character_yuno.roadPoison=true;s.characters.character_mirei.inventory={potion:2};
assert(C.depart(s,'east'));assert(C.travel(s,'short',()=>0));assert(C.validate(s).ok);
console.log(JSON.stringify({deployment:JSON.parse(C.serialize(s))}).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
