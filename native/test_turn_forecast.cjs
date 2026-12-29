'use strict';
const assert=require('node:assert/strict'),B=require('./campaign-battle.js'),C=require('./campaign.js');
const forecast=require('./turn-forecast.cjs'),Road=require('./road-field.cjs');
function views(s){
  const data=C.serialize(s);
  const req=[{op:'campaign_load',data},{op:'view'},{op:'campaign_load',data}];
  const out=require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:req.map(r=>JSON.stringify(r)).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000});
  const rows=out.trim().split('\n').map(l=>JSON.parse(l));
  assert.equal(rows.length,3);
  for(const v of rows){
    assert(v.ok,v.error);
    assert.deepEqual(v.queue,B.queue(s.battle));
    assert.deepEqual(v.state,rows[0].state);
    assert.deepEqual(v.allyFirstTurns,rows[0].allyFirstTurns);
    assert.deepEqual(v.threatTargets,rows[0].threatTargets);
    assert.deepEqual(v.escapePreview,rows[0].escapePreview);
    assert.equal(v.threatRank,rows[0].threatRank);
  }
  return rows[0];
}
const feri='character_feri',mirei='character_mirei',shion='character_shion';
function deployment(){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  s.gold=500;
  const id=s.playerProfile.memberId;
  assert(C.select(s,[id,mirei,shion,'character_merina',feri]));
  s.characters[mirei].inventory['swift-boots']=1;
  assert(C.inventoryAction(s,mirei,'swift-boots','equip',null,1,'feet',C.inventoryToken(s)));
  assert(C.accept(s,'astaris-east-0-0',id)&&C.depart(s,'east')&&C.travel(s,'short',()=>0.25));
  return s;
}
{
  const s=deployment(),v=views(s),b=s.battle;
  const entry=id=>forecast(b,B).allyFirstTurns.entries.find(e=>e.id===id);
  assert.deepEqual(v.threatTargets,[]);
  assert.equal(v.queue.length,10);assert.equal(v.allyFirstTurns.limit,128);
  assert.equal(v.allyFirstTurns.entries.find(e=>e.id===feri).rank,97);
  assert.equal(B.deploymentHoverSummary(b,feri,1).turnRank,97);
  assert.equal(v.deployment[mirei].moveReach,3);
  assert.equal(v.deployment[mirei].normalReach,1);
  assert(B.deploymentHoverSummary(b,mirei,1).reachableEnemies.includes('enemy-scout-2'));
  const a=b.units.find(u=>u.id===shion);
  for(const spd of [23,35]){
    a.agi=spd;a.next=100/spd;a.skipNextTurn=true;
    const before=structuredClone(b),old=Math.random;
    try{
      Math.random=()=>{throw Error('RNG advanced');};
      const turns=B.queue(b,128);
      assert(turns[0].skip);
      assert.equal(entry(shion).rank,turns.findIndex(t=>t.id===shion&&!t.skip)+1);
      assert.deepEqual(before,b);
    }finally{Math.random=old;}
  }
  a.next=500;
  assert.equal(entry(shion).status,'outside');assert.equal(entry(shion).rank,null);
  a.hp=0;assert.equal(entry(shion),undefined);
  b.result='finished';assert.equal(entry(feri).status,'unavailable');
  console.log('PASS deployment, SPD 1/23/35, skip, KO, ceiling, read purity and bridge reload');
}
function scene(field){
  const b=B.create({ally:['guard','porter','scout'],enemy:['guard','archer','mage'],deployment:true});
  if(field)Road.install(b,0);
  b.difficulty='hard';b.units.forEach((u,i)=>u.next=i+1);
  const a=b.units[0],c=b.units[5];b.roadCaster=c.id;c.next=50;
  assert(B.begin(b));
  a.pos=23;c.pos=24;a.activeSkills=['skill_knockback'];a.mp=10;a.attackWeapons=[{atk:22,reach:1}];
  b.hardThreat.cells=[23,24,33];
  return {a,b,c};
}
for(const field of [true,false]){
  const {a,b,c}=scene(field),slow=b.units[1],other=b.units[2];
  slow.pos=33;slow.skipNextTurn=true;other.pos=12;c.next=2.5;
  const initial=structuredClone(b);
  let calls=0;
  const {threat,turns}=forecast(b,{queue(...args){calls++;return B.queue(...args);}});
  assert.equal(calls,1);assert.deepEqual(b,initial);
  assert.equal(threat.threatRank,3);assert(turns[1].skip);
  const targets=()=>forecast(b,B).threat.threatTargets;
  assert.deepEqual(threat.threatTargets.map(t=>[t.id,t.pos,t.rank,t.timing]),
    [[a.id,23,1,'before'],[slow.id,33,turns.findIndex(t=>t.id===slow.id&&!t.skip)+1,'after']]);
  slow.next=500;assert.equal(targets()[1].status,'outside');assert.equal(targets()[1].timing,'unknown');
  slow.hp=0;assert.equal(targets().length,1);
  c.next=500;assert.equal(targets()[0].timing,'unknown');
  c.hp=0;assert.deepEqual(targets(),[]);
  c.hp=1;b.hardThreat.active=false;assert.deepEqual(targets(),[]);
  b.hardThreat.active=true;b.result='finished';assert.deepEqual(targets(),[]);
  console.log('PASS current area, skipped turn, both limits, death and interruption',field);
}
for(const field of [true,false]){
  const {a,b,c}=scene(field),initial=structuredClone(b),old=Math.random;
  let p;
  try{
    Math.random=()=>{throw Error('RNG advanced');};
    p=B.escapePreview(b,a);
    assert.deepEqual(b,initial);
  }finally{Math.random=old;}
  assert(p.castRank>20);assert.equal(forecast(b,B).threat.threatRank,p.castRank);
  assert.equal(B.queue(b,128)[p.castRank-1].queuedAttack,p.castRank);
  assert.equal(p.canCancel,field);
  assert(p.safeCells.length);
  for(const cell of p.safeCells){
    const copy=structuredClone(b);
    assert(B.legal(copy,'action_move',cell));assert(B.act(copy,'action_move',cell));
    assert.equal(copy.units[0].pos,cell);assert(!copy.hardThreat.cells.includes(cell));
  }
  for(const [kind,item] of [['action_stun_grenade','stun-grenade'],['action_caltrops','caltrops']]){
    const copy=structuredClone(b);
    copy.itemInventories={[a.id]:{[item]:1}};
    const listed=B.escapePreview(copy,copy.units[0]).cancelCandidates.some(x=>x.kind===kind);
    assert.equal(listed,field||kind==='action_stun_grenade');
    assert(B.act(copy,kind,c.id));
    assert.equal(copy.hardThreat.resolved==='interrupted',listed);
  }
  c.next=500;
  assert.equal(forecast(b,B).threat.threatRankStatus,'outside');
  assert.equal(B.escapePreview(b,a).castRank,null);
  c.hp=0;assert.equal(forecast(b,B).threat.threatRankStatus,'unavailable');
  console.log('PASS cast rank, legal escapes, outside, caster KO',field,p.castRank);
}
{
  const {a,b,c}=scene(true);
  const before=forecast(b,B);
  assert(B.act(b,'action_move',33));assert(Road.undo(b));assert.deepEqual(forecast(b,B),before);
  const wall=structuredClone(b);wall.field.walls.push(25);
  assert(B.escapePreview(wall,wall.units[0]).canCancel);
  assert(B.act(wall,'action_skill',c.id,()=>0));assert.equal(wall.hardThreat.resolved,'interrupted');
  const miss=structuredClone(b);assert(B.act(miss,'action_skill',c.id,()=>0.99));assert(miss.hardThreat.active);
  assert(B.act(b,'action_skill',c.id,()=>0));assert.equal(b.hardThreat.resolved,'interrupted');
  assert.equal(forecast(b,B).threat.threatRank,null);
  console.log('PASS Undo, wall collision ON, miss and successful push');
}
{
  const s=require('./test-current-fixture.cjs')();
  const savedRandom=Math.random;Math.random=()=>0.2;
  try{
    let seed=0;
    const rng=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
    assert(C.depart(s,'east')&&C.travel(s,'short',rng)&&C.begin(s));
    for(let i=0;!s.battle.result;i++){
      assert(i<200);
      const b=s.battle,a=b.units.find(u=>u.id===b.actor);
      let {kind,target}=B.chooseAction(b,a);
      if(a.job==='job_porter'){
        const pos=[...B.paths(b,a).keys()].filter(p=>p%10>a.pos%10&&B.legal(b,'action_move',p)).sort((l,r)=>r%10-l%10)[0];
        if(pos!==undefined){kind='action_move';target=pos;}
      }
      assert(C.act(s,kind,target),JSON.stringify([a.id,kind,target]));
    }
    assert(C.finishBattle(s)&&C.rest(s)&&C.onward(s)&&C.travel(s,'short',rng)&&C.begin(s));
    assert(!s.battle.field&&s.battle.hardThreat.active);
    const v=views(s);
    const exposed=s.battle.units.filter(u=>u.side==='ally'&&u.hp>0&&s.battle.hardThreat.cells.includes(u.pos));
    assert(exposed.length);
    assert.deepEqual(v.threatTargets.map(t=>t.id),exposed.map(u=>u.id));
    for(const t of v.threatTargets){
      assert.equal(t.rank,v.allyFirstTurns.entries.find(e=>e.id===t.id).rank);
      assert.equal(t.timing,t.rank===null?'unknown':t.rank<v.threatRank?'before':'after');
    }
    console.log('bridge targets',JSON.stringify(v.threatTargets));
    assert.equal(v.threatRankStatus,'predicted');
    assert(v.threatRank>1);
    assert.equal(v.escapePreview.castRank,v.threatRank);
    assert(v.escapePreview.safeCells.every(cell=>v.choices.action_move.includes(cell)));
    console.log('PASS non-field campaign second leg bridge restoration',v.threatRank,v.escapePreview.safeCells.length);
  }finally{Math.random=savedRandom;}
}
