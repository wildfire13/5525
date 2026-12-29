'use strict';
const assert=require('node:assert/strict');
const B=require('./campaign-battle'),C=require('./campaign'),AP=require('./battle-ap.cjs');
const Field=require('./road-field.cjs'),{Presentation}=require('./battle-presentation.cjs');
const {handle}=require('./bridge.cjs');
const atk='action_attack',move='action_move',skill='action_skill',end='action_end_turn',guard='action_defend';
const current=b=>b.units.find(u=>u.id===b.actor);
function test(name,fn){fn();console.log('PASS',name);}
function fixture(setup=()=>{},apTrial=true){
  const b=B.create({ally:['archer','porter'],enemy:['guard'],deployment:true,apTrial});
  const [a,p,e]=b.units;
  a.pos=23;p.pos=12;e.pos=25;a.next=1;p.next=3;e.next=100;
  setup(b,a,p,e);
  assert(B.begin(b));
  return {b,a,p,e};
}
test('CT slot, gauge, poison, warm carry, unsupported input and no re-roll',()=>{
  const {b,a,p,e}=fixture((s,u)=>{s.commandGauge=0;u.roadPoison=true;u.blindTurns=2;});
  const before=structuredClone(b);
  assert(!B.act(b,move,55));assert.deepEqual(b,before);
  assert(B.act(b,move,24));
  assert.equal(a.ap,1);assert.equal(a.next,1);assert.equal(b.actions,0);
  assert.equal(b.commandGauge,0);assert.equal(a.blindTurns,2);
  assert.equal(B.queue(b)[0].id,a.id);
  assert(!B.act(b,move,23));assert(!B.act(b,skill,e.id));
  assert(B.act(b,atk,e.id,()=>0));
  assert.equal(a.ap,0);assert.equal(a.hp,a.max-Math.floor(a.max/10));
  assert.equal(b.actions,1);assert.equal(b.commandGauge,1);assert.equal(a.blindTurns,1);
  assert.equal(b.actor,p.id);assert.equal(p.ap,2);
  assert(!B.act(b,atk,e.id));assert(B.act(b,end));assert.equal(p.ap,2);
  assert.equal(b.actor,a.id);assert.equal(a.ap,2);
  assert(B.act(b,end));assert.equal(p.ap,4);
  assert(B.act(b,guard));assert.equal(p.ap,3);assert(p.guard);
});
test('order consumes gauge once, combo per committed attack; move undo restores AP',()=>{
  const {b,a,e}=fixture(s=>{s.commandGauge=3;Field.install(s,0);s.units[2].pos=25;});
  assert(B.act(b,'action_order_assault'));assert(!B.act(b,'action_order_assault'));
  assert.equal(a.ap,2);
  assert(B.act(b,move,24));assert(Field.canUndo(b));assert(Field.undo(b));
  assert.equal(b.actor,a.id);assert.equal(current(b).ap,2);assert(!Field.undo(b));
  assert(B.act(b,atk,e.id));assert.equal(current(b).focus.count,1);
  assert(!B.act(b,atk,e.id));assert.equal(current(b).focus.count,1);
  assert(B.act(b,end));assert.equal(b.units[0].focus.count,1);
  assert.equal(b.commandGauge,-1);
});
test('terrain sampled on CT entry only; skipped turn and held skill',()=>{
  const {b,a,p,e}=fixture((s,u,v,w)=>{
    Field.install(s,0);s.field.looted=true;u.pos=14;v.pos=24;w.pos=25;
    u.skipNextTurn=true;v.next=100;
  });
  assert.equal(a.ap,4);assert.equal(b.apTurn.recovery,3);
  assert(B.act(b,skill,e.id));assert.equal(a.ap,2);
  assert(!B.act(b,skill,e.id));assert(B.act(b,end));assert.equal(a.ap,4);
  a.pos=b.field.trap;e.pos=28;assert(B.act(b,end));assert.equal(a.ap,3);
  assert.equal(b.apTurn.max,3);
});
test('stamp reserves once, resolves once, no extra input or MP charge',()=>{
  const {b,a,p,e}=fixture((s,u,v)=>{u.equippedSkill='skill_stamp';u.mp=5;v.next=100;u.pos=24;});
  assert(B.act(b,skill,25));assert(!a.pendingStamp);assert.equal(a.mp,4);
  assert(e.hp<e.max);assert.equal(b.actions,2);assert.equal(a.ap,4);
});
test('enemy movement + attack once; presentation and instant agree',()=>{
  const {b,a,e}=fixture((s,u,v,w)=>{w.pos=26;w.next=2;v.next=50;u.pos=23;});
  const copy=structuredClone(b),player=new Presentation();
  assert(B.act(b,end));assert(a.hp<a.max);assert.equal(e.ap,0);
  assert.equal(b.recentEnemies.length,2);assert.equal(b.actor,a.id);
  assert(player.start(copy,B,()=>B.act(copy,end)));
  assert(player.finish(player.info().id));assert.deepEqual(copy,b);
});
test('bridge: repeat preview, stale playback, same actor and AP reasons',()=>{
  process.env.NATIVE5525_AP_TRIAL='1';
  let v=handle({op:'reset',presentation:true});
  v=handle({op:'presentation_finish',id:v.presentation.id});
  assert.equal(v.ap.current,2);const id=v.ap.actorId;
  const target=v.choices.action_move[0],command={kind:move,target};
  const snap=structuredClone(v.state);
  for(let i=0;i<3;i++){
    const q=handle({op:'preview',...command});assert(q.ok);assert.equal(q.preview.actionCost,1);assert.equal(q.preview.apAfter,1);
  }
  assert.deepEqual(handle({op:'view'}).state,snap);
  const r=handle({op:'act',...command,presentation:true});
  assert(r.ok);assert(!handle({op:'act',...command}).ok);
  v=handle({op:'presentation_finish',id:r.presentation.id});
  assert.equal(v.ap.current,1);assert.equal(v.ap.actorId,id);
  assert(!handle({op:'presentation_finish',id:r.presentation.id}).ok);
  assert.match(v.ap.actions[skill].reason,/AP不足/);assert.deepEqual(v.choices[skill],[]);
  assert(!handle({op:'act',kind:skill,target:'enemy-guard'}).ok);
  assert.equal(handle({op:'view'}).ap.current,1);
  assert(handle({op:'act',kind:end,target:null}).ok);
});
function tutorial(ap,solo=false){
  if(ap)process.env.NATIVE5525_AP_TRIAL=ap===2?'2':'1';else delete process.env.NATIVE5525_AP_TRIAL;
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  const id=s.playerProfile.memberId;
  if(!solo)assert(C.select(s,[id,'character_mirei','character_rio','character_merina','character_shion']));
  assert(C.tutorialAction(s,'intro_done')&&C.accept(s,'astaris-east-0-0',id)&&C.depart(s,'east')&&C.travel(s,'safe',()=>.25));
  return s;
}
test('legacy deployment and mid-turn AP bridge save preserve exact rules',()=>{
  const old=tutorial(false,true);
  process.env.NATIVE5525_AP_TRIAL='1';
  const legacy=C.deserialize(C.serialize(old));
  assert(C.begin(legacy));assert(!legacy.battle.apVersion);
  assert(!C.act(legacy,end));assert(C.act(legacy,move,24));
  const mid=C.deserialize(C.serialize(legacy));assert(!mid.battle.apVersion);assert(!C.act(mid,end));assert(C.act(mid,guard));
  const s=tutorial(true,true);assert(C.begin(s));
  assert(C.act(s,move,24));const before=C.serialize(s);
  delete process.env.NATIVE5525_AP_TRIAL;
  const reloaded=handle({op:'campaign_load',data:before});
  assert(reloaded.ok,reloaded.error);assert.equal(reloaded.ap.current,1);
  assert(!handle({op:'act',kind:move,target:26}).ok);
  assert.deepEqual(handle({op:'campaign_save'}).data,JSON.parse(before));
  assert(handle({op:'act',kind:end}).ok);
  assert.equal(handle({op:'view'}).ap.current,3);
  s.battle.apTurn.used.push('action_move');assert(!C.validate(s).ok);
});
test('skill cooldown, fog and optional heal between movement and turn boundary',()=>{
  const {a,p,b}=fixture((s,u,v)=>{
    u.equippedSkill='skill_heal';u.mp=4;v.pos=22;v.hp-=65;
    s.skillCooldownVersion=1;s.hardThreat={poisonFog:true};u.fogPoison=3;
  });
  assert(B.act(b,skill,p.id));assert.equal(a.ap,1);assert.equal(a.fogPoison,2);
  assert.equal(p.hp,p.max-5);assert.equal(Object.values(a.skillCooldowns)[0],2);
  assert(!B.act(b,skill,p.id));assert(B.act(b,end));
  assert.equal(a.fogPoison,2);assert.equal(Object.values(a.skillCooldowns)[0],1);
});
function play(s,trace,combined,focusChief=true){
  const b=s.battle,stats={inputs:0,ends:0,multi:0,skills:0,enemyAttacks:0,enemyMoves:0};
  while(!b.result){
    assert(++stats.inputs<200);
    const u=current(b);
    let {kind,target}=B.chooseAction(b,u);
    if(u.job==='job_porter'){
      const cells=[...B.paths(b,u,B.moveReach(u)).keys()].filter(p=>p%10>u.pos%10&&B.legal(b,move,p));
      target=cells.sort((a,b)=>b%10-a%10)[0]??null;
      kind=target===null?guard:move;
    }else if(focusChief&&b.banditChiefId&&B.legal(b,atk,b.banditChiefId)){
      kind=atk;target=b.banditChiefId;
    }
    if(!B.legal(b,kind,target)||b.apTurn?.used.length&&kind===guard){kind=end;target=null;}
    const last=combined&&combined[trace.length];
    if(last){assert.deepEqual([kind,target],last.slice(0,2));}
    trace.push([kind,target]);
    if(kind===end)stats.ends++;
    if(kind===skill)stats.skills++;
    if(b.apTurn?.used.length&&kind!==end)stats.multi++;
    if(b.apTurn?.used.includes(kind))stats[kind]=(stats[kind]||0)+1;
    assert(C.act(s,kind,target,last?.[2]===true));
    for(const event of b.recentEnemies){
      if(event.action==='攻撃')stats.enemyAttacks++;
      if(event.action==='移動')stats.enemyMoves++;
    }
    if(stats.inputs<=2||kind===skill||b.result){
      const saved=C.serialize(s);
      assert.equal(C.serialize(C.deserialize(saved)),saved);
    }
  }
  return {...stats,ko:b.units.filter(u=>u.side==='ally'&&u.hp<=0).length,turns:b.actions,outcome:b.resultKind,loss:b.units.filter(u=>u.side==='ally').reduce((n,u)=>n+u.max-u.hp,0)};
}
function route(ap,seed,trace,plan,focusChief=true){
  Math.random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  const s=tutorial(ap);
  assert(C.begin(s));const scout=play(s,trace,plan);
  assert(C.finishBattle(s)&&!C.finishBattle(s)&&C.tutorialAction(s,'camp_seen')&&C.rest(s)&&C.onward(s));
  assert(C.travel(s,'short',()=>0)&&C.deploy(s,s.playerProfile.memberId,44)&&C.begin(s));
  const boss=play(s,trace,plan,focusChief);assert(C.finishBattle(s));assert(!C.finishBattle(s));
  if(s.phase==='arrival'){
    assert(C.arrive(s)&&C.completeQuest(s));assert(!C.completeQuest(s));
    assert(C.validate(C.deserialize(C.serialize(s))).ok);
  }
  return [scout,boss,s.result?.gold,s.result?.quality];
}
test('new tutorial, boss, rewards and optional endTurn parity',()=>{
  const trace=[];
  const old=route(false,1,[]),ap=route(true,1,trace);
  const plan=[];
  for(const [kind,target] of trace){
    if(kind===end&&plan.length&&!plan.at(-1)[2])plan.at(-1)[2]=true;
    else plan.push([kind,target]);
  }
  const fast=route(true,1,[],plan);
  assert.equal(ap[2],old[2]);assert(ap[2]>0);
  assert.deepEqual(fast.slice(2),ap.slice(2));
  for(let i=0;i<2;i++){
    assert.equal(fast[i].inputs,ap[i].inputs-ap[i].ends);
    for(const key of ['loss','turns','skills','outcome','multi'])assert.equal(fast[i][key],ap[i][key]);
  }
  console.log({old,ap,fast});
});
test('rescue pickup, automatic safe wait, real movement and single settlement',()=>{
  const s=C.create();s.completed=1;
  assert(C.accept(s,'north-rescue')&&C.depart(s,'north')&&C.travel(s,'short',()=>.25));
  const b=s.battle,p=b.units.find(u=>u.side==='ally'&&u.job==='job_porter');
  const guards=b.units.filter(u=>u.side==='ally'&&u!==p);
  // Stage a cleared lane. Enter the actor through begin(), not a synthetic AP turn.
  p.next=1;guards.forEach((g,i)=>g.next=2+i);
  assert(C.begin(s));
  b.units.filter(u=>u.side==='enemy').forEach(e=>e.hp=0);
  guards.forEach((g,i)=>g.pos=10+i);p.pos=28;
  for(const pos of [27,25,23,21,20]){
    assert.equal(b.actor,p.id);
    assert(C.act(s,move,pos,true));assert(b.rescue.carried);
    assert.equal(C.serialize(C.deserialize(C.serialize(s))),C.serialize(s));
  }
  assert(b.actions>5);assert.equal(b.resultKind,'breakthrough');
  assert(C.finishBattle(s));assert(!C.finishBattle(s));
});
test('bridge combined end and stale AP token',()=>{
  let v=handle({op:'reset',presentation:true});
  v=handle({op:'presentation_finish',id:v.presentation.id});
  const cmd={kind:move,target:v.choices[move][0],apToken:v.ap.token,endTurn:true};
  const preview=handle({op:'preview',...cmd}).preview;
  assert(preview.endsTurn);assert.deepEqual(preview.targets,[]);
  const accepted=handle({op:'act',...cmd});assert(accepted.ok);assert.equal(accepted.state.actions,1);
  assert(!handle({op:'act',kind:end,apToken:cmd.apToken}).ok);
  assert.equal(accepted.state.actions,1);
});
test('fast archer versus SPD 1 courier: CT rank and attack cap',()=>{
  for(const speed of [10,23,35]){
    const ranks=[false,true].map(apTrial=>{
      const b=B.create({ally:['archer','porter'],enemy:['guard'],deployment:true,apTrial});
      const [a,p,e]=b.units;
      a.pos=23;p.pos=12;e.pos=25;e.next=200;e.max=e.hp=100000;
      a.agi=speed;a.next=100/speed;p.agi=1;p.next=100;
      assert(B.begin(b));
      const rank=B.queue(b,128).findIndex(turn=>turn.id===p.id)+1;
      while(b.actor!==p.id&&b.actions<128){
        assert(B.act(b,atk,e.id,()=>0));
        if(apTrial){
          assert(!B.act(b,atk,e.id));assert(B.act(b,end));
        }
      }
      assert.equal(b.actor,p.id);assert.equal(rank,b.actions+1);
      if(apTrial)assert.equal(p.ap,2);
      return rank;
    });
    assert.equal(ranks[0],ranks[1]);console.log('SPD',speed,'courier first ranks',ranks);
  }
});
test('road cast follows CT, never fires between subactions; one poison and AP payment',()=>{
  const {b,p,e}=fixture((s,u,v,w)=>{
    s.roadCaster=w.id;w.next=2;v.next=80;
  });
  const rank=B.queue(b,128).findIndex(row=>row.queuedAttack);
  assert(rank>0);assert(B.act(b,move,24));
  assert.equal(B.queue(b,128).findIndex(row=>row.queuedAttack),rank);
  assert(b.hardThreat.active);assert(!p.roadPoison);
  for(let i=0;i<rank;i++)assert(B.act(b,end));
  assert.equal(b.hardThreat.resolved,'landed');assert(p.roadPoison);
  assert.equal(e.ap,0);assert.equal(b.log.filter(l=>l.includes('は毒を受けた')).length,1);
});
test('porter move does not complete bridge defense before ending CT slot',()=>{
  const {b,p}=fixture((s,u,v)=>{s.defense={anchor:24,turnsLeft:1};v.next=.5;});
  assert.equal(b.actor,p.id);assert(B.act(b,move,13));
  assert.equal(b.defense.turnsLeft,1);assert(!b.result);
  assert(B.act(b,end));assert.equal(b.defense.turnsLeft,0);
  assert.equal(b.resultKind,'defense');assert(!B.act(b,end));assert(AP.valid(b));
});
// Optional paired benchmark, no production policy or saved play data.
if(process.argv.includes('--compare')){
  for(let seed=1;seed<=12;seed++){
    function compare(trial){
      const trace=[],plan=[],full=route(trial,seed,trace);
      for(const [kind,target] of trace){
        if(kind===end&&plan.length&&!plan.at(-1)[2])plan.at(-1)[2]=true;
        else plan.push([kind,target]);
      }
      const compact=route(trial,seed,[],plan);
      assert.deepEqual(full.slice(2),compact.slice(2));
      for(const i of [0,1]){
        const {inputs,ends,...results}=full[i];
        assert.deepEqual(compact[i],{...results,inputs:inputs-ends,ends:0});
      }
      return [full,compact];
    }
    const legacy=route(false,seed,[]);
    const [plain,combined]=compare(1),[repeat,repeatCombined]=compare(2);
    const standardAI=route(2,seed,[],null,false);
    console.log('PAIRED',JSON.stringify({seed,legacy,plain,combined,repeat,repeatCombined,standardAI}));
  }
}
test('v2: attacks cap at AP, focus caps at two, one CT/poison tick, no repeat skill or tool',()=>{
  const {b,a,e}=fixture((s,u,p,w)=>{
    Field.install(s,0);w.pos=25;w.hp=w.max=5000;p.next=90;u.roadPoison=true;
  },2);
  const hp=a.hp;
  assert(B.act(b,end));assert.equal(a.ap,4);
  const before=a.next;
  for(let i=1;i<=4;i++){
    assert(B.act(b,atk,e.id,()=>0));
    assert.equal(a.focus.count,Math.min(i,2));
    if(i<4){
      assert.equal(a.next,before);assert.equal(a.ap,4-i);assert(AP.valid(b));
      assert.equal(a.hp,hp-Math.floor(a.max/10));
    }
  }
  assert.equal(b.actions,2);assert.equal(a.ap,2);
  assert.equal(a.hp,hp-2*Math.floor(a.max/10));
  assert(B.act(b,end));assert(B.act(b,skill,e.id));
  assert.equal(a.ap,2);assert(!B.act(b,skill,e.id));
  assert(B.act(b,'action_item',a.id));assert(!B.act(b,'action_item',a.id));assert.equal(a.ap,1);
});
test('v2: move twice, stale token, save and resume under changed flags',()=>{
  const s=tutorial(2,true);assert(C.begin(s));assert.equal(s.battle.apVersion,2);
  assert(C.act(s,end));
  const initial=handle({op:'campaign_load',data:C.serialize(s)});
  const req={op:'act',kind:move,target:23,apToken:initial.ap.token};
  const first=handle(req);assert(first.ok,first.error);
  assert(!handle({...req,target:24}).ok);
  assert(handle({...req,target:24,apToken:first.ap.token}).ok);
  const saved=handle({op:'campaign_save'}).data;
  process.env.NATIVE5525_AP_TRIAL='1';
  const loaded=handle({op:'campaign_load',data:saved});
  assert(loaded.ok,loaded.error);assert.equal(loaded.state.apVersion,2);
  assert.equal(loaded.ap.current,2);assert.deepEqual(loaded.ap.used,[move,move]);
  assert(loaded.ap.actions[move].available);assert(handle({op:'act',kind:end}).ok);
  const other=tutorial(true,true);assert(C.begin(other));assert(C.act(other,move,24));
  process.env.NATIVE5525_AP_TRIAL='2';
  const old=handle({op:'campaign_load',data:C.serialize(other)});
  assert.equal(old.state.apVersion,1);assert(!old.ap.actions[move].available);
});
test('v2: enemy repeated attacks, moving twice and presentation parity',()=>{
  for(const pos of [25,29]){
    const {b,e,a}=fixture((s,u,p,w)=>{
      u.pos=24;u.hp=u.max=500;p.pos=10;p.next=90;w.next=2;w.pos=pos;w.mp=0;
    },2);
    const copy=structuredClone(b),player=new Presentation();
    assert(B.act(b,end));assert.equal(b.recentEnemies.length,2);
    assert.equal(e.ap,0);assert.equal(b.actor,a.id);
    if(pos===25)assert(b.recentEnemies.every(r=>r.action==='攻撃'));
    else assert(b.recentEnemies.every(r=>r.action==='移動'));
    assert(player.start(copy,B,()=>B.act(copy,end)));
    assert(player.finish(player.info().id));assert.deepEqual(copy,b);
  }
});
test('v2: 2 attacks per recovered slot, no extra CT or free attack at SPD 10/23/35',()=>{
  for(const speed of [10,23,35]){
    const {a,p,e,b}=fixture((s,u,v,w)=>{
      u.agi=speed;u.next=100/speed;v.agi=1;v.next=100;
      w.next=200;w.max=w.hp=100000;
    },2);
    const first=B.queue(b,128).findIndex(turn=>turn.id===p.id)+1;
    let count=0;
    while(b.actor!==p.id){
      assert(++count<100);assert(B.act(b,atk,e.id,()=>0));
      if(count%2)assert.equal(a.ap,1);
    }
    assert.equal(b.actions+1,first);assert.equal(count,b.actions*2);assert.equal(p.ap,2);
    console.log('SPD v2',speed,'porter rank',first,'shots',count);
  }
});
test('v2: terrain and stamp, charge once; ordinary movement cannot break the reservation',()=>{
  const {a,b,p,e}=fixture((s,u,v,w)=>{
    Field.install(s,0);u.pos=14;s.field.looted=true;
    w.pos=25;u.equippedSkill='skill_stamp';u.mp=5;v.next=3;
  },2);
  assert.equal(a.ap,2);
  assert(B.act(b,skill,15));assert.equal(b.actor,p.id);
  assert(a.pendingStamp);assert.equal(a.ap,0);assert.equal(a.mp,4);
  assert(B.act(b,end));assert(!a.pendingStamp);assert.equal(a.ap,3);
  assert.equal(a.mp,4);assert(e.hp<e.max);
});
test('v2: road warning resolves only once after both attacks',()=>{
  const {b,e,p}=fixture((s,u,v,w)=>{
    w.max=w.hp=1000;w.next=2;s.roadCaster=w.id;v.next=80;
  },2);
  const rank=B.queue(b,128).findIndex(turn=>turn.queuedAttack);
  for(let i=0;i<rank;i++){
    assert(B.act(b,atk,e.id));assert(b.hardThreat.active);
    assert(B.act(b,atk,e.id));
  }
  assert.equal(b.hardThreat.resolved,'landed');assert(p.roadPoison);
  assert.equal(e.ap,0);assert.equal(b.log.filter(l=>l.includes('は毒を受けた')).length,1);
});
test('escort comparison: cleared lane, no extra burden or duplicate settlement',()=>{
  for(const mode of [0,1,2]){
    if(mode)process.env.NATIVE5525_AP_TRIAL=String(mode);
    else delete process.env.NATIVE5525_AP_TRIAL;
    const s=C.create();s.completed=1;
    assert(C.accept(s,'north-rescue')&&C.depart(s,'north')&&C.travel(s,'short',()=>.25));
    const b=s.battle,p=b.units.find(u=>u.side==='ally'&&u.job==='job_porter');
    const guards=b.units.filter(u=>u.side==='ally'&&u!==p);
    p.next=1;guards.forEach((g,i)=>g.next=2+i);assert(C.begin(s));
    b.units.filter(u=>u.side==='enemy').forEach(e=>e.hp=0);
    guards.forEach((g,i)=>g.pos=10+i);p.pos=28;
    const wt=p.carriedWeight;
    let inputs=0,slots=0;
    for(const pos of [27,25,23,21,20]){
      assert.equal(b.actor,p.id);
      if(!b.apTurn?.used.length)slots++;
      assert(C.act(s,move,pos));inputs++;
      if(mode===1&&!b.result){assert(C.act(s,end));inputs++;}
      assert.equal(p.carriedWeight,wt+6);
      assert.equal(C.serialize(C.deserialize(C.serialize(s))),C.serialize(s));
    }
    assert.equal(slots,mode===2?3:5);assert.equal(inputs,mode===1?9:5);
    console.log('escort',mode,'slots',slots,'inputs',inputs);
    assert.equal(b.resultKind,'breakthrough');assert(C.finishBattle(s));assert(!C.finishBattle(s));
  }
});
test('v2: undo last movement only, no free AP or skill reset',()=>{
  const {b}=fixture((s,u,v,w)=>{Field.install(s,0);v.next=90;w.pos=26;},2);
  assert(B.act(b,end));assert(B.act(b,move,24));
  const first=structuredClone(b);
  assert(B.act(b,move,23));assert.equal(current(b).ap,2);
  assert(Field.undo(b));assert.deepEqual(b,first);assert(!Field.undo(b));
  assert.equal(current(b).ap,3);assert(B.act(b,move,23,Math.random,true));
  assert.equal(current(b).ap,4);
});
