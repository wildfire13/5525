'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign'), B=require('./campaign-battle'), Field=require('./road-field.cjs');
const {capture}=require('./battle-presentation.cjs');
const porter=b=>b.units.find(u=>u.side==='ally'&&u.job==='job_porter');
const guards=b=>b.units.filter(u=>u.side==='ally'&&u.job!=='job_porter');
const enemy=b=>b.units.find(u=>u.side==='enemy');
const s=C.create();
s.completed=1;
assert(C.accept(s,'north-rescue')&&C.depart(s,'north')&&C.travel(s,'short',()=>.25)&&C.begin(s));
// Stage the last pickup. Use the real pickup, CT and weight rules.
const b=s.battle,p=porter(b);
for(const u of b.units)if(u.side==='enemy')u.hp=0;
guards(b).forEach((u,i)=>{u.next=1+i;u.pos=10+i;});
p.pos=28;p.next=0;b.actor=p.id;
assert(C.act(s,'action_move',27));
assert(b.rescue.carried&&b.actor===p.id);
assert(b.actions>1);
b.commandGauge=0;
const guard=guards(b)[0];
guard.slowTurns=2;
guard.blindTurns=2;
guard.hawkTurns=2;
const saved=C.serialize(s);
assert.equal(C.serialize(C.deserialize(saved)),saved);
function stop(name,setup,verify=()=>{}){
  const t=C.deserialize(saved),board=t.battle,g=guards(board)[0];
  g.next=porter(board).next+.1;
  guards(board).slice(1).forEach((u,i)=>u.next=g.next+1+i);
  setup(board,g);
  const n=board.actions,hp=g.hp;
  assert(C.act(t,'action_move',25));
  assert.equal(board.actor,g.id,name);
  assert.equal(board.actions,n+1,name);
  verify(board,g,hp);
  console.log('PASS stop',name);
}
stop('enemy',board=>{enemy(board).hp=1;enemy(board).pos=49;enemy(board).next=999;});
stop('road poison',(board,g)=>g.roadPoison=true,(board,g,hp)=>assert.equal(g.hp,hp-Math.floor(g.max/10)));
stop('porter poison',board=>porter(board).roadPoison=true);
stop('fog',(board,g)=>{board.hardThreat={poisonFog:true};g.fogPoison=2;},(board,g,hp)=>{
  assert(B.act(board,'action_defend',null));assert(g.hp<hp);assert.equal(g.fogPoison,1);
});
stop('trap on route',board=>{Field.install(board,0);board.field.trap=23;});
stop('no exit',board=>{Field.install(board,1);board.field.walls=[0,10,20,30,40];},
  board=>assert(![...B.paths(board,porter(board)).keys()].some(cell=>cell%10===0)));
stop('ally forces detour',(board,g)=>g.pos=23);
stop('not carried',board=>{board.rescue.carried=false;delete board.rescue.carrierId;});
stop('pending skip',board=>porter(board).skipNextTurn=true);
stop('other porter',(board,g)=>g.job='job_porter');
{const t=C.deserialize(saved);delete t.battle.rescue;assert(C.act(t,'action_move',25));assert.equal(t.battle.resultKind,'annihilation');}
// Park one guard in the lane for a manual control. Defense has no
// positional effect. Restore its position before comparing entire saves.
const manual=C.deserialize(saved);
let waits=0;
for(const cell of [25,23,21,20]){
  const control=manual.battle,blocker=guards(control)[0],home=blocker.pos;
  if(cell!==20)blocker.pos=20;
  assert(C.act(manual,'action_move',cell));
  while(control.actor&&control.actor!==p.id){
    assert(++waits<100);assert(C.act(manual,'action_defend',null));
  }
  blocker.pos=home;
  const {ok,frames}=capture(b,B,()=>C.act(s,'action_move',cell));
  assert(ok);assert.deepEqual(frames.map(f=>f.phase),['action','move','settled']);
  assert.equal(b.actor,cell===20?null:p.id);
  assert.equal(Field.undo(b),false);
  assert.equal(C.serialize(s),C.serialize(manual));
  assert.equal(C.serialize(C.deserialize(C.serialize(s))),C.serialize(s));
}
assert(waits>0);
assert.equal(b.commandGauge,3);
for(const key of ['slowTurns','blindTurns','hawkTurns'])assert.equal(guard[key],undefined);
assert.equal(b.resultKind,'breakthrough');
assert(C.finishBattle(s)&&C.finishBattle(manual));
assert.equal(C.serialize(s),C.serialize(manual));
const reload=C.deserialize(C.serialize(s));
assert(!C.finishBattle(reload));assert.equal(C.serialize(reload),C.serialize(s));
console.log('PASS manual/auto parity, presentation, CT, reload, Undo and settlement. Defends:',waits,'-> 0');

// Godot's real bridge must not persist a partial batch or replay its waits.
function bridge(requests){
  return require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:requests.map(r=>JSON.stringify(r)).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000
  }).trim().split('\n').map(JSON.parse);
}
const load={op:'campaign_load',data:JSON.parse(saved)},save={op:'campaign_save'};
const move={op:'act',kind:'action_move',target:25,presentation:true,batchPresentation:true};
const undo={op:'campaign',action:'undoMove'};
const [start,first,locked,repeat,ack,stale,denied,after]=bridge([load,move,save,move,
  {op:'presentation_next',id:1,index:0,through:2},{op:'presentation_finish',id:1},undo,save]);
assert(start.ok&&first.ok&&!locked.ok&&!repeat.ok&&ack.ok&&!stale.ok&&!denied.ok&&after.ok);
assert.equal(ack.state.actor,p.id);
assert(ack.state.actions>start.state.actions+1);
const closed=bridge([load,move,{op:'presentation_finish',id:1},save]);
assert(closed[2].ok);
assert.deepEqual(closed[3].data,after.data);
const restarted=bridge([{...load,data:after.data},undo,save]);
assert(restarted[0].ok&&!restarted[1].ok);
assert.deepEqual(restarted[2].data,after.data);
console.log('PASS bridge repeated input, save lock, early close, stale ACK and fresh process');
