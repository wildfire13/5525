'use strict';
const Clock=require('./party-clock.cjs');
const Guide=require('./dispatch-guidance.cjs');
const Cargo=require('./quest-cargo.js');

// A field shares the dispatch slot's actors. Only encounter-specific state
// lives under dispatch.encounter. No second wallet, inventory or clock.
module.exports=function rescueRules({D,groups,local,commit,dispatchFields,startJourney,travel,
  settleFreight,appendSquadBonds,playerLost,endPlayerJourney,recordCasualties,itemsUsed,roadBattleReward,gainXp,settleWages,
  name,inn,innPrice,slots,burden,costs,shortest,porter,select}){
  const group=(s,id)=>groups(s).find(p=>p.id===id);
  const team=(s,id)=>local(s,group(s,id));
  const main=(s,t)=>s.playerProfile?.created&&t.selected.includes(s.playerProfile.memberId);
  function project(s,p){
    const t=local(s,p);
    const ids=t.selected.slice().sort((a,b)=>Number(porter(b))-Number(porter(a))).slice(0,5);
    const f={...t,dispatch:Clock.initial(),battleSelected:ids,rollback:null,history:[...s.history]};
    // The single-party field renders all character sheets but owns only its cargo.
    f.characters={...t.characters};
    for(const other of groups(s)){
      if(other===p)continue;
      const cargo=local(s,other).activeQuest;
      if(!cargo?.cargoItemId)continue;
      const id=cargo.cargoOwnerId,c=f.characters[id];
      f.characters[id]={...c,inventory:{...c.inventory}};
      delete f.characters[id].inventory[cargo.cargoItemId];
    }
    dispatchFields.add(f);
    return f;
  }
  function field(s){
    const e=s.dispatch.encounter;
    if(!e)return s;
    const f=project(s,group(s,e.id));
    return Object.assign(f,{phase:e.journey.phase,journey:e.journey,battle:e.battle,battleSelected:e.ids});
  }
  function open(s,p,event,route=null){
    if(s.dispatch.rescue||s.dispatch.encounter||!p.order||Clock.nextDecision(s)!==event)return false;
    const f=project(s,p);
    // The first leg was already advanced by the common clock.
    startJourney(f,p.order.to,'convoy');
    f.projectedRoadHours=p.order.done;
    if(!travel(f,route??'short',Math.random,()=>0))return false;
    if(f.result?.roadKnockout){
      // A projected journey has no rollback snapshot. Resolve the road event
      // once, without billing a battle or undoing the partner's progress.
      if(!D.resolve(s,p.id,event.id))return false;
      const t=local(s,p),wipe=t.selected.every(id=>s.characters[id].hp<=0);
      if(wipe&&main(s,t))return playerDefeat(s,p,t);
      const freight=!!t.activeQuest;
      if(!(wipe?openRescue(s,p,t):closeQuest(s,p)))return false;
      if(freight)Object.assign(p.settlement,{freightFailed:true,battleWon:false,battleGold:0,battleXp:0});
      return true;
    }
    if(f.phase!=='deployment')return false;
    s.dispatch.encounter={id:p.id,event:event.id,...(route?{roadEncounter:true}:{}),journey:f.journey,battle:f.battle,ids:f.battleSelected};
    return true;
  }
  function closeQuest(s,p){
    const t=local(s,p),q=t.activeQuest;
    if(q){
      if(!Cargo.consume(t))return false;
      Clock.clearTrip(p,q);
      p.settlement={quest:q.id,token:q.token,at:s.worldTime,gold:0,xp:0,rp:0,outcome:'failed'};
      if(t===s)s.activeQuest=null;else p.activeQuest=null;
      if(t===s)s.rollback=null;
    }
    p.order=null;
    return true;
  }
  function settle(s){
    const e=s.dispatch.encounter;
    if(!e||!e.battle.result||e.journey.phase!=='battle')return false;
    const p=group(s,e.id),t=local(s,p),f=field(s),b=e.battle;
    const allies=b.units.filter(u=>u.side==='ally');
    const failed=b.resultKind==='defeat'||(!b.cargoOwnerId&&allies.some(u=>porter(u.id)&&u.startedAlive!==false&&u.hp<=0))||allies.every(u=>u.hp<=0);
    if(failed&&main(s,t)){
      delete s.dispatch.encounter;
      if(!D.resolve(s,p.id,e.event))return false;
      p.order=null;
      if(playerLost(f)){
        for(const u of allies)s.characters[u.id].hp=u.hp;
        return playerDefeat(s,p,t);
      }
      // Field actions are uncommitted. As in rollbackFailure only casualties
      // survive the rollback. Never restore a snapshot of the other party.
      recordCasualties(f,s.worldTime);
      return closeQuest(s,p);
    }
    // Keep the fighting party blocked while the other party advances.
    if(!D.spend(s,1)||!D.resolve(s,p.id,e.event))return false;
    delete s.dispatch.encounter;
    for(const u of allies){
      const c=s.characters[u.id];c.hp=u.hp;c.mp=u.mp;
      if(u.roadPoison)c.roadPoison=true;
      for(const item of itemsUsed){
        const n=b.itemInventories[u.id][item.id];
        if(n)c.inventory[item.id]=n;else delete c.inventory[item.id];
      }
    }
    recordCasualties(f,s.worldTime);
    if(!failed){
      settleFreight(t,b);
      // Use the committed road event, not the projected journey's temporary token.
      const participants=allies.filter(u=>u.hp>0&&t.selected.includes(u.id)).map(u=>u.id);
      appendSquadBonds(s,participants,'battle:'+p.id+':'+e.event,
        (t.activeQuest?.name||'街道の戦い')+'を共に抜けた');
      gainXp(t,roadBattleReward.xp);
      s.gold+=roadBattleReward.gold;settleWages(s);
      if(b.freightFailed||allies.some(u=>u.id===b.cargoOwnerId&&u.hp<=0)){
        if(!closeQuest(s,p))return false;
        Object.assign(p.settlement,{freightFailed:true,battleWon:true,battleGold:roadBattleReward.gold,battleXp:roadBattleReward.xp});
        return true;
      }
      // One battle hour is included in the shortest route estimate.
      if(!e.roadEncounter&&p.order.duration-p.order.done>1)p.order.duration--;
      return true;
    }
    return openRescue(s,p,t);
  }
  function playerDefeat(s,p,t){
    if(t!==s&&!closeQuest(s,p))return false;
    for(const other of groups(s)){
      other.order=null;
      other.pending=other.pending.filter(x=>x.kind!=='delivery'||other!==groups(s)[0]);
    }
    return endPlayerJourney(s);
  }
  function openRescue(s,p,t){
    const destination=p.order.to;
    if(!closeQuest(s,p))return false;
    const partner=groups(s).find(x=>x!==p);
    s.dispatch.focus=partner.id;
    s.dispatch.rescue={lost:p.id,helper:partner.id,origin:t.location,destination,
      at:s.worldTime,trip:null,people:t.selected.map(id=>{
        const c=s.characters[id];
        return {id,status:'waiting',until:c.hp>0?null:c.rescueUntil??s.worldTime+12};
      })};
    expire(s);
    return true;
  }
  function finish(s){return !!s.dispatch.encounter&&commit(s,settle);}
  const waiting=r=>r.people.filter(x=>x.status==='waiting');
  const carried=r=>r.people.filter(x=>x.status==='carried');
  const recoverable=r=>r.people.filter(x=>x.status!=='lost');
  function expire(s,includeEqual=false){
    const r=s.dispatch.rescue;if(!r)return;
    const lost=team(s,r.lost);
    for(const x of waiting(r)){
      if(x.until===null||x.until>s.worldTime||(!includeEqual&&!s.characters[x.id].rescueExclusive&&x.until===s.worldTime))continue;
      x.status='lost';
      const c=s.characters[x.id];
      c.inventory={};c.mp=0;c.buried=true;c.rescueUntil=x.until;
      for(const slot of Object.keys(slots.slots))c[slots.storage(slot)]='empty-'+slot;
      lost.selected.splice(lost.selected.indexOf(x.id),1);
      if(lost===s)s.battleSelected=s.selected.slice(0,5);
      if(s.contractRenewals)delete s.contractRenewals[x.id];
      s.buriedRecruitIds=[...new Set([...(s.buriedRecruitIds||[]),x.id])];
    }
  }
  function limit(s){
    const r=s.dispatch.rescue;
    return r?Math.min(Infinity,...waiting(r).filter(x=>x.until!==null).map(x=>Math.max(1,x.until-s.worldTime+(s.characters[x.id].rescueExclusive?0:1)))):Infinity;
  }
  function quote(s){
    const r=s.dispatch.rescue,t=team(s,r.helper),p=group(s,r.helper);
    const parties=D.view(s).parties;
    const rows=parties.find(x=>x.id===r.helper).loads,gear=parties.find(x=>x.id===r.lost).loads;
    const extra=x=>x.until===null?0:burden+(gear[x.id]?.own.total??0);
    const carriers=t.selected.filter(id=>s.characters[id].hp>0).map(id=>{
      const load=rows[id],total=load.total+carried(r).filter(x=>x.carrier===id).reduce((sum,x)=>sum+extra(x),0);
      return {id,name:name(s,id),total,limit:load.limit};
    });
    const leg=over=>(over?4:2)*([r.origin,r.destination].includes('astaris')?1:3);
    const overload=carriers.some(c=>c.total>c.limit)||carried(r).some(x=>x.until===null&&gear[x.id].own.total>gear[x.id].limit);
    // Approach the midpoint of the failed road. Return by the same road,
    // then bring the rescued members to the Astaris inn.
    const from=t.location,near=[r.origin,r.destination].includes(from);
    const out=costs(t).short*(near?1:3);
    const back=leg(overload);
    const rejoin=from==='astaris'?0:shortest(costs(t));
    const q=t.activeQuest,remaining=p.order?p.order.duration-p.order.done:q&&from!==q.to?shortest(costs(t)):0;
    const delay=r.trip?r.trip.left:out;
    const slack=q?q.deadline-(q.elapsedHours||0)-remaining:null;
    const eta=s.worldTime+delay;
    const returning=['back','rejoin'].includes(r.trip?.stage);
    const pending=waiting(r);
    for(const c of carriers)c.options=pending.map(x=>({
      id:x.id,extra:extra(x),back:leg(overload||(x.until===null?gear[x.id].own.total>gear[x.id].limit:c.total+extra(x)>c.limit))
    }));
    // Before selection show one feasible example, not the empty return.
    // Keep back authoritative for skip, interrupt and the current manifest.
    let example=null;
    if(!returning&&!carried(r).length){
      const target=pending.filter(x=>x.until===null||eta<x.until||(!s.characters[x.id].rescueExclusive&&eta===x.until))
        .sort((a,b)=>(a.until??Number.MAX_SAFE_INTEGER)-(b.until??Number.MAX_SAFE_INTEGER))[0];
      if(target)for(const c of carriers){
        const option=c.options.find(o=>o.id===target.id);
        if(example&&example.back<=option.back)continue;
        const walking=target.until===null;
        const load=walking?gear[target.id]:c;
        example={id:target.id,person:name(s,target.id),carrier:c.id,by:c.name,walking,
          total:walking?load.own.total:c.total+option.extra,limit:load.limit,back:option.back};
      }
    }
    const detour=returning?delay+(r.trip.stage==='back'?rejoin:0)
      :delay+(example?.back??back)+rejoin;
    return {carriers,out,back,rejoin,eta,example,detour,slack,remaining,burden,innPrice,
      comparison:Guide.compare(s.worldTime,q,remaining,detour,r.trip),
      interruption:Guide.interruption(r,back)};
  }
  function view(s){
    const r=s.dispatch.rescue;if(!r)return null;
    const p=group(s,r.helper),t=team(s,r.helper);
    const rows=r.people.map(x=>({...x,name:name(s,x.id),hp:s.characters[x.id].hp}));
    return {...structuredClone(r),people:rows,...quote(s),open:waiting(r).length>0,
      available:!r.trip&&(!p.order||!p.order.done||p.pending.some(e=>e.kind==='road'))&&!p.pending.some(e=>e.kind==='delivery'),
      ...Guide.stages(r,p,t,s.gold,innPrice)};
  }
  function elapse(s,hours){
    // Suspend the original segment, not the deadline.
    const p=group(s,s.dispatch.rescue.helper),order=p.order;
    p.order=null;
    const ok=D.spend(s,hours);
    p.order=order;
    return ok;
  }
  function apply(s,cmd,[id,carrier]){
    const r=s.dispatch.rescue,j=r.trip,x=r.people.find(row=>row.id===id);
    const p=group(s,r.helper),t=local(s,p),q=view(s);
    if(cmd==='rescue'&&q.open&&q.available){
      r.trip={stage:'out',left:q.out,directAt:q.comparison?.direct.at??null};return true;
    }
    if(cmd==='wait'&&!j&&!p.order&&!Clock.nextDecision(s)){
      if(!elapse(s,1))return false;
      expire(s);return true;
    }
    if(cmd==='advance'&&j&&j.stage!=='pick'){
      const midpoint=j.stage==='back'&&j.left===q.back?Math.max(1,Math.floor(q.back/2)):Infinity;
      const n=Math.min(j.left,limit(s),midpoint);
      if(!elapse(s,n))return false;
      j.left-=n;expire(s);
      if(j.left)return true;
      if(j.stage==='out'&&waiting(r).length){j.stage='pick';return true;}
      if(j.stage==='out'){r.trip=null;return true;}
      if(j.stage==='back'){
        for(const person of carried(r)){
          person.status=person.until===null?'ready':'home';
          delete person.carrier;
        }
        if(q.rejoin){r.trip={...j,stage:'rejoin',left:q.rejoin};return true;}
      }
      r.trip=null;
      return true;
    }
    if(j?.stage==='pick'){
      if(cmd==='pickup'&&x?.status==='waiting'&&q.carriers.some(c=>c.id===carrier)){
        x.status='carried';x.carrier=carrier;
        if(x.until!==null){x.remaining=x.until-s.worldTime;delete s.characters[id].rescueUntil;}
        return true;
      }
      if(cmd==='drop'&&x?.status==='carried'){
        x.status='waiting';delete x.carrier;
        if(x.until!==null){
          x.until=s.worldTime+x.remaining;delete x.remaining;
          if(!porter(id)||s.characters[id].rescueExclusive)s.characters[id].rescueUntil=x.until;
        }
        return true;
      }
      if(cmd==='return'||cmd==='skipRescue'){
        if(cmd==='return'&&!carried(r).length||cmd==='skipRescue'&&carried(r).length)return false;
        r.trip={...j,stage:'back',left:q.back};
        return true;
      }
    }
    if(cmd==='interrupt'&&q.interruption){
      // Return to the site before unloading. The remaining grace is frozen until release.
      const walked=q.interruption.hours;
      if(walked>0&&!elapse(s,walked))return false;
      j.stage='pick';j.left=0;
      for(const person of carried(r))apply(s,'drop',[person.id]);
      expire(s);return true;
    }
    if(cmd==='lodge'&&q.lodge.available){
      const patients=r.people.filter(z=>z.status==='home');
      if(!patients.length)return false;
      const ctx={...s,location:'astaris',selected:patients.map(z=>z.id)};
      if(!inn(ctx))return false;
      s.gold=ctx.gold;
      for(const z of patients){z.status='ready';delete z.remaining;}
      return true;
    }
    if(cmd==='reform'&&q.reform){
      const ids=[...t.selected,...recoverable(r).map(z=>z.id)];
      s.selected=ids;s.battleSelected=ids.slice(0,5);s.location='astaris';
      s.dispatch.parties=[groups(s)[0]];s.dispatch.focus=Clock.first;
      delete s.dispatch.rescue;
      return select(s,ids);
    }
    return false;
  }
  function validate(s,demand,validField){
    const d=s.dispatch,e=d.encounter,r=d.rescue;
    if(e){
      const p=group(s,e.id);
      demand(!r&&groups(s).length===2&&p?.order&&p.pending.some(x=>x.id===e.event&&x.kind==='road')&&
        e.journey?.destination===p.order.to&&Array.isArray(e.ids)&&e.ids.length>0&&new Set(e.ids).size===e.ids.length&&e.ids.every(id=>local(s,p).selected.includes(id))&&
        e.battle&&validField(field(s)),'隊戦闘');
    }
    if(!r)return;
    const lost=group(s,r.lost),help=group(s,r.helper);
    demand(lost&&help&&lost!==help&&d.focus===r.helper&&Number.isSafeInteger(r.at)&&r.at>=0&&
      r.origin===local(s,lost).location&&['astaris','east','west','north','south'].includes(r.destination)&&!lost.order&&!local(s,lost).activeQuest&&r.at<=s.worldTime&&Array.isArray(r.people),'救助地点');
    const ids=new Set();
    for(const x of r.people){
      const c=s.characters[x.id];
      demand(c&&!ids.has(x.id)&&['waiting','carried','home','ready','lost'].includes(x.status)&&
        (x.status==='lost'?c.buried:local(s,lost).selected.includes(x.id)),'救助隊員');
      ids.add(x.id);
      if(x.status==='home')demand(c.hp===0,'宿の患者');
      if(x.status==='ready')demand(c.hp>0,'復帰後の体力');
      if(x.status==='carried')demand(['pick','back'].includes(r.trip?.stage)&&(x.until===null)===(c.hp>0)&&local(s,help).selected.includes(x.carrier)&&s.characters[x.carrier].hp>0,'搬送者');
      if(x.status==='waiting')demand(c.hp>0?x.until===null:Number.isSafeInteger(x.until)&&x.until>=s.worldTime,'救助期限');
      if(c.hp===0&&['carried','home'].includes(x.status))demand(Number.isSafeInteger(x.remaining)&&x.remaining>=0,'停止中の期限');
    }
    demand(recoverable(r).length===local(s,lost).selected.length,'救助人数');
    if(r.trip?.directAt!=null)demand(Number.isSafeInteger(r.trip.directAt)&&r.trip.directAt>=0&&!!local(s,help).activeQuest,'救助前の直行見込');
    if(r.trip)demand(['out','pick','back','rejoin'].includes(r.trip.stage)&&Number.isSafeInteger(r.trip.left)&&(r.trip.stage==='pick'?r.trip.left===0:r.trip.left>0),'救助行程');
  }
  return {open,finish,field,apply,view,expire,limit,validate};
};
