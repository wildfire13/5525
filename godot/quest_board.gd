extends RefCounted
const PartyLoad = preload("res://party_load.gd")
## Board selection is presentation-only. Cargo is issued only by the final accept.
const WEIGHT_EFFECTS := "WtがSTR上限を超えると、本人の戦闘SPDは半分になります。\n生存者が1人でも超過すると、隊の区間移動時間は2倍です。"
# Keep the action row steady across quests, with room above it for a delivery's base reward.
const MIN_DETAIL_BODY_HEIGHT := 648.0
var owner_ref: WeakRef
var pages:
	get:return owner_ref.get_ref()
var ui
var selected_id := ""
var picker_generation := 0
var picker_owner := ""
var picker_candidates: Array=[]
var submitted := false
var dialogue
var meeting
const Grid=preload("res://screen_grid.gd")
const Tokens=preload("res://ui_tokens.gd")
const HelpBadge=preload("res://help_badge.gd")
func _init(owner):owner_ref=weakref(owner);ui=owner.ui;meeting=preload("res://quest_meeting.gd").new(ui)
func _dialogue():
	if not is_instance_valid(dialogue):dialogue=preload("res://quest_dialogue.gd").new(ui,self)
	return dialogue
func reset():
	selected_id="";picker_generation+=1;picker_owner="";submitted=false;meeting.reset()
func render(parent):
	var quests: Array=pages.c().get("board",[])
	var aftermath: Array=pages.c().get("scenarioAftermath",[])
	var active=pages.c().get("activeQuest")
	if active is Dictionary:quests=[active]
	if quests.is_empty():
		selected_id=""
	elif not quests.any(func(q):return str(q.id)==selected_id):
		var suggested=quests.filter(func(q):return q.get("suggested",false))
		var intro=pages.c().get("dispatchAccess",{}).get("offer")
		var initial=quests[0] if suggested.is_empty() else suggested[0]
		selected_id=str(intro) if quests.any(func(q):return q.id==intro) else str(initial.id)
	var split=Control.new();split.name="QuestBoardColumns";split.custom_minimum_size.y=ui.mock_shell.content_height();parent.add_child(split)
	var list=ui.scroller(split);list.get_parent().name="QuestList"
	ui.memory.watch(list.get_parent(),"quest_board_list")
	var campaign: Dictionary=pages.c()
	var access=campaign.get("dispatchAccess",{})
	if not access.is_empty():
		pages.l(pages.card(list),"第2隊　"+access.hint.trim_prefix("R2相当（暫定）　")).name="DispatchHint"
	if campaign.location=="east":
		var member=ui.mock_shell.urgent_member(campaign)
		if not member.is_empty() and not member.dead:
			pages.l(pages.card(list),str(member.name)+"　"+ui.mock_shell.rescue_deadline(int(member.rescueHours))+"\n救命はアスタリスの宿屋で。依頼の希望期限とは別です。").name="QuestRescueNotice"
	if quests.is_empty():
		pages.l(list,"いま受注できる依頼はありません。")
		if pages.c().has("townCredit"):
			var stock_btn: Button = pages.b(list, "在庫納品で町信用を回復", func(): ui.pages.guild_view.open_stock_dialog(true))
			stock_btn.name = "QuestStockDelivery"
	var detail=Panel.new();detail.name="QuestDetail";detail.add_theme_stylebox_override("panel",ui.mock_shell.surface_style());split.add_child(detail)
	detail.visible=not quests.is_empty()
	for q in quests:
		var choice=pages.b(list,("【導入便】" if access.get("offer")==q.id or q.get("dispatchIntro",false) else "")+str(q.name),choose.bind(str(q.id)))
		choice.name="QuestChoice_"+str(q.id);choice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;choice.alignment=HORIZONTAL_ALIGNMENT_LEFT;choice.custom_minimum_size.y=76;ui.mark_selected(choice,str(q.id)==selected_id)
		ui.memory.key(choice,"quest_choice_"+str(q.id))
		if str(q.id)==selected_id:
			render_detail(detail,q,active is Dictionary)
			render_requester(split,q)
	for entry in aftermath:
		var after=pages.card(list);after.name="QuestAftermath_"+str(entry.id);pages.l(after,str(entry.name),true)
		var after_story=pages.b(after,"出来事を知る",func():play_scene(entry.story,str(entry.get("portrait",""))))
		after_story.name="QuestAftermathStory_"+str(entry.id);Tokens.apply_button_preset(after_story,"md",false)
	for container in [split,parent,parent.get_parent()]:
		container.item_rect_changed.connect(layout_board.bind(split))
	layout_board.call_deferred(split)

func layout_board(split: Control):
	if not is_instance_valid(split) or not split.is_inside_tree() or split.is_queued_for_deletion():return
	var view: Vector2=ui.size
	Grid.place(split.get_node("QuestList"),Grid.cell_rect(view,0,1,3,8))
	var detail=split.get_node("QuestDetail")
	if not detail.visible:return
	var body_rows=clampi(ceili(MIN_DETAIL_BODY_HEIGHT/maxf(1.0,view.y/Grid.DIVISIONS)),5,7)
	var frame=Grid.cell_rect(view,3,1,4,body_rows+1)
	var action=Grid.cell_rect(view,3,1+body_rows,4,1)
	Grid.place(detail,frame)
	var availability=detail.get_node_or_null("QuestMerchantAvailability")
	Grid.place(detail.get_node("QuestDetailActions"),action)
	var footer_line=detail.get_node_or_null("QuestDetailFooterDivider")
	if footer_line!=null:Grid.place(footer_line,Rect2(action.position,Vector2(action.size.x,Tokens.BORDER_WIDTH)))
	var body_end=action.position.y
	if availability!=null:
		Grid.place(availability,meeting.panel_rect())
	Grid.place(detail.get_node("QuestDetailContent"),Rect2(frame.position+Vector2(8,8),Vector2(frame.size.x-16,body_end-frame.position.y-16)))
	var stage=split.get_node("QuestRequester")
	stage.visible=availability==null
	Grid.place(stage,Grid.cell_rect(view,7,1,3,8))
	position_requester(stage.get_node_or_null("QuestRequesterPortrait"))
func choose(id: String):
	if ui.locked or ui.modal_open():return
	if id==selected_id:return
	var active=pages.c().get("activeQuest")
	var quests=[active] if active is Dictionary else pages.c().get("board",[])
	for quest in quests:
		if str(quest.id)!=id:continue
		var split=ui.content.find_child("QuestBoardColumns",true,false)
		if split==null:return
		var list=split.get_node("QuestList").get_child(0)
		ui.mark_selected(list.get_node("QuestChoice_"+selected_id),false)
		selected_id=id
		ui.mark_selected(list.get_node("QuestChoice_"+id),true)
		ui.memory.request_focus("quest_choice_"+id)
		ui.refresh_panel(func():
			var detail=split.find_child("QuestDetail",true,false)
			ui.clear(detail)
			render_detail(detail,quest,active is Dictionary)
			render_requester(split,quest)
			layout_board(split))
		return
func time_status(q: Dictionary) -> String:
	var remaining: int
	if q.get("scenario",false):
		var due=int(q.get("deadlineAt",int(q.get("eventEpoch",q.get("postedAt",0)))+int(q.deadline)))
		remaining=due-int(pages.c().get("worldTime",0))
		return "期限超過" if remaining<0 else "期限まであと%d時間" % remaining
	var elapsed=int(q.get("elapsedHours",0))
	var journey=pages.c().get("journey")
	if journey is Dictionary:elapsed+=int(journey.get("hours",0))
	remaining=int(q.deadline)-elapsed
	return "希望条件を超過（遅配）" if remaining<0 else "希望条件まであと%d時間" % remaining

func render_detail(parent,q: Dictionary,active: bool):
	var content=VBoxContainer.new();content.name="QuestDetailContent";parent.add_child(content)
	# Text wrapping updates the minimum height after the detail column receives its width.
	content.minimum_size_changed.connect(layout_board.bind(parent.get_parent()),CONNECT_DEFERRED)
	pages.l(content,("受注中: " if active else "")+str(q.name),true).name="QuestDetailTitle"
	var title_line=ColorRect.new();title_line.name="QuestDetailTitleDivider";title_line.color=Tokens.BORDER;title_line.custom_minimum_size.y=Tokens.BORDER_WIDTH;title_line.size_flags_horizontal=Control.SIZE_EXPAND_FILL;title_line.mouse_filter=Control.MOUSE_FILTER_IGNORE;content.add_child(title_line)
	var details=ui.scroller(content);details.name="QuestDetailBody";details.get_parent().custom_minimum_size.y=64
	var condition = ""
	if q.id in ["astaris-east-0-0", "astaris-east-0-2", "east-astaris-1-1"]:
		condition = "\n品質S：遅配でも荷を運ぶ人が被弾しなければ維持。"
	if q.has("timeMargins"):condition+="\n峠・休息なし："+" ／ ".join(q.timeMargins)
	var description_text=str(q.get("motive",""))+str(q.get("text",""))
	if description_text.length()>36 and not description_text.contains("\n"):
		var pause=description_text.find("。")
		if pause>=0 and pause<description_text.length()-1:
			description_text=description_text.insert(pause+1,"\n")
	var description=pages.l(details,description_text+condition);description.name="QuestDetailDescription";description.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	if q.id=="astaris-west-emma":preload("res://emma_loom_view.gd").attach(ui,details)
	var facility=pages.hub_view.FACILITIES.get(q.get("deliveryFacility",""),[])
	var destination=pages.town(q.get("to",""))+("・"+str(facility[0]) if not facility.is_empty() else "")
	var emma=pages.c().get("emmaWorkshop")
	if emma is Dictionary and q.id==emma.get("offerId"):
		pages.l(details,"任意：%sの織機復旧（鎧の入手は必須ではありません）" % str(emma.person)).name="QuestEmmaGoal"
	var named_person: String = str(q.get("namedPersonName", ""))
	if not named_person.is_empty():
		pages.l(details, "名指し便：%s（%s）→ %s" % [named_person, str(q.get("namedRole", "")), destination]).name = "QuestNamedFollowUp"
	var offer_branch: Variant = q.get("offerBranch", null)
	if offer_branch is Dictionary and bool(offer_branch.get("ok", false)):
		var branch_text: String = "同隊の能力条件達成（別解・特別条件可）" if bool(offer_branch.get("matched", false)) else str(offer_branch.get("reason", "通常契約で進行可"))
		pages.l(details, branch_text).name = "QuestOfferBranch"
	if q.id=="relay-waymarks":
		field(details,"依頼者",str(q.client))
		for method in q.methods:
			field(details,method.label,"%d時間 ／ %s ／ %s" % [int(method.hours),method.cost,"便に間に合う" if method.makesCourier else "便に間に合わない"])
		field(details,"当日便","%02d:00までに点検を終えると、ウエスの掲示板に「当日便の荷札合わせ」が届きます（任意・1時間で25G）。" % int(q.courierHour))
		field(details,"確定操作","経路ボタンを押すと、点検から精算まで行います。")
		reward_line(details,"点検報酬","money",int(q.reward),int(q.xp))
	elif q.id=="west-relay-manifest":
		field(details,"作業","荷札を照合したら、その場で精算（%d時間）" % int(q.hours))
		reward_line(details,"照合報酬","money",int(q.reward),0)
	elif q.id=="outpost-beacon":
		field(details,"現場","対岸の詰所・狼煙の火床")
		field(details,"依頼者",str(q.client))
		reward_line(details,"避難隊の護衛報酬","money",int(q.reward),int(q.xp))
	elif q.id=="seal-forger":
		field(details,"現場",pages.BOUNTY_SITE)
		field(details,"捕縛の準備","イースの武器店で装備枠へドラッグし、「購入して装備」。\n突き崩しの槌：網の反対側から「吹き飛ばし」で押し込む。\n鉤縄：網の右隣へ追い込み、左隣から「引き寄せ」。\n使い終えた装備は、外して武器店で売却できる。")
		field(details,"依頼者",str(q.client))
	elif q.id=="relay-parcels":
		field(details,"届け先","ノース・ウエス（順不同）" if q.deliveryStops.size()==2 else destination)
		field(details,"残りの荷物","%s　Wt%d" % [q.cargo,int(q.weight)])
		for stop in (["north","west"] if q.deliveryStops.size()==2 else [q.firstStop]):
			var quote=q.orderQuotes[stop]
			var label="注文札を先に" if stop=="north" else "染料箱を先に"
			field(details,label,"%dG（遅配%dG）・%dRP" % [quote.reward,quote.late,q.xp])
		field(details,"希望条件","二件とも移動計%d時間以内" % int(q.deadline)+(" / "+time_status(q) if active else ""))
	elif q.id=="outpost-recon":
		field(details,"依頼者",str(q.client))
		field(details,"荷物","なし")
	elif q.id in ["old-bridge-defense","north-rescue"]:
		field(details,"現場","ノース方面の雪道" if q.id=="north-rescue" else "サウス街道の古橋")
		if q.id=="north-rescue":
			field(details,"帰還・精算先","アスタリス")
			for carrier in q.get("transport",[]):
				field(details,str(carrier.name),"往路 → 搬送時　"+transport_text(carrier))
				var practice=ui.roster().any(func(u):return u.id==carrier.id and u.get("practicePoints",0)>0)
				if not active and (carrier.carrying>carrier.limit or practice):
					var row=pages.row(details)
					pages.b(row,"装備・荷分け",pages.party_view.open_inventory.bind(str(carrier.id)))
					pages.b(row,"初便の振り返り" if practice else "能力を確認",open_ability.bind(str(carrier.id))).name="RescueAbility_"+str(carrier.id)
				if practice:
					var help=q.get("packingHelp",{})
					if help.get("owner")==carrier.id:packing_note(details,carrier,help)
					else:pages.l(details,"Lv3までの能力点を先に試せます。STRで積載量、AGIで速さを調整。")
			if not active:pages.l(details,"荷重超過でも受注可。護衛で帰路を守る手もあります。")
		field(details,"依頼者",str(q.client))
		field(details,"荷物","なし")
		reward_line(details,"救出報酬" if q.id=="north-rescue" else "防衛成功報酬","money",int(q.reward),int(q.xp))
	else:
		if q.has("cratePackingByPorter") and not active:
			var names=pages.c().selected.map(func(id):return ui.member_name(id))
			field(details,"同行編成","・".join(names))
			field(details,"出発準備",pages.delivery_supplies())
			if pages.c().get("guildAvailable",false):
				pages.b(details,"ギルドで編成",ui.navigate.bind("party")).name="QuestPartyChange"
		delivery_details(details,q,active,destination)
	var meeting_column: VBoxContainer=null
	if q.get("scenario",false) and str(q.get("eventId",""))=="wheel" and not q.get("meeting",{}).is_empty():
		var panel=PanelContainer.new();panel.name="QuestMerchantAvailability";panel.add_theme_stylebox_override("panel",ui.mock_shell.surface_style());parent.add_child(panel)
		meeting_column=VBoxContainer.new();meeting_column.add_theme_constant_override("separation",Tokens.SPACE_MD);panel.add_child(meeting_column)
		meeting.render(ui.scroller(meeting_column),q,"Quest",true)
	if q.get("story") is Array and not q.story.is_empty():
		var story=pages.b(details,"依頼時の話" if active else "話を聞く",open_story.bind(q.duplicate(true)));story.name="QuestStory_"+str(q.id);story.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;Tokens.apply_button_preset(story,"md",false)

	var footer_line=ColorRect.new();footer_line.name="QuestDetailFooterDivider";footer_line.color=Tokens.BORDER;footer_line.mouse_filter=Control.MOUSE_FILTER_IGNORE;parent.add_child(footer_line)
	var actions=pages.row(parent);actions.name="QuestDetailActions";actions.alignment=BoxContainer.ALIGNMENT_END
	var primary_btn: Button=null
	if active:
		var m: Dictionary=q.get("meeting",{})
		if q.id=="outpost-beacon":
			pages.b(actions,"依頼を取り下げる",func():ui.confirm("狼煙の依頼を取り下げますか？",ui.act.bind("retreat",[])))
			primary_btn=pages.b(actions,"火床への道を確認",ui.navigate.bind("map"))
		elif q.id=="outpost-recon":
			primary_btn=pages.b(actions,"偵察に戻る",ui.navigate.bind("map"))
		elif m.get("canWait",false):
			primary_btn=ui.action_button(pages.b(actions,meeting.wait_label(q),meeting.open_wait));primary_btn.name="WaitForMerchant"
		elif not m.is_empty() and (m.get("canDeliver",false) or m.get("canSettleFailure",false)):
			primary_btn=ui.action_button(pages.b(actions,"拠点で期限切れを確認" if m.get("canSettleFailure",false) else "拠点で受け渡しを確認",ui.navigate.bind("hub")))
		elif pages.c().location in q.get("deliveryStops",[q.to]) and q.get("eventId")!="wheel":
			if not pages.c().get("cargoAboard",false):pages.l(details,"同行ポーターがこの依頼の荷物を持っていません。依頼は未完了です。")
			var label="拠点で荷物を届ける" if facility.is_empty() else str(facility[0])+"で納品する"
			primary_btn=ui.action_button(pages.b(actions,label,ui.navigate.bind("hub" if facility.is_empty() else facility[1])))
		else:
			primary_btn=pages.b(actions,"印判屋を追う道を確認" if q.id=="seal-forger" else "古橋への道を確認" if q.id=="old-bridge-defense" else "雪道への道を確認" if q.id=="north-rescue" else "出発の準備へ",ui.navigate.bind("map"))
			primary_btn=ui.action_button(primary_btn)
			primary_btn.name="QuestPrepareDeparture"
	elif q.id=="relay-waymarks":
		for method in q.methods:
			var button=pages.b(actions,str(method.label),ui.act.bind("inspectWaymarks",[method.id]),not method.available)
			button.name="Waymarks_"+str(method.id)
			Tokens.apply_button_preset(button,"lg_md")
	elif q.id=="west-relay-manifest":
		primary_btn=pages.b(actions,"荷札を照合する",ui.act.bind("checkRelayManifest",[]))
		primary_btn.name="CheckRelayManifest"
	else:
		var needs_porter=q.id not in ["outpost-recon","seal-forger","outpost-beacon"] and not pages.c().get("hasPorter",false)
		primary_btn=ui.action_button(pages.b(actions,"偵察に出る" if q.id=="outpost-recon" else ("導入便を受注　"+str(q.name) if pages.c().get("dispatchAccess",{}).get("offer")==q.id else "この依頼を引き受ける"),open_picker.bind(str(q.id)),needs_porter));primary_btn.name="QuestAccept";primary_btn.size_flags_horizontal=Control.SIZE_SHRINK_END
		if needs_porter:pages.l(details,"受注には編成中のポーターが必要です。")
	if primary_btn!=null:Tokens.apply_button_preset(primary_btn,"lg_md")
	var return_target="hub" if pages.c().get("phase")=="town" else "map"
	var back=pages.b(actions,"戻る",ui.navigate.bind(return_target),false,"md");back.name="QuestBoardReturn"
	var actions_pad=Control.new();actions_pad.custom_minimum_size.x=Tokens.SPACE_MD;actions_pad.mouse_filter=Control.MOUSE_FILTER_IGNORE;actions.add_child(actions_pad)

func delivery_details(details,q: Dictionary,active: bool,destination: String):
	if q.has("arrivalQuotes"):
		field(details,"受取場所","行商人の停車先")
	elif q.get("meeting",{}).get("canSettleFailure",false):field(details,"期限切れの確認","どの町でも可能")
	else:field(details,"届け先",destination)
	field(details,"依頼者" if q.get("scenario",false) else "受取人",str(q.get("client","")))
	if q.get("scenario",false) and q.get("eventId")!="wheel":field(details,"受取人",str({"turnip":"計量係","kiln":"陶工の師匠"}.get(str(q.get("eventId","")),"")))
	if q.get("scenario",false) and q.get("eventId")!="wheel":
		field(details,"期限","掲載から%d時間以内 / %s" % [q.deadline,time_status(q)])
	elif not q.get("scenario",false):field(details,"希望条件","%d時間以内に配達" % q.deadline+(" / "+time_status(q) if active else ""),"deadline")
	var silver=preload("res://journey_advice.gd").silver_reward(q)
	if not silver.is_empty():field(details,"納品報酬",silver)
	var cargo_line=pages.row(details);cargo_line.name="QuestCargoInformation"
	var caption=pages.l(cargo_line,"荷物情報");caption.name="QuestCargoCaption";caption.custom_minimum_size.x=150;caption.size_flags_horizontal=Control.SIZE_FILL;caption.add_theme_font_size_override("font_size",Tokens.FONT_SM);caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	var cargo_items=q.get("cargoItems",[{"name":q.get("cargo","荷物"),"quantity":1,"weight":q.get("weight",0)}])
	var cargo_flow=HFlowContainer.new();cargo_flow.name="QuestCargoItems";cargo_flow.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;cargo_flow.add_theme_constant_override("h_separation",Tokens.SPACE_MD);cargo_flow.add_theme_constant_override("v_separation",Tokens.SPACE_MD);cargo_line.add_child(cargo_flow)
	var total_weight=0.0
	for cargo in cargo_items:
		var item=HBoxContainer.new();cargo_flow.add_child(item)
		var icon_key=str(cargo.get("icon","items"));var icon=ui.icons.add(item,icon_key,32);icon.tooltip_text=str(cargo.get("name","荷物"));icon.mouse_filter=Control.MOUSE_FILTER_STOP
		var cargo_name=icon.tooltip_text
		preload("res://equipment_tooltip.gd").bind_hover(icon,{"name":cargo_name,"kind":"quest","definition":cargo},pages.c())
		icon.tooltip_text=cargo_name
		var count=pages.l(item,"×%d" % int(cargo.get("quantity",1)));count.autowrap_mode=TextServer.AUTOWRAP_OFF;count.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		total_weight+=float(cargo.get("weight",0))*int(cargo.get("quantity",1))
	var weight_text=str(int(total_weight)) if is_equal_approx(total_weight,round(total_weight)) else str(total_weight)
	var total=pages.l(cargo_line,"合計Wt "+weight_text);total.name="QuestCargoWeight";total.autowrap_mode=TextServer.AUTOWRAP_OFF;total.size_flags_horizontal=Control.SIZE_SHRINK_END;total.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	HelpBadge.attach(cargo_line,"荷物情報と重量（Wt）","依頼の荷物は同行ポーターが運びます。"+WEIGHT_EFFECTS,"HelpQuestCargo",26)
	if not active:
		var inv_by_char: Dictionary=pages.c().get("inventoryByCharacter",{})
		var q_wt := int(round(total_weight))
		var warn_parts: Array=[]
		var unknown_parts: Array=[]
		var warn_uid := ""
		var unknown_uid := ""
		for member in pages.roster():
			if not pages.c().selected.has(member.id) or member.job!="job_porter":continue
			var inv: Dictionary=inv_by_char.get(member.id,{})
			var wt_obj=PartyLoad.for_member(pages.c(),member.id)
			var wt_limit := int(inv.get("weightLimit",0))
			if not (wt_obj is Dictionary) or wt_obj.get("total")==null:
				if unknown_uid.is_empty():unknown_uid=str(member.id)
				unknown_parts.append("%sは現在Wt不明" % str(member.name))
				continue
			var cur_wt := float(wt_obj.get("total"))
			if wt_limit>0 and cur_wt+q_wt>wt_limit:
				if warn_uid.is_empty():warn_uid=str(member.id)
				warn_parts.append("%sが持つと上限超過（Wt %s → %s / %d）" % [str(member.name),PartyLoad.number(cur_wt),PartyLoad.number(cur_wt+q_wt),wt_limit])
		if not warn_parts.is_empty() or not unknown_parts.is_empty():
			var all_parts: Array=warn_parts+unknown_parts
			var target_uid := warn_uid if not warn_uid.is_empty() else unknown_uid
			var warn_row=pages.row(details);warn_row.name="QuestPreAcceptCargoWarning"
			var warning="出発前に荷重を確認\n" if not warn_parts.is_empty() else ""
			var campaign=pages.c()
			if q.get("openingByPorter",{}).has(warn_uid) and campaign.get("cargoCandidates",[])==[warn_uid] and campaign.get("inventoryOverflow",[]).is_empty():
				warning="Wt超過だけなら受注・出発可。区間移動時間は2倍\n"
			var warn_lbl=pages.l(warn_row,warning+"受注前Wt見込："+" / ".join(all_parts))
			warn_lbl.name="QuestPreAcceptCargoWarningText"
			warn_lbl.add_theme_font_size_override("font_size",Tokens.FONT_BODY if not warn_parts.is_empty() else Tokens.FONT_SM)
			warn_lbl.add_theme_color_override("font_color",Tokens.DANGER if not warn_parts.is_empty() else Tokens.MUTED_INK)
			warn_lbl.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			var fix_btn=pages.b(warn_row,"荷物を整理",pages.party_view.open_inventory.bind(target_uid),false,"md")
			fix_btn.name="QuestManageCargo";fix_btn.size_flags_horizontal=Control.SIZE_SHRINK_END
			Tokens.apply_button_preset(fix_btn,"md",false)
	separator(details,"QuestCargoSeparator")

	var rewards=q.get("rewards",{})
	if rewards.is_empty():reward_line(details,"基本報酬","money",int(q.get("reward",0)),0)
	else:
		reward_line(details,"基本報酬",str(rewards.get("type","money")),int(rewards.get("base",0)),int(rewards.get("baseRP",0)))
		# Scenario quests also carry the on-time difference in bonus/bonusRP.
		reward_line(details,"希望条件達成報酬",str(rewards.get("type","money")),int(rewards.get("bonus",0)),int(rewards.get("bonusRP",0)))
		if rewards.get("type","money")=="money" and rewards.get("characterXp") is Dictionary:
			var xp: Dictionary=rewards.characterXp
			if int(xp.get("onTime",0))>0:field(details,"同行者の納品EXP","定時%d ／ 遅配%d" % [int(xp.onTime),int(xp.late)],"experience")
		if rewards.get("legacyXP",false):reward_line(details,"キャラクター報酬","experience",int(q.get("xp",0)),0)

func field(parent,caption: String,value: String,icon: String=""):
	var row=pages.row(parent);row.name="QuestField_"+caption;var label=pages.l(row,caption);label.name="QuestFieldCaption";label.custom_minimum_size.x=150;label.size_flags_horizontal=Control.SIZE_FILL;label.add_theme_font_size_override("font_size",Tokens.FONT_SM);label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	if not icon.is_empty():ui.icons.add(row,icon,32)
	var content=pages.l(row,value);content.name="QuestFieldValue";content.size_flags_horizontal=Control.SIZE_EXPAND_FILL;content.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	separator(parent,"QuestFieldSeparator")
func reward_line(parent,caption: String,kind: String,amount: int,rp: int):
	var row=pages.row(parent);row.name="QuestRewardRow_"+caption;var label=pages.l(row,caption);label.name="QuestRewardCaption";label.custom_minimum_size.x=150;label.size_flags_horizontal=Control.SIZE_FILL;label.add_theme_font_size_override("font_size",Tokens.FONT_SM);label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	ui.icons.add(row,"experience" if kind=="experience" else "money",28)
	var amount_label=pages.l(row,"×%d" % amount);amount_label.name="QuestRewardAmount";amount_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;amount_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	if rp>0:
		var rp_label=pages.l(row,"RP ×%d" % rp);rp_label.name="QuestRewardRP";rp_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;rp_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
		if caption=="基本報酬":
			HelpBadge.attach(row,"報酬とRPについて","・G（ゴールド）：武器・防具・アイテム購入や宿屋で使う資金です。\n・RP：依頼達成で貯まるパーティの評価・報酬ポイント。希望条件（納期）を守ると追加ボーナスが得られます。","HelpQuestRewards",26)
	separator(parent,"QuestRewardSeparator")

func separator(parent: Node,control_name: String):
	var line=HSeparator.new();line.name=control_name;parent.add_child(line)
func packing_note(parent,carrier: Dictionary,offer: Dictionary):
	var excess=maxf(0,carrier.carrying-carrier.limit)
	var tip="帰りは%sWt超えるよ" % pages.party_view.workspace.cargo_wt(excess) if excess>0 else "帰りも速度は落ちないよ"
	pages.l(parent,"控えの%s「%s、荷を量ったよ。%s」" % [offer.helper,carrier.name,tip]).name="PackingNote"
	var actions=pages.row(parent)
	if offer.has("item"):
		var route="隊の移動　近道 %d→%d時間 ／ 川沿い %d→%d時間" % [offer.beforeRoute.short,offer.afterRoute.short,offer.beforeRoute.safe,offer.afterRoute.safe]
		var detail="%sを預ける　搬送時SPD %s→%s　DEF %s→%s" % [offer.name,carrier.returnSpeed,offer.after.returnSpeed,offer.def,offer.nextDef].map(func(v):return v if v is String else pages.party_view.workspace.cargo_wt(v))
		var weight="搬送時Wt %s→%s ／ 上限 %s" % [carrier.carrying,offer.after.carrying,carrier.limit].map(pages.party_view.workspace.cargo_wt)
		var prompt="%sの%sを外して倉庫に預けますか？\n預ける前 → 預けた後\n%s\n%s\n%s\n装備は倉庫から取り出せます。" % [carrier.name,offer.name,route,weight,detail]
		pages.b(actions,detail,func():ui.confirm(prompt,ui.act.bind("answerPacking",["store",offer.token]))).name="PackingStore"
		pages.l(parent,route+"　"+weight).name="PackingTrip"
	else:
		pages.l(actions,"初便の振り返りでSTRとAGIを仮配分できます。")
	pages.b(actions,"今回は見送る",ui.act.bind("answerPacking",["skip",offer.token])).name="PackingSkip"

func open_ability(uid: String):
	if ui.locked or ui.presenting or ui.modal_open() or not ui.active_member(uid):return
	pages.party_uid=uid
	pages.party_view.open_camp_inventory("ability")

func transport_text(carrier: Dictionary) -> String:
	var values=[carrier.weight,carrier.carrying,carrier.limit,carrier.speed,carrier.returnSpeed]
	return "Wt %s → %s / %s　SPD %s → %s" % values.map(pages.party_view.workspace.cargo_wt)
func render_requester(parent,q: Dictionary):
	var stage=parent.get_node_or_null("QuestRequester")
	if stage==null:
		stage=Control.new();stage.name="QuestRequester"
		stage.mouse_filter=Control.MOUSE_FILTER_IGNORE;parent.add_child(stage)
		var art=TextureRect.new();art.name="QuestRequesterPortrait";art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;art.mouse_filter=Control.MOUSE_FILTER_IGNORE
		stage.add_child(art)
	var image=stage.get_node("QuestRequesterPortrait")
	var path="res://assets/quest_npcs/"+str(q.get("portrait","requester-placeholder"))+".png"
	if not ResourceLoader.exists(path):path="res://assets/quest_npcs/requester-placeholder.png"
	image.texture=load(path)
func position_requester(image: TextureRect):
	if is_instance_valid(image):Grid.place(image,image.get_parent().get_global_rect())
func open_story(q: Dictionary):
	if ui.locked or ui.modal_open() or ui.presenting:return
	var scene=_dialogue()
	if scene.get_parent()==null:ui.add_child(scene)
	var scene_quest=q.duplicate(true);scene_quest["cast"]=scene_cast(str(q.get("eventId","")),"request",q.get("cast",[]));scene_quest["sceneLabel"]="依頼時の話" if pages.c().get("activeQuest") is Dictionary else "依頼の話"
	var image=ui.content.find_child("QuestRequesterPortrait",true,false)
	scene.open(scene_quest,Callable() if pages.c().get("activeQuest") is Dictionary else func():open_picker(str(q.id)),Callable(),image)
func scene_cast(event_id: String,kind: String,fallback: Array=[]) -> Array:
	var request={"turnip":["farmer"],"kiln":["apprentice"],"wheel":["wheelwright"]}
	var delivery={"turnip":["weigher","farmer"],"kiln":["master"],"wheel":["merchant"]}
	return (request if kind=="request" else delivery).get(event_id,fallback).duplicate()
func play_scene(story: Array,portrait_key: String,cast: Array=[],event_id: String=""):
	if not event_id.is_empty():cast=scene_cast(event_id,"delivery",cast)
	if story.is_empty():return
	var scene=_dialogue()
	if scene.get_parent()==null:ui.add_child(scene)
	scene.open({"name":"依頼のあと","story":story,"portrait":portrait_key,"cast":cast})
func render_sluice_story(parent: Control, result: Dictionary) -> void:
	if result.get("storyId") != "sluice-bell" or not result.get("story") is Array or result.story.is_empty():
		return
	var lines: Array = result.story
	var first: Array = lines.front()
	if first.size() < 2:return
	var speaker := str(preload("res://quest_dialogue.gd").SPEAKERS.get(first[0], ""))
	var opening = pages.l(parent, str(first[1]) if speaker.is_empty() else speaker + "「" + str(first[1]) + "」")
	opening.name = "SluiceStoryOpening"
	opening.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if lines.size() > 1:
		var read = ui.local_button(parent, "続きを読む", play_scene.bind(lines.slice(1), str(result.get("portrait", "")), result.get("cast", [])), "md")
		read.name = "ResultStory"
		read.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

func open_picker(id: String):
	if ui.locked or ui.modal_open() or pages.c().get("phase")!="town" or pages.c().get("activeQuest") is Dictionary:return
	if id=="outpost-recon":
		var reply=await ui.act("accept",[id])
		if reply is Dictionary and reply.get("ok",false):ui.navigate("map")
		return
	if id in ["old-bridge-defense","north-rescue","seal-forger","outpost-beacon"]:
		await ui.act("accept",[id]);return
	picker_generation+=1;picker_owner="";submitted=false
	var generation=picker_generation;var token=pages.c().get("inventoryToken");var epoch=pages.epoch;var connection=ui.engine.connection_generation
	var offer: Dictionary = {}
	for q in pages.c().get("board", []):
		if str(q.get("id", "")) == id:
			offer = q
			break
	if offer.is_empty():return
	var candidates: Array=pages.c().get("cargoCandidates",[])
	picker_candidates=candidates.duplicate()
	var inv_by_char: Dictionary = pages.c().get("inventoryByCharacter", {})
	var single=candidates.size()==1
	var frame=Rect2i(3,2,4,6) if single else Rect2i(2,1,6,8)
	ui.dialog.open("運搬者の確認" if single else "荷物を持つポーターを選択",func(body,actions):
		var packing: Array = offer.get("packingHintFor", [])
		var prompt := "荷物を持つポーターを選び、決定してください。"
		if single:prompt="この運搬者で受注しますか？"
		if candidates.is_empty():prompt="荷物を受け取れるポーターがいません。"
		var hint := "\nこのまま受注できます。出発前にギルドの倉庫で荷重を調整できます。"
		var instruction = pages.l(body, prompt + (hint if not candidates.is_empty() and not packing.is_empty() and packing.size() == offer.get("hoursByPorter", {}).size() else ""))
		var choices=HBoxContainer.new() if single else HFlowContainer.new()
		choices.name="QuestCargoChoices"
		choices.add_theme_constant_override("separation",Tokens.SPACE_MD)
		choices.add_theme_constant_override("h_separation",Tokens.SPACE_MD)
		choices.add_theme_constant_override("v_separation",Tokens.SPACE_MD)
		body.add_child(choices)
		var info=body
		if single:
			info=VBoxContainer.new()
			info.alignment=BoxContainer.ALIGNMENT_CENTER
			info.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			info.add_theme_constant_override("separation",Tokens.SPACE_MD)
			choices.size_flags_vertical=Control.SIZE_EXPAND_FILL
			choices.add_child(info)
			instruction.reparent(info)
			instruction.add_theme_color_override("font_color",Tokens.POSITIVE)
		var estimate: Label = pages.l(info,"")
		estimate.name = "QuestCargoTravelEstimate"
		estimate.hide()
		var note_lbl: Label = pages.l(info,"ポーターの所持枠は無制限です。\n"+WEIGHT_EFFECTS)
		note_lbl.add_theme_font_size_override("font_size",Tokens.FONT_XS)
		note_lbl.add_theme_color_override("font_color",Tokens.MUTED_INK)
		var buttons: Array=[]
		var sole_choice:Callable
		var confirm=ui.primary(pages.b(actions,"決定",commit.bind(id,token,epoch,connection,generation),true));confirm.name="QuestCargoConfirm"
		for member in pages.roster():
			if not pages.c().selected.has(member.id) or member.job!="job_porter":continue
			if not candidates.has(member.id):continue
			var box=pages.card(choices);box.get_parent().custom_minimum_size.x=240
			if single:box.get_parent().size_flags_vertical=Control.SIZE_SHRINK_CENTER
			var choose_owner=func():
				if generation!=picker_generation or submitted:return
				picker_owner=str(member.id)
				instruction.text = prompt + (hint if packing.has(picker_owner) else "")
				estimate.hide()
				var hours = offer.get("hoursByPorter", {}).get(picker_owner)
				if hours != null:
					estimate.text = "現編成・休息なしで最短%d時間 ／ 希望%d時間以内\n遅配でも納品でき、基本報酬を受け取れます。" % [hours, offer.deadline]
					var opening: Dictionary=offer.get("openingByPorter",{}).get(picker_owner,{})
					if not opening.is_empty():
						var clock=preload("res://world_clock.gd")
						estimate.text+="\n峠経由　初戦 %s → 納品 %s（最終期限なし）" % [clock.hour_text(int(opening.firstArrival)),clock.hour_text(int(opening.delivery))]
					var packing_quote: Dictionary = offer.get("cratePackingByPorter", {}).get(picker_owner, {})
					if not packing_quote.is_empty():
						estimate.text += "\n%s　%s" % [pages.crate_route_text(packing_quote), pages.delivery_supplies()]
					estimate.visible = true
				for other in buttons:
					var selected=str(other.get_meta("owner_id"))==picker_owner;other.set_pressed_no_signal(selected);ui.mark_selected(other,selected)
				confirm.disabled=false;confirm.set_meta("base_disabled",false)
			var button=pages.b(box,str(member.name),choose_owner)
			sole_choice=choose_owner
			button.name="QuestCargoOwner_"+str(member.id);button.toggle_mode=true;button.set_meta("owner_id",str(member.id));button.custom_minimum_size=Vector2(224,210);button.clip_text=true;button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;button.alignment=HORIZONTAL_ALIGNMENT_CENTER;button.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP;button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
			button.icon=ui.portraits.texture(member,false);button.expand_icon=true;button.add_theme_constant_override("icon_max_width",140);buttons.append(button)
			var inv: Dictionary = inv_by_char.get(member.id, {})
			var wt_obj=PartyLoad.for_member(pages.c(),member.id)
			var wt_limit := int(inv.get("weightLimit", 0))
			var loaded: Dictionary = offer.get("cratePackingByPorter", {}).get(member.id, {})
			if not loaded.is_empty():
				pages.l(box, "積載Wt %s / %d" % [String.num(loaded.total,2).trim_suffix(".0"), loaded.limit]).name="QuestCargoWeight_" + str(member.id)
			elif wt_limit > 0:
				var has_total: bool = wt_obj is Dictionary and wt_obj.get("total") != null
				var cur_wt := float(wt_obj.get("total")) if has_total else 0.0
				var after_wt := cur_wt + int(offer.get("weight", 0))
				var over := has_total and after_wt > wt_limit
				var wt_text := ("Wt %s → %s / %d%s" % [PartyLoad.number(cur_wt), PartyLoad.number(after_wt), wt_limit, "（超過）" if over else ""]) if has_total else ("Wt 不明 / %d" % wt_limit)
				var wt_lbl: Label = pages.l(box, wt_text)
				wt_lbl.name = "QuestCargoWeight_" + str(member.id)
				wt_lbl.add_theme_font_size_override("font_size", Tokens.FONT_XS)
				wt_lbl.add_theme_color_override("font_color", Tokens.DANGER if over else Tokens.MUTED_INK)
		if single:choices.move_child(info,-1)
		if buttons.size()==1:sole_choice.call()
		pages.b(actions,"キャンセル",ui.dialog.close).name="QuestCargoCancel",func():picker_generation+=1;picker_owner="",Rect2(),frame)
func commit(id: String,token,epoch: int,connection: int,generation: int):
	if submitted or ui.locked or ui.closing or generation!=picker_generation or epoch!=pages.epoch or connection!=ui.engine.connection_generation or token!=pages.c().get("inventoryToken") or picker_owner.is_empty():return
	if not is_instance_valid(ui.dialog.window) or not ui.dialog.window.visible:return
	if picker_candidates!=pages.c().get("cargoCandidates",[]) or not picker_candidates.has(picker_owner) or pages.c().get("activeQuest") is Dictionary:return
	var owner_id=picker_owner;submitted=true;picker_generation+=1
	ui.dialog.close(false)
	await ui.act("acceptIntro" if pages.c().get("dispatchAccess",{}).get("offer")==id else "accept",[id,owner_id])
	var q=pages.c().get("activeQuest")
	if q is Dictionary:ui.destination=str(q.get("mapDestination",q.to))
