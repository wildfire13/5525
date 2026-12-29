'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
function make(ap,attack=false,items=false){
  if(ap===null)delete process.env.NATIVE5525_AP_TRIAL;
  else process.env.NATIVE5525_AP_TRIAL=String(ap);
  const s=C.create();
  if(items){const shion=s.characters.character_shion;shion.inventory={potion:2};shion.weapon="dagger-wood";shion.leftHand="empty-leftHand";}
  assert(C.depart(s,'east'));assert(C.travel(s,'safe',()=>0));
  const b=s.battle,a=b.units.find(u=>u.id==='character_shion');
  assert(a);
  for(const u of b.units)u.next=1000;
  a.next=1;b.units.find(u=>u.id==="character_mirei").next=3;
  const occupy=(u,pos)=>{const other=b.units.find(v=>v!==u&&v.pos===pos);if(other)other.pos=u.pos;u.pos=pos};
  occupy(a,attack?15:14);occupy(b.units.find(u=>u.side==='enemy'),25);
  assert(C.begin(s));assert.equal(b.actor,a.id);
  if(items)a.hp=a.max-30;
  assert.equal(b.apVersion??0,ap??2);
  assert(C.validate(s).ok,C.validate(s).error);
  return JSON.parse(C.serialize(s));
}
function formationFixture(code){
  const B=require('../../native/campaign-battle.js');
  process.env.NATIVE5525_AP_TRIAL='2';
  const s=C.create(),ids=['character_yuno','character_mirei','character_shion'];
  if(code!=='shortage')ids.push('character_merina');
  assert(C.select(s,ids));
  assert(C.depart(s,'east'));assert(C.travel(s,'safe',()=>0));
  const b=s.battle;
  for(const u of b.units)u.next=1000;
  const a=b.units.find(u=>u.id===ids[0]);a.next=1;a.mp=3;
  const occupy=(u,pos)=>{const other=b.units.find(v=>v!==u&&v.pos===pos);if(other)other.pos=u.pos;u.pos=pos};
  ids.forEach((id,i)=>occupy(b.units.find(u=>u.id===id),[22,24,13,code==='formed'?33:32][i]));
  assert(C.begin(s));assert.equal(b.actor,a.id);
  assert(B.selectSkill(b,'skill_formation_boost'));
  assert.equal(B.formationStatus(b).code,code);
  assert(C.validate(s).ok,C.validate(s).error);
  return JSON.parse(C.serialize(s));
}
function lineFixture(enabled){
  const B=require('../../native/campaign-battle.js');
  process.env.NATIVE5525_AP_TRIAL='2';
  process.env.NATIVE5525_AP_LINE_CHARGE=enabled?'1':'0';
  const random=Math.random;Math.random=()=>.25;
  try{
    const s=C.create({returningPlayer:false});
    assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
    assert(C.tutorialAction(s,'intro_done'));
    const id='character_mirei',targets=['character_rio','character_merina'],end='action_end_turn';
    assert(C.select(s,['character_yuno',id,...targets,'character_shion']));
    s.location='east';s.gold=5000;
    assert(C.buyGear(s,id,'battleline-shield','leftHand'));s.location='astaris';
    assert(C.accept(s,'astaris-east-0-0','character_yuno')&&C.depart(s,'east')&&C.travel(s,'safe',()=>.2));
    assert(C.deploy(s,targets[0],14)&&C.deploy(s,targets[1],34)&&C.begin(s));
    function untilMirei(){for(let n=0;n<50&&s.battle.actor!==id;n++)assert(C.act(s,end));assert.equal(s.battle.actor,id);}
    untilMirei();assert(B.selectSkill(s.battle,'skill_defense_line'));
    const before=JSON.parse(C.serialize(s));
    assert(C.act(s,'action_skill',targets));untilMirei();
    return {before,after:JSON.parse(C.serialize(s)),targets};
  }finally{Math.random=random;delete process.env.NATIVE5525_AP_LINE_CHARGE;}
}
console.log(JSON.stringify({defaultAp:make(null),ap:make(1),repeat:make(2),repeatAttack:make(2,true),item:make(2,false,true),old:make(0),shortage:formationFixture('shortage'),position:formationFixture('position'),formed:formationFixture('formed'),lineOff:lineFixture(false),lineOn:lineFixture(true)}).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
