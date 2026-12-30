extends RefCounted
## Session-only selection. Existing Campaign.select commits one ordered ID array.
const HelpBadge=preload("res://help_badge.gd")
const LEGACY_PARTY_LIMIT=5
const Tokens=preload("res://ui_tokens.gd")
const UiMotion=preload("res://ui_motion.gd")
var owner_ref: WeakRef
var pages:
	get:return owner_ref.get_ref()
var ui
var chosen_id := ""
var current_id := ""
var reserve: VBoxContainer
var compare: HBoxContainer
var footer: Control
var detail_tab := 0
var current_tab := "ability"
var reserve_tab := "ability"
var origin_id := ""
var stage := "idle"
var mode := ""
var notice := ""
var generation := 0
var reserve_job := ""
var drag_serial := 0
func _init(owner):owner_ref=weakref(owner);ui=owner.ui
func c() -> Dictionary:return pages.c()
func party_limit() -> int:
	var value=c().get("partyLimit",LEGACY_PARTY_LIMIT)
	return int(value) if (value is int or value is float) and value>=1 else LEGACY_PARTY_LIMIT
func l(parent,text,large:=false):return ui.label_(parent,str(text),large)
func b(parent,text,fn,disabled:=false,preset:=""):return ui.button(parent,text,fn,disabled,preset)
func available() -> bool:return ui.page=="party" and pages.facility_entry.view!="warehouse" and c().get("guildAvailable",false) and c().get("phase")=="town" and c().get("location")=="astaris"
func busy() -> bool:return ui.locked or ui.presenting or ui.closing or ui.engine.disconnected or stage in ["pending","unknown","animating"]
func reset():
	generation+=1;chosen_id="";origin_id="";mode="";stage="idle";notice="";reserve_job=""
func person(id: String) -> Dictionary:
	for member in ui.roster():
		if member.id==id:return member
	return {}
func active(id: String) -> bool:return c().get("selected",[]).has(id)
func porter_count() -> int:return c().get("selected",[]).filter(func(id):return person(str(id)).get("job")=="job_porter").size()
func stamp() -> String:return JSON.stringify([pages.epoch,ui.engine.connection_generation,c().get("inventoryToken"),c().get("selected")])
func groups() -> Array:
	var current=[];var reserves=[]
	for id in c().get("selected",[]):
		var u=person(str(id))
		if not u.is_empty():current.append(u)
	for u in ui.roster():
		if not active(str(u.id)):reserves.append(u)
	return [reserves,current]
func visible_reserves(reserves: Array) -> Array:
	return reserves if reserve_job.is_empty() else reserves.filter(func(u):return str(u.get("job",""))==reserve_job)
func set_reserve_job(value: String):
	if not available() or busy() or ui.modal_open() or stage!="idle":return
	if value==reserve_job:return
	reserve_job=value
	var selected=person(chosen_id)
	if not selected.is_empty() and not active(chosen_id) and not visible_reserves([selected]).has(selected):
		notice="%sは絞り込み対象外のため、選択を解除しました。" % selected.name
		generation+=1;chosen_id="";origin_id="";mode=""
	else:notice=""
	ui.memory.request_focus("guild_reserve_job");ui.render()
func reserve_filter(parent):
	var filter_row=ui.row(parent);filter_row.name="GuildReserveFilter"
	var chooser=ui.mock_shell.job_filter(filter_row,reserve_job,set_reserve_job)
	chooser.name="GuildReserveJobFilter";chooser.disabled=busy() or stage!="idle";ui.memory.key(chooser,"guild_reserve_job")
	return filter_row
func render(parent):
	var lists=groups();var current=lists[1];var reserves=visible_reserves(lists[0])
	select_filtered_current(current,str(ui.mock_shell.roster_jobs.get("party","")))
	if active(chosen_id):chosen_id=""
	var split=ui.mock_shell.columns(parent);split.name="GuildColumns";split.custom_minimum_size.y=ui.mock_shell.content_height()
	split.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	var panel=PanelContainer.new();panel.name="GuildComparison";panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL;split.add_child(panel)
	var background=Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_NONE)
	panel.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	var center=VBoxContainer.new();center.add_theme_constant_override("separation",Tokens.SPACE_NONE);center.size_flags_horizontal=Control.SIZE_EXPAND_FILL;center.size_flags_vertical=Control.SIZE_EXPAND_FILL;panel.add_child(center)
	build_comparison(center)
	var reserve_panel=PanelContainer.new();reserve_panel.custom_minimum_size.x=ui.mock_shell.grid_cell().x*2;reserve_panel.add_theme_stylebox_override("panel",background);split.add_child(reserve_panel)
	reserve=VBoxContainer.new();reserve.name="GuildReserveColumn";reserve.size_flags_vertical=Control.SIZE_EXPAND_FILL;reserve.add_theme_constant_override("separation",Tokens.SPACE_NONE);reserve_panel.add_child(reserve)
	var reserve_margin=MarginContainer.new();reserve_margin.size_flags_vertical=Control.SIZE_EXPAND_FILL;reserve.add_child(reserve_margin)
	for edge in ["left","right","top","bottom"]:reserve_margin.add_theme_constant_override("margin_"+edge,Tokens.SPACE_SM)
	var reserve_body=VBoxContainer.new();reserve_body.size_flags_vertical=Control.SIZE_EXPAND_FILL;reserve_margin.add_child(reserve_body)
	var heading=ui.row(reserve_body)
	l(heading,"控え %d人" % lists[0].size()).name="GuildReserveHeading"
	HelpBadge.attach(heading,"雇用費","1日分はレベル×2 G、元主人公はレベル×1 G。現主人公にはかかりません。\n雇う時に初日分を払い、以降はその仲間を雇ってから24時間ごとに支払います。\n不足分は次の入金から精算します。戦闘不能の間も雇用は続き、死亡すると以後の雇用費はかかりません。","HelpGuildHire",24)
	if c().get("registrationBook",false) and c().get("activeQuest")==null:
		var register=ui.local_button(reserve_body,"隊員登録書を使う",func():ui.character_creator.open_registration(),"md")
		register.name="GuildRegisterMember"
	if c().get("activeQuest")==null:
		for member in ui.roster():
			if member.get("registered",false):
				ui.local_button(reserve_body,"登録隊員を編集",ui.character_creator.open.bind(true,member)).name="GuildEditRegistered"
				break
	reserve_filter(reserve_body)
	var body=ui.scroller(reserve_body);body.get_parent().name="GuildReserveScroll";ui.memory.watch(body.get_parent(),"guild_reserves_"+reserve_job)
	var PartyLoad = preload("res://party_load.gd")
	for u in reserves:
		var id=str(u.id);var button=b(body,"",choose.bind(id),busy());button.name="GuildMember_"+id;button.custom_minimum_size=Vector2(300,116)
		button.set_script(preload("res://guild_member_card.gd"));button.configure(self,id);button.set_meta("member_id",id);button.set_meta("guild_active",false);ui.memory.key(button,"guild_member_"+id)
		ui.mark_selected(button,id==chosen_id)
		button.tooltip_text=str(u.name)
		var margin=MarginContainer.new();margin.mouse_filter=Control.MOUSE_FILTER_IGNORE;button.add_child(margin);margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for edge in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+edge,Tokens.SPACE_SM)
		var line=ui.row(margin);line.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var face=ui.portrait(line,u,false,40);face.custom_minimum_size=Vector2(44,72);face.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var copy=VBoxContainer.new();copy.mouse_filter=Control.MOUSE_FILTER_IGNORE;copy.size_flags_horizontal=Control.SIZE_EXPAND_FILL;copy.add_theme_constant_override("separation",Tokens.SPACE_NONE);line.add_child(copy)
		var load_info: Dictionary = PartyLoad.for_member(c(), id)
		var weight_limit = c().get("inventoryByCharacter", {}).get(id, {}).get("weightLimit")
		var weight_text := PartyLoad.caption(load_info.total, weight_limit, float(load_info.get("share", 0.0)))
		var overloaded: bool = not u.get("dead", false) and float(u.get("hp", 0)) > 0 and load_info.total != null and weight_limit != null and float(load_info.total) > float(weight_limit)
		if overloaded: weight_text += "（超過）"
		var rows := [
			str(u.name),
			"%s · Lv.%d · %d G/日" % [u.get("role",""),u.get("level",1),u.get("dailyFee",0)],
			("登録隊員 · " if u.get("registered",false) else "")+ui.mock_shell.member_condition(u),
			weight_text,
		]
		for i in range(rows.size()):
			var label=l(copy,rows[i]);label.add_theme_font_size_override("font_size",Tokens.FONT_SM);label.autowrap_mode=TextServer.AUTOWRAP_OFF;label.clip_text=true;label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;label.mouse_filter=Control.MOUSE_FILTER_IGNORE
			if i == 3:
				label.name = "GuildMemberWeight_" + id
				if overloaded: label.add_theme_color_override("font_color", Tokens.DANGER)
	if reserves.is_empty():l(body,"この職業の控えはいません")
	var add_footer=VBoxContainer.new();add_footer.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	add_footer.custom_minimum_size.y=ui.mock_shell.grid_cell().y-Tokens.SPACE_SM;reserve_body.add_child(add_footer)
	var add_divider=ColorRect.new();add_divider.color=Tokens.BORDER;add_divider.custom_minimum_size.y=Tokens.BORDER_WIDTH;add_divider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;add_divider.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_footer.add_child(add_divider)
	var add_center=CenterContainer.new();add_center.size_flags_vertical=Control.SIZE_EXPAND_FILL;add_footer.add_child(add_center)
	var add=b(add_center,"編成に加える",func():guild_action("add",chosen_id),busy() or candidate("add","",chosen_id).is_empty(),"lg_md");add.name="GuildAdd";add.size_flags_horizontal=Control.SIZE_SHRINK_CENTER;ui.action_button(add,"lg_md")
	update_contract_button(add,chosen_id,"add");update_remove_button();ui.mock_shell.refresh_roster_selection()
func select_tab(index: int):
	var names=["ability","equipment","skills","inventory"]
	if index<0 or index>=names.size():return
	select_party_tab(names[index])

func select_party_tab(tab: String):
	if current_tab==tab:return
	current_tab=tab
	detail_tab={"ability":0,"equipment":1,"skills":2,"inventory":3}.get(tab,0)
	refresh_selection()

func select_reserve_tab(tab: String):
	if reserve_tab==tab:return
	reserve_tab=tab
	refresh_selection()

func refresh_selection():
	if not is_instance_valid(compare) or not compare.is_inside_tree():
		ui.render()
		return
	ui.refresh_panel(func():
		var center=compare.get_parent()
		center.remove_child(compare)
		compare.queue_free()
		build_comparison(center)
		for button in reserve.find_children("GuildMember_*","Button",true,false):
			var selected=button.get_meta("member_id")==chosen_id
			if button.get_meta("selected",false)!=selected:ui.mark_selected(button,selected)
		var add=reserve.find_child("GuildAdd",true,false)
		update_contract_button(add,chosen_id,"add")
		update_remove_button()
		ui.mock_shell.refresh_roster_selection())

func build_comparison(center):
	var cell=ui.mock_shell.grid_cell()
	var active_u=person(current_id)
	var reserve_u=person(chosen_id)
	compare=HBoxContainer.new();compare.name="GuildComparisonDetails";compare.size_flags_horizontal=Control.SIZE_EXPAND_FILL;compare.size_flags_vertical=Control.SIZE_EXPAND_FILL;compare.add_theme_constant_override("separation",Tokens.SPACE_NONE);center.add_child(compare)
	render_member_sheet(compare,active_u,current_tab,select_party_tab,"GuildTab_",false)
	var mid=VBoxContainer.new();mid.custom_minimum_size=Vector2(cell.x*2,ui.mock_shell.content_height());mid.size_flags_horizontal=Control.SIZE_EXPAND_FILL;mid.size_flags_vertical=Control.SIZE_EXPAND_FILL;mid.add_theme_constant_override("separation",Tokens.SPACE_NONE);compare.add_child(mid)
	var swap_margin=MarginContainer.new();swap_margin.name="GuildSwapColumnRegion";swap_margin.size_flags_horizontal=Control.SIZE_EXPAND_FILL;swap_margin.size_flags_vertical=Control.SIZE_EXPAND_FILL
	for edge in ["left","right","top","bottom"]:swap_margin.add_theme_constant_override("margin_"+edge,Tokens.SPACE_MD)
	mid.add_child(swap_margin)
	var swap_column=VBoxContainer.new();swap_column.name="GuildSwapColumn";swap_column.alignment=BoxContainer.ALIGNMENT_CENTER;swap_column.add_theme_constant_override("separation",Tokens.SPACE_MD);swap_margin.add_child(swap_column)
	var swap=b(swap_column,"入れ替える",prepare.bind("swap",current_id,chosen_id),busy() or candidate("swap",current_id,chosen_id).is_empty(),"lg_md");swap.name="GuildSwap";swap.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
	if int(c().get("unpaidWages",0))>0:l(swap_column,"未払い雇用費 %d G" % c().unpaidWages)
	var notice_panel=PanelContainer.new();notice_panel.size_flags_horizontal=Control.SIZE_FILL;notice_panel.visible=not notice.is_empty()
	notice_panel.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_SM));swap_column.add_child(notice_panel)
	var notice_label=l(notice_panel,notice);notice_label.name="GuildNotice";notice_label.add_theme_font_size_override("font_size",Tokens.FONT_SM);notice_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	footer=VBoxContainer.new();footer.name="GuildActions";footer.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	footer.custom_minimum_size.y=cell.y;mid.add_child(footer)
	var footer_margin=MarginContainer.new();footer_margin.size_flags_vertical=Control.SIZE_EXPAND_FILL;footer_margin.add_theme_constant_override("margin_left",Tokens.SPACE_MD);footer_margin.add_theme_constant_override("margin_right",Tokens.SPACE_MD);footer_margin.add_theme_constant_override("margin_bottom",Tokens.SPACE_SM);footer.add_child(footer_margin)
	var footer_center=CenterContainer.new();footer_center.size_flags_vertical=Control.SIZE_EXPAND_FILL;footer_margin.add_child(footer_center)
	var controls=VBoxContainer.new()
	controls.add_theme_constant_override("separation",Tokens.SPACE_SM)
	footer_center.add_child(controls)
	var names=preload("res://journey_advice.gd").memorial(c())
	if not names.is_empty():
		b(controls,"名鑑",func():
			ui.dialog.open("名鑑　旅を共にした仲間",func(body,actions):
				for who in names:l(body,"✦　%s　戦死" % who)
				ui.local_button(actions,"閉じる",ui.dialog.close))).name="GuildMemorial"
	if c().has("workshop") or c().has("workshopPreview") or c().get("warehouse", {}).has("north-silver"):
		var ws_btn: Button = b(controls, "工房", open_workshop_dialog, busy(), "md")
		ws_btn.name = "GuildWorkshopButton"
	if c().has("reserveTraining") or c().has("workshop"):
		var tr_btn: Button = b(controls, "控え訓練", open_training_dialog, busy(), "md")
		tr_btn.name = "GuildTrainingButton"
	if c().has("townCredit"):
		var st_btn: Button = b(controls, "在庫納品", open_stock_dialog, busy(), "md")
		st_btn.name = "GuildStockButton"
	var asp_profile: Dictionary = c().get("playerProfile", {}) if c().get("playerProfile") is Dictionary else {}
	var has_aspiration: bool = c().get("aspiration", null) != null or asp_profile.has("aspiration")
	if c().has("workshop") and not bool(asp_profile.get("returningPlayer", false)) and not has_aspiration and int(c().get("completed", 0)) == 0 and c().get("activeQuest") == null:
		var asp_btn: Button = b(controls, "抱負", open_aspiration_dialog, busy(), "md")
		asp_btn.name = "GuildAspirationButton"
	var context=pages.party_view.workspace.hiring
	var caption="戻る" if context.is_empty() else "依頼に戻る" if context.origin=="board" else "地図に戻る"
	var back=b(controls,caption,leave_formation,busy(),"md");back.name="GuildReturn"
	render_member_sheet(compare,reserve_u,reserve_tab,select_reserve_tab,"GuildReserveTab_",true)

func leave_formation() -> void:
	notice=""
	if pages.party_view.workspace.return_from_guild():return
	pages.facility_entry.back()

static func wearer_summary(data: Dictionary) -> String:
	var parts: Array[String]=[]
	for holder in data.get("holders",[]):
		if holder.get("ownerId")!=null and holder.ownerId==data.get("targetId") and holder.get("equipped",false):
			var current=data.get("targetWeight")
			if current is Dictionary:
				return "本人が装備中　引渡不要　総Wt %d / %d（変更なし）" % [current.before,current.limit]
	for key in ["targetCanReceive","targetEligible"]:
		var label="受取" if key=="targetCanReceive" else "装備"
		var reason=data.get("targetReceiveReason" if key=="targetCanReceive" else "targetEligibilityReason")
		var ok=data.get(key)
		var status="未判定" if ok==null else ("可" if ok else "不可")
		if ok==false and reason is String and not reason.is_empty():status+="（"+reason+"）"
		parts.append(label+status)
	var w=data.get("targetWeight")
	if w is Dictionary and w.get("before")!=null and w.get("after")!=null and w.get("limit")!=null:
		parts.append("総Wt %d → %d / %d%s（旧装備は所持）" % [w.before,w.after,w.limit," 超過" if w.after>w.limit else ""])
	return "　".join(parts)

# Same native quote dimensions across routes. Unknown values stay unreported.
static func logistics_cost(opt: Dictionary) -> String:
	var parts: Array[String]=[]
	if opt.get("price")!=null:
		var cost="%dG" % int(opt.price)
		if opt.get("wages")!=null:cost+=" ＋賃金%dG" % int(opt.wages)
		parts.append("費用 "+cost)
	if opt.get("hours")!=null:parts.append("所要%d時間" % int(opt.hours))
	if opt.get("remainingGold")!=null:parts.append("残金%dG" % int(opt.remainingGold))
	if int(opt.get("shortfall",0))>0:parts.append("%dG不足" % int(opt.shortfall))
	return "　".join(parts)

static func logistics_risk(opt: Dictionary, include_credit: bool=true) -> String:
	var parts: Array[String]=[]
	var w=opt.get("targetWeight")
	if w is Dictionary and w.get("before")!=null and w.get("after")!=null and w.get("limit")!=null:
		parts.append("総Wt %d → %d / %d%s" % [w.before,w.after,w.limit," 超過" if w.after>w.limit else ""])
	if include_credit and opt.get("creditDelta")!=null:
		parts.append("信用変化なし" if int(opt.creditDelta)==0 else "信用 %+d" % int(opt.creditDelta))
	if include_credit and opt.has("deadline") and opt.deadline==null:parts.append("依頼期限なし")
	var risk=opt.get("risk")
	if risk is String and not risk.is_empty():parts.append("危険："+risk)
	if opt.get("deadlineMargin")!=null:
		var margin=int(opt.deadlineMargin)
		parts.append("期限余裕%d時間" % margin if margin>=0 else "期限超過見込%d時間" % -margin)
	if opt.get("escortMissing",false) and (int(opt.get("roundTrips",0))>0 or int(opt.get("outboundHours",0))+int(opt.get("returnHours",0))>0):parts.append("護衛不足")
	return "　".join(parts)

func logistics_holder(h: Dictionary) -> String:
	var caption=str(h.get("name","不明"))+("（装備中）" if h.get("equipped",false) else "（所持）")
	if h.get("moving",false):
		var target=h.get("destination")
		caption+=" 移動中"+("→"+ui.town_name(target) if target is String else "")
		if h.get("remainingHours")!=null:caption+=" あと%d時間" % int(h.remainingHours)
	elif h.get("town") is String:caption+=" "+ui.town_name(h.town)
	if int(h.get("count",1))>1:caption+=" ×%d" % int(h.count)
	return caption

func material_plan(plan: Dictionary) -> String:
	var parts: Array[String]=[]
	if plan.mode=="contract":
		var id=plan.get("offerId")
		if plan.get("questToken")!=null:
			parts.append("素材便　受注中")
		elif id==null:
			return "素材便　"+(plan.reason if plan.get("reason") is String else "掲示なし")
		else:
			var offers: Array=c().get("board",[])
			var desk=c().get("desk")
			if desk is Dictionary:
				for team in desk.parties:
					if team.id==plan.get("partyId"):offers=team.get("offers",[])
			var listed=offers.any(func(q):return q.id==id)
			parts.append("素材便・北の銀を工房へ　"+("受注可" if listed and plan.get("canAccept")==true else "受注不可"))
		parts.append(preload("res://journey_advice.gd").silver_reward(plan))
		if plan.get("deadline")!=null and plan.get("elapsed")!=null:
			parts.append("配達 %d / 希望%d時間%s" % [plan.elapsed,plan.deadline," 遅配見込" if plan.get("late") else ""])
		parts.append("+%dG・%dRP" % [plan.reward,plan.rp])
	elif plan.mode=="owned":
		parts.append("所持済みの銀を使用" if plan.usableSilver>0 else "所持済みの銀を回収")
	else:
		parts.append("自費購入　北の銀 ×%d　%dG" % [plan.purchaseCount,plan.materialPrice])
	parts.append("往路%d＋帰路%d＋製作%d＝%d時間" % [plan.outboundHours,plan.returnHours,plan.craftHours,plan.hours])
	parts.append("製作費%dG　購入・製作計%dG＋賃金%dG　残金%dG" % [plan.craftCost,plan.price,plan.wages,plan.remainingGold])
	if plan.get("shortfall",0)>0:parts.append("製作時%dG不足" % plan.shortfall)
	if plan.get("projectedUnpaid",0)>0:parts.append("完成時未払%dG" % plan.projectedUnpaid)
	if plan.get("reason") is String:parts.append(plan.reason)
	var dimensions=logistics_risk(plan,false)
	var next=plan.get("nextAction")
	if next is String and not next.is_empty() and not parts.has(next):dimensions+="　次："+next
	return "　".join(parts)+("\n"+dimensions if not dimensions.is_empty() else "")

static func silver_source(craft: Dictionary) -> String:
	return "（素材便の銀）" if craft.get("sourceOfferId")!=null and craft.get("sourceQuestToken")!=null else ""

func open_workshop_dialog() -> void:
	if not available() or busy() or ui.modal_open():return
	if not active(current_id):
		notice="左の名簿で装備する人を選んでください。"
		refresh_selection()
		return
	await open_workshop_for(current_id,chosen_id,false)

func workshop_allowed(dispatch_mode: bool) -> bool:
	if busy() or ui.modal_open():return false
	if not dispatch_mode:return available()
	return ui.page=="dispatch" and ui.dispatch_desk.workshop_ready()

func workshop_context(dispatch_mode: bool) -> String:
	return stamp()+str(c().get("desk",{}).get("key","")) if dispatch_mode else stamp()

func workshop_context_matches(target: String,assistant: String,context: String,dispatch_mode: bool) -> bool:
	return workshop_allowed(dispatch_mode) and context==workshop_context(dispatch_mode) and (dispatch_mode or (current_id==target and chosen_id==assistant))

func open_workshop_for(target: String,assistant: String,dispatch_mode: bool) -> void:
	if not workshop_allowed(dispatch_mode) or not active(target):return
	var ws: Variant = c().get("workshop", {})
	var ws_dict: Dictionary = ws if ws is Dictionary else {}
	var context:=workshop_context(dispatch_mode)
	var preview: Variant
	var logistics_var: Variant
	var active_craft: Variant = ws_dict.get("active", null)
	var completed: Variant = ws_dict.get("completed", [])
	if ui.engine != null:
		var cmp_args: Dictionary = {"targetItemId": "armor-silver-1", "targetId": target}
		if not assistant.is_empty():
			cmp_args["assistantId"] = assistant
		var cmp_reply: Dictionary = await ui.engine.request({"op": "campaign", "action": "logisticsComparison", "args": [cmp_args]})
		if bool(cmp_reply.get("ok", false)) and cmp_reply.get("logisticsComparison") is Dictionary:
			var comparison: Dictionary = cmp_reply.logisticsComparison
			if comparison.get("targetId")==target:logistics_var=comparison
		if not workshop_context_matches(target,assistant,context,dispatch_mode):return
	if not (active_craft is Dictionary) and not assistant.is_empty() and ui.engine != null:
		var reply: Dictionary = await ui.engine.request({"op": "campaign", "action": "workshopPreview", "args": [{"recipeId": "armor-silver-1", "assistantId": assistant, "targetId": target}]})
		if bool(reply.get("ok", false)) and reply.get("workshopPreview") is Dictionary:
			preview = reply.get("workshopPreview")
		if not workshop_context_matches(target,assistant,context,dispatch_mode):return
	ui.dialog.open("工房　銀製の軽鎧＋1", func(body: Node, actions: Node):
		if not logistics_var is Dictionary:
			l(body,"装備条件を確認できません。選び直してください。")
		var goal=c().get("emmaWorkshop")
		if goal is Dictionary:
			l(body,"任意の目標　"+str(goal.title)+"\n"+str(goal.text)).name="WorkshopEmmaGoal"
		if logistics_var is Dictionary:
			var log_dict: Dictionary = logistics_var
			var tgt: Dictionary = log_dict.get("targetGear", {}) if log_dict.get("targetGear") is Dictionary else {}
			l(body, "対象完成品：%s（定価 %dG ／ Wt %d ／ DEF +%d）" % [
				str(tgt.get("name", "銀製の軽鎧＋1")),
				int(tgt.get("price", 190)),
				int(tgt.get("weight", 4)),
				int(tgt.get("def", 6)),
			]).name = "LogisticsTargetHeader"
			var wearer:=person(target)
			var fit:=wearer_summary(log_dict)
			var weight=c().inventoryByCharacter[target].weight.total
			var old_armor: Dictionary=wearer.equipmentDetails.upperBody
			if not log_dict.has("targetWeight") and weight!=null and tgt.get("slot")=="armor":
				var removed:=0 if old_armor.type=="empty" else int(old_armor.get("weight",1))
				var limit: int=c().inventoryByCharacter[target].weightLimit
				var after:=int(weight)-removed+int(tgt.weight)
				if log_dict.get("targetEligible")==true:
					fit+="　Wt %d → %d / %d%s（旧鎧を預けた場合）" % [weight,after,limit," 超過" if after>limit else ""]
				else:
					fit+="　Wt %d / %d" % [weight,limit]
			l(body,"%s　%s" % [wearer.name,fit]).name="LogisticsWearer"
			if not assistant.is_empty():l(body,"製作補佐　"+str(person(assistant).name))
			elif log_dict.get("assistantId") is String:
				var estimate=person(log_dict.assistantId)
				l(body,"補佐未選択　%sで試算（費用・工期は補佐で変わります）" % estimate.get("name","仮の補佐")).name="LogisticsEstimate"
			var opts: Variant = log_dict.get("options", [])
			if opts is Array:
				for opt_var in opts:
					if not (opt_var is Dictionary): continue
					var opt: Dictionary = opt_var
					var oid: String = str(opt.get("id", ""))
					var avail_txt: String = "可" if bool(opt.get("available", false)) else "不可"
					var detail_txt: String = ""
					if oid == "handDown":
						var holder_names: Array[String] = []
						var local_var: Variant = opt.get("localHolders", opt.get("holders", []))
						if local_var is Array:
							for h_var in local_var:
								if not (h_var is Dictionary): continue
								var h: Dictionary = h_var
								holder_names.append(logistics_holder(h))
						var remote_cnt: int = int(opt.get("remoteCount", 0))
						var moving_cnt: int = int(opt.get("movingCount", 0))
						var status_parts: Array[String] = ["同町 %d件" % int(opt.get("localCount", holder_names.size()))]
						if remote_cnt > 0:
							status_parts.append("別町 %d件" % remote_cnt)
						if moving_cnt > 0:
							status_parts.append("移動中 %d件" % moving_cnt)
						avail_txt="在庫の所在"
						if opt.has("canHandOver"):
							avail_txt="引渡可" if opt.canHandOver else "引渡不可"
							if opt.canHandOver and opt.get("targetEligible")==false:avail_txt+="・装備不可"
						if log_dict.get("holders",[]).any(func(h):return h.get("ownerId")==target and h.get("equipped",false)):
							avail_txt="本人が装備中・引渡不要"
						detail_txt = "／".join(status_parts) + (("：" + "・".join(holder_names)) if not holder_names.is_empty() else "")
						for h in opt.get("remoteHolders",[])+opt.get("movingHolders",[]):
							detail_txt+="　"+logistics_holder(h)
						if log_dict.get("holders",[]).any(func(h):return h.get("ownerId")==target and h.get("equipped",false)):
							detail_txt+="　次：装備維持（買い直し不要）"
						elif opt.get("canHandOver",false):
							var routes: Array[String]=[]
							if opt.get("localHolders",[]).any(func(h):return h.get("ownerId")==target):routes.append("本人の所持品を装備")
							if opt.get("localHolders",[]).any(func(h):return h.get("ownerId")=="warehouse"):routes.append("倉庫から出庫")
							if opt.get("localHolders",[]).any(func(h):return h.get("ownerId") not in [target,"warehouse"]):routes.append("同町の所持者から渡す")
							if not routes.is_empty():detail_txt+="　次："+"／".join(routes)
						elif remote_cnt>0 or moving_cnt>0:detail_txt+="　次：所在を確認し、到着・回収後に渡す"
					elif oid == "directBuy":
						var shop_name=opt.get("shopTownName")
						detail_txt = "%sの店で購入（店までの時間・帰路なし）" % shop_name if shop_name is String and not shop_name.is_empty() else "取扱店なし"
						if opt.get("reason") is String:detail_txt+="　"+opt.reason
					elif oid == "contractDelivery":
						if log_dict.get("contractDelivery") is Dictionary:continue
						var usable_silver: int = int(opt.get("usableSilver", opt.get("materialOwned", 0)))
						var other_silver: int = int(opt.get("remoteOrMovingSilver", 0))
						var silver_txt: String = "工房の銀 %d個" % usable_silver
						if other_silver > 0:
							silver_txt += "（別町/移動中%d個は除外）" % other_silver
						avail_txt="見積"
						detail_txt = "%s ／ 素材%dG＋製作%dG＝%dG ／ %d時間 ／ %s" % [
							silver_txt,
							int(opt.get("materialPrice", 60)),
							int(opt.get("craftCost", 90)),
							int(opt.get("price", 150)),
							int(opt.get("hours", 8)),
							str(opt.get("bonusTag", "標準仕上げ")),
						]
						if usable_silver==0 and other_silver>0:
							detail_txt=silver_txt+" ／ 回収後の製作 %dG・%d時間（回収時間を除く）" % [opt.craftCost,opt.craftHours]
						elif int(c().gold)<int(opt.price):
							avail_txt="資金不足"
					var caption: String="素材調達と製作" if oid=="contractDelivery" else str(opt.get("label",""))
					var dimensions="　".join([logistics_cost(opt),logistics_risk(opt)]).strip_edges()
					var next=opt.get("nextAction")
					if next is String and not next.is_empty() and not detail_txt.contains(next):
						dimensions+="　次："+next
					l(body, "%s [%s] %s%s" % [caption, avail_txt, detail_txt,"\n"+dimensions if not dimensions.is_empty() else ""]).name = "LogisticsOpt_" + oid
			if log_dict.get("contractDelivery") is Dictionary:
				l(body,"完成までの見積（最短経路・寄り道なし）")
				for key in ["contractDelivery","selfPurchase"]:
					if log_dict.get(key) is Dictionary:l(body,material_plan(log_dict[key])).name="LogisticsOpt_"+key
		if dispatch_mode and c().get("location")!="astaris":
			l(body,"製作の開始・完成品の受取は本部アスタリスで行います。").name="WorkshopHomeHint"
		if active_craft is Dictionary:
			l(body, "制作中：%s（完了予定 %d時／補佐：%s／%s）" % [
				"銀製の軽鎧＋1",
				int(active_craft.get("finishAt", 0)),
				str(person(str(active_craft.get("assistantId", ""))).get("name","不明")),
				str(active_craft.get("bonusTag", "")),
			]+silver_source(active_craft)).name = "WorkshopActiveInfo"
		elif preview is Dictionary and bool(preview.get("ok", false)):
			var contrib: Dictionary = preview.get("contributions", {}) if preview.get("contributions") is Dictionary else {}
			var str_c: Dictionary = contrib.get("str", {}) if contrib.get("str") is Dictionary else {}
			var int_c: Dictionary = contrib.get("int", {}) if contrib.get("int") is Dictionary else {}
			l(body, "%s ｜ %dG ／ %d時間 ｜ %s" % [
				str(preview.get("label", "銀製の軽鎧＋1")),
				int(preview.get("cost", 0)),
				int(preview.get("duration", 0)),
				str(preview.get("bonusTag", "")),
			]+silver_source(preview)).name = "WorkshopPreviewSummary"
			var comparison=preview.get("comparison")
			if comparison is Dictionary and comparison.get("targetId")==target and comparison.get("deltas") is Dictionary:
				l(body,"装備単体の差　Wt %+d" % comparison.deltas.weight)
			l(body, "STR寄与：%s ／ INT寄与：%s" % [str(str_c.get("effect", "なし")), str(int_c.get("effect", "なし"))]).name = "WorkshopPreviewStats"
			var can_start: bool = bool(preview.get("canStart", false)) and c().get("location")=="astaris"
			if not can_start and not str(preview.get("reason", "")).is_empty():
				l(body, str(preview.reason).replace("north-silver","北の銀")).name = "WorkshopPreviewReason"
			var start_btn: Button = ui.local_button(actions, "制作を開始", func():
				ui.dialog.close()
				await ui.act("startCraft", [{"recipeId": str(preview.get("recipeId", "armor-silver-1")), "assistantId": assistant, "targetId": target}])
			, "md")
			start_btn.name = "WorkshopStartCraft"
			start_btn.disabled = not can_start or assistant.is_empty()
		else:
			l(body, "控え隊員を選び、素材「北の銀」と資金で銀製の軽鎧＋1を試作できます（完成後の補佐は自動で元隊に戻りません）。").name = "WorkshopEmptyHint"
		if completed is Array:
			for entry in completed:
				if not entry is Dictionary or bool(entry.get("claimed", false)): continue
				var cid: String = str(entry.get("id", ""))
				l(body, "完成：銀製の軽鎧＋1　倉庫で受取後、装備は別途変更できます。"+silver_source(entry))
				var claim_btn: Button = ui.local_button(actions, "受け取る", func():
					ui.dialog.close()
					await ui.act("claimCraft", [cid])
				, "md")
				claim_btn.name = "WorkshopClaim_" + cid
				claim_btn.disabled = c().get("location")!="astaris"
		ui.local_button(actions, "閉じる", ui.dialog.close).name = "WorkshopClose"
	)

func open_training_dialog() -> void:
	open_training_for(chosen_id,false)

func open_training_for(assistant: String,dispatch_mode: bool) -> void:
	if not workshop_allowed(dispatch_mode) or c().get("location")!="astaris":return
	var training_map: Dictionary = c().get("reserveTraining", {}) if c().get("reserveTraining") is Dictionary else {}
	ui.dialog.open("控えの短期訓練", func(body: Node, actions: Node):
		if training_map.is_empty():
			l(body, "現在訓練中の控えはいません。訓練中は出発・編成できません。").name = "TrainingEmpty"
		for member_id in training_map:
			var row: Variant = training_map[member_id]
			if not row is Dictionary: continue
			l(body, "%s：%s ＋%d（完了予定 %d時）" % [
				str(person(str(member_id)).get("name","不明")),
				str(row.get("stat", "")).to_upper(),
				int(row.get("delta", 1)),
				int(row.get("finishAt", 0)),
			]).name = "TrainingActive_" + str(member_id)
			var cancel_btn: Button = ui.local_button(actions, "中止", func():
				ui.dialog.close()
				await ui.act("cancelTraining", [str(member_id)])
			, "md")
			cancel_btn.name = "TrainingCancel_" + str(member_id)
		if not assistant.is_empty() and not active(assistant) and not training_map.has(assistant):
			for stat_key in ["str", "int", "agi"]:
				var s_btn: Button = ui.local_button(actions, "%s訓練" % str(stat_key).to_upper(), func():
					ui.dialog.close()
					await ui.act("startTraining", [{"memberId": assistant, "stat": str(stat_key)}])
				, "md")
				s_btn.name = "TrainingStart_" + str(stat_key).to_upper()
		ui.local_button(actions, "閉じる", ui.dialog.close).name = "TrainingClose"
	)

func open_stock_dialog(allow_board: bool = false) -> void:
	if (not available() and not (allow_board and c().get("phase") == "town")) or busy() or ui.modal_open(): return
	var wh: Dictionary = c().get("warehouse", {}) if c().get("warehouse") is Dictionary else {}
	var credit_map: Dictionary = c().get("townCredit", {}) if c().get("townCredit") is Dictionary else {}
	var here: String = str(c().get("location", "astaris"))
	var credit_now: int = int(credit_map.get(here, 0))
	ui.dialog.open("在庫納品で町信用を回復", func(body: Node, actions: Node):
		l(body, "%s の町信用：%d（ギルドRPとは別管理）" % [ui.town_name(here), credit_now]).name = "StockCreditNow"
		for item_id in ["north-silver", "bandage"]:
			var count: int = int(wh.get(item_id, 0))
			if count <= 0: continue
			var btn: Button = ui.local_button(actions, "%sを1個納品（残%d）" % ["北の銀" if item_id=="north-silver" else "包帯", count], func():
				ui.dialog.close()
				await ui.act("deliverStock", [{"town": here, "itemId": str(item_id), "count": 1}])
			, "md")
			btn.name = "StockDeliver_" + str(item_id)
		ui.local_button(actions, "閉じる", ui.dialog.close).name = "StockClose"
	)

func open_aspiration_dialog() -> void:
	if not available() or busy() or ui.modal_open(): return
	ui.dialog.open("創設の抱負（1回のみ・未選択も後で到達可）", func(body: Node, actions: Node):
		l(body, "初便の出発前にギルドの方針を1つ選べます。").name = "AspirationPrompt"
		for spec in [["steady", "堅実な運搬屋"], ["speed", "俊足の急便"], ["trust", "地域の信頼"]]:
			var btn: Button = ui.local_button(actions, str(spec[1]), func():
				ui.dialog.close()
				await ui.act("chooseAspiration", [str(spec[0])])
			, "md")
			btn.name = "Aspiration_" + str(spec[0])
		ui.local_button(actions, "閉じる", ui.dialog.close).name = "AspirationClose"
	)

func render_member_sheet(parent: Control,u: Dictionary,tab: String,on_tab: Callable,tab_prefix: String,is_reserve: bool):
	if u.is_empty():
		var empty_region=Control.new()
		empty_region.name="GuildReserveDetailRegion" if is_reserve else "GuildActiveDetailRegion"
		empty_region.custom_minimum_size=Vector2(ui.mock_shell.grid_cell().x*2,ui.mock_shell.content_height())
		empty_region.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		empty_region.size_flags_vertical=Control.SIZE_EXPAND_FILL
		empty_region.mouse_filter=Control.MOUSE_FILTER_IGNORE
		parent.add_child(empty_region)
		var detail_stub=Control.new()
		detail_stub.name="GuildReserveDetail" if is_reserve else "GuildActiveDetail"
		detail_stub.mouse_filter=Control.MOUSE_FILTER_IGNORE
		empty_region.add_child(detail_stub)
		return
	var sheet=preload("res://member_loadout_column.gd").new()
	sheet.name="GuildReserveDetailRegion" if is_reserve else "GuildActiveDetailRegion"
	parent.add_child(sheet)
	sheet.build(ui,u,tab,on_tab,tab_prefix,busy(),true,true)
	sheet.panel.name="GuildReserveDetail" if is_reserve else "GuildActiveDetail"
	var tab_bar=sheet.panel.find_child("LoadoutTabBar",true,false)
	if tab_bar!=null:tab_bar.name="GuildReserveTabs" if is_reserve else "GuildInfoTabs"
	var side="reserve" if is_reserve else "active"
	match tab:
		"equipment":
			sheet.equipment(ui,u,"","GuildEq_"+str(u.id)+"_",func(_item):pass,Callable(),true,true)
		"inventory":
			var give=Callable()
			if not is_reserve and active(u.id):
				var valid=transfer_current.bind(u.id,stamp(),weakref(sheet))
				give=pages.party_view.workspace.choose_recipient.bind(u.id,valid)
			var items=sheet.render_readonly_inventory(ui,u,"GuildInv_"+str(u.id)+"_",Callable(),null,"GuildInventory_"+side,"アイテムはありません",true,give)
			var context=pages.party_view.workspace.hiring
			if not is_reserve and context.get("origin") in ["board","map"] and context.epoch==pages.epoch:
				var manage=b(items,"荷物を整理",resume_packing.bind(u.id),busy(),"md")
				manage.name="GuildResumePacking"
				items.move_child(manage,0)
		"ability":
			sheet.render_ability(ui,u,false,"GuildAbility_"+side,"guild_ability_"+side)
		"skills":
			sheet.render_skills(ui,u,"GuildSkill_"+str(u.id)+"_","GuildSkillList_"+side)
func transfer_current(uid: String,context: String,sheet: WeakRef) -> bool:
	var source=sheet.get_ref()
	return is_instance_valid(source) and source.is_visible_in_tree() and available() and not busy() and stage=="idle" and current_tab=="inventory" and current_id==uid and active(uid) and stamp()==context

func resume_packing(uid: String):
	if busy() or ui.page!="party" or not ui.active_member(uid) or ui.modal_open():return
	var workspace=pages.party_view.workspace
	var origin=workspace.hiring.get("origin")
	if origin not in ["board","map"] or not workspace.return_from_guild() or ui.page!=origin:return
	notice=""
	pages.party_uid=uid
	pages.party_view.open_camp_inventory()

func remove_button(parent):
	var remove_footer=VBoxContainer.new();remove_footer.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	remove_footer.custom_minimum_size.y=ui.mock_shell.grid_cell().y-Tokens.SPACE_SM;parent.add_child(remove_footer)
	var remove_divider=ColorRect.new();remove_divider.color=Tokens.BORDER;remove_divider.custom_minimum_size.y=Tokens.BORDER_WIDTH;remove_divider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;remove_divider.mouse_filter=Control.MOUSE_FILTER_IGNORE;remove_footer.add_child(remove_divider)
	var remove_center=CenterContainer.new();remove_center.size_flags_vertical=Control.SIZE_EXPAND_FILL;remove_footer.add_child(remove_center)
	var actions=ui.row(remove_center)
	var remove=b(actions,"パーティから外す",func():guild_action("remove",current_id),false,"lg_md");remove.name="GuildRemove";remove.size_flags_horizontal=Control.SIZE_SHRINK_CENTER;ui.action_button(remove,"lg_md")
	var help=HelpBadge.attach(actions,"埋葬","埋葬費はレベル×10 G、元主人公はレベル×5 Gです。\n残したい装備や所持品は、先にパーティ情報で仲間に渡してください。残った品は一緒に埋葬されます。\n埋葬すると遺体の重量負担がなくなります。次の主人公の旅でも、この仲間はギルドに戻りません。","HelpGuildBurial",24)
	help.visible=person(current_id).get("dead",false)
func update_remove_button():
	var button=ui.content.find_child("GuildRemove",true,false)
	if button!=null:
		update_contract_button(button,current_id,"remove")
		button.get_parent().get_node("HelpGuildBurial").visible=person(current_id).get("dead",false)
func update_contract_button(button: Button,id: String,kind: String):
	var u=person(id)
	if u.get("dead",false):
		button.text="埋葬 %d G" % int(u.burialFee)
		button.disabled=busy() or int(c().gold)<int(u.burialFee) or (active(id) and c().selected.size()==1)
	elif kind=="remove":
		button.text="パーティから外す"
		button.disabled=busy() or candidate(kind,id,"").is_empty()
	else:
		button.text="雇用して加える　%d G" % int(u.dailyFee) if not u.is_empty() else "編成に加える"
		if not u.is_empty() and int(u.dailyFee)>int(c().gold):button.text="所持金不足　%d G必要" % int(u.dailyFee)
		elif c().selected.size()>=party_limit():button.text="編成上限　%d人" % party_limit()
		button.disabled=busy() or candidate(kind,"",id).is_empty()
	button.set_meta("base_disabled",button.disabled)
func guild_action(kind: String,id: String):
	if busy() or not available() or ui.modal_open():return
	var u=person(id)
	if u.get("dead",false):
		var items=c().inventoryByCharacter[id].burialItems
		var losses=PackedStringArray()
		for entry in items:losses.append("%s ×%d" % [entry.name,int(entry.count)])
		var detail="失う装備・所持品　"+("なし" if losses.is_empty() else "、".join(losses))
		var prompt=ui.confirm("%sを%d Gで埋葬しますか？\n%s" % [u.name,u.burialFee,detail],func():
			var reply=await ui.act("bury",[id])
			if reply.get("ok",false):
				reset();current_id="";ui.render())
		if not losses.is_empty():
			prompt.cancel_button_text="戻って回収"
			var epoch=pages.epoch
			prompt.canceled.connect(func():
				if available() and pages.epoch==epoch and active(id):
					pages.party_uid=id
					var tab="equipment" if c().inventoryByCharacter[id].entries.is_empty() else "inventory"
					pages.party_view.open_camp_inventory(tab),CONNECT_DEFERRED)
	elif kind=="add":prepare(kind,"",id)
	else:prepare(kind,id,"")
func select_filtered_current(current: Array,job: String):
	var matches=current.filter(func(u):return job.is_empty() or u.job==job)
	if not matches.any(func(u):return str(u.id)==current_id):current_id=str(matches[0].id) if not matches.is_empty() else ""
	ui.pages.party_uid=current_id
func match_current_filter(job: String):
	select_filtered_current(groups()[1],job);refresh_selection()
func select_current(id: String):
	if not available() or busy() or ui.modal_open() or not active(id):return
	current_id=id;notice="";refresh_selection()
func choose(id: String):
	if not available() or busy() or ui.modal_open() or person(id).is_empty() or stage!="idle":return
	if active(id):select_current(id);return
	if not reserve_job.is_empty() and str(person(id).get("job",""))!=reserve_job:return
	chosen_id=id;notice="";ui.memory.request_focus("guild_member_"+id);refresh_selection()
func cancel_selection():
	if busy():return
	generation+=1;stage="idle";mode="";origin_id="";chosen_id="";notice="";refresh_selection()
func outside_press(point: Vector2):
	if not available() or busy() or ui.modal_open() or chosen_id.is_empty():return
	for name_ in ["GuildColumns","PartyRoster","PartyFaceBar"]:
		var area=ui.find_child(name_,true,false)
		if area!=null and area.get_global_rect().has_point(point):return
	cancel_selection()
func candidate(kind: String,outgoing: String,incoming: String) -> Array:
	if not available():return []
	var ids=c().get("selected",[]).duplicate()
	if kind=="reorder":
		if outgoing==incoming or not ids.has(outgoing) or not ids.has(incoming):return []
		var first=ids.find(outgoing);var second=ids.find(incoming)
		ids[first]=incoming;ids[second]=outgoing;return ids
	if kind in ["swap","remove"] and (not ids.has(outgoing) or int(person(outgoing).get("hp",0))<=0):return []
	if kind in ["swap","add"] and (person(incoming).is_empty() or ids.has(incoming)):return []
	if kind in ["swap","add"] and (person(incoming).get("dead",false) or person(incoming).get("dailyFee",0)>c().gold):return []
	if kind=="swap":ids[ids.find(outgoing)]=incoming
	elif kind=="add":
		if ids.size()>=party_limit():return []
		ids.append(incoming)
	elif kind=="remove":ids.erase(outgoing)
	else:return []
	if ids.is_empty() or ids.size()>party_limit() or ids.any(func(id):return person(str(id)).is_empty()):return []
	var unique={}
	for id in ids:unique[id]=true
	if unique.size()!=ids.size():return []
	return ids
func prepare(kind: String,outgoing: String,incoming: String):
	if busy() or ui.modal_open():return
	if stage!="idle":return
	var ids=candidate(kind,outgoing,incoming)
	if ids.is_empty():notice="人数・所属・固定条件を確認してください。";ui.render();return
	mode=kind;generation+=1;var ticket=generation;var context=stamp();stage="confirm"
	var quest=c().get("activeQuest")
	var cargo_warning=kind in ["swap","remove"] and quest is Dictionary and quest.get("cargoOwnerId")==outgoing
	if not cargo_warning:commit(kind,outgoing,incoming,ids,context,ticket);return
	var text="%sを控えに戻し、%sを編成します。" % [ui.member_name(outgoing),ui.member_name(incoming)] if kind=="swap" else "%sを編成の末尾へ加えます。" % ui.member_name(incoming) if kind=="add" else "%sを控えへ戻します。人物・装備・所持品は保持します。" % ui.member_name(outgoing)
	ui.dialog.open("編成変更の確認",func(body,actions):
		if kind in ["swap","remove"] and quest is Dictionary and quest.get("cargoOwnerId")==outgoing:
			l(body,"そのポーター、荷物を持っていますが、控えに戻してよいですか？",true)
			l(body,"荷物は本人が持ち続けます。控えのままでは納品できません。")
		l(body,text,true)
		if kind=="swap":l(body,"雇用費 %d G / 24時間" % person(incoming).dailyFee)
		b(actions,"取り消す",ui.dialog.close).name="GuildConfirmCancel"
		ui.primary(b(actions,"入れ替える" if kind=="swap" else "編成に加える" if kind=="add" else "控えへ戻す",commit.bind(kind,outgoing,incoming,ids,context,ticket))).name="GuildConfirm",
		func():
			if ticket!=generation or stage!="confirm":return
			generation+=1;stage="idle";notice="確認を取り消しました。";ui.render())
func commit(kind: String,outgoing: String,incoming: String,ids: Array,context: String,ticket: int):
	if busy() or stage!="confirm" or ticket!=generation:return
	if context!=stamp() or ids!=candidate(kind,outgoing,incoming):
		ui.dialog.close(false);stage="idle";notice="編成の状態が変わりました。最新の一覧から選び直してください。";ui.render();return
	var old_rects={}
	var old_faces={}
	for control in ui.find_children("PartyFace_*","Button",true,false):old_faces[str(control.get_meta("member_id"))]=control.get_global_rect()
	for control in ui.find_children("GuildMember_*","Button",true,false):old_rects[str(control.get_meta("member_id"))]=control.get_global_rect()
	if not incoming.is_empty() and not old_faces.has(incoming) and old_rects.has(incoming):old_faces[incoming]=old_rects[incoming]
	stage="pending";ui.dialog.close(false);var epoch=pages.epoch;var connection=ui.engine.connection_generation;ui.render()
	var reply=await ui.act("select",[ids])
	if ticket!=generation or epoch!=pages.epoch or connection!=ui.engine.connection_generation or ui.closing:return
	if reply.get("connection_lost",false):stage="unknown";notice="編成結果を確認できません。再送せず、保存済み進行を読み込んで確認してください。"
	elif reply.get("ok",false) and c().get("selected")==ids:
		stage="animating";chosen_id="";origin_id=""
		notice="%s → %s 入替完了" % [ui.member_name(outgoing),ui.member_name(incoming)] if kind in ["swap","reorder"] else "%sを編成に加えました。" % ui.member_name(incoming) if kind=="add" else "%sを控えへ戻しました。" % ui.member_name(outgoing)
		var former=c().get("predecessor",{})
		if kind in ["add","swap"] and former.get("hire",false) and former.memberId==incoming:
			notice+="\n「また一緒に運べるね」"
	else:stage="idle";notice=str(reply.get("error","編成を変更できませんでした。最新の一覧から選び直してください。"))
	ui.render()
	if stage=="animating":
		animate_faces(old_faces,ticket)
		await animate_swap(old_rects,ticket)
func animate_swap(old_rects: Dictionary,ticket: int):
	await ui.get_tree().process_frame
	await ui.get_tree().process_frame
	if generation!=ticket or ui.closing:return
	var columns=ui.find_child("GuildColumns",true,false)
	var clip=Control.new();clip.name="GuildAnimationClip";clip.mouse_filter=Control.MOUSE_FILTER_IGNORE;clip.clip_contents=true;clip.z_index=100
	ui.add_child(clip)
	clip.global_position=columns.global_position;clip.size=columns.size
	var bounds=clip.get_global_rect()
	var ghosts=[];var hidden=[];var tween=ui.create_tween().set_parallel(true)
	for control in ui.find_children("GuildMember_*","Button",true,false):
		var id=str(control.get_meta("member_id"));var target=control.get_global_rect()
		if not old_rects.has(id) or old_rects[id].position.distance_to(target.position)<1:continue
		if not bounds.intersects(old_rects[id]) and not bounds.intersects(target):continue
		var ghost=control.duplicate(0) as Button
		clip.add_child(ghost);ghost.name="GuildSlide_"+id;ghost.mouse_filter=Control.MOUSE_FILTER_IGNORE;ghost.focus_mode=Control.FOCUS_NONE
		ghost.position=old_rects[id].position-bounds.position;ghost.size=old_rects[id].size;ghost.modulate=Color.WHITE
		ghosts.append(ghost);hidden.append(control);control.modulate.a=0
		var slide_dur=0.001 if ui.preferences.reduced_motion else UiMotion.EMPHASIS
		tween.tween_property(ghost,"position",target.position-bounds.position,slide_dur).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
		tween.tween_property(ghost,"size",target.size,slide_dur).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
	if ghosts.is_empty():tween.kill()
	else:await tween.finished
	for ghost in ghosts:
		if is_instance_valid(ghost):ghost.queue_free()
	if is_instance_valid(clip):clip.queue_free()
	for control in hidden:
		if is_instance_valid(control):control.modulate.a=1
	if generation==ticket and not ui.closing:stage="idle";ui.render()
func guard_leave() -> bool:
	if busy():return false
	generation+=1;stage="idle";origin_id="";chosen_id="";mode="";return true
func escape() -> bool:
	if ui.page!="party" or not c().get("guildAvailable",false):return false
	if busy():return true
	if not chosen_id.is_empty():cancel_selection()
	elif not pages.party_view.workspace.hiring.is_empty():leave_formation()
	else:pages.facility_entry.back()
	return true

func drag_payload(id: String):
	if not available() or busy() or ui.modal_open() or stage!="idle" or person(id).is_empty():return null
	if not active(id) and not visible_reserves([person(id)]).has(person(id)):return null
	drag_serial+=1
	return {"kind":"guild_member","uid":id,"stamp":stamp(),"generation":generation,"serial":drag_serial,"consumed":false}
func valid_drag(data) -> bool:
	if not available() or busy() or ui.modal_open() or stage!="idle" or not data is Dictionary:return false
	return data.get("kind")=="guild_member" and data.get("uid") is String and not person(data.uid).is_empty() and data.get("stamp")==stamp() and data.get("generation")==generation and data.get("serial")==drag_serial and data.get("consumed")==false
func drop_operation(data,target: String="",append_slot:=false) -> Array:
	if not valid_drag(data):return []
	var source=str(data.uid)
	if append_slot:
		if active(source) or not target.is_empty():return []
		return ["add","",source] if not candidate("add","",source).is_empty() else []
	if target==source or person(target).is_empty():return []
	var operation=[]
	if active(source) and active(target):operation=["reorder",source,target]
	elif active(source):operation=["swap",source,target]
	elif active(target):operation=["swap",target,source]
	if operation.is_empty() or candidate(operation[0],operation[1],operation[2]).is_empty():return []
	return operation
func drop_member(data,target: String="",append_slot:=false):
	var operation=drop_operation(data,target,append_slot)
	if operation.is_empty():return
	data.consumed=true
	prepare(operation[0],operation[1],operation[2])
func animate_faces(old_rects: Dictionary,ticket: int):
	await ui.get_tree().process_frame
	await ui.get_tree().process_frame
	if generation!=ticket or ui.closing:return
	var strip=ui.find_child("PartyFacesScroll",true,false)
	if strip==null:return
	var clip=Control.new();clip.name="GuildPartyAnimation";clip.mouse_filter=Control.MOUSE_FILTER_IGNORE;clip.clip_contents=true;clip.z_index=100;ui.add_child(clip);clip.global_position=strip.global_position;clip.size=strip.size
	var hidden=[];var tween=ui.create_tween().set_parallel(true)
	for control in ui.find_children("PartyFace_*","Button",true,false):
		var id=str(control.get_meta("member_id"));var target=control.get_global_rect()
		if not old_rects.has(id) or old_rects[id].position.distance_to(target.position)<1:continue
		var ghost=control.duplicate(0) as Button;clip.add_child(ghost);ghost.mouse_filter=Control.MOUSE_FILTER_IGNORE;ghost.focus_mode=Control.FOCUS_NONE;ghost.position=old_rects[id].position-clip.global_position;ghost.size=target.size
		hidden.append(control);control.modulate.a=0
		tween.tween_property(ghost,"position",target.position-clip.global_position,0.001 if ui.preferences.reduced_motion else UiMotion.EMPHASIS).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
	if hidden.is_empty():tween.kill()
	else:await tween.finished
	for control in hidden:
		if is_instance_valid(control):control.modulate.a=1
	if is_instance_valid(clip):clip.queue_free()
