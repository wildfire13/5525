'use strict';
// Isolated Gate 2. The bridge owns access, and the campaign owns the only
// characters, contracts, inventory, cargo, clock, wallet and save slot.
const {createHash}=require('node:crypto');
const Clock=require('./party-clock.cjs');
const I=require('./character-inventory.js');
const J=require('./journey.js');
const Guide=require('./dispatch-guidance.cjs');
const Cargo=require('./quest-cargo.js');

module.exports=function desk(deps){
  const {D,context,board,accept,acknowledge,select,canHire,fee,porter,
  token,commit,move,capacity,items,equipment,name,stats,costs,shortest,destinations,overflow}=deps;
  const groups=s=>s.dispatch.parties;
  const first=p=>p.id===Clock.first;
  const local=(s,p)=>first(p)?s:context(s,p);
  const rescue=require('./dispatch-rescue.cjs')({...deps,local,groups});
  const idle=p=>!p.order&&!Clock.blocked(p);
  const together=s=>!s.dispatch.rescue&&s.phase==='town'&&!s.battle&&!s.journey&&groups(s).length===2&&
    groups(s).every(p=>idle(p)&&local(s,p).location===s.location);
  const able=(s,id)=>s.characters[id]?.hp>0&&porter(id);
  const home=s=>!s.dispatch.rescue&&s.phase==='town'&&!s.battle&&!s.journey&&s.location==='astaris'&&
    groups(s).every(p=>idle(p)&&!p.pending.length&&!local(s,p).activeQuest&&local(s,p).location===s.location);
  // inventoryToken includes a process/load epoch. Bind the exact direction,
  // receiver, item and dispatch state too. A successful commit rotates it.
  function stamp(s,...args){
    return createHash('sha256').update(JSON.stringify([token(s),s.worldTime,s.dispatch,...args])).digest('hex');
  }
  function handoff(s,from,to,item){
    if(!together(s))return null;
    const owner=groups(s).find(p=>local(s,p).selected.includes(from));
    const receiver=groups(s).find(p=>local(s,p).selected.includes(to));
    if(!owner||!receiver||owner===receiver)return null;
    const a=s.characters[from],b=s.characters[to],def=items.find(i=>i.id===item);
    if(!def||Cargo.isKey(item)||def.important||def.transferable===false||
       a.hp<=0||b.hp<=0||Object.values(equipment(a)).includes(item)||
       !I.count(a.inventory,item)||!I.canReceive(b.inventory,item,1,capacity(s,to)))return null;
    const draft={...s,characters:{...s.characters,[from]:{...a},[to]:{...b}}};
    if(!move(draft,from,item,to,1))return null;
    const load=(state,party=receiver,id=to)=>D.view(state).parties.find(p=>p.id===party.id).loads[id];
    const before=load(s),after=load(draft);
    return {from,to,item,label:def.name,source:name(s,from),target:name(s,to),before,after,
      sourceBefore:load(s,owner,from),sourceAfter:load(draft,owner,from),
      sourceLeft:I.count(draft.characters[from].inventory,item),targetCount:I.count(draft.characters[to].inventory,item),
      direction:[owner.id,receiver.id],key:stamp(s,from,to,item)};
  }
  function routes(s,p){
    const t=local(s,p);
    if(!idle(p)||!t.selected.some(id=>able(s,id))||overflow(t).length)return [];
    const duration=shortest(costs(t));
    return destinations(t).filter(d=>['astaris','west','east','north','south'].includes(d.id))
      .filter(d=>!t.activeQuest||d.id===t.activeQuest.to)
      .map(d=>({to:d.id,duration,kind:'move',stops:[{kind:'road',after:duration/2}]}));
  }
  function offers(s,p){
    const t=local(s,p),carrier=t.selected.find(id=>able(s,id));
    if(!idle(p)||!carrier||t.activeQuest)return [];
    const rows=[];
    for(const q of board(t)){
      if(q.eventId||!q.id.startsWith(t.location+'-')||!q.weight||
        groups(s).some(other=>local(s,other).activeQuest?.id===q.id||
          other.settlement?.outcome==='failed'&&other.settlement.quest===q.id))continue;
      const copy=structuredClone(s);
      if(!take(copy,p.id,q.id,carrier))continue;
      const proposed=groups(copy).find(v=>v.id===p.id);
      const trip=routes(copy,proposed).find(r=>r.to===q.to);
      if(!trip)continue;
      const load=D.view(copy).parties.find(v=>v.id===p.id).loads[carrier];
      rows.push({id:q.id,to:q.to,cargo:q.cargo,weight:q.weight,deadline:q.deadline,reward:q.reward,
        rewardType:q.rewardType,carrier,load,hours:trip.duration});
    }
    return rows;
  }
  function take(s,id,quest,carrier){
    return id===Clock.first?accept(s,quest,carrier):D.assignDelivery(s,id,quest,carrier);
  }
  function recruits(s){
    if(!home(s)||groups(s).length!==1||!s.selected.some(id=>able(s,id)))return [];
    return Object.keys(s.characters).filter(id=>able(s,id)&&canHire(s,id)&&id!==s.playerProfile?.memberId&&
      s.selected.some(other=>other!==id&&able(s,other))).map(id=>({id,name:name(s,id),cost:s.selected.includes(id)?0:fee(s,id)}));
  }
  function reassignable(s,p){
    if(!home(s)||groups(s).length!==2)return [];
    const roster=local(s,p).selected;
    return roster.filter(id=>id!==s.playerProfile?.memberId&&s.characters[id].hp>0&&
      roster.some(other=>other!==id&&able(s,other)));
  }
  // Pure read-only projection. Never mutates state, clock, or inventories.
  function medicineSupply(s,focusId=s.dispatch?.focus||Clock.first){
    const parties=groups(s);
    const target=parties.find(p=>p.id===focusId)||parties[0];
    const t=first(target)?{...s,battle:null,journey:null}:local(s,target);
    const atTown=t.location;
    const paused=!!s.dispatch?.encounter;
    const urgent=[];
    for(const id of t.selected){
      const c=s.characters[id];
      if(!c||c.hp<=0)continue;
      const st=stats(c),perHour=Math.max(1,Math.floor(st.max/10));
      if(c.roadPoison||c.hp*2<=st.max){
        urgent.push({id,name:name(s,id),hp:c.hp,max:st.max,poisoned:!!c.roadPoison,
          perHour:c.roadPoison?perHour:0,hoursToDown:c.roadPoison?Math.ceil(c.hp/perHour):null});
      }
    }
    const holdersOf=(selected)=>selected
      .filter(id=>I.count(s.characters[id]?.inventory,'potion')>0)
      .map(id=>({memberId:id,name:name(s,id),count:I.count(s.characters[id].inventory,'potion'),alive:s.characters[id].hp>0}));
    const ownHolders=holdersOf(t.selected).map(h=>({partyId:target.id,...h}));
    const sameTown=[],otherTown=[];
    for(const p of parties){
      if(p===target)continue;
      const pt=first(p)?{...s,battle:null,journey:null}:local(s,p);
      const holders=holdersOf(pt.selected).map(h=>({partyId:p.id,...h}));
      if(!holders.length)continue;
      const stationary=idle(p);
      if(!paused&&stationary&&pt.location===atTown){
        sameTown.push({partyId:p.id,location:pt.location,holders,canHandoff:together(s)});
      }else{
        const moving=!!p.order&&p.order.kind==='move';
        const remaining=moving?p.order.duration-p.order.done:null;
        const eta=!paused&&moving&&p.order.to===atTown?s.worldTime+remaining:null;
        const travelHours=paused?null:pt.location===atTown?0:shortest(costs(pt));
        otherTown.push({partyId:p.id,location:pt.location,stationary,moving,
          destination:moving?p.order.to:null,eta,estimateHours:moving?(eta!==null?remaining:null):travelHours,holders});
      }
    }
    const minHoursToDown=urgent.filter(u=>u.hoursToDown!==null).reduce((m,u)=>Math.min(m,u.hoursToDown),Infinity);
    const innTravelHours=atTown==='astaris'?0:shortest(costs(t));
    const safeToInn=atTown==='astaris'||!(minHoursToDown<Infinity&&innTravelHours>=minHoursToDown);
    let mode='none',reason='この町ですぐ使えるポーションがありません。';
    if(paused){
      mode='interrupt';
      reason=ownHolders.length
        ?'遭遇で時計停止中：自隊の手持ち薬のみ今すぐ使用可（別隊の移動・受け渡しは停止中）。'
        :'遭遇で時計停止中：今すぐ使える薬がありません。別隊の到着や遠隔補給は戦闘中には行えません。';
    }else if(ownHolders.length){
      mode='self';
      reason='自隊にポーション所持者がいます。';
    }else if(sameTown.length){
      mode='same_town';
      reason='同じ町に待機中の別隊がポーションを所持しています（荷渡し→本人使用／荷渡し時は総数・時間不変）。';
    }else if(otherTown.length){
      mode='other_town';
      reason='同じ町に薬がありません。別町の隊から補給できます。'+(safeToInn?'':'負傷中の隊が宿へ移動すると到着前に倒れる恐れがあります。');
    }
    const warehousePotions=atTown==='astaris'||atTown==='relay_post'?I.count(s.warehouse,'potion'):0;
    return {partyId:target.id,location:atTown,paused,mode,reason,urgent,
      ownHolders,sameTown,otherTown,warehousePotions,
      innTravelHours,safeToInn,canRecommendInn:safeToInn&&!paused&&atTown!=='astaris',
      minHoursToDown:minHoursToDown===Infinity?null:minHoursToDown};
  }
  function view(s){
    const v=D.view(s);
    v.key=stamp(s);
    v.recruits=recruits(s);
    v.merge=home(s)&&v.parties.length===2;
    v.handoffs=[];
    v.together=together(s);
    v.next=Clock.nextDecision(s)?.id??null;
    for(const [i,p] of groups(s).entries()){
      const row=v.parties[i];
      if(s.dispatch.rescue?.lost===p.id || s.dispatch.rescue?.trip){
        row.idle=false;row.routes=[];row.offers=[];row.assignable=[];
        row.names=row.selected.map(id=>name(s,id));
        continue;
      }
      row.names=row.selected.map(id=>name(s,id));
      if(row.quest)row.quality=require('./east-contracts.cjs').quality(s,row.quest);
      row.assignable=reassignable(s,p);
      row.routes=routes(s,p);
      if(p.pending.some(e=>e.kind==='road')){
        const c=costs(local(s,p));
        row.detour=c.safe-c.short;
      }
      row.offers=offers(s,p);
      row.idle=idle(p);
      if(!v.together||p.id!==v.focus)continue;
      for(const from of row.selected)for(const to of v.parties[1-i].selected){
        for(const item of Object.keys(s.characters[from].inventory)){
          const q=handoff(s,from,to,item);
          if(q)v.handoffs.push(q);
        }
      }
    }
    v.rescue=rescue.view(s,v);
    v.supply=medicineSupply(s,v.focus);
    Guide.annotate(v);
    return v;
  }
  function apply(s,cmd,args){
    const p=groups(s).find(x=>x.id===s.dispatch.focus);
    const r=s.dispatch.rescue;
    if(r){
      if(['rescue','pickup','drop','return','interrupt','lodge','reform','wait','skipRescue'].includes(cmd)||r.trip&&cmd==='advance')
        return rescue.apply(s,cmd,args);
      if(r.trip||p.id===r.lost&&cmd!=='focus'||cmd==='focus'&&args[0]===r.lost)return false;
    }
    switch(cmd){
      case 'split': {
        const id=args[0];
        if(!recruits(s).some(v=>v.id===id))return false;
        if(!s.selected.includes(id)&&!select(s,[...s.selected,id]))return false;
        return D.splitParty(s,[id]);
      }
      case 'assign': {
        const [id]=args;
        if(!reassignable(s,p).includes(id))return false;
        const source=first(p)?s:p,target=first(p)?groups(s)[1]:s;
        source.selected=source.selected.filter(member=>member!==id);
        target.selected.push(id);
        if(s.battleSelected)s.battleSelected=s.selected.slice(0,5);
        return true;
      }
      case 'merge': {
        if(!home(s)||groups(s).length!==2)return false;
        const b=groups(s).pop();
        s.selected.push(...b.selected);
        s.dispatch.focus=Clock.first;
        return select(s,s.selected);
      }
      case 'focus':return D.focus(s,args[0]);
      case 'accept': {
        const q=offers(s,p).find(v=>v.id===args[0]);
        return !!q&&take(s,p.id,q.id,q.carrier);
      }
      case 'move': {
        const route=routes(s,p).find(r=>r.to===args[0]);
        return !!route&&D.register(s,p.id,route);
      }
      case 'rest':return D.register(s,p.id,{kind:'rest',duration:2});
      case 'cancel':return D.cancel(s,p.id);
      case 'advance': {
        const resting=groups(s).filter(x=>x.order?.kind==='rest');
        if(!D.advance(s,rescue.limit(s)))return false;
        rescue.expire(s);
        for(const x of resting)if(!x.order)for(const id of local(s,x).selected){
          const c=s.characters[id],st=stats(c);
          if(c.hp>0)Object.assign(c,J.restRecovery({...c,max:st.max,maxMp:st.maxMp}));
        }
        return true;
      }
      case 'respond': {
        const [id,eventId,choice]=args;
        const target=groups(s).find(x=>x.id===id);
        const event=target?.pending.find(e=>e.id===eventId);
        if(event?.kind==='road'&&choice==='fight')return rescue.open(s,target,event);
        if(!event||event.kind==='battle'||(event.kind==='road'&&!['short','safe',undefined].includes(choice)))return false;
        if(!D.resolve(s,id,eventId))return false;
        if(event.kind==='road'&&choice==='safe'&&target.order){
          const c=costs(local(s,target));
          target.order.duration+=c.safe-c.short;
        }
        if(event.kind==='delivery'&&first(target))return acknowledge(s);
        return true;
      }
      default:return false;
    }
  }
  function run(s,cmd,key,...args){
    if(s.dispatch.encounter||s.phase!=='town'||s.battle||s.journey||s.result)return false;
    if(cmd==='handoff'){
      if(args.length!==3)return false;
      const [from,to,item]=args;
      const fresh=handoff(s,from,to,item);
      if(!fresh||fresh.key!==key||fresh.direction[0]!==s.dispatch.focus)return false;
      return commit(s,draft=>move(draft,from,item,to,1));
    }
    if(key!==stamp(s)||(groups(s).length===1&&cmd!=='split'))return false;
    return commit(s,draft=>apply(draft,cmd,args));
  }
  return {run,view,handoff,supply:medicineSupply,field:rescue.field,finish:rescue.finish,validate:rescue.validate};
};
