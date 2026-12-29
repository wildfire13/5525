'use strict';
const assert=require('node:assert/strict'),C=require('../../native/campaign.js'),D=C.desk;
const owner='character_yuno',guard='character_mirei',backup='character_teo';
const pack=s=>{assert(C.validate(s).ok,C.validate(s).error);return JSON.parse(C.serialize(s))};
function fresh(){
 const s=C.create({returningPlayer:false,roadTrial:'60/20',growthTrial:'40'});
 assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
 Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
 assert(C.select(s,[owner,guard,backup]));return s;
}
const town=fresh(),road=fresh();
assert(C.accept(road,'astaris-north-2-1',owner)&&C.depart(road,'north'));
const desk=fresh();desk.dispatch.permit={quest:'astaris-east-0-0',token:1};assert(C.dispatch.splitParty(desk,[backup,guard]));
function run(cmd,...args){assert(D.run(desk,cmd,D.view(desk).key,...args),cmd)}
run('focus','party-2');run('accept','astaris-north-2-1');run('move','north');run('advance');
const toxicDesk=fresh();toxicDesk.dispatch.permit={quest:'astaris-east-0-0',token:1};assert(C.dispatch.splitParty(toxicDesk,[backup,guard]));
const dcmd=(cmd,...args)=>assert(D.run(toxicDesk,cmd,D.view(toxicDesk).key,...args),cmd);
dcmd('focus','party-2');dcmd('accept','astaris-north-2-1');dcmd('move','north');
Object.assign(toxicDesk.characters[backup],{hp:1,roadPoison:true});
dcmd('focus','party-1');dcmd('rest');dcmd('advance');
assert(toxicDesk.dispatch.parties[1].settlement.freightFailed);
let battle=C.create();assert(C.select(battle,[guard,owner,backup]));
assert(C.accept(battle,'astaris-west-0-1',owner)&&C.depart(battle,'west')&&C.travel(battle,'short',()=>.25)&&C.begin(battle));
battle.battle.units.find(u=>u.id===owner).hp=0;battle.battle.actor=guard;assert(C.act(battle,'action_defend',null));assert(battle.battle.freightFailed&&!battle.battle.result);
const failedBattle=pack(battle);
for(const u of battle.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
assert(C.act(battle,'action_defend',null)&&C.finishBattle(battle));
const failedResult=pack(battle);assert(C.acknowledge(battle));const rescued=pack(battle);
function innBoundary(hours){
 const c=C.deserialize(rescued);c.worldTime+=hours;c.characters[guard].hp=1;c.gold=900;
 return pack(c);
}
const w=C.create({returningPlayer:false}),B=require('../../native/campaign-battle.js'),mage='character_merina';
assert(C.createPlayer(w,{race:'human',job:'job_porter',skipTutorial:true,difficulty:'hard'}));
const player=w.playerProfile.memberId;
assert(C.select(w,[player,'character_mirei','character_shion',mage,'character_rio']));
Object.assign(w,{completed:2,boardRound:2,sequence:1,gold:5000});
const q=C.board(w)[0];assert(C.accept(w,q.id,player)&&C.depart(w,q.to));
w.characters[mage].weapon='breaker-hammer';
assert(C.travel(w,'safe',()=>.2)&&C.begin(w));
for(const u of w.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
assert(C.act(w,'action_defend',null)&&C.finishBattle(w)&&C.onward(w));
assert(C.travel(w,'short',()=>.2)&&C.begin(w));
const b=w.battle,a=b.units.find(u=>u.id===mage),e=b.units.find(u=>u.id===b.roadCaster);
assert(b.field.walls.includes(26)&&e);
b.actor=mage;a.next=1;
for(const [unit,cell] of [[a,24],[e,25]]){const other=b.units.find(u=>u.pos===cell);if(other)other.pos=unit.pos;unit.pos=cell}
assert(B.selectSkill(b,'skill_knockback'));
const {camp,healer}=require('../../native/trials/camp-care-fixtures.cjs');
function injuredCamp(exclusive){
 const c=camp(C.serialize(C.create()),true),m=c.characters[healer];
 c.journey.party.find(u=>u.id===healer).hp=m.hp=0;
 m.rescueUntil=c.worldTime+2;if(exclusive)m.rescueExclusive=true;
 return pack(c);
}
module.exports={town:pack(town),road:pack(road),desk:pack(desk),toxicDesk:pack(toxicDesk),failedBattle,failedResult,rescued,inn23:innBoundary(23),inn24:innBoundary(24),wall:pack(w),wallTarget:e.id,oldCamp:injuredCamp(false),newCamp:injuredCamp(true)};
