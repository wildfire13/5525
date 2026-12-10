
'use strict';
const assert=require('node:assert/strict');
const {spawnSync}=require('node:child_process');
const B=require('./campaign-battle.js');
const Trial=require('./trials/hard-threat.cjs');
const u=(s,id)=>s.units.find(x=>x.id===id);
const start={op:'reset',scenario:'hard-threat'};
const action=(kind,target=null)=>({op:'act',kind,target});
const forecast=(kind,target=null)=>({op:'preview',kind,target});
const view={op:'view'};
function requests(...reqs){
  const r=spawnSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:reqs.map(x=>JSON.stringify(x)).join('\n')+'\n',
    cwd:__dirname,encoding:'utf8'
  });
  assert.equal(r.status,0,r.stderr);
  return r.stdout.trim().split('\n').map(JSON.parse);
}
const caster='enemy-mage';
const [opening,delay,cancel,interrupt,clear,last]=requests(start,forecast('action_trial_delay',caster),view,forecast('action_trial_interrupt',caster),view,action('action_trial_interrupt',caster));
assert(opening.ok&&delay.ok&&interrupt.ok&&last.ok);
assert.deepEqual(opening.hardThreat.default.cells,[24,25,34]);
assert.equal(opening.queue[2].queuedAttack,1);
assert.equal(opening.queue[2].id,caster);
assert(B.range(u(opening.state,'enemy-guard'),{pos:34})<=B.attackReach(u(opening.state,'enemy-guard')));
assert(B.range(u(opening.state,'enemy-guard'),{pos:36})<=B.attackReach(u(opening.state,'enemy-guard')));
assert(!opening.hardThreat.default.cells.includes(36));
assert.deepEqual(delay.preview.hardThreat.cells,opening.hardThreat.default.cells);
assert(delay.preview.hardThreat.earlier.includes(u(opening.state,'archer').name));
assert.deepEqual(cancel.state,opening.state);
assert.deepEqual(clear.state,opening.state);
assert.equal(interrupt.preview.hardThreat.outcome,'interrupted');
assert.deepEqual(interrupt.preview.hardThreat.cells,[]);
assert.equal(last.state.hardThreat.interrupts,0);
assert(!last.queue.some(q=>q.queuedAttack));
assert.deepEqual(last.hardThreat.default.cells,[]);
assert.equal(last.state.actor,'guard');
const [,first,full]=requests(start,action('action_defend'),action('action_defend'));
assert(first.ok&&full.ok);
assert.equal(full.state.hardThreat.resolved,'landed');
assert(!full.queue.some(q=>q.queuedAttack));
for(const hit of first.hardThreat.default.impacts){
  if(hit.recipient===u(full.state,'guard').name)continue; // guard defended before cast
  assert.equal(full.state.units.find(a=>a.name===hit.recipient).hp,hit.onHitHp);
}
const [,scoutMove,scoutMoved,guardMove,escaped]=requests(start,forecast('action_move',15),action('action_move',15),forecast('action_move',33),action('action_move',33));
assert(scoutMove.ok&&scoutMoved.ok&&guardMove.ok&&escaped.ok);
assert.equal(scoutMove.preview.hardThreat.impacts.length,1);
assert.equal(guardMove.preview.hardThreat.impacts.length,0);
assert.equal(escaped.state.hardThreat.resolved,'landed');
assert.equal(u(escaped.state,'scout').hp,u(opening.state,'scout').hp);
assert.equal(u(escaped.state,'guard').hp,u(opening.state,'guard').hp);
const [,delayed,afterGuard]=requests(start,action('action_trial_delay',caster),action('action_defend'));
assert(delayed.ok&&afterGuard.ok&&afterGuard.state.hardThreat.active);
assert.deepEqual(afterGuard.hardThreat.default.cells,[24,25,34]);
assert.equal(afterGuard.state.actor,'archer');
assert(delayed.queue.findIndex(q=>q.queuedAttack)>delayed.queue.findIndex(q=>q.id==='archer'));
const sweep=Trial.create(B);
assert(B.sweepTargets(sweep,u(sweep,'scout')).includes(u(sweep,caster)));
assert(B.act(sweep,'action_skill','scout',()=>0));
assert(u(sweep,caster).skipNextTurn);
assert(B.queue(sweep).find(q=>q.id===caster).skip);
assert(B.queue(sweep).some(q=>q.queuedAttack));
assert(B.act(sweep,'action_defend',null));
assert(sweep.hardThreat.active);
assert(!u(sweep,caster).skipNextTurn);
assert(!B.legal(B.create(),'action_trial_delay',caster));
console.log('PASS_HARD_THREAT_QUEUE_ESCAPE_DELAY_SKIP_INTERRUPT');

