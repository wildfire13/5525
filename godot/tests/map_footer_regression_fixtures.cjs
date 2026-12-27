'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
const seed=require('./phase_b_emma_ui_fixtures.cjs');
function save(s){assert(C.validate(s).ok,C.validate(s).error);return JSON.parse(C.serialize(s));}
function single(mode,town='west'){
 const s=C.deserialize(seed.restored);
 s.location=town;
 if(mode!=='over')s.characters.character_yuno.accessory2='empty-accessory2';
 if(mode==='light')s.characters.character_teo.accessory2='empty-accessory2';
 return save(s);
}
function pair(light){
 const s=C.deserialize(seed.stock);
 if(light)for(const id of ['character_yuno','character_teo'])s.characters[id].accessory2='empty-accessory2';
 assert(C.desk.run(s,'split',C.desk.view(s).key,'character_teo'));
 return save(s);
}
function many(){
 const s=C.deserialize(seed.restored);s.location='astaris';
 assert(C.select(s,Object.keys(s.characters).slice(0,12)));
 s.location='west';for(const id of s.selected)s.characters[id].inventory.potion=8;
 return save(s);
}
module.exports={many:many(),over:single('over'),onlyTeo:single('onlyTeo'),light:single('light'),astaris:single('light','astaris'),pairOver:pair(false),pairLight:pair(true)};
