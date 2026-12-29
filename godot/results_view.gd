extends CanvasLayer
## Receipts describe successful canonical replies. Display never grants rewards.
var ui
var active := false
const Advice=preload("res://journey_advice.gd")
var sequence := 0
var pending: Array=[]
var recent: Array=[]
var current: Dictionary={}
var shade: Control
var panel: Panel
var body: Control
var continue_button: Button
var intro: Tween
var record_button: Button
var recording := false
var record_retry := false
var _replaying := false
var _compact := false
var _layout_queued := false
const Grid=preload("res://screen_grid.gd")
const Tokens=preload("res://ui_tokens.gd")
const GOLD=Tokens.ACCENT
const MUTED=Tokens.MUTED_INK
func _init(frontend=null):ui=frontend
func _ready():
 layer=1500;name="ResultsView"
 shade=Control.new();shade.theme=ui.theme;shade.name="ResultBackground";shade.mouse_filter=Control.MOUSE_FILTER_STOP;add_child(shade);shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 var bg=ColorRect.new();bg.name="ResultPaper";bg.color=Tokens.SURFACE_BACKDROP;bg.mouse_filter=Control.MOUSE_FILTER_IGNORE;shade.add_child(bg);bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);bg.anchor_top=0.1;bg.anchor_bottom=0.9
 panel=Panel.new();panel.theme=ui.theme;panel.name="ResultsPanel";panel.clip_contents=true;panel.add_theme_stylebox_override("panel",style(Tokens.SURFACE,Tokens.BORDER,Tokens.SPACE_XL,Tokens.RADIUS_LG));shade.add_child(panel)
 ui.resized.connect(_layout);shade.hide()
func style(fill: Color,border: Color,padding: int,radius: int=Tokens.RADIUS_LG) -> StyleBoxFlat:
 return Tokens.box(fill,border,radius,padding)
func reset():
 active=false;pending.clear();recent.clear();current.clear();shade.hide()
 if intro and intro.is_running():intro.kill()
func _member(c: Dictionary,id: String) -> Dictionary:
 for member in c.get("roster",[]):
  if str(member.id)==id:return member
 return {}
static func freight_detail_text(detail) -> String:
 if not detail is Dictionary or not detail.has("hits"):return ""
 var hits="不明" if detail.hits==null else "%d回" % int(detail.hits)
 return "荷担当への被弾 %s ／ 補修 %d回%s" % [hits,int(detail.get("repairs",0))," ／ 連結で保護" if detail.get("protected",false) else ""]
func delivery_status(result: Dictionary) -> String:
 var outcome=result.get("outcome")
 if outcome not in ["success","late"]:return ""
 if result.get("scenario")=="west-relay-manifest":return "当日便の荷札を照合した"
 if result.get("scenario")=="relay-waymarks":return "峠の道標を立て直した"
 if result.get("scenario")=="outpost-recon":return "詰所に帰還・偵察情報%d件を報告" % int(result.reports)
 if result.get("scenario")=="outpost-beacon":return "吊り索を切って避難隊を守った" if result.get("signalOutcome")=="rope_cut" else "合図役を倒して避難隊を守った"
 if result.get("scenario")=="seal-forger":return "印判屋を捕縛" if result.get("bountyOutcome")=="bounty_capture" else "印判屋を撃破"
 if result.get("scenario")=="north-rescue":return "運び屋を救出・アスタリス帰還"
 if result.get("scenario")=="old-bridge-defense":return "古橋の防衛成功・アスタリス帰還"
 var text="配達完了"
 var preferred=result.get("preferredMet")
 if preferred is bool:text+=" / "+("希望条件達成" if preferred else "希望条件未達")
 if outcome=="late":text+="（遅配）"
 return text
func receipt_for(action: String,before: Dictionary,battle: Dictionary,reply: Dictionary) -> Dictionary:
 if not reply.get("ok",false) or not reply.get("campaign") is Dictionary:return {}
 var after: Dictionary=reply.campaign
 var kind=""
 if action=="turnBack" and after.get("result") is Dictionary and after.result.get("scenario")=="outpost-recon" and after.result.outcome=="success":kind="quest"
 elif action=="finishBattle" and before.get("phase")=="battle" and after.get("phase") in ["camp","arrival"]:kind="battle"
 elif (action in ["completeQuest","inspectWaymarks","checkRelayManifest"] or action=="finishBattle" and (battle.has("defense") or battle.has("rescue") or battle.has("bounty") or battle.has("beacon"))) and after.get("phase")=="result" and after.get("result",{}).get("outcome") in ["success","late"]:kind="quest"
 if kind.is_empty():return {}
 var rows=[]
 for id in before.get("selected",[]):
  var old=_member(before,str(id));var now=_member(after,str(id))
  if old.is_empty() or now.is_empty():continue
  var learned=now.get("activeSkillNames",[]).filter(func(skill):return skill not in old.get("activeSkillNames",[]))
  rows.append({"learned":learned,"id":str(id),"name":now.name,"member":now.duplicate(true),"xp_before":old.get("xp",0),"xp_after":now.get("xp",0),"xp_gain":int(now.get("xp",0))-int(old.get("xp",0)),"level_before":old.get("level",1),"level_after":now.get("level",1),"stat_gain":int(now.get("statPoints",0))-int(old.get("statPoints",0)),"skill_gain":int(now.get("skillPoints",0))-int(old.get("skillPoints",0))})
 var result: Dictionary=after.get("result",{}) if after.get("result") is Dictionary else {}
 var fallen=battle.get("units",[]).filter(func(u):return u.get("side")=="enemy" and int(u.get("hp",0))<=0).size()
 return {"mvp":Advice.spotlight(before,battle) if action=="finishBattle" else {},"kind":kind,"title":"BATTLE VICTORY" if kind=="battle" else "QUEST COMPLETE","subtitle":"戦闘勝利" if kind=="battle" else delivery_status(result),"rp_gain":int(result.get("rp",0)),"gold_gain":int(result.gold) if result.get("scenario") in ["old-bridge-defense","outpost-recon","north-rescue","seal-forger","outpost-beacon","relay-waymarks","west-relay-manifest"] else int(after.get("gold",0))-int(before.get("gold",0)),"wages_paid":result.get("wagesPaid"),"gold_after":after.get("gold",0),"members":rows,"crew_line":result.get("crewLine","") if result.get("outcome") in ["late","success"] else "","work_detail":result.get("workDetail",""),"freight_detail":result.get("freightDetail"),"emma_workshop":result.get("emmaWorkshop"),"road_decision":result.get("roadDecision"),"quest":str(result.get("quest","")),"hours":result.get("hours"),"actions":battle.get("actions"),"defeated":fallen,"outcome":str(result.get("outcome","")),"location":str(after.get("location","")),"scenario":str(result.get("scenario","")),"storyId":result.get("storyId",""),"story":result.get("story",[]),"portrait":str(result.get("portrait","")),"cast":result.get("cast",[]),"restored":false,"acknowledge":kind=="quest"}
func enqueue(receipt: Dictionary):
 if receipt.is_empty():return
 pending.append(receipt.duplicate(true));recent=[receipt.duplicate(true)]
func restore_quest(c: Dictionary):
 var result=c.get("result",{})
 if c.get("phase")!="result" or not result is Dictionary or result.get("outcome") not in ["success","late"]:return
 var rows=[]
 var decision: Variant=result.get("roadDecision")
 for id in c.get("selected",[]):
  var now=_member(c,str(id))
  if now.is_empty():continue
  var extra=int(decision.get("xpEach",0)) if decision is Dictionary and id in decision.get("recipients",[]) else 0
  var entitled=id in result.xpRecipients if result.get("xpRecipients") is Array else not now.get("dead",false)
  rows.append({"id":str(id),"name":now.name,"member":now.duplicate(true),"xp_before":null,"xp_after":now.get("xp",0),"xp_gain":int(result.get("xp",0))*int(entitled)+extra,"level_before":null,"level_after":now.get("level",1),"stat_gain":null,"skill_gain":null})
 enqueue({"kind":"quest","title":"QUEST COMPLETE","subtitle":delivery_status(result),"rp_gain":int(result.get("rp",0)),"gold_gain":int(result.get("gold",0)),"wages_paid":result.get("wagesPaid"),"gold_after":c.get("gold",0),"members":rows,"crew_line":result.get("crewLine","") if result.get("outcome") in ["late","success"] else "","work_detail":result.get("workDetail",""),"freight_detail":result.get("freightDetail"),"emma_workshop":result.get("emmaWorkshop"),"road_decision":result.get("roadDecision"),"quest":str(result.get("quest","")),"hours":result.get("hours"),"outcome":str(result.get("outcome","")),"location":str(c.get("location","")),"scenario":str(result.get("scenario","")),"storyId":result.get("storyId",""),"story":result.get("story",[]),"portrait":str(result.get("portrait","")),"cast":result.get("cast",[]),"restored":true,"acknowledge":true})
func present_pending():
 if active or pending.is_empty() or ui.closing or ui.loading_screen.active:return
 _replaying=false;_open(pending.pop_front())
func reopen():
 if active or recent.is_empty() or ui.locked or ui.presenting or ui.loading_screen.active or ui.campaign().get("phase") in ["battle","deployment"] or ui.data.get("trial")!=null:return
 _replaying=true;_open(recent[-1].duplicate(true))
func _open(receipt: Dictionary):
 recording=false;record_retry=false
 sequence+=1;current=receipt;active=true;shade.theme=ui.theme;panel.theme=ui.theme
 ui.menu.hide()
 if is_instance_valid(ui.dialog.window):ui.dialog.close()
 for window in ui.find_children("*","Window",true,false):window.hide()
 get_parent().move_child(self,-1)
 for child in panel.get_children():panel.remove_child(child);child.queue_free()
 body=Control.new();panel.add_child(body)
 _build();shade.show();_layout();continue_button.grab_focus()
 if intro and intro.is_running():intro.kill()
 body.modulate.a=0.0;intro=create_tween();intro.tween_property(body,"modulate:a",1.0,.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
func _label(parent: Node,text: String,size_: int,color:=Tokens.INK) -> Label:
 var l=Label.new();l.text=text;l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;l.add_theme_font_size_override("font_size",size_);l.add_theme_color_override("font_color",color);parent.add_child(l);return l
static func rescue_priority(c: Dictionary) -> String:
 var urgent=[]
 for member in c.get("roster",[]):
  if member.id in c.get("selected",[]) and not member.get("dead",false) and member.get("rescueHours")!=null:
   urgent.append(member)
 if urgent.is_empty():return ""
 urgent.sort_custom(func(a,b):return a.rescueHours<b.rescueHours)
 var first=urgent[0]
 var who=str(first.name)+(" ほか%d人" % (urgent.size()-1) if urgent.size()>1 else "")
 return "救命期限　%s　残り%d時間　アスタリスの宿屋へ" % [who,first.rescueHours]

func _build():
 record_button=null
 var compact=ui.size.x<1120 or ui.size.y<720
 _compact=compact
 body.add_theme_constant_override("separation",Tokens.SPACE_NONE)
 var heading=HBoxContainer.new();heading.name="ResultHeading";heading.add_theme_constant_override("separation",Tokens.SPACE_XL);body.add_child(heading)
 var crest=TextureRect.new();crest.name="ResultCrest";crest.custom_minimum_size=Vector2(80,80) if compact else Vector2(100,100);crest.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;crest.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;crest.mouse_filter=Control.MOUSE_FILTER_IGNORE
 var path="res://assets/results/"+("battle-crest.png" if current.kind=="battle" else "quest-crest.png")
 if ResourceLoader.exists(path):crest.texture=load(path)
 heading.add_child(crest)
 var titles=VBoxContainer.new();titles.size_flags_horizontal=Control.SIZE_EXPAND_FILL;titles.add_theme_constant_override("separation",Tokens.SPACE_XS);heading.add_child(titles)
 var stage_label=_label(titles,current.title,Tokens.FONT_SM,GOLD);stage_label.name="ResultStage"
 var title_label=_label(titles,current.subtitle,Tokens.FONT_HEADING);title_label.name="ResultTitle"
 for label in [stage_label,title_label]:
  label.max_lines_visible=1;label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;label.tooltip_text=label.text
 for line in [stage_label,title_label]:
  line.autowrap_mode=TextServer.AUTOWRAP_OFF;line.clip_text=true
 var summary=Control.new();summary.name="ResultSummary";body.add_child(summary)
 if current.get("scenario") in ["old-bridge-defense","north-rescue","seal-forger","outpost-beacon","relay-waymarks","west-relay-manifest"]:
  _summary(summary,"契約報酬","%d G" % int(current.gold_gain),"ResultGold")
  if current.get("wages_paid")!=null:
   var paid=int(current.wages_paid)
   if paid>0:_summary(summary,"精算時の雇用費","−%d G" % paid,"ResultWages")
   _summary(summary,"所持金の増減","%+d G" % (int(current.gold_gain)-paid),"ResultNet")
 elif int(current.gold_gain)>0:_summary(summary,"偵察報酬" if current.get("scenario")=="outpost-recon" else current.get("net_caption","獲得した所持金"),"+%d G" % int(current.gold_gain),"ResultGold")
 var gains=current.members.map(func(m):return int(m.xp_gain));var xptext="成長対象なし"
 if not gains.is_empty():
  var lo=gains.min();var hi=gains.max();xptext="+%d EXP / 人" % lo if lo==hi else "+%d〜%d EXP" % [lo,hi]
 if gains.any(func(value):return value>0):_summary(summary,"獲得EXP",xptext,"ResultExperience")
 if int(current.get("rp_gain",0))>0:_summary(summary,"獲得RP","+%d RP" % int(current.rp_gain),"ResultRankPoints")
 var scroll=ScrollContainer.new();scroll.name="ResultMembersScroll";scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;scroll.follow_focus=true;scroll.focus_mode=Control.FOCUS_ALL;body.add_child(scroll)
 var members_margin=MarginContainer.new();members_margin.size_flags_horizontal=Control.SIZE_EXPAND_FILL;members_margin.add_theme_constant_override("margin_top",Tokens.SPACE_SM);members_margin.add_theme_constant_override("margin_bottom",Tokens.SPACE_SM);scroll.add_child(members_margin)
 var members=VBoxContainer.new();members.name="ResultMembers";members.size_flags_horizontal=Control.SIZE_EXPAND_FILL;members.add_theme_constant_override("separation",Tokens.SPACE_SM);members_margin.add_child(members)
 var priority="" if _replaying else rescue_priority(ui.campaign())
 if not priority.is_empty():_label(members,priority,Tokens.FONT_HEADING,Tokens.DANGER).name="ResultRescueDeadline"
 var mvp=current.get("mvp",{})
 if not mvp.is_empty():
  var feature=HBoxContainer.new();feature.name="ResultMVP";members.add_child(feature)
  var face=TextureRect.new();face.custom_minimum_size=Vector2(60,60);face.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;face.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;face.texture=ui.portraits.texture(mvp.member,true);feature.add_child(face)
  var caption=_label(feature,"MVP　%s　%s" % [mvp.name,mvp.reason],Tokens.FONT_HEADING,GOLD)
  caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
  caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
 var quest_title=str(current.get("quest","")) if current.kind=="quest" else ""
 if not quest_title.is_empty():_label(members,quest_title,Tokens.FONT_SM,MUTED).name="ResultContext"
 if not str(current.get("work_detail","")).is_empty():_label(members,current.work_detail,Tokens.FONT_SM,MUTED).name="ResultWorkDetail"
 var emma=current.get("emma_workshop")
 if emma is Dictionary:_label(members,str(emma.title)+"\n"+str(emma.text),Tokens.FONT_SM,GOLD).name="ResultEmmaGoal"
 var decision=current.get("road_decision")
 if decision is Dictionary:_label(members,ui.pages.road_decision_text(decision),Tokens.FONT_SM,MUTED).name="RoadDecisionResult"
 var freight_text=freight_detail_text(current.get("freight_detail"))
 if not freight_text.is_empty():_label(members,freight_text,Tokens.FONT_SM,MUTED).name="ResultFreightDetail"
 var data_dict: Dictionary = ui.data if ui.data is Dictionary else {}
 var post_choice: Variant = data_dict.get("postDeliveryChoice", ui.campaign().get("postDeliveryChoice", null))
 if current.kind == "quest" and not _replaying and post_choice is Dictionary and bool(post_choice.get("ok", false)):
  var locked: Dictionary = post_choice.get("lockedResult", {}) if post_choice.get("lockedResult") is Dictionary else {}
  var quality: String="品質 "+locked.quality if locked.get("quality") is String and not locked.quality.is_empty() else "品質評価なし"
  _label(members, "寄り道前の確定額：%s ／ 契約 %d G ／ %d RP（寄り道で変化しません）" % [quality, int(locked.get("gold", 0)), int(locked.get("rp", 0))], Tokens.FONT_SM, MUTED).name = "ResultDetourLocked"
 var endgame: Variant = ui.campaign().get("endgameSummary", data_dict.get("endgameSummary", null))
 if endgame is Dictionary and str(endgame.get("phase", "")) in ["delivery_pending", "cleared"]:
  var phase_text: String = "最終納品待ち（最後の一撃とは別判定）" if str(endgame.get("phase", "")) == "delivery_pending" else "クリア記録（現世界継続可／世界線引継ぎは保留）"
  _label(members, phase_text, Tokens.FONT_HEADING, GOLD).name = "ResultEndgamePhase"
  var ach: Dictionary = endgame.get("achievements", {}) if endgame.get("achievements") is Dictionary else {}
  _label(members, "実績：配達%d回 ／ 品質S %d回 ／ 救出%d人" % [int(ach.get("completedDeliveries", 0)), int(ach.get("qualitySCount", 0)), int(ach.get("rescuedCount", 0))], Tokens.FONT_SM).name = "ResultEndgameAchievements"
  var cast: Dictionary = endgame.get("cast", {}) if endgame.get("cast") is Dictionary else {}
  var alive_list: Array = cast.get("alive", []) if cast.get("alive") is Array else []
  var fb_list: Array = cast.get("flashbacks", []) if cast.get("flashbacks") is Array else []
  var alive_names: Array[String] = []
  for a in alive_list:
   if a is Dictionary: alive_names.append(str(a.get("name", a.get("id", ""))))
  var fb_names: Array[String] = []
  for f in fb_list:
   if f is Dictionary: fb_names.append(str(f.get("name", f.get("id", ""))))
  if not alive_names.is_empty():
   _label(members, "現役：" + "・".join(alive_names), Tokens.FONT_SM).name = "ResultEndgameAlive"
  if not fb_names.is_empty():
   _label(members, "回想：" + "・".join(fb_names), Tokens.FONT_SM, MUTED).name = "ResultEndgameFlashbacks"
 ui.pages.quest_board.render_sluice_story(members,current)
 if current.kind=="quest" and current.get("hours")!=null:_label(members,"所要時間 %d時間" % int(current.hours),Tokens.FONT_SM,MUTED).name="ResultFacts"
 var details=VBoxContainer.new();details.name="ResultMemberDetails";details.size_flags_horizontal=Control.SIZE_EXPAND_FILL;details.add_theme_constant_override("separation",Tokens.SPACE_SM);members.add_child(details)
 for row in current.members:_member_card(details,row,compact)
 if current.restored:_label(members,"保存済みの結果です。成長前の値は記録されていません。",Tokens.FONT_XS,MUTED)
 if current.get("kind")=="quest" and not str(current.get("crew_line","")).is_empty():_label(members,current.crew_line,Tokens.FONT_SM,MUTED).name="DeliveryCrewLine"
 if current.kind=="quest" and not _replaying and ui.campaign().has("nextRescue"):
  var rescue=ui.campaign().nextRescue
  var tip="次の候補　雪道のはぐれ運び屋救出（任意）\nアスタリスの掲示板へ。搬送は＋%d Wt。装備・荷分け・護衛でも備えられます。" % int(rescue.burden)
  for carrier in rescue.transport:
   tip+="\n%s　%s" % [carrier.name,ui.pages.quest_board.transport_text(carrier)]
  _label(members,tip,Tokens.FONT_SM).name="ResultRescueHint"
 var md_preset := "md" if compact else "md_lg"
 var actions=HBoxContainer.new();actions.name="ResultActions";actions.add_theme_constant_override("separation",Tokens.SPACE_LG);body.add_child(actions)
 if current.kind=="quest" and not _replaying and str(current.location) in ["east","west","south","north"]:
  var shortcut=Button.new();shortcut.name="ResultShop";shortcut.text=ui.town_name(current.location)+"の"+{"east":"武器店","west":"防具店","south":"道具店","north":"装飾品店"}[str(current.location)]+"へ";Tokens.apply_button_preset(shortcut,md_preset);actions.add_child(shortcut)
  var shortcut_owner=sequence;shortcut.pressed.connect(func():if active and sequence==shortcut_owner:advance_to("shop"))
 var result: Variant=ui.campaign().get("result")
 if current.kind=="quest" and not _replaying and result is Dictionary and result.get("materialReceipt") is Dictionary:
  var silver=Advice.silver_reward(result)
  if not silver.is_empty():
   var receipt=_label(members,"納品報酬　"+silver,Tokens.FONT_BODY,GOLD)
   receipt.name="ResultMaterialReceipt"
   members.move_child(receipt,details.get_index())
 if current.kind=="quest" and not _replaying and result is Dictionary and result.get("registrationReward",false) and ui.campaign().get("registrationBook",false):
  var award=_label(members,"隊員登録書を入手",Tokens.FONT_BODY,GOLD)
  award.name="RegistrationAward"
  members.move_child(award,details.get_index())
  var register=ui.local_button(actions,"隊員登録書を使う",func():ui.character_creator.open_registration(),md_preset)
  register.name="ResultRegisterMember"
 if not priority.is_empty() or (current.kind=="quest" and not _replaying and ui.campaign().has("nextRescue")):
  var ticket=sequence
  var route=ui.local_button(actions,"帰路を確認",func():
   if not active or sequence!=ticket or ui.locked:return
   var phase=ui.campaign().get("phase")
   if phase=="result":
    ui.destination="astaris"
    advance_to("map")
   else:
    advance()
    if phase=="camp" and not active:ui.pages.show_camp_care(),md_preset)
  route.name="ResultRescueRoute"
  if not priority.is_empty():actions.move_child(route,0)
 var spacer=Control.new();spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL;actions.add_child(spacer)
 continue_button=Button.new();continue_button.name="ResultContinue";continue_button.text="OK";ui.action_button(continue_button,md_preset);actions.add_child(continue_button)
 if current.get("storyId")!="sluice-bell" and current.get("story",[]) is Array and not current.get("story",[]).is_empty():
  var scene=Button.new();scene.name="ResultStory";scene.text="会話を見る";Tokens.apply_button_preset(scene,md_preset);actions.add_child(scene);scene.pressed.connect(func():if active:ui.pages.quest_board.play_scene(current.story,str(current.get("portrait","")),current.get("cast",[]),str(current.get("scenario",""))))
 var owner=sequence;continue_button.pressed.connect(func():if active and sequence==owner:advance())
 var record_id:=clear_record_id(ui.campaign())
 if current.kind=="quest" and not _replaying and not record_id.is_empty():
  # present_pending runs before the receipt autosave begins in the same frame.
  record_button=ui.button(actions,"クリア記録を残す",save_clear_record.bind(owner,record_id),true,md_preset)
  record_button.name="ResultRecordClear"
  record_button.custom_minimum_size.x=record_button.get_combined_minimum_size().x
  record_button.text="記録準備中…"
  actions.move_child(record_button,maxi(0,actions.get_child_count()-2))
  if not ui.slot_enabled:_sync_record()

func _process(_delta):
 if active and is_instance_valid(record_button):_sync_record()

func _sync_record():
 var key=clear_record_id(ui.campaign())
 var reason=""
 if ui.slot_failed or ui.engine.disconnected:reason="保存不可・接続を確認"
 elif recording:reason="記録保存中…"
 elif has_clear_record(ui.campaign(),key):reason="クリア記録済み"
 elif ui.saving_slot:reason="精算保存中…"
 elif key.is_empty() or ui.presenting or ui.locked or ui.engine.busy or ui.loading_screen.active or ui.closing or ui.quit_requested:reason="記録準備中…"
 var disabled=not reason.is_empty()
 var caption=reason if disabled else ("保存失敗・再試行" if record_retry else "クリア記録を残す")
 if record_button.text!=caption:record_button.text=caption
 if record_button.get_meta("base_disabled")!=disabled:record_button.set_meta("base_disabled",disabled)
 record_button.disabled=disabled
 continue_button.disabled=recording or ui.saving_slot

static func clear_record_id(c: Dictionary) -> String:
 var endgame=c.get("endgameSummary")
 var delivery=c.get("finalDeliveryId")
 if c.get("phase")!="result" or c.get("finalDeliveryCompleted")!=true or not endgame is Dictionary or endgame.get("phase")!="cleared":return ""
 if not delivery is String or delivery.strip_edges().is_empty() or endgame.get("finalDeliveryId")!=delivery:return ""
 var key: String="clear:"+delivery
 return key if c.get("clearRecordId")==key and endgame.get("clearRecordId")==key else ""

static func has_clear_record(c: Dictionary,key: String) -> bool:
 for record in c.get("clearRecords",[]):
  if record is Dictionary and record.get("recordId")==key:return true
 return false

func save_clear_record(owner: int,key: String):
 if not active or owner!=sequence or _replaying or current.get("kind")!="quest" or not is_instance_valid(record_button):return
 _sync_record()
 if record_button.disabled or key!=clear_record_id(ui.campaign()):return
 recording=true
 _sync_record()
 var reply: Dictionary=await ui.update({"op":"campaign","action":"commitClearRecord","args":[{}]})
 if owner!=sequence:return
 recording=false
 record_retry=not reply.get("ok",false) or not has_clear_record(ui.campaign(),key)
 if active and is_instance_valid(record_button):_sync_record()

func refresh_registration():
 if active:
  var register=panel.find_child("ResultRegisterMember",true,false)
  if is_instance_valid(register):
   register.text="ギルドの控えに登録済み"
   register.disabled=true
  continue_button.grab_focus()
func _summary(parent: Node,title: String,value: String,node_name: String):
 var card=PanelContainer.new();card.name=node_name;card.size_flags_horizontal=Control.SIZE_EXPAND_FILL;card.size_flags_vertical=Control.SIZE_EXPAND_FILL;card.add_theme_stylebox_override("panel",style(Tokens.SURFACE_ALT,Tokens.BORDER,Tokens.SPACE_SM if _compact else Tokens.SPACE_MD,Tokens.RADIUS_LG));parent.add_child(card)
 var box=VBoxContainer.new();box.alignment=BoxContainer.ALIGNMENT_CENTER;box.add_theme_constant_override("separation",Tokens.SPACE_XS);card.add_child(box)
 for entry in [[title,Tokens.FONT_XS if _compact else Tokens.FONT_SM,MUTED],[value,Tokens.FONT_HEADING,Tokens.DANGER if node_name=="ResultNet" and value.begins_with("−") else GOLD]]:
  var caption=_label(box,entry[0],entry[1],entry[2])
  caption.autowrap_mode=TextServer.AUTOWRAP_OFF;caption.clip_text=true;caption.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
func _member_card(parent: Node,row: Dictionary,compact: bool):
 var card=PanelContainer.new();card.name="ResultMember_"+str(row.id);card.size_flags_horizontal=Control.SIZE_EXPAND_FILL;card.add_theme_stylebox_override("panel",style(Tokens.SURFACE,Tokens.BORDER,Tokens.SPACE_SM,Tokens.RADIUS_SM));parent.add_child(card)
 var line=HBoxContainer.new();line.add_theme_constant_override("separation",Tokens.SPACE_MD);card.add_child(line)
 var portrait=TextureRect.new();portrait.custom_minimum_size=Vector2(56,56) if compact else Vector2(64,64);portrait.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;portrait.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;portrait.texture=ui.portraits.texture(row.member,true);portrait.mouse_filter=Control.MOUSE_FILTER_IGNORE;line.add_child(portrait)
 var info=VBoxContainer.new();info.size_flags_horizontal=Control.SIZE_EXPAND_FILL;info.size_flags_vertical=Control.SIZE_SHRINK_CENTER;info.add_theme_constant_override("separation",Tokens.SPACE_XS);line.add_child(info)
 var leveled_up: bool=row.level_before!=null and row.level_after>row.level_before
 var level="Lv.%d" % int(row.level_after)
 if row.level_before!=null and row.level_before!=row.level_after:level="Lv.%d → Lv.%d" % [int(row.level_before),int(row.level_after)]
 var headline=HBoxContainer.new();headline.add_theme_constant_override("separation",Tokens.SPACE_MD);info.add_child(headline)
 var name_level=_label(headline,str(row.name)+"　"+level,Tokens.FONT_BODY,GOLD if leveled_up else Tokens.INK)
 name_level.autowrap_mode=TextServer.AUTOWRAP_OFF
 var points=[]
 if leveled_up and int(row.level_after)==2 and row.member.get("practiceAdvanced",false):
  points.append("初便で前倒し済み・能力＋0（Lv3で＋1）")
 if row.stat_gain!=null and row.stat_gain>0:points.append("能力 +%d" % int(row.stat_gain))
 if not row.get("learned",[]).is_empty():points.append("習得　"+"・".join(row.learned))
 if not points.is_empty():
  var bonus=_label(headline," / ".join(points),Tokens.FONT_SM,GOLD)
  bonus.name="ResultLevelUpPoints_"+str(row.id)
  bonus.autowrap_mode=TextServer.AUTOWRAP_OFF
  bonus.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
 var experience="累計EXP %d" % int(row.xp_after) if row.xp_before==null else "累計EXP %d → %d" % [int(row.xp_before),int(row.xp_after)]
 _label(info,experience,Tokens.FONT_SM,MUTED)
 if int(row.xp_gain)==0:return
 var gain=_label(line,"+%d EXP" % int(row.xp_gain),Tokens.FONT_HEADING,Tokens.POSITIVE);gain.name="ResultGain_"+str(row.id);gain.autowrap_mode=TextServer.AUTOWRAP_OFF;gain.custom_minimum_size.x=128 if compact else 150;gain.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT;gain.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
func _queue_layout():
 if _layout_queued:return
 _layout_queued=true;call_deferred("_deferred_layout")
func _deferred_layout():
 _layout_queued=false
 if active and is_inside_tree():_layout()
func _layout():
 if not is_instance_valid(panel):return
 var compact=ui.size.x<1120 or ui.size.y<720
 if active and compact!=_compact:
  if intro and intro.is_running():intro.kill()
  for child in panel.get_children():panel.remove_child(child);child.queue_free()
  body=Control.new();panel.add_child(body);_build();continue_button.grab_focus()
 if not is_instance_valid(body):return
 var view=ui.size
 Grid.place(panel,preload("res://window_grid.gd").frame_rect(view))
 body.position=Vector2.ZERO;body.size=panel.size
 # Keep the receipt body between the heading and the always-visible actions.
 var row_height=Grid.cell_rect(view,0,1,1,1).size.y
 var crest=body.find_child("ResultCrest",true,false)
 crest.custom_minimum_size.y=minf(80 if compact else 100,row_height)
 for entry in [["ResultHeading",1,1,8,1],["ResultSummary",1,2,8,1],["ResultMembersScroll",1,3,8,5],["ResultActions",1,8,8,1]]:
  var region=panel.find_child(entry[0],true,false)
  if region==null:continue
  region.clip_contents=true
  Grid.place(region,Grid.cell_rect(view,entry[1],entry[2],entry[3],entry[4]))
 var summary=panel.find_child("ResultSummary",true,false)
 if summary!=null:
  var cards=summary.get_children()
  var spans={1:[8],2:[4,4],3:[3,3,2],4:[2,2,2,2]}.get(cards.size(),[])
  var col=1
  for i in range(mini(cards.size(),spans.size())):
   Grid.place(cards[i],Grid.cell_rect(view,col,2,spans[i],1))
   col+=spans[i]
func advance():advance_to("hub")
func advance_to(destination: String):
 if not active or ui.locked or recording or (is_instance_valid(record_button) and ui.saving_slot):return
 var action=current.get("acknowledge",false) and not _replaying
 active=false;shade.hide();current={}
 if intro and intro.is_running():intro.kill()
 if not pending.is_empty():ui.audio.trial_confirm();_open(pending.pop_front());return
 if action:
  # The successful acknowledge already plays the common confirm cue.
  ui.page=destination;await ui.act("acknowledge",[])
 else:
  ui.audio.trial_confirm();ui.render()
func _input(event):
 if not active:return
 if ui.character_creator!=null and ui.character_creator.is_open():return
 if event is InputEventKey:
  if event.echo:get_viewport().set_input_as_handled();return
  if event.pressed and event.keycode==KEY_ESCAPE:advance();get_viewport().set_input_as_handled();return
  if event.pressed and event.keycode==KEY_TAB:
   var controls=[]
   for control in [shade.find_child("ResultMembersScroll",true,false),shade.find_child("ResultShop",true,false),shade.find_child("ResultRescueRoute",true,false),shade.find_child("ResultStory",true,false),continue_button]:
    if is_instance_valid(control) and control.is_visible_in_tree():controls.append(control)
   var index=controls.find(get_viewport().gui_get_focus_owner());controls[posmod(index+(-1 if event.shift_pressed else 1),controls.size())].grab_focus();get_viewport().set_input_as_handled();return
  var scroll=shade.find_child("ResultMembersScroll",true,false)
  if event.pressed and is_instance_valid(scroll):
   if event.keycode in [KEY_PAGEDOWN,KEY_PAGEUP,KEY_HOME,KEY_END]:
    var bar=scroll.get_v_scroll_bar();scroll.scroll_vertical=int(bar.max_value) if event.keycode==KEY_END else 0 if event.keycode==KEY_HOME else scroll.scroll_vertical+int(bar.page)*(1 if event.keycode==KEY_PAGEDOWN else -1)
    get_viewport().set_input_as_handled();return
   if get_viewport().gui_get_focus_owner()==scroll and event.keycode in [KEY_UP,KEY_DOWN]:
    scroll.scroll_vertical+=64 if event.keycode==KEY_DOWN else -64;get_viewport().set_input_as_handled();return
  if event.keycode not in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:get_viewport().set_input_as_handled()
