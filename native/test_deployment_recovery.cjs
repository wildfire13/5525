'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js'),D=C.desk;
const Y='character_yuno',M='character_mirei',T='character_teo',B='party-2';
const save=s=>C.serialize(s),reload=s=>C.deserialize(save(s));
const quote=(s,owner,item,target)=>C.deploymentRecoveryOptions(s).find(q=>q.ownerId===owner&&q.itemId===item&&q.targetId===target);
const act=(s,q)=>C.deploymentRecovery(s,q.ownerId,q.itemId,q.targetId,q.token);
const unit=(s,id)=>s.battle.units.find(u=>u.id===id);
function fixture(){const s=C.create();s.characters[Y].hp=65;s.characters[Y].roadPoison=true;s.characters[M].inventory={potion:2,ether:1};s.characters[M].mp=0;assert(C.depart(s,'east'));assert(C.travel(s,'short',()=>0));return s;}
{
 let s=fixture(),initial=save(s),q=quote(s,M,'potion',Y);assert.equal(q.before,21);assert.equal(q.after,76);assert(q.curesPoison);assert.equal(save(s),initial);
 // Quotes cannot survive a reload; nothing happens on a stale request.
 let copy=reload(s);assert(!act(copy,q));assert.equal(save(copy),initial);
 const clock=s.worldTime,j=s.journey.hours,positions=s.battle.units.map(u=>[u.id,u.pos]),enemies=structuredClone(s.battle.units.filter(u=>u.side==='enemy')),actions=s.battle.actions;
 assert(act(s,q));assert.equal(s.characters[M].inventory.potion,1);assert.equal(s.battle.itemInventories[M].potion,1);assert.equal(s.characters[Y].hp,76);assert.equal(unit(s,Y).hp,76);assert(!s.characters[Y].roadPoison&&!unit(s,Y).roadPoison);assert.equal(s.worldTime,clock);assert.equal(s.journey.hours,j);assert.equal(s.battle.actions,actions);assert.deepEqual(s.battle.units.map(u=>[u.id,u.pos]),positions);assert.deepEqual(s.battle.units.filter(u=>u.side==='enemy'),enemies);
 const after=save(s);assert(!act(s,q));assert.equal(save(s),after);assert(!quote(s,M,'stun-grenade',Y));
 s=reload(s);assert.equal(save(s),after);const e=quote(s,M,'ether',M);assert(e);assert(act(s,e));assert.equal(s.characters[M].inventory.ether,undefined);assert.equal(s.battle.itemInventories[M].ether,0);assert.equal(unit(s,M).mp,s.characters[M].mp);
 // Changing deployment membership must not refill consumed items.
 const pos=unit(s,M).pos;assert(C.deployment_assign(s,M,null));assert(C.deployment_assign(s,M,pos));assert.equal(s.battle.itemInventories[M].potion,1);assert.equal(s.battle.itemInventories[M].ether,0);
 const pending=quote(s,M,'potion',Y);assert(C.begin(s));assert.deepEqual(C.deploymentRecoveryOptions(s),[]);if(pending)assert(!act(s,pending));
 console.log('PASS single party: exact recovery, poison, MP, positions, clock, stale/load, redeployment, no combat action');
}
{
 const s=fixture();const max=C.stats(s.characters[Y]).max;s.characters[Y].hp=max;unit(s,Y).hp=max;
 const full=quote(s,M,'potion',Y);assert(full&&full.before===full.after&&full.curesPoison);assert(act(s,full));assert(!quote(s,M,'potion',Y));
 console.log('PASS full HP poison can be cured; healthy full HP cannot consume potion');
}
{
 let s=C.create({returningPlayer:false});assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));assert(C.tutorialAction(s,'intro_done'));
 const run=(cmd,...args)=>assert(D.run(s,cmd,D.view(s).key,...args),cmd);
 run('split',T);s.characters[T].inventory.potion=2;s.characters[T].hp=50;s.characters[T].roadPoison=true;run('accept','astaris-west-0-1');run('focus',B);run('accept','astaris-east-0-0');run('move','east');run('advance');run('respond',B,1,'fight');
 const old=save(s),q=quote(s,T,'potion',T);assert(q&&q.before===6);assert.equal(save(s),old);assert(!quote(s,Y,'potion',T));assert(!quote(s,T,'potion',Y));assert(!C.deploymentRecovery(s,Y,'potion',T,q.token));assert.equal(save(s),old);
 const clock=s.worldTime,other=structuredClone(s.dispatch.parties[0]),otherMember=structuredClone(s.characters[Y]),otherQuest=structuredClone(s.activeQuest);
 assert(act(s,q));assert.equal(s.worldTime,clock);assert.deepEqual(s.dispatch.parties[0],other);assert.deepEqual(s.characters[Y],otherMember);assert.deepEqual(s.activeQuest,otherQuest);assert.equal(s.characters[T].inventory.potion,1);assert.equal(D.field(s).battle.itemInventories[T].potion,1);assert.equal(unit(D.field(s),T).hp,61);assert(!unit(D.field(s),T).roadPoison);
 s=reload(s);assert(!act(s,q));assert(C.begin(D.field(s)));assert(C.validate(s).ok);
 console.log('PASS dispatch: current party only, other contract/clock intact, save/reload, no duplicate');
}
// Route through the bridge, as the Godot footer does; no file or ordinary slot is opened.
const {spawn}=require('node:child_process'),readline=require('node:readline'),path=require('node:path');
const child=spawn(process.execPath,[path.join(__dirname,'bridge.cjs')],{cwd:__dirname,stdio:['pipe','pipe','pipe']});
let stderr='';const pending=[];child.stderr.on('data',d=>stderr+=d);
readline.createInterface({input:child.stdout}).on('line',line=>{const p=pending.shift();if(p)try{p.resolve(JSON.parse(line));}catch(e){p.reject(e);}});
child.on('exit',code=>{while(pending.length)pending.shift().reject(Error(`bridge exited ${code}: ${stderr}`));});
const timer=setTimeout(()=>{child.kill();process.exitCode=1;},20000);
const req=x=>new Promise((resolve,reject)=>{pending.push({resolve,reject});child.stdin.write(JSON.stringify(x)+'\n');});
(async()=>{
 try{
  let v=await req({op:'campaign_load',data:JSON.parse(save(fixture()))});assert(v.ok,v.error);
  const q=v.campaign.deploymentRecovery.find(x=>x.ownerId===M&&x.targetId===Y&&x.itemId==='potion');assert(q);
  const args=[q.ownerId,q.itemId,q.targetId,q.token],msg={op:'campaign',action:'deploymentRecovery',args};
  v=await req(msg);assert(v.ok,v.error);assert.equal(v.state.itemInventories[M].potion,1);assert.equal(v.campaign.characters[Y].hp,76);
  const after=(await req({op:'campaign_save'})).data;
  assert(!(await req(msg)).ok);assert.deepEqual((await req({op:'campaign_save'})).data,after);
  assert((await req({op:'campaign_load',data:after})).ok);assert(!(await req(msg)).ok);
  assert.deepEqual((await req({op:'campaign_save'})).data,after);
  console.log('PASS bridge: view offers, exact commit, stale replay and reload');
 }finally{clearTimeout(timer);child.stdin.end();}
})().catch(e=>{console.error(e);process.exitCode=1;child.kill();});
