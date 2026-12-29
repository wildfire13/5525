'use strict';
const assert=require('node:assert/strict');
const B=require('./campaign-battle'),C=require('./campaign'),AP=require('./battle-ap.cjs');
const {handle}=require('./bridge.cjs');
const end='action_end_turn',move='action_move',skill='action_skill',line='skill_defense_line';
const active=s=>s.battle.units.find(u=>u.id===s.battle.actor);
function send(r){const v=handle(r);assert(v.ok,v.error);return v;}
function load(s){return send({op:'campaign_load',data:C.serialize(s)});}
function dummy(mode){
  process.env.NATIVE5525_AP_TRIAL=String(mode);
  const s=require('./test-current-fixture.cjs')();s.location='east';s.gold=5000;
  const cmd={op:'campaign',action:'trial',args:['character_merina','breaker-hammer','leftHand']};
  load(s);
  const original=send(cmd);assert(!original.state.apVersion);assert(!original.ap);
  send({op:'campaign',action:'endTrial'});
  // Normal dummies intentionally opt out. Instrument only the constructor for
  // the otherwise dormant AP branch; keep preview, act and trialAct intact.
  const factory=C.trial;
  C.trial=(...args)=>{
    const t=factory(...args);
    AP.init(t.battle,mode);AP.begin(t.battle,active(t));
    return t;
  };
  let v;
  try{v=send(cmd);}finally{C.trial=factory;}
  const action={kind:move,target:v.choices[move][0],endTurn:true};
  const q=send({op:'preview',...action}).preview;
  assert(q.endsTurn);assert.equal(q.apAfter,1);
  const next=send({op:'act',...action,apToken:v.ap.token});
  assert.equal(next.state.actions,1);assert.equal(next.ap.current,3);
  const r=send({op:'act',kind:end,target:null,presentation:true});
  assert.equal(r.presentation.label,'手番終了（AP温存）');
  assert.equal(r.presentation.phase,'settled');assert.deepEqual(r.presentation.voiceEvents,[]);
  assert.equal(send({op:'presentation_finish',id:r.presentation.id}).ap.current,4);
  send({op:'campaign',action:'endTrial'});
  assert.deepEqual(send({op:'campaign_save'}).data,JSON.parse(C.serialize(s)));
  console.log('PASS isolated dummy, AP execution + end, quiet label',mode);
}
const id='character_mirei',target=['character_rio','character_merina'];
function untilMirei(s){
  for(let n=0;n<50&&s.battle.actor!==id;n++)assert(C.act(s,end));
  assert.equal(s.battle.actor,id);
}
function charge(mode,enabled){
  process.env.NATIVE5525_AP_TRIAL=String(mode);
  process.env.NATIVE5525_AP_LINE_CHARGE=enabled?'1':'0';
  Math.random=()=>.25;
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.tutorialAction(s,'intro_done'));
  assert(C.select(s,['character_yuno',id,...target,'character_shion']));
  // Shop fixture only. Use the actual shield and normal tutorial deployment.
  s.location='east';s.gold=5000;
  assert(C.buyGear(s,id,'battleline-shield','leftHand'));s.location='astaris';
  assert(C.accept(s,'astaris-east-0-0','character_yuno')&&C.depart(s,'east')&&C.travel(s,'safe',()=>.2));
  assert(C.deploy(s,target[0],14)&&C.deploy(s,target[1],34)&&C.begin(s));
  untilMirei(s);assert(B.selectSkill(s.battle,line));
  const v=load(s),cmd={kind:skill,target,apToken:v.ap.token};
  assert.equal(v.ap.actions[skill].nextRecoveryBonus,enabled?1:undefined);
  const q=send({op:'preview',...cmd}).preview;
  assert.equal(q.actionCost,2);assert.equal(q.apAfter,0);
  assert.equal(q.nextRecoveryBonus,enabled?1:undefined);
  assert(!handle({op:'act',...cmd,target:[]}).ok);
  assert.deepEqual(send({op:'campaign_save'}).data,JSON.parse(C.serialize(s)));
  send({op:'act',...cmd});assert(!handle({op:'act',...cmd}).ok);
  process.env.NATIVE5525_AP_LINE_CHARGE=enabled?'0':'1';
  const saved=send({op:'campaign_save'}).data;
  const restored=C.deserialize(JSON.stringify(saved));
  assert.equal(restored.battle.units.find(u=>u.id===id).lineCharge,enabled?true:undefined);
  untilMirei(restored);
  assert.equal(active(restored).ap,enabled?3:2);assert(!active(restored).lineCharge);
  const next=load(restored);
  assert.equal(next.ap.current,enabled?3:2);
  assert.equal(next.ap.lineBonus,enabled?1:undefined);
  if(mode===2){
    // After two moves, the bonus alone allows a third input in this CT slot.
    const origin=active(restored).pos;
    const to=next.choices[move].find(pos=>!restored.battle.units.some(u=>u.pos===pos));
    assert(Number.isInteger(to));assert(C.act(restored,move,to)&&C.act(restored,move,origin));
    assert.equal(restored.battle.actor===id,enabled);
    if(enabled){
      assert.equal(active(restored).ap,1);
      assert(C.act(restored,'action_defend'));assert(restored.battle.units.find(u=>u.id===id).guard);
    }
  }else assert(C.act(restored,end));
  untilMirei(restored);
  assert.equal(restored.battle.apTurn.recovery,2);assert.equal(active(restored).ap,mode===2?2:4);
  console.log('PASS shield, one-shot recovery across save',mode,enabled);
}
for(const mode of [1,2]){dummy(mode);charge(mode,false);charge(mode,true);}
