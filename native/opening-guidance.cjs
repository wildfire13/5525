'use strict';
const Workshop=require('./workshop.cjs');

// Presentation only. No saved cursor, synthetic completion event or new lock.
// The existing six-step Godot guide owns pages, highlights and dialogue.
module.exports=function openingGuidance(s,view,{access,delivered,canRegister,firstHome,projected,canTakeCargo}){
  const town=s.phase==='town',home=s.location==='astaris',q=s.activeQuest;
  // A dispatch battle is a temporary single-team projection without the permit.
  if(projected)return {stage:'inactive',nextAction:'none',title:'',text:'',offerId:null,features:[]};
  const single=(s.dispatch?.parties.length??1)===1;
  const register=single&&canRegister&&(town||s.result?.registrationReward===true);
  const carrier=single&&town&&!q&&s.selected.some(id=>canTakeCargo(s,id));
  const training=view.guildAvailable&&view.roster.some(u=>!s.selected.includes(u.id)&&
    Workshop.previewTraining(s,{memberId:u.id,stat:Workshop.TRAINING_DEFAULTS.stats[0]}).canStart);
  const hero=view.roster.find(u=>u.isPlayer);
  const practice=hero?.practicePoints||0;
  const allocation=single&&town&&view.roster.some(u=>s.selected.includes(u.id)&&u.statPoints>0);
  const feature=(id,unlocked,reason)=>({id,unlocked:!!unlocked,reason:unlocked?'':reason});
  const features=[
    feature('practice',single&&practice,
      s.difficulty==='hard'?'HARDでは前倒しなし。レベルアップで能力点を獲得。':
      s.openingPractice?'初帰還の前倒しは利用済み。':
      !s.playerProfile?.firstLife?'初代主人公の初帰還時のみ。':
      s.practiceVisit==='left'||s.northRescueCompleted?'初帰還の振り返りは終了。':
      !firstHome?'初便の鍛冶場の包帯を届けてアスタリスへ初帰還。':
      !town||q?'町で受注中の依頼がない時に利用可能。':
      '行動可能な主人公が同行し、前倒しできる能力点が必要。'),
    feature('allocation',allocation,
      !single?'複数隊の指示中は通常の能力配分を利用できません。':
      !town?'町で同行者の能力を配分。':'レベルアップで未配分の能力点を獲得。'),
    feature('reserve_training',training,
      !view.guildAvailable?'アスタリスのギルドで控えを選択。':
      '行動可能で手の空いた控えと訓練費'+Workshop.TRAINING_DEFAULTS.cost+'Gが必要。'),
    feature('registration',register,
      s.bookUsed||s.registeredMember?'隊員登録書は使用済み。':
      s.registrationBook?'アスタリスのギルドで、単隊・依頼のない時に使用。':
      s.missedBook?'別の急ぎ便（希望6時間・荷重3）を定時納品。':
      '初便の鍛冶場の包帯を定時納品。'),
    feature('dispatch_intro',carrier&&access.offer,
      access.open?'導入便は完了済み。':access.offer&&!carrier?'ポーターの所持枠を空けてから受注。':access.hint),
    feature('dispatch',access.open,access.hint)
  ];
  const hint=(stage,nextAction,title,text,offerId=null)=>({stage,nextAction,title,text,offerId,features});
  const stop=stage=>hint(stage,'none','','');
  if(s.playerProfile?.created===false)return stop('inactive');
  if(!s.playerProfile?.created||!s.tutorial)return stop('legacy');
  if(s.tutorial.skipped)return stop('skipped');
  if(access.open||!single||view.playerDeath)return stop('complete');
  const tutorial=s.tutorial.active;
  if(!tutorial&&!s.tutorial.completed)return stop('legacy');
  const stage=tutorial?'tutorial':q?.dispatchIntro?'dispatch_intro':home?'home':'return';
  const next=(...args)=>hint(stage,...args);
  if(s.phase==='result')return next('acknowledge','結果を確認','精算と隊員の状態を確認して町へ戻ろう。');
  if(s.phase==='road')return next('travel','道を選ぶ','所要時間と道中の危険を比べよう。');
  if(s.phase==='deployment')return next('deploy','出撃準備','隊員の配置と体力を確認して戦闘開始。');
  if(s.phase==='battle')return s.battle?.result?next('finish_battle','決着','戦闘結果を確認しよう。'):
    next('battle','戦闘','行動順と敵の予測を確認しよう。');
  if(s.phase==='camp')return next('onward','次の区間へ',s.journey?.rested?'野営は完了。次の区間に進もう。':'体力と納期を見て、休息するか先に進むか選ぼう。');
  if(s.phase==='arrival')return next('arrive','町へ入る','到着した町へ入ろう。');
  if(!town)return stop('inactive');
  if(tutorial&&s.completed>0)return next('complete_tutorial','初便完了','初回納品後の会話を終えよう。');
  if(q){
    const intro=q.dispatchIntro?'導入便':'依頼';
    if(q.scenario||q.eventId)return next('review_quest','依頼の確認','受注中の依頼の目的を確認しよう。');
    if(q.to===s.location)return next('deliver',intro+'の納品','届け先で荷物を渡して精算しよう。');
    return next('depart',intro+'の出発準備','荷重と行き先を確認して街道口から出発しよう。');
  }
  if(!s.completed){
    if(tutorial&&!s.tutorial.introShown)return next('intro','旅の始まり','最初の説明を聞こう。');
    if(!carrier)return next('prepare_cargo','荷造り','行動可能なポーターを編成し、依頼荷物の所持枠を空けよう。');
    const opening=view.board.find(o=>o.id==='astaris-east-0-0');
    return next('accept','初便の受注','掲示板で配達依頼を選ぼう。',opening?.id??null);
  }
  if(!home){
    const back=view.board.find(o=>o.to==='astaris'&&!o.eventId&&o.weight>0);
    return back&&carrier?
      next('return_load','アスタリスへ','掲示板で帰り荷を確認。空荷で帰っても構いません。',back.id):
      next('return_home','拠点へ帰る','街道口でアスタリスへの帰路を確認しよう。');
  }
  if(!delivered)return next('review_board','第2隊の条件',access.hint);
  const extras=[];
  if(practice)extras.push('振り返りで能力'+practice+'点を前倒しできます。');
  if(register)extras.push('ギルドで隊員登録書も使えます。');
  if(allocation)extras.push('未配分の能力点も確認できます。');
  if(!access.ready)return next('select_porters','第2隊の準備',access.hint+extras.join(''));
  if(access.offer&&!carrier)return next('prepare_cargo','導入便の荷造り','ポーターの所持枠を空けよう。');
  if(access.offer)return next('accept_intro','導入便の受注','掲示板の導入便を納品・精算すると第2隊が開放されます。'+extras.join(''),access.offer);
  return next('review_board','掲示板を確認','現在受注できる導入便はありません。');
};
