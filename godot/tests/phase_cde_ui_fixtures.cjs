'use strict';
const assert=require('node:assert/strict'),C=require('../../native/campaign.js'),B=require('../../native/campaign-battle.js');
const feri='character_feri',shion='character_shion';
const s=C.create();assert(C.select(s,['character_yuno','character_mirei',shion,'character_rio',feri]));
s.characters[shion].feet='swift-boots';
assert(C.depart(s,'east')&&C.travel(s,'short',()=>.2));
const pack=x=>{assert(C.validate(x).ok,C.validate(x).error);return JSON.parse(C.serialize(x));};
const deploy=pack(s),expected=B.deploymentHoverSummary(s.battle,shion,3),feriExpected=B.deploymentHoverSummary(s.battle,feri,4);
assert(C.begin(s));
const battle=pack(s);
const tactical=JSON.parse(require('node:child_process').execFileSync(process.execPath,[require.resolve('./inventory_battle_fixtures.cjs')],{encoding:'utf8',maxBuffer:16000000})).tactical;
const road=C.deserialize(require('./phase_b_emma_ui_fixtures.cjs').stock),D=C.desk;
const run=(cmd,...args)=>assert(D.run(road,cmd,D.view(road).key,...args),cmd);
run('split','character_teo');run('accept','astaris-east-0-0');run('move','east');run('advance');
function reserve(hire){
 const id='character_rio';
 const options={buriedRecruitIds:[id],returningPlayer:true,predecessor:{memberId:id,name:'先代',hire}};
 const state=C.create({returningPlayer:false,...options});
 assert(C.createPlayer(state,{race:'human',job:'job_porter',skipTutorial:true,difficulty:'hard'}));
 Object.assign(state,{gold:900,completed:2,boardRound:2,sequence:2});
 assert(C.select(state,['character_yuno','character_mirei','character_teo']));
 state.dispatch.permit={quest:'astaris-east-0-0',token:1};
 assert(C.dispatch.splitParty(state,['character_teo']));
 return pack(state);
}
module.exports={deploy,expected,feriExpected,battle,tactical,road:pack(road),buried:reserve(false),hired:reserve(true)};
