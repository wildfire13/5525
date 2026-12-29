'use strict';
const assert=require('node:assert/strict'), C=require('./campaign.js'), B=require('./campaign-battle.js'), D=C.desk;
const hero='character_yuno',porter='character_teo',guard='character_mirei',scout='character_shion',mage='character_merina',reserve='character_rio';
const first='party-1',second='party-2';
function reload(s){return C.deserialize(C.serialize(s));}
function run(s,cmd,...args){assert(D.run(s,cmd,D.view(s).key,...args),cmd);}
function fresh(options={}){
  const s=C.create({returningPlayer:false,...options});
  assert(C.createPlayer(s,{race:'human',job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
  s.characters[hero].inventory={};
  return s;
}
function party(id,light=false){
  const s=fresh();
  if(light){
    Object.assign(s.characters[hero],{xp:100,level:2,statPoints:2,skillPoints:1});
    assert(C.allocate(s,hero,'str',2));
    for(const slot of ['upperBody','lowerBody','feet','accessory1']){
      assert(C.inventoryAction(s,hero,C.equipment(s.characters[hero])[slot],'depositEquipped',null,1,slot,C.inventoryToken(s)));
    }
  }
  const escorts=[guard,scout,mage];
  assert(C.select(s,[hero,...escorts,porter]));
  assert(C.dispatch.splitParty(s,id===first?[porter]:[porter,...escorts]));
  if(id===second)run(s,'focus',id);
  run(s,'accept','astaris-north-2-1');
  run(s,'move','north');run(s,'advance');
  return reload(s);
}
function fight(s){
  const b=s.battle;
  assert(C.begin(s));
  for(let i=0;!b.result;i++){
    assert(i<140);
    const a=b.units.find(u=>u.id===b.actor);
    let action;
    if(a.job==='job_porter'){
      const cells=[...B.paths(b,a,B.moveReach(a,b)).keys()].filter(p=>p%10>a.pos%10&&p!==b.field?.trap);
      const target=cells.sort((l,r)=>r%10-l%10)[0];
      action=target===undefined?{kind:'action_defend',target:null}:{kind:'action_move',target};
    }else action=B.chooseAction(b,a);
    assert(C.act(s,action.kind,action.target));
  }
  assert(['annihilation','breakthrough'].includes(b.resultKind));
}
function delivery(s){
  for(let i=0;s.completed<3;i++){
    assert(i<6);
    const e=D.view(s).pending[0];
    if(e)run(s,'respond',e.partyId,e.id);
    else run(s,'advance');
    s=reload(s);
  }
  return s;
}
function events(s,type){
  return Object.entries(s.bonds||{}).flatMap(([pair,row])=>row.events.filter(e=>e.eventId.startsWith(type+':')).map(e=>({pair,...e})));
}
function win(id){
  let s=party(id);
  const e=D.view(s).pending[0];
  run(s,'respond',id,e.id,'fight');
  fight(D.field(s));
  s=reload(s);
  assert.equal(events(s,'battle').length,0);
  assert(D.finish(s));s=reload(s);
  assert(!D.finish(s));
  const rows=events(s,'battle'),who=[id===first?hero:porter,guard,scout,mage];
  assert.equal(new Set(rows.map(r=>r.pair)).size,6);
  assert.equal(rows.length,6);
  for(const row of rows){
    assert(row.pair.split('|').every(uid=>who.includes(uid)));
    assert.equal(row.eventId,'battle:'+id+':'+e.id);
    assert.equal(row.at,s.worldTime);
  }
  const {pair,...event}=rows[0], [idA,idB]=pair.split('|'),payload={...event,idA,idB};
  const before=C.serialize(s);
  assert.equal(C.recordBondEvent(s,payload,true).added,false);
  assert(C.recordBondEvent(s,payload,true).ok);
  for(const change of [{at:s.worldTime+1},{idA:reserve},{label:'別件'},{eventId:'任意'}]){
    assert(!C.recordBondEvent(s,{...payload,...change},true).ok);
  }
  assert.equal(C.serialize(s),before);
  s=delivery(s);
  assert.deepEqual(events(s,'battle'),rows);
  assert.equal(events(s,'quest').length,6);
  assert(!C.recordBondEvent(s,payload,true).ok);
  console.log('PASS dispatch victory, saved participants, event replay, delivery',id);
}
function routes(light,choice){
  let s=party(first,light);
  const before=C.serialize(s),v=D.view(s),r=v.parties[0],e=v.pending[0],q=r.roadChoices[choice];
  assert.equal(C.serialize(s),before);
  assert.equal(r.roadChoices.short.label,'そのまま進む');
  assert.match(r.roadChoices.safe.label,/時間調整・回避効果なし/);
  assert.equal(q.extraHours,choice==='safe'?(light?2:4):0);
  assert.equal(q.arrivalAt,v.now+r.remaining+q.extraHours);
  run(s,'respond',first,e.id,choice);assert.equal(s.worldTime,v.now);
  assert(!D.run(s,'respond',v.key,first,e.id,choice));
  s=delivery(reload(s));
  const receipt=s.dispatch.parties[0].settlement;
  assert.equal(receipt.arrivedAt,q.arrivalAt);
  assert.equal(receipt.outcome,q.slack<0?'late':'success');
  assert.equal(events(s,'battle').length,0);
  assert.equal(events(s,'quest').length,6);
  assert.match(receipt.quality,/品質S/);
  console.log('PASS no combat',choice,q.arrivalAt,q.slack);
}
const random=Math.random;
try{
  for(const id of [first,second]){
    let seed=2654435761;
    Math.random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
    win(id);
  }
  for(const light of [false,true])for(const choice of ['short','safe'])routes(light,choice);
}finally{Math.random=random;}
const craft={assistantId:reserve,recipeId:'armor-silver-1'},training={memberId:reserve,stat:'str'};
for(const hire of [null,false,true]){
  const options={buriedRecruitIds:[reserve],returningPlayer:true};
  if(hire!==null)options.predecessor={memberId:reserve,name:'先代',hire};
  let s=fresh(options);
  s.warehouse={'north-silver':1};
  s=reload(s);
  let t=reload(s);
  const allowed=hire===true;
  assert.equal(C.view(s).roster.some(x=>x.id===reserve),allowed);
  assert.equal(C.workshopPreview(s,craft).canStart,allowed);
  const old=C.serialize(s),x=C.startTraining(s,training),y=C.startCraft(t,craft);
  assert.equal(x.ok,allowed);assert.equal(y.ok,allowed);
  if(!allowed){
    assert.equal(C.serialize(s),old);assert.equal(C.serialize(t),old);
  }else{
    assert(!C.startTraining(t,training).ok);
    assert(!C.startCraft(s,craft).ok);
    assert(!C.recordBondEvent(t,{idA:hero,idB:reserve,eventId:'new',label:'共闘'}).ok);
    assert(!C.select(t,[hero,reserve]));
    C.tickWorld(t,y.craft.finishAt);
    C.tickWorld(s,x.training.finishAt);
    t=reload(t);s=reload(s);
    assert.equal(s.characters[reserve].trained.str,1);
    assert(C.claimCraft(t,y.craft.id).ok);
    t=reload(t);
    assert(!C.claimCraft(t,y.craft.id).ok);
    assert.equal(t.warehouse['armor-silver-1'],1);
    assert(!t.selected.includes(reserve));
    assert(C.select(t,[hero,reserve]));
  }
  console.log('PASS prior burial and predecessor hire',hire);
}
for(const due of [9,10,11]){
  let s=fresh();
  assert(C.select(s,[hero,guard,scout,mage]));
  Object.assign(s.characters[guard],{hp:0,rescueUntil:due});
  s.worldTime=1;s.battleSelected=[hero,scout,mage];s=reload(s);
  assert(C.depart(s,'north'));assert(C.travel(s,'safe',()=>0.2));
  const retreat=reload(s);assert(C.retreat(retreat));assert.equal(events(reload(retreat),'battle').length,0);
  const old=Math.random;
  try{Math.random=()=>0.2;fight(s);}finally{Math.random=old;}
  assert(C.finishBattle(s));s=reload(s);
  assert.equal(s.worldTime,10);
  assert.equal(s.characters[guard].xp,due<10?0:20);
  const rows=events(s,'battle');
  assert.equal(rows.length,3);
  assert(rows.every(r=>!r.pair.includes(guard)&&r.eventId==='battle:3:1'));
  console.log('PASS single-party retreat, survivors and rescue boundary',due);
}
{
  let s=fresh();
  assert(C.select(s,[hero,porter]));
  assert(C.dispatch.splitParty(s,[porter]));
  run(s,'focus',second);run(s,'move','north');run(s,'advance');
  run(s,'respond',second,D.view(s).pending[0].id,'fight');
  const f=D.field(s);
  assert(C.begin(f));
  for(let n=0;!f.battle.result;n++){
    assert(n<200);assert(C.act(f,'action_defend',null));
  }
  assert.equal(f.battle.resultKind,'defeat');
  assert(D.finish(s));
  s=reload(s);
  assert(!D.finish(s));
  assert.equal(events(s,'battle').length,0);
  console.log('PASS defeat and retry without victory bonds');
}
{
  const s=fresh({buriedRecruitIds:[reserve]});
  s.warehouse={'north-silver':1};
  const cmd=(action,payload)=>({op:'campaign',action,args:[payload]});
  const input=[{op:'campaign_load',data:C.serialize(s)},
    cmd('workshopPreview',craft),cmd('startCraft',craft),cmd('startTraining',training),
    cmd('recordBondEvent',{idA:hero,idB:guard,label:'架空',eventId:'any'}),{op:'campaign_save'}];
  const {spawnSync}=require('node:child_process');
  const proc=spawnSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:input.map(r=>JSON.stringify(r)).join('\n')+'\n',encoding:'utf8',maxBuffer:16*1024*1024,timeout:20000,
    env:{...process.env,NATIVE5525_USER_DATA_DIR:''}});
  assert.equal(proc.status,0,proc.stderr);
  const rows=proc.stdout.trim().split('\n').map(l=>JSON.parse(l));
  assert.deepEqual(rows.map(r=>r.ok),[true,true,false,false,false,true]);
  assert.equal(rows[1].workshopPreview.canStart,false);
  const restored=C.deserialize(JSON.stringify(rows[5].data));
  assert.equal(restored.gold,s.gold);
  assert.deepEqual(restored.warehouse,s.warehouse);
  assert.deepEqual(restored.bonds||{},{});
  console.log('PASS bridge rejects archived assistant, trainee and synthetic bond');
}
for(const id of [first,second]){
  let s=party(id);
  const owner=id===first?hero:porter;
  run(s,'respond',id,D.view(s).pending[0].id,'fight');
  const f=D.field(s);assert(C.begin(f));
  const b=f.battle;b.actor=guard;
  b.units.find(u=>u.id===owner).hp=0;
  assert(C.act(f,'action_defend',null));assert(b.freightFailed&&!b.result);
  s=reload(s);
  const resumed=D.field(s);
  for(const u of resumed.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
  assert(C.act(resumed,'action_defend',null));assert(D.finish(s));
  s=reload(s);assert(!D.finish(s));
  const r=s.dispatch.parties.find(p=>p.id===id).settlement;
  assert.deepEqual([r.outcome,r.freightFailed,r.battleWon,r.battleGold,r.battleXp,r.gold,r.xp],['failed',true,true,8,20,0,0]);
  assert.equal(s.characters[owner].rescueUntil,s.worldTime+24);
  console.log('PASS dispatched carrier KO then victory',id);
}
for(const wipe of [false,true]){
  let s=party(second),p=s.dispatch.parties[1];
  const e=D.view(s).pending[0],hour=s.worldTime,remaining=p.order.done;
  for(const id of wipe?p.selected:[porter])Object.assign(s.characters[id],{roadPoison:true,hp:1});
  run(s,'respond',second,e.id,'fight');
  s=reload(s);p=s.dispatch.parties[1];
  assert(!s.dispatch.encounter&&!p.activeQuest&&p.settlement.freightFailed);
  assert.equal(s.worldTime,hour);assert.equal(s.characters[porter].rescueUntil,hour-remaining+1+24);
  assert.equal(!!s.dispatch.rescue,wipe);assert(!D.finish(s));
  console.log('PASS dispatch poison before deployment, no phantom combat',wipe);
}
