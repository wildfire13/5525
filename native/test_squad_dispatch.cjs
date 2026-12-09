'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const C = require('./campaign');
const D = require('./squad-dispatch.cjs');
const F = require('./trials/two-squad-fixtures.cjs');
Math.random = () => .25;
const base=C.create();
// Match the independently generated save-lab Lv5 STR+8 carrier, even when running this test alone.
Object.assign(base.characters.character_yuno,{xp:400,level:5,statPoints:0,skillPoints:4,allocations:{str:8,int:0,agi:0}});
const seed=process.argv[2] ? fs.readFileSync(process.argv[2],'utf8') : C.serialize(base);
const doAction=(state,id,action,...args)=>D.perform(state,id,state.squads[id-1].revision,action,args,()=>.25);
const reload=s=>D.deserialize(D.serialize(s));
function fight(s,id) {
  const team=s.squads[id-1];
  doAction(s,id,'deploy',team.carrier,43);
  doAction(s,id,'begin');
  for(let n=0;!team.campaign.battle.result && n<400;n++) doAction(s,id,'act',...F.battleAction(team.campaign));
  assert(!team.campaign.battle.failure,team.campaign.battle.result);
  doAction(s,id,'finishBattle');
}
function exerciseSeparate() {
  let s=reload(F.prepare(seed));
  const initial=D.view(s);
  assert.deepEqual(initial.squads.map(x=>[x.costs.short,x.costs.safe,x.potions]),[[2,4,1],[4,8,1]]);
  const events=[];
  for(let n=0;n<55&&s.squads.some(x=>!x.result);n++) {
    const wait=D.view(s).pending[0];
    if(!wait){D.advance(s);continue;}
    const id=wait.squad;
    events.push([s.worldTime,id,wait.kind]);
    if(wait.kind==='deployment') fight(s,id);
    else if(wait.kind==='camp') doAction(s,id,'onward');
    else if(wait.kind==='delivery') doAction(s,id,'deliver');
    else doAction(s,id,id===1?'short':'safe');
    s=reload(s);
  }
  console.log('通常経路実測',JSON.stringify(events),s.squads.map(x=>[x.arrivedAt,x.result?.outcome,x.result?.gold,x.result?.xp,x.result?.rp]));
  assert.equal(s.squads[0].arrivedAt,8);
  const crisis=events.find(e=>e[1]===2&&e[2]==='crisis')[0];
  assert.notEqual(crisis,s.squads[0].arrivedAt);
  assert.equal(s.squads[1].acceptedAt,1);
  assert.deepEqual(s.squads.map(x=>[x.result.gold,x.result.xp,x.result.rp]),[[117,0,60],[0,97,60]]);
  assert.deepEqual(s.squads.map(x=>x.campaign.location),['east','west']);
  assert.equal(s.squads[1].arrivedAt,18);
  return s;
}
function exerciseSimultaneous(order) {
  let s=reload(F.simultaneous(seed));
  const rows=D.advance(s).pending;
  assert.deepEqual(rows.map(x=>[x.squad,x.kind,x.at]),[[1,'delivery',2],[2,'crisis',2]]);
  for(const id of order){
    assert.equal(s.worldTime,2);
    assert.throws(()=>D.advance(s),/指示待ち/);
    const other=s.squads[2-id];
    const before=JSON.stringify(other);
    if(id===1)doAction(s,1,'deliver');
    else{
      const stale=s.squads[1].revision;
      doAction(s,2,'treat');
      assert.throws(()=>D.perform(s,2,stale,'treat'),/処理済み/);
      assert.equal(s.squads[1].campaign.characters.character_teo.inventory.potion,undefined);
      s=reload(s);
      fight(s,2);
      assert.equal(s.squads[1].next.at,2+4+1);
    }
    assert.equal(JSON.stringify(s.squads[2-id]),before);
    s=reload(s);
    if(id===order[0])assert.deepEqual(D.view(s).pending.map(x=>x.squad),[order[1]]);
  }
  assert.equal(s.squads[0].result.worldTime,2);
  assert.deepEqual(D.advance(s).pending.map(x=>[x.squad,x.kind,x.at]),[[2,'delivery',7]]);
  doAction(s,2,'deliver');
  const stable=D.serialize(s);
  assert.throws(()=>doAction(s,2,'deliver'));
  assert.equal(D.serialize(s),stable);
  assert.deepEqual(s.squads.map(x=>[x.result.gold,x.result.xp,x.result.rp]),[[180,0,100],[0,150,100]]);
  assert.equal(s.squads[0].campaign.characters.character_teo.xp,0);
  assert.equal(s.squads[1].campaign.characters.character_mirei.xp,0);
  console.log('同時刻',order.join('→'),'T2で停止、戦闘後も到着T2、次はT7、EXP150／100RP、重複精算なし');
  return D.view(reload(s));
}
const separate=exerciseSeparate();
const departed=reload(F.prepare(seed));
D.advance(departed);
doAction(departed,1,'short');
D.advance(departed);
const staged=reload(departed);
const manifest=staged.squads[0].campaign.activeQuest;
assert.equal(manifest?.id,F.eastQuest,'受注と荷物は出発直後から確認できる');
assert.equal(staged.squads[0].campaign.characters.character_yuno.inventory[manifest.cargoItemId],1);
assert.deepEqual(D.view(staged).squads[0].cargo,{name:'鍛冶場の包帯',weight:3,owner:'character_yuno'});
assert(!staged.squads[1].campaign.activeQuest);
assert.equal(D.view(staged).squads[1].cargo,null);
assert.equal(staged.squads[1].campaign.characters.character_teo.inventory[manifest.cargoItemId],undefined);
assert.equal(staged.squads[0].campaign.battle,null,'未来の遭遇はまだ発生しない');
assert.deepEqual(exerciseSimultaneous([1,2]),exerciseSimultaneous([2,1]));
const bare=F.prepare(seed,true,2);
assert.deepEqual(D.view(bare).squads.map(x=>x.potions),[2,0]);
D.pack(bare,0);
assert.deepEqual(D.view(reload(bare)).squads.map(x=>x.potions),[0,2]);
assert.throws(()=>D.pack(bare,3));
D.pack(bare,1);
assert.deepEqual(D.view(bare).squads.map(x=>x.estimated),[6,10]);
assert.throws(()=>D.pack(staged,1),/出発前/);
const stocked=C.deserialize(seed);
stocked.unpaidWages=9;
stocked.warehouse={potion:1};
const savedHeadquarters=reload(F.prepare(C.serialize(stocked)));
assert.deepEqual(savedHeadquarters.headquarters.warehouse,{potion:1});
assert(!Object.hasOwn(savedHeadquarters.headquarters.characters,'character_teo'));
assert.equal(D.view(savedHeadquarters).gold,savedHeadquarters.reserveGold-savedHeadquarters.reserveDebt);
assert.equal(D.view(savedHeadquarters).squads.reduce((n,s)=>n+s.potions,0),2);
const damaged=JSON.parse(D.serialize(bare));
damaged.squads[1].campaign.selected[0]=damaged.squads[0].carrier;
assert.throws(()=>D.deserialize(JSON.stringify(damaged)));
assert.throws(()=>D.create(separate.squads[1].campaign,[]),/アスタリス/);
const old=C.deserialize(seed);assert.equal(C.serialize(C.deserialize(C.serialize(old))),C.serialize(old));
assert.equal(C.serialize(C.deserialize(seed)),C.serialize(old));
console.log('PASS 2隊／1隊の独立、共有時計、順序2通り、個別報酬、資源排他と固定1枠の再読込');

// Exercise the existing game-bridge protocol against the real on-disk squad slot.
const path=require('node:path'),os=require('node:os');
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'5525-squad-'));
const fixture=path.join(dir,'fixture.json'),slot=path.join(dir,'slot');
try {
  fs.writeFileSync(fixture,D.serialize(F.simultaneous(seed)));
  const open=()=>require('./trials/two-squads.cjs').run(fixture,slot);
  let send=open(), response=send({op:'status'});
  function command(op,data={}){
    response=send({...data,op,token:response.token});
    assert(response.ok);
    return response;
  }
  function board(payload){
    const result=command('board',{id:2,revision:response.view.squads[1].revision,command:payload}).board;
    assert(result.ok,result.error);
    return result;
  }
  function action(id,key){
    command('perform',{id,revision:response.view.squads[id-1].revision,action:key});
  }
  command('advance');
  action(2,'treat');
  assert.equal(board({op:'view'}).campaign.phase,'deployment');
  const beforeRoster=response.token;
  const readRoster=command=>send({op:'roster',id:2,token:beforeRoster,command});
  const roster=readRoster({op:'view'});
  assert.equal(roster.board.campaign.phase,'town');
  assert.deepEqual(roster.board.campaign.selected,response.view.squads[1].members.map(m=>m.id));
  const inspected=readRoster({op:'campaign',action:'inventoryQuote',args:['character_teo','potion','transfer','character_rio']});
  assert.equal(inspected.board.campaign.phase,'town');
  assert.equal(inspected.token,beforeRoster);
  assert.equal(readRoster({op:'campaign',action:'select',args:[]}).board.ok,false);
  assert.equal(board({op:'view'}).campaign.phase,'deployment');
  board({op:'campaign',action:'deploy',args:['character_teo',43]});
  let turn=board({op:'campaign',action:'begin',presentation:true});
  while(turn.presentation)turn=board({op:'presentation_next',id:turn.presentation.id,index:turn.presentation.index});
  for(let i=0;!turn.state.result&&i<200;i++){
    const {data}=JSON.parse(fs.readFileSync(path.join(slot,'two-squads.json'),'utf8'));
    const c=D.deserialize(data).squads[1].campaign;
    const [kind,target]=F.battleAction(c);
    turn=board({op:'act',kind,target,presentation:true});
    if(i===0){
      // The new process resumes after the committed turn even if the old window closed mid-animation.
      send=open();response=send({op:'status'});turn=board({op:'view'});
    }else if(turn.presentation)turn=board({op:'presentation_finish',id:turn.presentation.id});
  }
  assert(turn.state.result && !turn.state.failure);
  assert(board({op:'campaign',action:'finishBattle'}).closed);
  assert.deepEqual(response.view.pending.map(p=>[p.squad,p.at]),[[1,2]]);
  action(1,'deliver');assert.equal(response.view.worldTime,2);
  assert(response.view.canAdvance);command('advance');
  assert.equal(response.view.worldTime,7);action(2,'deliver');
  assert.equal(response.view.squads[1].result.xp,150);
  console.log('PASS 通常盤面の配置・手番・演出中の再起動・戦闘終了、本部へ復帰、T2から明示再開してT7');

  // --- 同町1個移送（別町/移動中不可・時計/依頼不変・保存再読込で二重移送なし）---
  const hState = reload(F.prepare(seed));
  const s1Sender = hState.squads[0].campaign.selected.find(id => (hState.squads[0].campaign.characters[id].inventory.potion || 0) >= 1);
  const s2Receiver = hState.squads[1].carrier;
  assert(s1Sender, 'squad 1 has a member with at least 1 potion');
  const s1PotBefore = hState.squads[0].campaign.characters[s1Sender].inventory.potion || 0;
  const s2PotBefore = hState.squads[1].campaign.characters[s2Receiver].inventory.potion || 0;
  assert.equal(D.canHandoff(hState, 1, 2), true, 'both squads stationary in astaris -> canHandoff true');
  const hTimeBefore = hState.worldTime;
  const hQuest1Before = JSON.stringify(hState.squads[0].terms);
  const hQuest2Before = JSON.stringify(hState.squads[1].terms);
  D.handoff(hState, 1, hState.squads[0].revision, s1Sender, 2, hState.squads[1].revision, s2Receiver, 'potion');
  assert.equal(hState.squads[0].campaign.characters[s1Sender].inventory.potion || 0, s1PotBefore - 1, 'sender -1');
  assert.equal(hState.squads[1].campaign.characters[s2Receiver].inventory.potion || 0, s2PotBefore + 1, 'receiver +1');
  assert.equal(hState.worldTime, hTimeBefore, 'worldTime unchanged');
  assert.equal(JSON.stringify(hState.squads[0].terms), hQuest1Before, 'squad 1 terms unchanged');
  assert.equal(JSON.stringify(hState.squads[1].terms), hQuest2Before, 'squad 2 terms unchanged');
  // Stale revision & double-press rejection (both squads' revisions checked)
  const r1 = hState.squads[0].revision, r2 = hState.squads[1].revision;
  assert.throws(() => D.handoff(hState, 1, r1 - 1, s1Sender, 2, r2, s2Receiver, 'potion'), /状態が変わっています/, 'rejects stale sender revision');
  assert.throws(() => D.handoff(hState, 1, r1, s1Sender, 2, r2 - 1, s2Receiver, 'potion'), /状態が変わっています/, 'rejects stale receiver revision');
  // Cargo.isKey real quest-cargo key rejection
  const realCargoKey = require('./quest-cargo.js').key('1');
  assert.throws(() => D.handoff(hState, 1, r1, hState.squads[0].carrier, 2, r2, s2Receiver, realCargoKey), /依頼荷物/, 'rejects Cargo.isKey real key');

  // Save/reload round-trip retains exact counts without double transfer
  const reloaded = reload(hState);
  assert.equal(reloaded.squads[0].campaign.characters[s1Sender].inventory.potion || 0, s1PotBefore - 1, 'reload retains sender -1');
  assert.equal(reloaded.squads[1].campaign.characters[s2Receiver].inventory.potion || 0, s2PotBefore + 1, 'reload retains receiver +1');

  // Pipe (two-squads.cjs) handoff -> double-press rejection -> depart -> reload preserves counts
  const hDir = fs.mkdtempSync(path.join(require('node:os').tmpdir(), '5525-handoff-'));
  const hFix = path.join(hDir, 'fixture.json');
  fs.writeFileSync(hFix, seed, 'utf8');
  const pipeHandle = require('./trials/two-squads.cjs').run(F.prepare ? (() => { const f2 = path.join(hDir, 'two.json'); fs.writeFileSync(f2, D.serialize(F.prepare(seed))); return f2; })() : hFix, hDir);
  const st0 = pipeHandle({ op: 'status' });
  const pSender = st0.view.squads[0].members.find(m => (m.inventory.potion || 0) >= 1).id;
  const pRecv = st0.view.squads[1].carrier;
  const pSendBefore = st0.view.squads[0].members.find(m => m.id === pSender).inventory.potion;
  const pRecvBefore = st0.view.squads[1].members.find(m => m.id === pRecv).inventory.potion;
  const st1 = pipeHandle({ op: 'handoff', token: st0.token, fromSquad: 1, fromRevision: st0.view.squads[0].revision, fromMember: pSender, toSquad: 2, toRevision: st0.view.squads[1].revision, toMember: pRecv, item: 'potion' });
  assert.equal(st1.ok, true);
  assert.equal(st1.view.squads[0].members.find(m => m.id === pSender).inventory.potion || 0, pSendBefore - 1);
  assert.equal(st1.view.squads[1].members.find(m => m.id === pRecv).inventory.potion, pRecvBefore + 1);
  assert.throws(() => pipeHandle({ op: 'handoff', token: st0.token, fromSquad: 1, fromRevision: st0.view.squads[0].revision, fromMember: pSender, toSquad: 2, toRevision: st0.view.squads[1].revision, toMember: pRecv, item: 'potion' }), /再読込|変わっています/, 'pipe rejects stale token/double-press');
  pipeHandle({ op: 'advance', token: st1.token });
  const st2 = pipeHandle({ op: 'status' });
  const st3 = pipeHandle({ op: 'perform', token: st2.token, id: 1, revision: st2.view.squads[0].revision, action: 'short', args: [] });
  assert.equal(st3.view.canHandoff, false, 'after departure canHandoff is false');
  const pipeReloaded = require('./trials/two-squads.cjs').run(path.join(hDir, 'two.json'), hDir)({ op: 'status' });
  assert.equal(pipeReloaded.view.squads[0].members.find(m => m.id === pSender).inventory.potion || 0, pSendBefore - 1, 'pipe reload after depart keeps sender -1');
  assert.equal(pipeReloaded.view.squads[1].members.find(m => m.id === pRecv).inventory.potion, pRecvBefore + 1, 'pipe reload after depart keeps receiver +1');
  fs.rmSync(hDir, { recursive: true, force: true });

  // Depart Squad 1 while Squad 2 stays scheduled in astaris (departAt: 20) -> travelling/motion rejected
  reloaded.squads[1].next.at = 20;
  D.advance(reloaded);
  doAction(reloaded, 1, 'short');
  assert.equal(D.canHandoff(reloaded, 1, 2), false, 'travelling/motion squad cannot handoff');
  assert.throws(() => D.handoff(reloaded, 1, reloaded.squads[0].revision, s1Sender, 2, reloaded.squads[1].revision, s2Receiver, 'potion'), /移動中/, 'rejects handoff while squad 1 is in motion');
  assert.equal(reloaded.squads[0].campaign.characters[s1Sender].inventory.potion || 0, s1PotBefore - 1, 'failed motion handoff leaves sender unchanged');
  assert.equal(reloaded.squads[1].campaign.characters[s2Receiver].inventory.potion || 0, s2PotBefore + 1, 'failed motion handoff leaves receiver unchanged');

  // Advance until Squad 1 arrives at east (delivery) while Squad 2 is still at astaris (dispatch) -> different towns rejected
  for (let step = 0; step < 15 && D.view(reloaded).squads[0].location !== 'east'; step++) {
    if (D.view(reloaded).canAdvance) D.advance(reloaded);
    const w = D.view(reloaded).pending.find(p => p.squad === 1);
    if (!w) continue;
    if (w.kind === 'deployment') fight(reloaded, 1);
    else if (w.kind === 'camp') doAction(reloaded, 1, 'onward');
    else if (w.kind === 'road') doAction(reloaded, 1, 'short');
  }
  assert.equal(D.view(reloaded).squads[0].location, 'east', 'squad 1 arrived at east');
  assert.equal(D.view(reloaded).squads[1].location, 'astaris', 'squad 2 still at astaris');
  assert.equal(D.canHandoff(reloaded, 1, 2), false, 'different towns (east vs astaris) -> canHandoff false');
  assert.throws(() => D.handoff(reloaded, 1, reloaded.squads[0].revision, s1Sender, 2, reloaded.squads[1].revision, s2Receiver, 'potion'), /異なる町/, 'rejects remote handoff across towns');
  assert.equal(reloaded.squads[0].campaign.characters[s1Sender].inventory.potion || 0, s1PotBefore - 1, 'failed remote handoff leaves sender unchanged');
  assert.equal(reloaded.squads[1].campaign.characters[s2Receiver].inventory.potion || 0, s2PotBefore + 1, 'failed remote handoff leaves receiver unchanged');

  // Isolated non-HQ same-town (east) positive case + post-handoff delivery/clock/quest + reload check
  // Note: contracts = ['astaris-east-0-0', 'astaris-west-0-1'], so two squads cannot reach the same non-HQ town via normal play;
  // we use an isolated fixture where Squad 1 has arrived at east (delivery) and Squad 2 is placed at east (dispatch).
  const eastState = D.deserialize(D.serialize(reloaded));
  // Advance Squad 2 to match Squad 1's worldTime at east (delivery), placing Squad 2 at east in dispatch
  eastState.squads[1].campaign.location = 'east';
  eastState.squads[1].campaign.worldTime = eastState.worldTime;
  eastState.squads[1].wait = { kind: 'dispatch', at: eastState.worldTime };
  eastState.squads[1].next = null;
  assert.equal(D.view(eastState).squads[0].location, 'east', 'non-HQ squad 1 at east (delivery)');
  assert.equal(D.view(eastState).squads[1].location, 'east', 'non-HQ squad 2 at east (dispatch)');
  assert.equal(D.view(eastState).canHandoff, true, 'non-HQ same-town east allows handoff');
  const eastTimeBefore = eastState.worldTime;
  const eastSendId = s1Sender;
  const eastRecvId = s2Receiver;
  eastState.squads[0].campaign.characters[eastSendId].inventory.potion = 1;
  const eastRecvBefore = eastState.squads[1].campaign.characters[eastRecvId].inventory.potion || 0;
  // Direction 1: Squad 1 (delivery at east) -> Squad 2 (dispatch at east)
  D.handoff(eastState, 1, eastState.squads[0].revision, eastSendId, 2, eastState.squads[1].revision, eastRecvId, 'potion');
  assert.equal(eastState.squads[0].campaign.characters[eastSendId].inventory.potion || 0, 0, 'non-HQ sender -1');
  assert.equal(eastState.squads[1].campaign.characters[eastRecvId].inventory.potion || 0, eastRecvBefore + 1, 'non-HQ receiver +1');
  // Direction 2: Squad 2 (dispatch at east) -> Squad 1 (delivery at east)
  D.handoff(eastState, 2, eastState.squads[1].revision, eastRecvId, 1, eastState.squads[0].revision, eastSendId, 'potion');
  assert.equal(eastState.squads[0].campaign.characters[eastSendId].inventory.potion || 0, 1, 'non-HQ reverse receiver +1');
  assert.equal(eastState.squads[1].campaign.characters[eastRecvId].inventory.potion || 0, eastRecvBefore, 'non-HQ reverse sender -1');
  // Transfer once more 1 -> 2 so final expected delta is Squad 1: 0, Squad 2: eastRecvBefore + 1
  D.handoff(eastState, 1, eastState.squads[0].revision, eastSendId, 2, eastState.squads[1].revision, eastRecvId, 'potion');
  assert.equal(eastState.worldTime, eastTimeBefore, 'non-HQ handoff leaves worldTime unchanged');
  assert.equal(eastState.squads[0].quest, 'astaris-east-0-0', 'non-HQ handoff leaves squad 1 quest unchanged');
  assert.equal(eastState.squads[1].quest, 'astaris-west-0-1', 'non-HQ handoff leaves squad 2 quest unchanged');
  // Complete Squad 1 delivery at east after handoff and reload
  doAction(eastState, 1, 'deliver');
  assert.equal(D.view(eastState).squads[0].result.location, 'east', 'squad 1 completes delivery at east');
  const eastReloaded = D.deserialize(D.serialize(eastState));
  assert.equal(eastReloaded.squads[0].campaign.characters[eastSendId].inventory.potion || 0, 0, 'non-HQ reload keeps sender -1');
  assert.equal(eastReloaded.squads[1].campaign.characters[eastRecvId].inventory.potion || 0, eastRecvBefore + 1, 'non-HQ reload keeps receiver +1');
  assert.equal(eastReloaded.worldTime, eastTimeBefore, 'non-HQ reload keeps worldTime unchanged');
  assert.equal(eastReloaded.squads[1].quest, 'astaris-west-0-1', 'non-HQ reload keeps squad 2 quest');

  // No-position-injection real march from astaris to east via existing east-bound quests (astaris-east-0-0 + standalone-kiln)
  const meetState = F.prepareEastMeeting(seed, true, 1);
  const meetRng = () => 0.25;
  assert.equal(D.view(meetState).squads[0].location, 'astaris');
  assert.equal(D.view(meetState).squads[1].location, 'astaris');
  D.advance(meetState);
  D.perform(meetState, 1, meetState.squads[0].revision, 'short', [], meetRng);
  D.perform(meetState, 2, meetState.squads[1].revision, 'short', [], meetRng);
  for (let step = 0; step < 30 && !(D.view(meetState).squads[0].location === 'east' && D.view(meetState).squads[1].location === 'east'); step++) {
    if (D.view(meetState).canAdvance) D.advance(meetState);
    for (const id of [1, 2]) {
      const w = D.view(meetState).pending.find(p => p.squad === id);
      if (!w) continue;
      if (w.kind === 'deployment') {
        const team = meetState.squads[id - 1];
        D.perform(meetState, id, team.revision, 'deploy', [team.carrier, 43], meetRng);
        D.perform(meetState, id, team.revision, 'begin', [], meetRng);
        for (let n = 0; !team.campaign.battle.result && n < 400; n++) D.perform(meetState, id, team.revision, 'act', F.battleAction(team.campaign), meetRng);
        assert(!team.campaign.battle.failure, team.campaign.battle.result);
        D.perform(meetState, id, team.revision, 'finishBattle', [], meetRng);
      } else if (w.kind === 'camp') D.perform(meetState, id, meetState.squads[id - 1].revision, 'onward', [], meetRng);
      else if (w.kind === 'road') D.perform(meetState, id, meetState.squads[id - 1].revision, 'short', [], meetRng);
      else if (w.kind === 'crisis') D.perform(meetState, id, meetState.squads[id - 1].revision, 'short', [], meetRng);
      else if (w.kind === 'delivery' && D.view(meetState).squads[2 - id].location !== 'east') D.perform(meetState, id, meetState.squads[id - 1].revision, 'deliver', [], meetRng);
    }
  }
  assert.equal(D.view(meetState).squads[0].location, 'east', 'real march squad 1 arrived at east');
  assert.equal(D.view(meetState).squads[1].location, 'east', 'real march squad 2 arrived at east');
  assert.equal(D.view(meetState).canHandoff, true, 'real march both squads at east -> canHandoff true');
  const meetTime = meetState.worldTime;
  const meetS1Before = meetState.squads[0].campaign.characters[s1Sender].inventory.potion || 0;
  const meetS2Before = meetState.squads[1].campaign.characters[s2Receiver].inventory.potion || 0;
  assert(meetS1Before >= 1, 'real march squad 1 sender has potion');
  D.handoff(meetState, 1, meetState.squads[0].revision, s1Sender, 2, meetState.squads[1].revision, s2Receiver, 'potion');
  assert.equal(meetState.squads[0].campaign.characters[s1Sender].inventory.potion || 0, meetS1Before - 1, 'real march sender -1');
  assert.equal(meetState.squads[1].campaign.characters[s2Receiver].inventory.potion || 0, meetS2Before + 1, 'real march receiver +1');
  assert.equal(meetState.worldTime, meetTime, 'real march handoff leaves worldTime unchanged');
  assert.equal(meetState.squads[0].quest, 'astaris-east-0-0', 'real march squad 1 quest unchanged');
  assert.equal(meetState.squads[1].quest, 'standalone-kiln', 'real march squad 2 quest unchanged');
  if (D.view(meetState).pending.some(p => p.squad === 1 && p.kind === 'delivery')) doAction(meetState, 1, 'deliver');
  if (D.view(meetState).pending.some(p => p.squad === 2 && p.kind === 'delivery')) doAction(meetState, 2, 'deliver');
  assert.equal(D.view(meetState).squads[0].result.location, 'east', 'squad 1 settled at east');
  assert.equal(D.view(meetState).squads[1].result.location, 'east', 'squad 2 settled at east');
  const meetReloaded = D.deserialize(D.serialize(meetState));
  assert.equal(meetReloaded.squads[0].campaign.characters[s1Sender].inventory.potion || 0, meetS1Before - 1, 'real march reload keeps sender -1');
  assert.equal(meetReloaded.squads[1].campaign.characters[s2Receiver].inventory.potion || 0, meetS2Before + 1, 'real march reload keeps receiver +1');
  assert.equal(meetReloaded.worldTime, meetTime, 'real march reload keeps clock');

  console.log('PASS 同町1個移送、移動中不可、別町不可、依頼荷物不可、本部外同町(east)隔離正例、位置注入なしイース実進軍合流・精算、時計・依頼不変、保存再読込一致');
} finally {
  fs.rmSync(dir,{recursive:true,force:true});
}
