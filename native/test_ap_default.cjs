'use strict';
const assert=require('node:assert/strict');
const {spawnSync}=require('node:child_process');
const B=require('./campaign-battle'),C=require('./campaign');
const {handle}=require('./bridge.cjs');
for(const key of ['NATIVE5525_AP_TRIAL','NATIVE5525_AP_LINE_CHARGE','NATIVE5525_TEST_LEGACY_BALANCE'])
  assert.equal(process.env[key],undefined,key);
const move='action_move',id='character_yuno';
const command=(action,...args)=>({op:'campaign',action,args});
const intro=[
  {op:'campaign_start',returningPlayer:false},
  command('createPlayer',{race:'human',sex:'female',job:'job_porter',name:'ナギ'}),
  command('tutorialAction','intro_done'),command('accept','astaris-east-0-0',id),
  command('depart','east'),command('travel','safe')
];
function run(commands,env={}){
  const proc=spawnSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:commands.map(c=>JSON.stringify(c)).join('\n')+'\n',encoding:'utf8',
    env:{...process.env,...env},maxBuffer:16*1024*1024
  });
  assert.equal(proc.status,0,proc.stderr);
  const rows=proc.stdout.trim().split('\n').map(line=>JSON.parse(line));
  assert.equal(rows.length,commands.length);
  rows.forEach((row,i)=>assert(row.ok,JSON.stringify(commands[i]).slice(0,90)+' '+row.error));
  return rows;
}
const begin=command('begin'),save={op:'campaign_save'},step={op:'act',kind:move,target:24};
const load=data=>({op:'campaign_load',data});
const [deploy,start,q,moved,twice]=run([...intro,begin,{...step,op:'preview'},step,
  {...step,target:26}]).slice(-5);
assert.equal(deploy.state.apVersion,2);
assert.equal(deploy.formationStatus.code,'shortage');
assert.equal(deploy.formationStatus.missingGuards,3);
assert.equal(start.ap.current,2);
assert.equal(start.state.apLineCharge,undefined);
assert.deepEqual(q.preview.formationStatusAfter,moved.formationStatus);
assert.equal(q.preview.formationAfter,moved.formationStatus.formed);
assert.equal(moved.ap.current,1);
assert.equal(q.preview.actionCost,1);
assert.equal(moved.state.actions,start.state.actions);
assert(twice.state.actions>start.state.actions);
assert.equal(twice.state.units.find(u=>u.id===id).pos,26);
console.log('PASS default tutorial via stdio');
for(const [mode,charge,override] of [[0,'1',{}],[1,'0',{NATIVE5525_AP_TRIAL:'2',NATIVE5525_AP_LINE_CHARGE:'1'}],[2,'1',{NATIVE5525_AP_TRIAL:'0'}],[2,'true',{NATIVE5525_AP_TRIAL:'1'}]]){
  const env={NATIVE5525_AP_TRIAL:String(mode),NATIVE5525_AP_LINE_CHARGE:charge};
  const [placed,,acted,mid]=run([...intro,save,begin,step,save],env).slice(-4);
  const [restored,again,restart,after]=run([load(placed.data),begin,load(mid.data),save],override);
  for(const v of [restored,again,acted,restart]){
    assert.equal(v.state.apVersion,mode||undefined);
    assert.equal(v.state.apLineCharge,mode&&charge==='1'?true:undefined);
  }
  assert.deepEqual(after.data,mid.data);
  assert.equal(restart.ap?.current,mode?1:undefined);
  if(!mode){
    const s=C.deserialize(JSON.stringify(after.data));
    for(let n=0;!s.battle.result;n++){
      assert(n<30);
      const b=s.battle,a=b.units.find(u=>u.id===b.actor);
      const cells=[...B.paths(b,a,B.moveReach(a)).keys()].filter(p=>p%10>a.pos%10&&B.legal(b,move,p));
      const target=cells.sort((x,y)=>y%10-x%10)[0];
      assert(C.act(s,target===undefined?'action_defend':move,target??null));
    }
    assert(C.finishBattle(s)&&C.tutorialAction(s,'camp_seen')&&C.rest(s)&&C.onward(s));
    assert(C.travel(s,'short',()=>0));
    assert.equal(s.battle.apVersion,2);
    assert(C.begin(s));assert.equal(s.battle.apVersion,2);
  }
  console.log('PASS deployment and mid-action process restart',mode,charge);
}
function send(r){const v=handle(r);assert(v.ok,v.error);return v;}
for(const [quest,to] of [['old-bridge-defense','south'],['sluice-bell','east'],['north-rescue','north']]){
  const s=C.create();s.completed=1;
  if(quest==='sluice-bell')assert(C.select(s,s.selected.filter(i=>i!=='character_shion')));
  assert(C.accept(s,quest,quest==='sluice-bell'?id:undefined)&&C.depart(s,to));
  assert(C.travel(s,quest==='old-bridge-defense'?'safe':'short',()=>.25));
  const v=send(load(C.serialize(s)));
  assert.equal(v.state.apVersion,2);assert(v.state.deploying);
  assert.equal(v.formationStatus.code,'formed');
  const first=v.queue[0].id;
  const actual=send(begin);
  assert.equal(actual.state.apVersion,2);
  assert.equal(actual.state.actor,first);
  assert.equal(actual.ap.current,2);
  assert.equal(actual.state.apLineCharge,undefined);
  assert.equal(actual.formationStatus.formed,B.formation(actual.state));
  console.log('PASS deployment and first turn',quest,first);
}
const dummy=require('./test-current-fixture.cjs')();dummy.location='east';dummy.gold=5000;
send(load(C.serialize(dummy)));
const trial=send(command('trial','character_merina','breaker-hammer','leftHand'));
assert(!trial.state.apVersion&&!trial.ap);
console.log('PASS shop dummy retains CT');
const b=B.create({ally:['porter','guard','archer','scout'],enemy:['mage'],deployment:true});
const [p,g,a,r]=b.units;
function check(code,n){
  const status=B.formationStatus(b);
  assert.equal(status.code,code);assert.equal(status.missingGuards,n);
  assert.equal(status.formed,B.formation(b));assert(status.reason);
}
p.pos=22;g.pos=24;a.pos=13;r.pos=33;check('formed',0);
r.pos=32;check('position',0);
assert.deepEqual(B.formationStatus(b).candidates,[{pos:33,ids:[r.id]}]);
const repaired=structuredClone(b);
assert(B.deploy(repaired,r.id,33)&&B.formation(repaired));
p.pos=2;check('position',0);
p.pos=22;r.pos=33;r.hp=0;check('shortage',1);assert.deepEqual(B.formationStatus(b).candidates,[]);
a.job='job_porter';check('shortage',2);
p.hp=0;a.hp=0;check('no_porter',2);
console.log('PASS formation boundaries');
// A real second-party encounter with deterministic road roll, no tutorial.
const D=C.desk,R=require('./road-encounters.cjs'),second='party-2';
const s=C.create({returningPlayer:false});
assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
assert(C.select(s,[id,'character_mirei','character_teo']));
assert(C.dispatch.splitParty(s,['character_teo','character_mirei']));
function desk(cmd,...args){assert(D.run(s,cmd,D.view(s).key,...args),cmd);}
desk('focus',second);desk('accept','astaris-north-2-1');desk('move','north');
const token=s.dispatch.parties[1].activeQuest.token;
for(let i=0;i<100;i++){
  s.roadTrial.seed=String(i).padStart(36,'0');
  if(R.roll(s.roadTrial,second,token,'astaris','north',0)<.6)break;
}
desk('advance');
const event=D.view(s).pending.find(e=>e.partyId===second&&e.kind==='road');
desk('respond',second,event.id,'short');
const field=D.field(C.deserialize(C.serialize(s)));
assert.equal(field.battle.apVersion,2);
assert(C.begin(field));assert.equal(field.battle.apVersion,2);
console.log('PASS second-party campaign encounter');
