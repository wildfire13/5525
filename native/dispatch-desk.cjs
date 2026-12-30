'use strict';
// Isolated Gate 2. The bridge owns access, and the campaign owns the only
// characters, contracts, inventory, cargo, clock, wallet and save slot.
const {createHash}=require('node:crypto');
const Clock=require('./party-clock.cjs');
const Emma=require('./emma-workshop.cjs');
const Silver=require('./silver-delivery.cjs');
const I=require('./character-inventory.js');
const J=require('./journey.js');
const Guide=require('./dispatch-guidance.cjs');
const Cargo=require('./quest-cargo.js');
const Encounters=require('./road-encounters.cjs');
const CycleStory=require('./cycle-story.cjs');

module.exports=function desk(deps){
  const {D,context,board,accept,acknowledge,select,canHire,fee,porter,
  token,commit,move,capacity,items,equipment,name,stats,costs,shortest,destinations,overflow,
  townName,roleOf,logistics}=deps;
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
    const a=s.characters[from],b=s.characters[to],def=item===Silver.targetItemId?deps.getGear(item):items.find(i=>i.id===item);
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
  // Without a risk profile both routes bypass the optional fight. A detour only
  // changes the remaining duration; an actual crossing can still alter ETA.
  function roadChoices(s,p){
    const t=local(s,p),c=costs(t),q=t.activeQuest;
    const option=(label,extraHours)=>{
      const remaining=p.order.duration-p.order.done+extraHours;
      return {label,extraHours,remaining,arrivalAt:s.worldTime+remaining,
        slack:q?q.deadline-(q.elapsedHours||0)-remaining:null};
    };
    const rates=Encounters.rates(s,q,p.order);
    if(rates){
      const risk=(label,extra,percent)=>{
        const row=option(label+'（遭遇'+percent+'%）',extra);
        return {...row,encounterPercent:percent,battleHours:1,arrivalIfBattle:row.arrivalAt+1};
      };
      return {short:risk('近道',0,rates.short),safe:risk('遠回り',c.safe-c.short,rates.safe)};
    }
    return {short:option('そのまま進む',0),
      safe:option('遠回り（時間調整・回避効果なし）',c.safe-c.short)};
  }
  function routes(s,p){
    const t=local(s,p);
    const returnOnly=!t.selected.some(id=>able(s,id));
    if(!idle(p)||overflow(t).length||returnOnly&&(t.activeQuest||!t.selected.some(id=>s.characters[id].hp>0)))return [];
    const duration=shortest(costs(t));
    return destinations(t).filter(d=>['astaris','west','east','north','south'].includes(d.id))
      .filter(d=>returnOnly?d.id==='astaris':!t.activeQuest||d.id===t.activeQuest.to)
      .map(d=>({to:d.id,duration,kind:'move',stops:[{kind:'road',after:duration/2}]}));
  }
  function offers(s,p){
    const t=local(s,p),carriers=t.selected.filter(id=>able(s,id));
    if(!idle(p)||!carriers.length||t.activeQuest)return [];
    const rows=[];
    for(const q of board(t)){
      if(q.eventId||!q.id.startsWith(t.location+'-')||!q.weight||
        groups(s).some(other=>local(s,other).activeQuest?.id===q.id||
          q.id!==Emma.id&&other.settlement?.outcome==='failed'&&other.settlement.quest===q.id))continue;
      const candidates=[];
      for(const carrier of carriers){
        const copy=structuredClone(s);
        if(!take(copy,p.id,q.id,carrier))continue;
        const proposed=groups(copy).find(v=>v.id===p.id);
        const trip=routes(copy,proposed).find(r=>r.to===q.to);
        if(!trip)continue;
        const load=D.view(copy).parties.find(v=>v.id===p.id).loads[carrier];
        candidates.push({carrier,load,hours:trip.duration});
      }
      if(!candidates.length)continue;
      const material=q.materialReward?{materialReward:q.materialReward,name:q.name,creditTown:q.creditTown,onTimeCredit:q.onTimeCredit,rewards:q.rewards}:{};
      rows.push({...material,name:q.name,text:q.text,id:q.id,to:q.to,cargo:q.cargo,weight:q.weight,deadline:q.deadline,reward:q.reward,
        rewards:q.rewards,rewardType:q.rewardType,candidates,...(candidates.length===1?candidates[0]:{})});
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
  // Pure read-only helpers for Gate 3-2 multi-squad visibility.
  function blockedReason(s,p){
    const r=s.dispatch?.rescue;
    if(r&&r.lost===p.id)return '救助待ち（荷喪失・移動不可）';
    if(s.dispatch?.encounter&&s.dispatch.encounter.id===p.id)return '戦闘遭遇で停止中';
    if(p.pending.some(e=>e.kind==='linkup'))return '同街道の連結判断待ち';
    if(Clock.blocked(p))return '保留中の分岐・精算あり';
    return null;
  }
  function roleSummary(s,p){
    const ids=local(s,p).selected;
    let porters=0,escorts=0;
    for(const id of ids){
      if(s.characters[id]?.hp<=0)continue;
      if(porter(id))porters++;else escorts++;
    }
    const missing=[];
    if(porters===0)missing.push('ポーター');
    if(escorts===0)missing.push('護衛');
    return {porters,escorts,missing};
  }
  function assignDetails(s,p){
    const roster=local(s,p).selected;
    const allowed=new Set(reassignable(s,p));
    return roster.map(id=>{
      const c=s.characters[id];
      const isPorter=porter(id);
      const othersAlive=roster.filter(x=>x!==id&&s.characters[x]?.hp>0);
      const remPorters=othersAlive.filter(x=>porter(x)).length;
      const remEscorts=othersAlive.filter(x=>!porter(x)).length;
      let blocked=null;
      if(!home(s)||groups(s).length!==2)blocked='アスタリスで両隊待機時のみ移動可';
      else if(id===s.playerProfile?.memberId)blocked='主人公は別隊へ移動不可';
      else if(c?.hp<=0)blocked='戦闘不能のため移動不可';
      else if(remPorters===0)blocked='唯一のポーターのため移動不可';
      return {id,name:name(s,id),isPorter,role:roleOf?roleOf(id):(isPorter?'ポーター':'護衛'),
        allowed:allowed.has(id),blocked,remainingPorters:remPorters,remainingEscorts:remEscorts};
    });
  }
  // Contract helper for future local recruits: never auto-teleport to another city.
  function joinPolicy(s,location,memberId=null){
    const here=groups(s).find(p=>local(s,p).location===location&&local(s,p).selected.length<12);
    if(here)return {action:'join_squad',targetPartyId:here.id,location,memberId,autoTeleport:false};
    return {action:'standby_local',targetPartyId:null,location,memberId,autoTeleport:false};
  }
  function linkupPreview(s,event){
    if(!event||event.kind!=='linkup')return null;
    const parties=groups(s).map(p=>{
      const t=local(s,p);
      const remaining=p.order?p.order.duration-p.order.done:0;
      const etaBefore=s.worldTime+remaining;
      const q=t.activeQuest;
      const deadline=q?s.worldTime+(q.deadline-(q.elapsedHours||0)):null;
      const slackBenefit=q&&p.order&&remaining>1?1:0;
      const etaAfter=etaBefore-slackBenefit;
      const guardUsed=!!q?.linkupQualityGuardUsed;
      const guardActive=!!q?.linkupQualityGuard&&!guardUsed;
      const qualityGuardGrantable=!!q&&!guardUsed;
      const qualityBefore=q?(q.impacted?'品質A（被弾）':guardUsed?'品質S保護：消費済み':guardActive?'品質S保護（適用済）':'品質S（無傷）'):'無荷';
      const qualityAfter=q?(guardUsed?'品質S保護：消費済み（再付与なし）':q.impacted?'品質A（既被弾・次1回軽減）':'品質S保護（荷傷み1回軽減）'):'無荷';
      return {id:p.id,name:'第'+p.id.slice(-1)+'隊',location:t.location,destination:p.order?.to||null,
        etaBefore,etaAfter,deadline,slackBenefit,
        qualityGuard:qualityGuardGrantable,
        qualityGuardGrantable,
        qualityGuardUsed:guardUsed,
        qualityBefore,
        qualityAfter};
    });
    return {eventId:event.id,meetingId:event.meetingId,edge:event.edge,at:event.at,parties};
  }
  // Warehouse, gear and inventory transactions use the root party. Never
  // substitute a remote party or bypass the existing quote/commit guards.
  function workshopActions(s){
    const p=groups(s)[0],rows=[];
    if(groups(s).length!==2||s.dispatch.focus!==p.id||!idle(p)||s.dispatch.rescue||
       s.phase!=='town'||s.battle||s.journey||s.activeQuest||s.dispatch.encounter)return rows;
    const armor=Silver.targetItemId;
    for(const ownerId of s.selected){
      const c=s.characters[ownerId];
      if(c.hp<=0||c.buried)continue;
      const add=(id,itemId,text)=>rows.push({id,itemId,ownerId,label:name(s,ownerId)+'・'+text});
      if(s.location==='astaris'&&deps.warehouseQuote(s,ownerId,Silver.itemId,'deposit').ok)
        add('depositSilver',Silver.itemId,'北の銀を1個預ける');
      if(equipment(c).upperBody===armor)continue;
      if(I.count(c.inventory,armor)){
        if(deps.inventoryQuote(s,ownerId,armor,'equip',null,1,'armor').ok)
          add('equipArmor',armor,'銀製の軽鎧＋1を装備');
        continue;
      }
      const q=deps.quote(s,ownerId,armor,'armor');
      if(!q?.eligible)continue;
      if(s.location==='astaris'&&deps.warehouseQuote(s,ownerId,armor,'withdraw').ok)
        add('withdrawArmor',armor,'銀製の軽鎧＋1を出庫');
      if(q.available&&q.affordable&&(!q.retained||I.canReceive(c.inventory,q.oldGearId,1,capacity(s,ownerId))))
        add('buyArmor',armor,'銀製の軽鎧＋1を購入・装備 '+q.cost+'G');
    }
    return rows;
  }
  function view(s){
    const v=D.view(s);
    v.key=stamp(s);
    v.workshopActions=workshopActions(s);
    v.recruits=recruits(s);
    v.merge=home(s)&&v.parties.length===2;
    v.handoffs=[];
    v.together=together(s);
    v.next=Clock.nextDecision(s)?.id??null;
    for(const [i,p] of groups(s).entries()){
      const row=v.parties[i];
      if(s.dispatch.rescue?.lost===p.id || s.dispatch.rescue?.trip){
        row.idle=false;row.routes=[];row.offers=[];row.assignable=[];
        row.blockedReason=blockedReason(s,p);
        row.roleSummary=roleSummary(s,p);
        row.assignDetails=assignDetails(s,p);
        row.names=row.selected.map(id=>name(s,id));
        continue;
      }
      row.names=row.selected.map(id=>name(s,id));
      row.blockedReason=blockedReason(s,p);
      row.roleSummary=roleSummary(s,p);
      row.assignDetails=assignDetails(s,p);
      if(row.quest&&s.balanceRevision===1)row.quest=deps.displayQuest(row.quest,local(s,p));
      if(row.quest)row.quality=require('./east-contracts.cjs').quality(s,row.quest);
      row.assignable=reassignable(s,p);
      row.routes=routes(s,p);
      if(p.order?.kind==='move'&&p.pending.some(e=>e.kind==='road')){
        row.roadChoices=roadChoices(s,p);
        row.detour=row.roadChoices.safe.extraHours;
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
    v.joinLocation=townName?townName(local(s,groups(s).find(x=>x.id===v.focus)||groups(s)[0]).location):null;
    const linkupEvent=v.pending.find(e=>e.kind==='linkup');
    v.linkupPreview=linkupEvent?linkupPreview(s,linkupEvent):null;
    const talkChars=Object.fromEntries(Object.keys(s.characters||{}).map(id=>[id,{...s.characters[id],id}]));
    v.innTalkPair=CycleStory.innTalkPair({
      paused:!!s.dispatch?.encounter,
      parties:v.parties,
      characters:talkChars,
      buriedIds:s.buriedRecruitIds||[],
    });
    if(logistics)v.logistics=logistics(s);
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
        const carrier=args.length===1?q?.carrier:args[1];
        return args.length<=2&&!!q?.candidates.some(c=>c.carrier===carrier)&&take(s,p.id,q.id,carrier);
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
        if(event?.kind==='road'&&choice==='fight'){
          // Trial routes must use the same roll as their preview, even for direct bridge calls.
          if(target.order?.kind==='move'&&roadChoices(s,target).short.encounterPercent!==undefined)return false;
          return rescue.open(s,target,event);
        }
        if(!event||event.kind==='battle'||(event.kind==='road'&&!['short','safe',undefined].includes(choice))||(event.kind==='linkup'&&!['link','pass'].includes(choice)))return false;
        const route=event.kind==='road'&&target.order?.kind==='move'?roadChoices(s,target)[choice??'short']:null;
        if(route?.encounterPercent!==undefined){
          const t=local(s,target),order=target.order;
          const draw=Encounters.roll(s.roadTrial,target.id,t.activeQuest?.token??('empty:'+(target.emptyTrips||0)),t.location,order.to,0);
          if(!t.activeQuest)target.emptyTrips=(target.emptyTrips||0)+1;
          if(Encounters.occurs(draw,route.encounterPercent)){
            order.duration+=route.extraHours;
            return rescue.open(s,target,event,choice??'short');
          }
        }
        if(!D.resolve(s,id,eventId))return false;
        if(event.kind==='linkup'){
          s.dispatch.linkups??=[];
          if(!s.dispatch.linkups.includes(event.meetingId))s.dispatch.linkups.push(event.meetingId);
          if(choice==='link'){
            for(const partyRow of groups(s)){
              const pt=local(s,partyRow);
              if(pt.activeQuest&&!pt.activeQuest.linkupQualityGuardUsed){
                pt.activeQuest.linkupQualityGuard=true;
              }
              if(partyRow.order){
                if(pt.activeQuest&&!pt.activeQuest.linkupQualityGuardUsed){
                  partyRow.order.linkupQualityGuard=true;
                }
                if(pt.activeQuest&&partyRow.order.duration-partyRow.order.done>1){
                  partyRow.order.duration--;
                }
              }
            }
          }
          return true;
        }
        if(route&&target.order)target.order.duration+=route.extraHours;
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
    if(cmd==='workshop'){
      const [id,owner]=args;
      const row=workshopActions(s).find(r=>r.ownerId===owner&&r.id===id);
      if(args.length!==2||!row)return false;
      if(id==='buyArmor')return deps.buyGear(s,owner,row.itemId,'armor',token(s));
      if(id==='equipArmor')return deps.inventoryAction(s,owner,row.itemId,'equip',null,1,'armor',token(s));
      return deps.warehouseAction(s,owner,row.itemId,id==='depositSilver'?'deposit':'withdraw',1,token(s));
    }
    return commit(s,draft=>apply(draft,cmd,args));
  }
  return {roadKnockout:rescue.roadKnockout,run,view,handoff,supply:medicineSupply,joinPolicy,blockedReason,roleSummary,field:rescue.field,finish:rescue.finish,validate:rescue.validate};
};
