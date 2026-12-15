'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),B=require('./campaign-battle'),
      F=require('./road-field.cjs'),{execFileSync}=require('node:child_process');
const mage='character_merina';
{
  const s=C.create();s.location='east';
  const b=C.trial(s,mage,'rune-edge','rightHand').battle;
  const a=b.units.find(u=>u.id===mage), e=b.units.find(u=>u.side==='enemy');
  F.install(b,0);a.pos=23;e.pos=24;
  e.def=100;e.defWater=0;
  const base=B.attackPreview(b,a,e);
  a.focus={target:e.id,count:2};
  const focused=B.attackPreview(b,a,e);
  assert(base.components.water>0);
  assert.equal(focused.components.water,base.components.water);
  assert.equal(focused.components.physical,base.components.physical+8);
  assert(focused.accuracy.parts.some(v=>v.label==='2C'&&v.points===20));
  assert.equal(focused.hpLoss,base.hpLoss,'physical concentration cannot bypass high physical defense');
  e.def=0;
  assert(B.attackPreview(b,a,e).hpLoss>focused.hpLoss);
  console.log('PASS rune-edge retains elemental component and independent physical concentration');
}
function setUp(){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  assert(C.select(s,[s.playerProfile.memberId,'character_mirei',mage]));
  s.location='east';s.gold=5000;s.sequence=1;
  assert(C.buyGear(s,mage,'breaker-hammer','rightHand'));
  assert(C.depart(s,'astaris')&&C.travel(s,'safe',()=>.2)&&C.begin(s));
  const b=s.battle,a=b.units.find(u=>u.id===mage),e=b.units.find(u=>u.side==='enemy');
  b.actor=mage;a.next=1;b.units[0].next=1.1;b.units.find(u=>u.id==='character_mirei').pos=33;
  a.pos=23;e.pos=24;assert(B.selectSkill(b,'skill_knockback'));
  return {s,b,a,e};
}
for(const hitKind of ['survives','direct_fatal','trap_fatal']){
  const {s,b,a,e}=setUp();
  const raw=B.damagePreview(b,a,'action_skill',e.id)[0].damage;
  if(hitKind==='direct_fatal')e.hp=1;
  if(hitKind==='trap_fatal')e.hp=raw+3;
  const before=e.hp;
  const requests=[{op:'campaign_load',data:JSON.parse(C.serialize(s))},
    {op:'preview',kind:'action_skill',target:e.id},{op:'hover_preview',kind:'action_skill',uid:e.id},{op:'view'}];
  const [loaded,p,h,unmodified]=execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:requests.map(x=>JSON.stringify(x)).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000}).trim().split('\n').map(JSON.parse);
  assert(loaded.ok&&p.ok&&h.ok&&unmodified.ok,loaded.error||p.error||h.error);
  assert.deepEqual(loaded.state,unmodified.state);
  const x=p.preview.damagePreview[0],y=h.hover.damagePreview[0], rank=loaded.queue.findIndex(q=>q.id===e.id&&!q.skip)+1;
  assert(rank>0);assert.deepEqual(x.push,y.push);assert.equal(x.removedTurnIfKilled,y.removedTurnIfKilled);
  if(hitKind==='direct_fatal'){
    assert.equal(x.removedTurnIfKilled,rank);assert.equal(x.push,undefined);
  } else {
    assert(x.push.trap);assert.equal(x.removedTurnIfKilled,undefined);
    assert.equal(x.push.removedTurnIfKilled,hitKind==='trap_fatal'?rank:undefined);
  }
  Math.random=()=>0;
  assert(C.act(s,'action_skill',e.id));
  if(x.push) assert.equal(e.pos,x.push.to);
  assert.equal(before-e.hp,x.hpLoss+(x.push?.loss||0));
  console.log('PASS conditional queue removal and push',hitKind);
}
