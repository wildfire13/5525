'use strict';
const Emma=require('./emma-workshop.cjs');
const Silver=require('./silver-delivery.cjs');
const rush='astaris-east-0-0',bridge='astaris-east-0-2';
function offers(s,list){
  if(s.dispatch?.parties.length>1)return;
  const first=list.find(q=>q.id===rush);
  if(first){
    first.motive='夜番の傷を縛る包帯を6時間以内に。定時なら隊員登録書で自分の護衛を登録できる。帰りは修理部品（Wt3・120G）。';
    list.push({...first,motive:'',id:bridge,name:'イースへ、橋の継ぎ金',cargo:'橋の継ぎ金',weight:5,deadline:12,reward:150,
      text:'雨で流された橋を直す。帰りは鍛冶場の工具をまとめて運べる（Wt7・240G）。豪雨の渡しで時間か体力を使う。'});
  }
  const back=list.find(q=>q.id==='east-astaris-1-1');
  if(back && s.eastContract==='bridge'){
    Object.assign(back,{cargo:'回収工具',name:'アスタリスへ、橋修理の回収工具',weight:7,deadline:14,reward:240,text:'橋が通れた。職人の工具をまとめてギルドへ返そう。'});
  }else if(back && s.eastContract==='rush'){
    Object.assign(back,{reward:120,weight:3,cargo:'村からの修理部品',deadline:6,text:'夜番から預かった軽い修理部品をギルドへ。'});
  }
  // A later circuit pays for a different customer instead of duplicating the first run.
  if(s.location==='astaris' && s.boardRound>=4){
    const round=Math.floor(s.boardRound/4);
    for(const q of list){
      q.name='第'+(round+1)+'期・'+q.name;
      q.text=(round%2?'次の市の開店前に。':'夜番交代に合わせて。')+q.text;
      q.deadline+=round%2?2:1;
    }
  }
}
function crossing(s,stats,name,costs,stage,destination){
  const q=s.activeQuest;
  if(q?.id!==bridge || stage!==0 || destination!=='east'||s.journey?.returning)return null;
  const candidates=s.selected.filter(id=>s.characters[id].hp>0 && stats(s.characters[id]).str>=15);
  return {id:'brace',label:'豪雨・綱を張る',guide:candidates.map(id=>name(s,id)).join('・')||null,
    requirement:'装備込みSTR15以上',hours:costs.short,carrier:name(s,q.cargoOwnerId),canWade:s.characters[q.cargoOwnerId].hp>5};
}
function quality(s,q){
  if(q.id!==Emma.id&&!Silver.isSilver(q)&&!(/^[a-z]+-[a-z]+-\d+-\d+$/).test(q.id))return null;
  if(q.impacted)return '品質A（運搬者被弾）';
  if(q.freightRepairs)return '品質S（補修済み）';
  if(q.linkupQualityGuardUsed)return '品質S（連結で保護）';
  return '品質S（無傷）';
}
function settle(s,q,late,hours){
  if(q.id===rush || q.id===bridge){
    s.eastContract=q.id===rush?'rush':'bridge';
    if(q.id===rush)s.eastThanks=late?'リタ「遅れたけど、包帯は夜明けの手当てに使えたよ」':'リタ「夜番の手当てが間に合ったよ。ありがとう！」';
  }
  if(quality(s,q)){
    const gap=hours-q.deadline;
    s.result.workDetail=(late?'遅配 '+gap+'時間':'定時・余裕 '+(-gap)+'時間')+' ／ '+quality(s,q);
  }
}
const CycleStory=require('./cycle-story.cjs');
function offerBranch(s,q,statsOf){
  if(!q)return null;
  if(q.id===bridge)return CycleStory.evaluateOfferBranch(s,{squadMemberIds:s.selected,requirement:{stat:'str',min:15},statsOf,branchTag:'brace-ready'});
  if(q.id===rush)return CycleStory.evaluateOfferBranch(s,{squadMemberIds:s.selected,requirement:{stat:'speed',min:14},statsOf,branchTag:'rush-ready'});
  return null;
}
function namedFollowUp(s){
  if(!s?.eastContract)return null;
  const completed=['east-contract'];
  const sourceId=s.lastEscortId||null;
  const characters=s.characters||{};
  const buriedIds=s.buriedRecruitIds||[];
  const sourceChar=sourceId?characters[sourceId]:null;
  const sourceName=sourceChar?.name||'リタ';
  const sourceRole=sourceId&&sourceChar?.job?sourceChar.job:'夜番連絡員';
  return CycleStory.namedFollowUpQuest({
    sourceMemberId:sourceId,
    sourceName,
    sourceRole,
    sourceEventId:'east-contract',
    completedEventIds:completed,
    characters,
    buriedIds,
    destination:'east',
  });
}
module.exports={offers,crossing,settle,quality,offerBranch,namedFollowUp};
