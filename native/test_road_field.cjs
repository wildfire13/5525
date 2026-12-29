'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),B=require('./campaign-battle'),F=require('./road-field.cjs');
const save=s=>C.deserialize(C.serialize(s));
function setup(trained,index=1){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  const id=s.playerProfile.memberId;
  assert(C.select(s,[id,'character_mirei','character_shion','character_merina','character_rio']));
  // Controlled post-opening offer, not a playthrough of the first two deliveries.
  s.completed=2;s.boardRound=2;s.sequence=index?0:1;
  if(trained){
    Object.assign(s.characters[id],{level:2,xp:100,statPoints:2,skillPoints:1});
    assert(C.allocate(s,id,'str',2));
  }
  const q=C.board(s)[0];
  assert(C.accept(s,q.id,id)&&C.depart(s,q.to));
  return save(s);
}
function action(b,a){
  if(a.job==='job_porter'){
    const options=[...B.paths(b,a,B.moveReach(a)).keys()].filter(p=>p%10>a.pos%10&&p!==b.field.trap).sort((p,q)=>q%10-p%10);
    if(options.length)return {kind:'action_move',target:options[0]};
    return {kind:'action_defend',target:null};
  }
  return B.chooseAction(b,a);
}
function run(trained,idx,seed){
  const draw=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  Math.random=draw;
  let s=setup(trained,idx),data=[];
  for(let n=0;n<2;n++){
    assert(C.travel(s,'safe',draw));assert.equal(s.battle.field.index,idx+n*2);
    assert(C.chooseFormation(s,'convoy'));assert.equal(s.battle.units[0].pos,22);
    assert(C.chooseFormation(s,'flank'));assert.equal(s.battle.units[0].pos,24);
    s=save(s);assert(C.begin(s));
    const b=s.battle;let progress=0,attacks=0;
    const rank=B.queue(b,100).find(t=>t.queuedAttack)?.queuedAttack;
    for(let i=0;i<120&&!b.result;i++){
      const a=b.units.find(u=>u.id===b.actor);
      const {kind,target}=action(b,a);
      if(a.job==='job_porter'&&kind==='action_move')progress++;
      if(kind==='action_attack'||kind==='action_skill')attacks++;
      assert(C.act(s,kind,target),[a.id,kind,target]);
    }
    assert(b.result);
    data.push([b.field.index,b.resultKind,b.units[0].hp,progress,attacks,rank,b.hardThreat?.resolved]);
    if(b.failure)return {failed:true,data};
    s=save(s);assert(C.finishBattle(s));
    if(!n){assert(C.rest(s)&&C.onward(s));}
  }
  assert(C.arrive(s)&&C.completeQuest(s));assert(!C.completeQuest(s));
  return {data,receipt:s.result.outcome,gold:s.result.gold};
}
for(const trained of [false,true])for(const idx of [0,1]){
  const runs=[1,2,3].map(seed=>run(trained,idx,seed));
  assert(runs.every(r=>!r.failed&&r.data.every(d=>d[2]>0&&d[3]>0&&d[4]>0)));
  console.log('HARD',trained,idx,JSON.stringify(runs));
}
// Controlled legal action boundaries independent of campaign RNG.
function fixture(index=0){
  const b=B.create({ally:['guard','porter','scout'],enemy:['guard','archer','mage'],deployment:true});
  F.install(b,index);b.difficulty='hard';
  b.units.forEach((u,i)=>u.next=i+1);
  b.roadCaster=b.units[5].id;
  assert(B.begin(b));
  return b;
}
{
  const b=fixture(),before=structuredClone(b);
  assert(B.act(b,'action_move',23));assert(F.canUndo(b));
  assert(!F.canUndo(structuredClone(b)));
  assert(F.undo(b));assert.deepEqual(b,before);assert(!F.undo(b));
  for(const pos of [14,25]){
    const s=fixture(),a=s.units[0];a.hp-=15;
    const risk=B.moveOptions(s,a,[pos])[pos].hazard,hp=a.hp;
    assert(B.act(s,'action_move',pos));assert(!F.canUndo(s));
    assert.equal(a.pos,risk.to);assert.equal(a.hp,hp+(risk.heal||0)-(risk.loss||0));
  }
  const z=fixture();z.units[0].pos=23;z.units[1].pos=24;
  assert.equal(F.hazard(z,z.units[0],25).loss,12);
  console.log('PASS clean undo / reload / pickup / trap / collision');
}
{
  const b=fixture(2),[a,,,e,f]=b.units;
  e.pos=25;f.pos=14;a.attackWeapons=[{atk:25,reach:1}];
  const p=B.attackPreview(b,a,e);
  for(const count of [1,2]){
    b.actor=a.id;a.next=1;
    assert(B.act(b,'action_attack',e.id,()=>.999));
    assert.equal(e.hp,e.max);assert.equal(a.focus.count,count);
    const next=B.attackPreview(b,a,e);
    assert(next.damage>p.damage&&next.accuracy.percent>p.accuracy.percent);
  }
  b.actor=a.id;a.next=1;assert(B.act(b,'action_attack',f.id,()=>.999));
  assert.equal(F.chain(a,e),0);assert.equal(F.chain(a,f),1);
  console.log('PASS two misses increase damage and accuracy / switch');
}
for(const kind of ['action_caltrops','action_skill','action_attack']){
  const b=fixture(),a=b.units[0],t=b.units[5];
  a.pos=23;t.pos=24;
  a.activeSkills=['skill_knockback'];a.mp=10;a.attackWeapons=[{atk:22,reach:1}];
  b.itemInventories={[a.id]:{caltrops:1}};
  const turn=B.queue(b,100).findIndex(q=>q.id===t.id);
  assert(turn>0);assert.equal(B.queue(b,100)[turn].queuedAttack,turn+1);
  if(kind==='action_attack')t.hp=1;
  assert(B.act(b,kind,t.id,()=>0),kind);
  assert.equal(b.hardThreat.resolved,kind==='action_attack'?'caster_defeated':'interrupted');
  assert(!B.queue(b,100).some(q=>q.queuedAttack));
  if(kind==='action_skill')assert.equal(t.pos,26);
  console.log('PASS CT rank / cancel',kind);
}
{
  const b=fixture();b.commandGauge=3;b.units[2].next=5.5;
  const prev=structuredClone(b),delta=B.orderDelta(b,'action_order_march');
  assert.deepEqual(b,prev);assert(delta.some(d=>d.id==='scout'&&d.delta>0));
  assert(B.act(b,'action_order_march',null));assert(b.units[2].next<b.units[3].next);
  console.log('PASS march delta matches CT');
}
{
  const s=setup(false,1);
  assert(C.travel(s,'safe',()=>.2)&&C.begin(s));
  const b=s.battle,a=b.units.find(u=>u.id===b.actor);
  // Approach the trap from the left with no intervening enemy.
  const dest=b.field.trap-1,occupant=b.units.find(u=>u.pos===dest);
  if(occupant)occupant.pos=a.pos;
  a.pos=dest;
  const requests=[{op:'campaign_load',data:JSON.parse(C.serialize(s))},
    {op:'preview',kind:'action_move',target:b.field.trap,previewKind:'action_attack'},{op:'view'}];
  const output=require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:requests.map(r=>JSON.stringify(r)).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000});
  const [before,move,after]=output.trim().split('\n').map(r=>JSON.parse(r));
  assert(before.ok&&move.ok&&after.ok, before.error||move.error);
  assert.deepEqual(before.state,after.state);
  const ghost=move.preview.units.find(u=>u.id===a.id);
  assert(C.act(s,'action_move',b.field.trap));
  assert.equal(ghost.pos,a.pos);assert.equal(ghost.hp,a.hp);assert(!F.canUndo(b));
  console.log('PASS bridge trap forecast matches actual position and HP');
}
for(const blocked of [false,true]){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  const mage='character_merina';
  assert(C.select(s,[s.playerProfile.memberId,'character_mirei',mage]));
  s.location='east';s.gold=5000;s.sequence=1;
  assert(C.buyGear(s,mage,'breaker-hammer','rightHand'));
  assert(C.depart(s,'astaris')&&C.travel(s,'safe',()=>.2)&&C.begin(s));
  const b=s.battle,a=b.units.find(u=>u.id===mage),e=b.units.find(u=>u.side==='enemy');
  b.actor=mage;a.next=1;b.units[0].next=1.1;
  b.units.find(u=>u.id==='character_mirei').pos=33;
  a.pos=blocked?13:23;e.pos=blocked?14:24;
  assert(B.selectSkill(b,'skill_knockback'));
  const rows=[{op:'campaign_load',data:JSON.parse(C.serialize(s))},
    {op:'preview',kind:'action_skill',target:e.id},{op:'hover_preview',kind:'action_skill',uid:e.id}];
  const [view,projection,hover]=require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:rows.map(r=>JSON.stringify(r)).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000}).trim().split('\n').map(r=>JSON.parse(r));
  assert(view.ok&&projection.ok&&hover.ok,view.error||projection.error);
  const hit=projection.preview.damagePreview[0],hp=e.hp;
  assert.deepEqual(hover.hover.damagePreview[0].push,hit.push);
  assert.equal(hit.push.wall,blocked);assert.equal(hit.push.interruptsCast,false);
  assert.equal(hit.push.loss,blocked?8:6);
  Math.random=()=>0;
  assert(C.act(s,'action_skill',e.id));
  assert.equal(e.pos,hit.push.to);assert.equal(hp-e.hp,hit.hpLoss+hit.push.loss);
  console.log('PASS hammer hover, preview and action',blocked?'collision':'trap',e.pos,hp-e.hp);
}
for(const [name,from,to] of [['rock15',13,14],['rock35',33,34],['edge',18,19],['occupied',11,12],['miss',13,14],['lethal',13,14]]){
  const b=fixture(),a=b.units[0],t=b.units[5];
  a.pos=from;t.pos=to;
  a.activeSkills=['skill_knockback'];a.mp=10;a.attackWeapons=[{atk:22,reach:1}];
  if(name==='occupied')b.units[1].pos=13;
  if(name==='miss')a.blindTurns=1;
  const hp=t.hp;
  const info=B.pushImpact(b,a,t);
  assert.equal(info.wall,!['edge','occupied'].includes(name));
  assert.equal(info.interruptsCast,info.wall);
  if(name==='lethal'){
    const probe=structuredClone(b);assert(B.act(probe,'action_skill',t.id,()=>0));
    t.hp=hp-probe.units[5].hp;assert(!B.pushImpact(b,a,t,8).interruptsCast);
  }
  assert(B.act(b,'action_skill',t.id,()=>name==='miss'?.999:0));
  assert.equal(t.pos,to);
  if(name==='miss')assert.equal(t.hp,hp);
  assert.equal(b.hardThreat.resolved,name.startsWith('rock')?'interrupted':name==='lethal'?'caster_defeated':null,name);
  console.log('PASS wall interrupt',name);
}
{
  const s=setup(false,0),mage='character_merina';
  s.gold=5000;
  // Controlled formation fixture, second leg uses the campaign caster and rock at 26.
  const c=s.characters[mage];c.weapon='breaker-hammer';
  assert(C.travel(s,'safe',()=>.2)&&C.begin(s));
  for(const u of s.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
  assert(C.act(s,'action_defend',null)&&C.finishBattle(s)&&C.onward(s));
  assert(C.travel(s,'short',()=>.2)&&C.begin(s));
  const b=s.battle,a=b.units.find(u=>u.id===mage),e=b.units.find(u=>u.id===b.roadCaster);
  assert(b.field.walls.includes(26)&&e);
  b.actor=mage;a.next=1;
  for(const [unit,cell] of [[a,24],[e,25]]){
    const other=b.units.find(u=>u.pos===cell);if(other)other.pos=unit.pos;unit.pos=cell;
  }
  assert(B.selectSkill(b,'skill_knockback'));
  const rows=[{op:'campaign_load',data:JSON.parse(C.serialize(s))},{op:'preview',kind:'action_skill',target:e.id},
    {op:'hover_preview',kind:'action_skill',uid:e.id}];
  const [loaded,p,h]=require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:rows.map(JSON.stringify).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000}).trim().split('\n').map(JSON.parse);
  assert(loaded.ok&&p.ok&&h.ok,loaded.error||p.error||h.error);
  const push=p.preview.damagePreview[0].push;
  assert(push.wall&&push.interruptsCast);
  assert.deepEqual(push,h.hover.damagePreview[0].push);
  assert(loaded.escapePreview.canCancel);
  assert(C.act(s,'action_skill',e.id));
  assert.equal(save(s).battle.hardThreat.resolved,'interrupted');
  console.log('PASS real stage two caster, bridge preview, hover, action and reload');
}
