extends RefCounted
const PartyLoad = preload("res://party_load.gd")
const ElementBadges=preload("res://element_badges.gd")
const ScreenGrid=preload("res://screen_grid.gd")
const Tokens=preload("res://ui_tokens.gd")
const BOUNTY_SITE := "イース郊外（アスタリス方面）"
const HelpBadge=preload("res://help_badge.gd")
## Presentation of existing Campaign.view fields. Mutations stay in the bridge.
const CAMP_REST := "休息する（+2時間）"
const CAMP_ONWARD := "次の区間へ"
const CAMP_CARE := "野営の手当て"

var ui
var party_uid := ""
var gear_id := ""
var epoch := 0
var quote_generation := 0
var travel_map_expanded := false
var quote_pending := false
var quote_stamp := ""
var trial_return: Dictionary={}
var cached_quotes: Dictionary={}
var party_focus_after := ""
var shop_view
var facility_entry
var party_view
var guild_view
var warehouse_view
var hub_view
var quest_board
var inn_view
var facility_art=preload("res://facility_art.gd").new()
var camp_care_open := false
var item_stage := "entry"
var item_id := ""
const ItemMenu=preload("res://item_menu.gd")
func _init(frontend):
	ui=frontend
	quest_board=preload("res://quest_board.gd").new(self)
	inn_view=preload("res://inn_view.gd").new(self)
	hub_view=preload("res://town_hub.gd").new(frontend)
	ui=frontend;shop_view=preload("res://shop_view.gd").new(self);party_view=preload("res://party_view.gd").new(self);guild_view=preload("res://guild_view.gd").new(self);facility_entry=preload("res://facility_entry.gd").new(self)
	warehouse_view=preload("res://warehouse_view.gd").new(self)
func l(parent,text,large:=false):return ui.label_(parent,str(text),large)
func b(parent,text,fn,disabled:=false,preset:=""):return ui.button(parent,text,fn,disabled,preset)
func row(parent):return ui.row(parent)
func card(parent):return ui.card(parent)
func c() -> Dictionary:return ui.campaign()
func roster() -> Array:return ui.roster()
func town(id) -> String:return ui.town_name(id)
func muted(parent,text):
	var label=l(parent,text);label.add_theme_color_override("font_color",Tokens.MUTED_INK);return label
# Display normal attack power before formation, skills and target defense.
# Match the battle rule: only reaching weapons, with growth added once.
func normal_reach(stats: Dictionary) -> int:
	return int(stats.get("normalReach",stats.get("reach",0)))
func normal_atk(stats: Dictionary,distance: int) -> int:
	if not stats.has("attackWeapons"):
		return int(stats.get("atk",0)) if distance<=normal_reach(stats) else 0
	var power=0;var reaches=false
	for weapon in stats.attackWeapons:
		if distance<=int(weapon.reach):power+=int(weapon.atk);reaches=true
	return power+int(stats.get("attackBonus",0)) if reaches else 0
func attack_profile(stats: Dictionary) -> String:
	var parts=[]
	for distance in range(1,normal_reach(stats)+1):
		parts.append("距離%d: %d" % [distance,normal_atk(stats,distance)])
	return "通常ATK（物理） "+(" / ".join(parts) if not parts.is_empty() else "なし")+" / 属性ATK 火%d 水%d 地%d / 最大射程 %d" % [stats.get("atkFire",0),stats.get("atkWater",0),stats.get("atkEarth",0),normal_reach(stats)]
func defense_profile(stats: Dictionary) -> String:
	return "DEF 物%d 火%d 水%d 地%d" % [stats.get("def",0),stats.get("defFire",0),stats.get("defWater",0),stats.get("defEarth",0)]
func element_name(element) -> String:
	return {"fire":"火","water":"水","earth":"地","none":"無属性"}.get(str(element),"無属性")
func elemental_combat_line(parent,stats: Dictionary):
	var detail=row(parent);detail.name="ElementalCombatProfile"
	var explanation=ElementBadges.MATCHUP_TIP
	var title=l(detail,"属性 ATK/DEF",false);title.tooltip_text=explanation
	for element in ["fire","water","earth"]:
		ElementBadges.add(detail,element,24)
		var values=l(detail,"%d / %d" % [stats.get("atk"+element.capitalize(),0),stats.get("def"+element.capitalize(),0)])
		values.tooltip_text=explanation
	detail.tooltip_text=explanation
func stats_text(stats: Dictionary,character_id: String="") -> String:
	var text="HP上限 %d / MP上限 %d / %s / %s / SPD %d / 属性 %s" % [stats.get("max",0),stats.get("maxMp",0),attack_profile(stats),defense_profile(stats),stats.get("speed",stats.get("agi",0)),element_name(stats.get("element","none"))]
	if not character_id.is_empty():
		var weight=c().get("inventoryByCharacter",{}).get(character_id,{}).get("weight",{})
		if weight is Dictionary:
			var current=weight.get("total")
			text+=" / Wt %s / STR上限 %d" % [str(current) if current!=null else str(weight.get("known",0))+"（一部不明）",stats.get("str",0)]
			if current!=null and current>stats.get("str",0):text+="（超過中: SPD 50%）"
	return text
func hub(parent):hub_view.render(parent)
func board(parent):quest_board.render(parent)
func accept(id: String):quest_board.open_picker(id)
func map_inventory_owner() -> String:
	var campaign: Dictionary=c()
	var selected: Array=campaign.get("selected",[])
	var inventories: Dictionary=campaign.get("inventoryByCharacter",{})
	# Prefer someone with an actionable problem. Do not change cargo ownership.
	for uid in campaign.get("inventoryOverflow",[]):
		if selected.has(uid):return str(uid)
	for member in roster():
		if member.id not in selected or member.hp<=0:continue
		var total=PartyLoad.for_member(campaign,member.id).total
		if total!=null and total>inventories.get(member.id,{}).get("weightLimit",INF):
			return str(member.id)
	for uid in campaign.get("cargoCarriers",[]):
		if selected.has(uid):return str(uid)
	return str(selected[0]) if not selected.is_empty() else ""

func delivery_supplies() -> String:
	var wounded=roster().filter(func(m):return m.id in c().selected and m.hp>0 and m.hp<m.max)
	return "負傷%d人　ポーション%d個" % [wounded.size(),c().inventory.potion]

func crate_route_text(quote: Dictionary) -> String:
	return "近道%d時間・迂回%d時間／区間%s" % [quote.short,quote.safe,"（Wt超過）" if quote.overloaded else ""]

func add_crate_routes(parent: Control) -> Control:
	var info: Dictionary=c().crateRoutes
	var panel=card(parent)
	var heading="%sへの到着見込み　配達経過%d時間 ／ 希望%d時間以内" % [town(c().activeQuest.to),info.elapsed,info.deadline]
	var conditions="現荷重・戦闘成功・休息なし"
	if int(info.stage)==0:conditions+="（第2区間は近道）"
	if info.restHours>0:conditions+=" ／ 野営で休息すると＋%d時間" % info.restHours
	l(panel,heading+"　"+conditions)
	for key in ["short","safe"]:
		var option: Dictionary=info[key]
		var risk="敵が多い" if key=="short" else "敵が少ない"
		if not option.encounter:risk="交戦なし"
		var arrival=int(option.arrival)
		var margin=int(info.deadline)-arrival
		var outcome="希望ちょうど" if margin==0 else "余裕%d時間" % margin if margin>0 else "遅配%d時間" % -margin
		l(panel,"%s（%s）　移動%d時間＋戦闘%d時間　到着：配達経過%d時間（%s）" % ["峠の近道" if key=="short" else "川沿いの道",risk,option.travel,option.battle,arrival,outcome])
	var box=panel.get_parent()
	box.name="CrateRouteComparison"
	return box

static func story_goal(campaign: Dictionary) -> String:
	return "本編 ｜ "+("包帯か継ぎ金をイースへ" if campaign.get("completed",0)==0 else "アスタリスで雪道救出を受注" if not campaign.get("northRescueCompleted",false) else "古橋を守り詰所へ" if not campaign.get("bridgeDefenseCompleted",false) else "詰所の偵察" if not campaign.get("outpostReconCompleted",false) else "各地の依頼を確認")

static func emma_goal(campaign: Dictionary,short: bool=false) -> String:
	var goal=campaign.get("emmaWorkshop")
	if not goal is Dictionary:return ""
	var prefix="任意の目標 ｜ "+str(goal.get("title",""))
	if goal.get("stage")=="accepted":
		var party=goal.get("partyId")
		if party is String:prefix+="　第"+party.get_slice("-",1)+"隊"
		var remaining=goal.get("remainingHours")
		if remaining!=null:prefix+=("　希望まで%d時間" % int(remaining)) if int(remaining)>=0 else ("　遅配%d時間" % -int(remaining))
	elif goal.get("stage")=="restored":prefix="復旧済み ｜ "+str(goal.get("title",""))
	return prefix if short else prefix+"\n"+str(goal.get("text",""))

func map(parent):
	var surface=card(parent);var panel=surface.get_parent()
	panel.custom_minimum_size.y=ui.mock_shell.content_height()
	var style=panel.get_theme_stylebox("panel").duplicate()
	for side in ["left","top","right","bottom"]:style.set("content_margin_"+side,0.0)
	panel.add_theme_stylebox_override("panel",style)
	surface.add_theme_constant_override("separation",Tokens.SPACE_NONE);parent=surface
	var available=[]
	for place in c().get("destinations",[]):available.append(place.id if place is Dictionary else place)
	var quest=c().get("activeQuest")
	if not available.has(ui.destination):ui.destination=str(available[0]) if not available.is_empty() else ""
	var chart=preload("res://town_map.gd").new();chart.name="TownMap"
	chart.towns=c().get("locations",[]);chart.current=c().location;chart.selected=ui.destination;chart.available=available;chart.routes=c().get("routes",{});chart.icons=ui.icons
	chart.set_quest(quest)
	if quest is Dictionary and quest.has("mapDestination"):
		var meeting: Dictionary=quest.meeting
		if meeting.currentStop!=null:chart.route_notes[meeting.currentStop]="行商人の現在地"
		if not chart.quest_destination.is_empty():
			chart.route_notes[chart.quest_destination]="ここで受け渡し" if meeting.canDeliver else "ここで到着を待つ" if meeting.canWait else "到着時の受け渡し先"
	var relay=c().get("relayTravel")
	if relay is Dictionary:
		if c().location=="relay_post":
			for id in ["west","north"]:chart.route_notes[id]="峠道 %d時間" % int(relay.hours)
		else:
			var direct="north" if c().location=="west" else "west"
			chart.route_notes[direct]="直行 最短%d時間・交戦あり" % int(relay.directHours)
			chart.route_notes["relay_post"]="依頼中は指定の街道を通行" if quest is Dictionary and not available.has("relay_post") else "ここまで%d時間・無戦闘" % int(relay.hours)
	if quest is Dictionary and quest.has("deliveryStops"):
		chart.route_notes.clear()
		if c().location!="relay_post":chart.route_notes["relay_post"]="峠道 %d時間" % int(relay.hours)
		for id in quest.deliveryStops:
			chart.route_notes[id]=("注文札" if id=="north" else "染料箱")+("　峠道%d時間" % int(relay.hours) if c().location=="relay_post" else "の届け先")
	var goal=story_goal(c())
	var pin=Label.new();pin.name="StoryObjective";pin.text=goal;pin.position=Vector2(16,8);pin.mouse_filter=Control.MOUSE_FILTER_IGNORE;pin.add_theme_color_override("font_color",Color.WHITE);pin.add_theme_color_override("font_outline_color",Color.BLACK);pin.add_theme_constant_override("outline_size",6);chart.add_child(pin)
	var emma=emma_goal(c(),true)
	if not emma.is_empty():
		var ep=Label.new();ep.name="EmmaObjective";ep.text=emma;ep.position=Vector2(16,42);ep.mouse_filter=Control.MOUSE_FILTER_IGNORE;ep.add_theme_color_override("font_color",Color("#ffe197"));ep.add_theme_color_override("font_outline_color",Color.BLACK);ep.add_theme_constant_override("outline_size",6);chart.add_child(ep)
		var goal_data=c().emmaWorkshop
		if goal_data.stage=="available" and c().get("board",[]).any(func(q):return q.id==goal_data.offerId):
			var go=ui.local_button(chart,"エマの依頼を確認",func():
				# Selecting an offer is not acceptance or time advance.
				ui.pages.quest_board.selected_id=goal_data.offerId;ui.navigate("board"),"md")
			go.name="EmmaMapBoard";go.position=Vector2(16,76)
		elif goal_data.stage=="restored":
			var image_button=preload("res://emma_loom_view.gd").attach(ui,chart)
			if image_button!=null:image_button.position=Vector2(16,76)
	parent.add_child(chart)
	# The map consumes the remaining fixed content height. Instructions can be
	# long, but only their own scroll region may expand internally.
	chart.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var controls=VBoxContainer.new();controls.name="MapControls";parent.add_child(controls)
	controls.add_theme_constant_override("separation",0)
	var detail_body=ui.scroller(controls)
	var detail_scroll: ScrollContainer=detail_body.get_parent()
	detail_scroll.name="MapDetailScroll"
	detail_scroll.size_flags_vertical=Control.SIZE_FILL
	detail_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_RESERVE
	var normal_details_height=grid_height(1)*1.5
	detail_scroll.custom_minimum_size.y=normal_details_height
	var detail_columns=row(detail_body);detail_columns.name="MapDetailColumns"
	var detail_pad=Control.new();detail_pad.custom_minimum_size.x=Tokens.SPACE_MD;detail_columns.add_child(detail_pad)
	var route=VBoxContainer.new();route.custom_minimum_size.x=500;route.size_flags_horizontal=Control.SIZE_EXPAND_FILL;detail_columns.add_child(route)
	var comparison_box: Control
	for id in chart.buttons:ui.widgets.append(chart.buttons[id])
	# Forecast width is independent of the fixed action row.
	route.add_theme_constant_override("separation",3)
	var route_title=l(route,map_route_title(ui.destination),true)
	route_title.name="DepartureRouteTitle"
	if quest is Dictionary:
		var active_delivery=l(route,"受注中：%s" % str(quest.name))
		active_delivery.name="DepartureActiveQuest"
		active_delivery.autowrap_mode=TextServer.AUTOWRAP_OFF
		active_delivery.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		active_delivery.tooltip_text=active_delivery.text
	var preparation=VBoxContainer.new();preparation.custom_minimum_size.x=580;preparation.size_flags_horizontal=Control.SIZE_EXPAND_FILL;detail_columns.add_child(preparation)
	var has_crate=c().has("cratePacking")
	var preparation_for=str(quest.to) if has_crate else "east" if c().get("firstDelivery",false) else ""
	preparation.visible=not preparation_for.is_empty() and ui.destination==preparation_for
	if has_crate:
		route.custom_minimum_size.x=ui.mock_shell.grid_cell().x*2
		preparation.custom_minimum_size.x=ui.mock_shell.grid_cell().x*3
		var owner_name=ui.member_name(quest.cargoOwnerId)
		var crate=c().cratePacking
		var cargo_text="%sが控えのため部品箱は未積載" % owner_name
		if crate is Dictionary:
			cargo_text="%s　積載Wt %s / %d" % [owner_name,String.num(crate.total,2).trim_suffix(".0"),crate.limit]
		l(preparation,cargo_text+"　"+delivery_supplies()).name="DepartureSupplies"
		if crate is Dictionary:l(preparation,crate_route_text(crate)).name="DepartureCargoLoad"
	if c().get("firstDelivery",false):
		var fees=roster().filter(func(u):return u.dailyFee>0 and not u.dead).map(func(u):return int(u.dailyFee))
		l(preparation,"第2区間　峠：頭目戦 ／ 川：頭目を迂回")
		var fee="　護衛は任意・初日1人%dG～" % fees.min() if not fees.is_empty() else ""
		l(preparation,"「荷物を整理」でWtをSTR以内に"+fee)
		l(preparation,"基本%dG ／ 希望達成で＋%dG" % [quest.rewards.base,quest.rewards.bonus])
	if c().has("rescuePorters"):
		var forecast=VBoxContainer.new();forecast.size_flags_horizontal=Control.SIZE_EXPAND_FILL;forecast.custom_minimum_size.x=500;detail_columns.add_child(forecast)
		for porter in c().rescuePorters:
			l(forecast,"%s　Wt %s/%d → %s（搬送＋%d）　SPD %s → %s" % [porter.name,String.num(porter.weight,2),porter.limit,String.num(porter.weight+c().rescueBurden,2),c().rescueBurden,String.num(porter.currentSpeed,2),String.num(porter.carryingSpeed,2)])
		if c().rescuePorters.is_empty():l(forecast,"出場メンバーにポーターが必要です")
		l(forecast,"護衛で道を開けてから、運び屋を迎えに行けます")
	var notes=VBoxContainer.new();notes.name="MapRouteNotes";notes.custom_minimum_size.x=500;notes.size_flags_horizontal=Control.SIZE_EXPAND_FILL;detail_columns.add_child(notes)
	var estimate=l(route,map_estimate(ui.destination))
	estimate.name="DepartureTravelForecast"
	var loads: Array[String]=[]
	var traveling_party: Array=c().get("selected",[])
	var inventories: Dictionary=c().get("inventoryByCharacter",{})
	for member in roster():
		if member.id not in traveling_party or float(member.get("hp",0))<=0:continue
		var inventory: Dictionary=inventories.get(member.id,{})
		var weight=PartyLoad.for_member(c(),member.id)
		var limit:=float(inventory.get("weightLimit",0))
		if weight is Dictionary and weight.get("total")!=null and limit>0.0 and float(weight.total)>limit:
			loads.append(member.name+" "+PartyLoad.caption(weight.total,limit,weight.share))
	if quest is Dictionary and quest.get("id") == "astaris-east-0-0":
		l(preparation if c().get("firstDelivery",false) else route,"イースへの配達は%d時間以内が希望。遅れても納品可" % int(quest.deadline))
	if c().has("crateRoutes"):
		comparison_box=add_crate_routes(detail_body)
		comparison_box.visible=ui.destination==quest.to
		if comparison_box.visible:detail_scroll.custom_minimum_size.y=grid_height(3)
	chart.destination_selected.connect(func(id):
		ui.destination=id
		chart.select_town(id)
		if comparison_box!=null:
			comparison_box.visible=id==quest.to
			detail_scroll.custom_minimum_size.y=grid_height(3) if comparison_box.visible else normal_details_height
		preparation.visible=not preparation_for.is_empty() and id==preparation_for
		route_title.text=map_route_title(id)
		estimate.text=map_estimate(id)
		ui.tutorial_guide.sync())
	# The lower row is for controls only: no forecast may change its height.
	var actions=row(controls);actions.name="MapActionRow";actions.custom_minimum_size.y=grid_height(1)*2.0/3.0
	actions.alignment=BoxContainer.ALIGNMENT_CENTER
	var left_pad=Control.new();left_pad.custom_minimum_size.x=Tokens.SPACE_MD;left_pad.mouse_filter=Control.MOUSE_FILTER_IGNORE;actions.add_child(left_pad)
	var over=c().get("inventoryOverflow",[])
	var own_potions: int = int(c().get("inventory",{}).get("potion",0))
	var potion_box: HBoxContainer = row(actions)
	potion_box.name = "DeparturePotionBadge"
	potion_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	potion_box.add_theme_constant_override("separation", Tokens.SPACE_XS)
	ui.icons.add(potion_box, "potion", 24)
	var potion_lbl: Label = l(potion_box, "×%d" % own_potions)
	potion_lbl.name = "DeparturePotionCount"
	potion_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	if own_potions <= 0:
		potion_lbl.add_theme_color_override("font_color", Tokens.DANGER)
		potion_box.tooltip_text = "編成中の隊にポーションがありません（倉庫・別隊分は含みません）"
	else:
		potion_box.tooltip_text = "編成中の隊の実携行ポーション数（倉庫・別隊分は含みません）"
	var depart=ui.action_button(b(actions,"出発する",func():ui.act("depart",[ui.destination,"convoy"]),ui.destination.is_empty() or not over.is_empty()),"md");depart.name="DepartButton"
	if not over.is_empty():depart.tooltip_text="インベントリ枠を超えているメンバーがいます"
	if c().get("phase")=="town" and not (quest is Dictionary) and str(c().get("location",""))!="astaris":
		var risk_text: String = preload("res://journey_advice.gd").risk(c())
		var ret_hours: int = int(c().get("travelTiming",{}).get("short",0))
		var ret_note: String = "無荷でアスタリスへ帰還（宿屋あり）：1区間 %d時間" % ret_hours
		if bool(c().get("travelTiming",{}).get("overloaded",false)):
			ret_note += "（過積載・2倍）"
		if not risk_text.is_empty():
			ret_note += "／危険：道中で倒れる恐れあり"
		var ret_lbl: Label = l(notes, ret_note)
		ret_lbl.name = "EmptyReturnHint"
		ret_lbl.add_theme_font_size_override("font_size", Tokens.FONT_XS)
		if not risk_text.is_empty():
			ret_lbl.add_theme_color_override("font_color", Tokens.DANGER)
	if c().get("phase")=="town" and not c().get("selected",[]).is_empty():
		var manage=b(actions,"荷物を整理",func():party_view.open_inventory(map_inventory_owner()),false,"md")
		manage.name="MapManageCargo"
		manage.tooltip_text="「荷物を整理」で品名を選び、倉庫への預け入れや受取人を確認できます。出発先は変わりません。"
		ui.memory.key(manage,"map_manage_cargo")
	b(actions,"都市に入る" if c().location=="astaris" else "詰所に入る" if c().location=="bridge_outpost" else "中継所に入る" if c().location=="relay_post" else "村に入る",ui.navigate.bind("hub"),false,"md")
	if relay is Dictionary and c().location!="relay_post" and not quest is Dictionary:
		var other_town=town("north" if c().location=="west" else "west")
		var comparison=l(notes,"中継所経由　%sまで移動計%d時間（同じ荷重）\n未受注のみ・共通倉庫・応急手当（別途2時間）" % [other_town,int(relay.hours)*2])
		comparison.name="MapRelayComparison"
		comparison.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	if not loads.is_empty() and c().get("travelTiming",{}).get("overloaded",false):
		var affected=l(notes,"上限超過　"+"\n　　　　　".join(loads))
		affected.name="DepartureOverloadedMembers"
		affected.add_theme_color_override("font_color",Tokens.DANGER)
		affected.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	notes.visible=notes.get_child_count()>0
	var space=Control.new();space.size_flags_horizontal=Control.SIZE_EXPAND_FILL;actions.add_child(space)
	var fit_button=b(actions,"全体表示",chart.reset_view,false,"md");fit_button.name="MapFit"
	var right_pad=Control.new();right_pad.custom_minimum_size.x=Tokens.SPACE_MD;right_pad.mouse_filter=Control.MOUSE_FILTER_IGNORE;actions.add_child(right_pad)
func map_route_title(id: String) -> String:
	var quest=c().get("activeQuest")
	if quest is Dictionary and quest.id=="outpost-beacon":return "詰所 → 狼煙の火床"
	if quest is Dictionary and quest.id=="seal-forger" and id==quest.to:return BOUNTY_SITE
	return town(c().location)+" → "+town(id)

func field_battle_estimate() -> String:
	return "現場まで最短%d時間（戦闘成功時＋1時間）" % int(c().travelTiming.short)

func map_estimate(id: String) -> String:
	var quest=c().get("activeQuest")
	if quest is Dictionary and quest.id=="outpost-beacon":return field_battle_estimate()
	if quest is Dictionary and quest.id=="seal-forger" and id==quest.to:return field_battle_estimate()
	if quest is Dictionary and quest.has("arrivalQuotes"):
		for quote in quest.arrivalQuotes:
			if id not in quote.stops:continue
			for window in quest.meeting.schedule:
				if window.stop==id:
					return "経過%d時間に到着 ／ %s" % [quote.arrival,quest_board.meeting.arrival_outcome(quote,window)]
	var relay=c().get("relayTravel")
	if relay is Dictionary and (id=="relay_post" or c().location=="relay_post"):
		return "峠道 %d時間・戦闘なし" % int(relay.hours)
	var crossing: Dictionary=c().get("bridgeCrossing",{})
	var penalty="（Wt超過：移動2倍）" if c().travelTiming.overloaded else ""
	if id==crossing.get("to"):
		return "古橋を渡る　%d時間%s" % [crossing.hours,penalty]
	var destination=town(id)+"まで" if quest is Dictionary and not id.is_empty() else "目的地まで"
	var estimate="%s最短 %d時間%s" % [destination,int(c().get("departureHours",c().travelTiming.remaining)),penalty]
	var passage=c().get("departurePassages",{}).get(id)
	if passage is Dictionary:
		var guide=passage.get("guide")
		estimate+="　／　第1区間：%s（%s）" % [passage.label,guide if guide!=null else passage.requirement]
	return estimate
func choose_formation(value: String):ui.formation=value;ui.render()
func grid_height(cells: int) -> float:
	return ScreenGrid.cell_rect(ui.size,0,0,1,cells).size.y

func recon_journey(parent,trip: Dictionary):
	var body=card(parent)
	var stage=int(trip.stage)
	if c().phase=="camp":
		l(body,"手前の見張り跡を調査した" if stage==1 else "奥の野営跡を調査した",true)
		var hours=int(c().returnHours)
		l(body,"記録 %d件　帰路 %d時間・交戦なし" % [stage,hours])
		l(body,"2地点とも詰所に報告すると、工兵の資材所に「見張り破りの軽脚絆」（初動移動＋1）が入荷します。")
		var back=b(body,"詰所へ戻って報告　%dG・%dRP" % [stage*90,stage*60],ui.act.bind("turnBack",[]))
		back.name="ReconReport"
		if stage==1:
			l(body,"奥へは近道%d時間（見張り3人）か迂回%d時間（見張り1人）。敗北・撤退なら記録を失い、報酬0。" % [int(c().travelTiming.short),int(c().travelTiming.safe)])
			b(body,"奥の野営跡を調べる　帰還で180G・120RP",ui.act.bind("onward",[])).name="ReconContinue"
	else:
		l(body,"手前の見張り跡へ" if stage==0 else "奥の野営跡へ",true)
		if stage==0:l(body,"近道には衛生兵がいる。負傷した見張りを一度だけ治す。")
		for route in ["safe","short"]:
			var enemies=int(c().reconEnemyCounts[route])
			var risk="交戦なし" if enemies==0 else "見張り%d人と交戦（勝利で＋1時間）" % enemies
			var title="%s　移動%d時間・%s" % ["迂回" if route=="safe" else "近道",int(c().travelTiming[route]),risk]
			b(body,title,ui.act.bind("travel",[route])).name="RouteChoice_"+route
		if stage==1:
			l(body,"奥まで調べて帰還すれば180G・120RP。敗北・撤退時は報酬0。")
			b(body,"詰所へ引き返す　%d時間・交戦なし／90G・60RP" % int(c().returnHours),ui.act.bind("turnBack",[])).name="ReconReport"

func road_conditions_text(choice: String) -> String:
	var info: Dictionary=c().get("roadConditions",{}).get(choice,{})
	if info.is_empty():return ""
	var weather={"clear":"晴天","fog":"霧","storm":"嵐"}.get(info.weather,"")
	return "\n%s %s・%s%s" % ["非交戦時到着" if info.has("encounterPercent") else "到着",preload("res://world_clock.gd").hour_text(int(info.arrival)),weather,"・精鋭の奇襲" if info.elite else ""]

func road_choice_forecast_text(info: Variant, label: String) -> String:
	if not info is Dictionary:return ""
	var timing="定時" if not info.get("late",false) else "%d時間遅配" % int(info.get("over",0))
	return "%s：配達経過 %d時間（%s）／契約報酬 %dG・%dRP" % [label,int(info.get("hours",0)),timing,int(info.get("reward",0)),int(info.get("rp",0))]

func road_choice_member_names(ids: Array) -> String:
	var names=[]
	for u in roster():
		if ids.has(u.id):names.append(str(u.name))
	return "、".join(names)

func open_road_choice(route_id: String):
	var event: Variant=c().get("roadChoiceEvent")
	if not event is Dictionary or not event.has("key"):return
	var key: String=str(event.key)
	var candidates: Array=event.get("choices",[]).filter(func(option):return option.get("routes",{}).has(route_id))
	if candidates.is_empty():return
	var route_name="峠の近道" if route_id=="short" else "川沿いの道"
	ui.dialog.open("街道での判断 ｜ "+route_name,func(body,actions):
		l(body,"どちらの方針でこの区間を進みますか？　確定するまで時間は進みません。")
		l(body,"同行者："+road_choice_member_names(event.get("members",[])))
		l(body,"配達経験値（通常分）：各%d EXP" % int(event.get("deliveryXp",0)))
		for option in candidates:
			var quote: Dictionary=option.routes[route_id]
			var panel=card(body)
			l(panel,str(option.label),true)
			var odds=quote.get("conditions",{}).get("encounterPercent")
			var risk="　／　遭遇率%d%%" % int(odds) if odds!=null else ""
			l(panel,"移動 %d時間%s" % [int(quote.moveHours),risk])
			if int(option.get("xpBonus",0))>0:
				l(panel,"納品成功で対象者に各＋%d EXP・対象者同士の絆＋%d" % [int(option.xpBonus),int(option.bondDelta)])
			else:l(panel,"移動時間を%d時間短縮・育成の追加なし" % -int(option.get("hoursDelta",0)))
			var without=road_choice_forecast_text(quote.get("withoutBattle"),"交戦なし")
			if not without.is_empty():l(panel,without)
			var with_battle=road_choice_forecast_text(quote.get("withBattle"),"交戦時（突破・勝利見込み）")
			if not with_battle.is_empty():l(panel,with_battle)
			var choice_id: String=str(option.id)
			var action=b(actions,"急いで進む" if choice_id=="speed" else "隊を整えて進む",func():
				var fresh: Variant=c().get("roadChoiceEvent")
				if not fresh is Dictionary or str(fresh.get("key",""))!=key:
					ui.dialog.close();return
				ui.dialog.close(false)
				await ui.act("travelWithChoice",[key,choice_id,route_id]))
			action.name="RoadChoiceConfirm_"+choice_id
		l(body,str(event.get("condition","")))
		var cancel=b(actions,"取消",ui.dialog.close);cancel.name="RoadChoiceCancel";actions.move_child(cancel,0)
	,Callable(),Rect2(),Rect2i(1,1,8,8))

func crate_crisis_choices(route, crisis: Dictionary):
	var choices=row(route)
	choices.name="RouteChoices"
	choices.custom_minimum_size.y=grid_height(1)
	var unavailable="ポーションがありません" if int(crisis.count)==0 else "護衛のHPは全快です" if int(crisis.hp)>=int(crisis.max) else ""
	for option in ["short","treat","safe"]:
		var title={"short":"負傷したまま直行","treat":"ポーション1個で手当て","safe":"川沿いを迂回"}[option]
		var detail={"short":"峠で交戦","treat":"HP %d → %d・峠で交戦" % [crisis.hp,crisis.healed],"safe":"交戦なし"}[option]
		var arrival=int(crisis[option])
		var margin=int(crisis.deadline)-arrival
		var outcome="定時ちょうど" if margin==0 else "余裕%d時間" % margin if margin>0 else "遅配%d時間" % -margin
		var estimate="到着 配達%d時間" % arrival if option=="safe" else "勝利時 配達%d時間" % arrival
		var caption="%s\n%s\n%s（%s）" % [title,detail,estimate,outcome]
		var disabled=option=="treat" and not unavailable.is_empty()
		var button=b(choices,title+"\n"+unavailable if disabled else caption+road_conditions_text(option),ui.act.bind("travel",[option]),disabled)
		button.name="RouteChoice_"+option
		button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		button.size_flags_vertical=Control.SIZE_FILL

func is_first_camp(campaign: Dictionary) -> bool:
	var delivery: Variant=campaign.get("activeQuest")
	return campaign.get("phase","")=="camp" and campaign.get("playerProfile",{}).get("firstLife",false) and campaign.get("completed",0)==0 and delivery is Dictionary and delivery.get("id","")=="astaris-east-0-0" and not campaign.get("journey",{}).get("returning",false)

func toggle_camp_care() -> void:
	camp_care_open=not camp_care_open
	ui.render()

static func rescue_expired_at(injured: Dictionary, hour: int) -> bool:
	var until=int(injured.until)
	return hour>until or (hour==until and injured.get("rescueExclusive",false))

static func rescue_margin(injured: Array,arrival: int) -> String:
	if injured.is_empty():return ""
	var until=int(injured[0].until)
	for member in injured:until=mini(until,int(member.until))
	var spare=until-arrival
	if spare==0:
		var exclusive=injured.any(func(member):return int(member.until)==until and member.get("rescueExclusive",false))
		return "・到着時は救命期限切れ" if exclusive else "・救命期限ちょうど"
	return "・救命余裕%d時間" % spare if spare>0 else "・救命%d時間超過" % -spare

func show_camp_care():
	var care=c().get("campCare")
	if not care is Dictionary:return
	ui.dialog.open("野営の手当て",func(body,actions):
		if not care.rested:
			l(body,"進む　回復なし　／　包帯1個　選んだ1人のHP＋%dまで　／　全員休息　HP＋60・MP＋2まで（戦闘不能は蘇生不可）" % care.focus.hpLimit)
		var grid=GridContainer.new();grid.columns=2 if care.rested else 4;body.add_child(grid)
		grid.add_theme_constant_override("h_separation",Tokens.SPACE_LG)
		grid.add_theme_constant_override("v_separation",Tokens.SPACE_SM)
		for title in (["隊員","現在"] if care.rested else ["隊員","現在","全員休息　%d時間" % care.rest.duration,"重点手当て　%d時間" % care.focus.duration]):
			l(grid,title,true).size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var group=ButtonGroup.new()
		var choices=[]
		var focus_button=b(actions,"重点手当て",func():
			var selected=group.get_pressed_button()
			if selected!=null:
				ui.dialog.close(false)
				ui.act("focusCare",[selected.get_meta("member_id")]),true)
		for m in care.members:
			var pick=b(grid,m.name,func():pass,not (care.focus.ok and m.canFocus))
			pick.toggle_mode=true;pick.button_group=group;pick.set_meta("member_id",m.id)
			l(grid,"HP %d　MP %d" % [m.hp,m.mp])
			if care.rested:continue
			l(grid,"HP %d　MP %d" % [m.restHp,m.restMp])
			var after=l(grid,"HP %d　MP %d" % [m.hp,m.mp])
			choices.append([pick,m,after])
		var preview=func(pick):
			for choice in choices:
				var m=choice[1]
				choice[2].text="HP %d　MP %d" % [m.focusHp if pick==choice[0] else m.hp,m.mp]
				ui.mark_selected(choice[0],pick==choice[0])
			focus_button.disabled=not care.focus.ok
			focus_button.text=pick.text+"を手当て"
		focus_button.name="CampFocusConfirm"
		focus_button.disabled=true
		group.pressed.connect(preview)
		for choice in choices:
			if not choice[0].disabled:
				choice[0].button_pressed=true;preview.call(choice[0]);break
		var deadline="" if care.deadline==null else "　｜　締切 %d時間" % int(care.deadline)
		l(body,"現在 %d時間　｜　残り行程 最短%d時間%s" % [care.hours,care.remainingHours,deadline])
		var direct={"duration":0,"remainingHours":care.remainingHours,"safeHours":care.safeHours}
		for option in ([direct] if care.rested else [direct,care.focus,care.rest]):
			var end=int(care.hours)+int(option.duration)
			var arrival=end+int(option.remainingHours)
			var river=end+int(option.safeHours)
			var late="（%d時間遅れ）" % (arrival-int(care.deadline)) if care.deadline!=null and arrival>int(care.deadline) else ""
			var river_late="（%d時間遅れ）" % (river-int(care.deadline)) if care.deadline!=null and river>int(care.deadline) else ""
			var supply="消費なし" if option!=care.focus else (str(care.focus.holderName)+"の包帯 ×1" if care.focus.holderId!=null else "包帯なし")
			var title="進む" if option==direct else ("全員休息" if option==care.rest else "重点手当て")
			if care.rescue.is_empty():
				l(body,"%s（＋%d時間）　出発 %d時間　近道 %d時間%s ／ 川沿い %d時間%s　%s" % [title,option.duration,end,arrival,late,river,river_late,supply])
			else:
				l(body,"%s（＋%d時間）　%s\n近道 %d時着%s%s　／　川沿い %d時着%s%s" % [title,option.duration,supply,arrival,rescue_margin(care.rescue,arrival),late,river,rescue_margin(care.rescue,river),river_late])
			for injured in care.rescue:
				if rescue_expired_at(injured,end) or rescue_expired_at(injured,arrival):
					l(body,"%s　%sに救命期限切れ（%s）" % [injured.name,"手当て中" if rescue_expired_at(injured,end) else "到着まで","旅終了" if injured.get("isPlayer",false) else "遺体 10 Wt"])
		if not care.rest.ok:l(body,care.rest.reason)
		if not care.focus.ok and care.focus.reason!=care.rest.reason:l(body,care.focus.reason)
		if care.rested:l(body,"今回の手当て　%s　｜　残り包帯 %d個" % [care.record,care.focus.bandages])
		var cancel=b(actions,"取消",ui.dialog.close)
		actions.move_child(cancel,0)
		var rest=b(actions,"全員休息する",func():
			ui.dialog.close(false);ui.act("rest",[]),not care.rest.ok)
		rest.visible=not care.rested
		focus_button.visible=not care.rested
		actions.move_child(rest,1)
		var onward=b(actions,"進む（＋0時間）",func():
			ui.dialog.close(false);ui.act("onward",[]))
		actions.move_child(onward,1)
	,Callable(),Rect2(),Rect2i(1,1,8,8))

func arrival_text(info: Dictionary, timing: Dictionary, stage: int) -> String:
	var origin="掲示から" if info.posted else "受注から"
	var terms="%s%d時間以内" % ["納品期限" if info.hard else "希望",info.deadline]
	if info.lateDeadline!=null:terms+="・納品期限%d時間以内" % info.lateDeadline
	var routes="近道%d時間 ／ 川沿い%d時間" % [info.short,info.safe]
	var conditions="ここから休息なし・交戦時は勝利"
	var forecast: Dictionary=c().get("roadForecast",{})
	if forecast.get("short") is Dictionary and forecast.get("safe") is Dictionary:
		routes="近道%d〜%d時間 ／ 川沿い%d〜%d時間" % [int(forecast.short.minHours),int(forecast.short.maxHours),int(forecast.safe.minHours),int(forecast.safe.maxHours)]
		conditions="ここから休息なし・交戦の有無で変動"
	if stage==0:conditions+="・次区間は近道"
	if timing.overloaded:conditions+="・Wt超過で移動2倍"
	return "到着見込み（%s）　%s　｜　%s\n%s" % [origin,routes,terms,conditions]

func journey(parent):
	if not c().has("travelTiming"):return
	if not is_first_camp(c()):camp_care_open=false
	var phase=c().get("phase","");var journey_: Dictionary=c().get("journey") if c().get("journey") is Dictionary else {}
	if phase=="result":
		result(card(ui.scroller(parent)))
		return
	if c().get("activeQuest") is Dictionary and c().activeQuest.id=="outpost-recon":
		recon_journey(parent,journey_);return
	if phase=="prepare":map(parent);return
	parent.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	var strip=preload("res://travel_strip.gd").new();strip.name="TravelRouteStrip"
	strip.origin=town(journey_.get("origin",c().get("location","")))
	strip.destination=town(journey_.get("outboundDestination",journey_.get("destination","")))
	strip.returning=journey_.get("returning",false);strip.stage=int(journey_.get("stage",0));strip.phase=phase
	var route=VBoxContainer.new();route.name="JourneyRoute";route.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	route.custom_minimum_size.y=ui.mock_shell.content_height()-ui.mock_shell.grid_cell().y;parent.add_child(route);route.add_child(strip)
	strip.custom_minimum_size.y=grid_height(2)
	var quest=c().get("activeQuest")
	var defense_trip=quest is Dictionary and quest.id=="old-bridge-defense"
	var rescue_trip=quest is Dictionary and quest.id=="north-rescue"
	var bounty_trip=quest is Dictionary and quest.id=="seal-forger"
	var beacon_trip=quest is Dictionary and quest.id=="outpost-beacon"
	if beacon_trip:strip.destination="狼煙の火床"
	if bounty_trip:strip.destination=BOUNTY_SITE
	if rescue_trip:strip.destination="雪道（ノース方面）"
	if defense_trip:strip.destination="古橋（サウス街道）"
	var sluice_routes: Dictionary=c().get("sluiceRoutes",{})
	var sluice_trip=not sluice_routes.is_empty()
	var crisis: Dictionary=c().get("crateCrisis",{})
	var map_row=row(parent);map_row.name="JourneyMapBar";map_row.alignment=BoxContainer.ALIGNMENT_END;map_row.custom_minimum_size.y=grid_height(3)-grid_height(2)
	var toggle=b(map_row,"経路だけ表示" if travel_map_expanded else "ワールドマップを表示",func():toggle_travel_map(parent,map_row,journey_),false,"lg_md")
	toggle.name="TravelMapToggle"
	var actions_panel=PanelContainer.new();actions_panel.name="CampActions"
	var action_cell=3
	actions_panel.custom_minimum_size.y=grid_height(action_cell+1)-grid_height(action_cell)
	actions_panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	actions_panel.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_SM))
	route.add_child(actions_panel)
	var actions=row(actions_panel)
	var copy=VBoxContainer.new();copy.size_flags_horizontal=Control.SIZE_EXPAND_FILL;copy.size_flags_vertical=Control.SIZE_SHRINK_CENTER;actions.add_child(copy)
	var road_head=row(copy)
	var road_title=l(road_head,"帰路" if strip.returning else "野営地" if phase=="camp" else "到着" if phase in ["arrival","delivery"] else "%d区間目の道" % (int(journey_.get("stage",0))+1),true)
	road_title.autowrap_mode=TextServer.AUTOWRAP_OFF
	road_title.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	var timing: Dictionary=c().travelTiming
	var arrival: Dictionary=c().get("arrivalWindow",{})
	if not arrival.is_empty() or not crisis.is_empty():actions_panel.custom_minimum_size.y=grid_height(2)
	if not crisis.is_empty():
		road_title.text="落石で%sが負傷。峠道に見張りがいる" % crisis.name
		road_title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		road_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		l(copy,"%s　HP %d/%d　　ポーション %d個　　荷物担当 %s　Wt %s/%d%s" % [crisis.name,crisis.hp,crisis.max,crisis.count,crisis.carrier,String.num(crisis.load.total,2).trim_suffix(".0"),crisis.load.limit,"（隊に超過あり）" if timing.overloaded else ""]).name="CrateCrisisFacts"
		l(copy,"配達経過 %d/%d時間　｜　基本 %d EXP・%d RP　定時なら追加 %d EXP・%d RP　｜　配達代金 0G" % [crisis.elapsed,crisis.deadline,crisis.rewards.base,crisis.rewards.baseRP,crisis.rewards.bonus,crisis.rewards.bonusRP]).name="CrateCrisisTerms"
		l(copy,"見張りに勝つと戦闘EXP %d・戦利品 %dG" % [crisis.battleReward.xp,crisis.battleReward.gold]).name="CrateCrisisLoot"
	else:
		if not defense_trip and not rescue_trip and not bounty_trip and not beacon_trip:HelpBadge.attach(road_head,"街道ルートの違い","近道は早いぶん、敵が多い道です。川沿いは時間がかかりますが、敵は少なめです。","HelpRoadRoutes")
		if arrival.is_empty():l(copy,field_battle_estimate() if (bounty_trip or beacon_trip) and phase=="road" else "目的地まで最短 %d時間%s" % [int(timing.remaining),"（Wt超過：移動2倍）" if timing.overloaded and int(timing.remaining)>0 else ""])
	if not arrival.is_empty():
		l(copy,arrival_text(arrival,timing,int(journey_.stage))).name="JourneyArrival"
	match phase:
		"camp":
			ui.action_button(b(actions,CAMP_ONWARD,ui.act.bind("onward",[])),"md")
			var rest_row: Control=actions
			if is_first_camp(c()):
				var entry=b(actions,CAMP_CARE,toggle_camp_care,false,"md")
				entry.name="CampCareEntry"
				entry.tooltip_text="全員の休息・包帯・回復アイテムを確認できます。"
				var care_row: HBoxContainer=row(route)
				care_row.alignment=BoxContainer.ALIGNMENT_END
				rest_row=care_row
				rest_row.name="CampCareChoices"
				rest_row.visible=camp_care_open
				var potions:=int(c().get("inventory",{}).get("potion",0))
				var wounded:=roster().any(func(member):return member.id in c().selected and member.hp>0 and member.hp<member.max)
				var item_care=b(rest_row,"回復アイテム（ポーション%d個）"%potions,ui.navigate.bind("items"),potions==0 or not wounded,"md")
				item_care.name="CampCareItem"
				item_care.tooltip_text="ポーションがありません。" if potions==0 else "手当てが必要な味方がいません。" if not wounded else "対象を選んでから使用します。"
			var rest=b(rest_row,"手当て済み" if journey_.get("rested",false) else CAMP_REST,ui.forecast_action.bind("rest","rest",[]),journey_.get("rested",false),"md");rest.name="CampRest";rest.tooltip_text="HP +60 / MP +2"
			var care: Variant=c().get("campCare")
			if care is Dictionary:
				var comparison=b(rest_row,"手当ての記録" if care.rested else "進む・休息・包帯%d個を比較" % care.focus.bandages,show_camp_care,false,"md")
				comparison.name="CampCareCompare"
				if care.rested and journey_.get("careLine","")!="":l(copy,journey_.careLine)
			if c().get("canTurnBack",false):
				var turn_back=b(actions,"引き返す",ui.forecast_action.bind("turnBack","turnBack",[]),false,"md");turn_back.tooltip_text="通った経路を戻る · 帰着まで%d時間" % c().get("returnHours",0)
		"road":
			if c().get("canTurnBack",false):
				var turn_back=b(actions,"引き返す",ui.forecast_action.bind("turnBack","turnBack",[]),false,"md");turn_back.tooltip_text="通った経路を戻る · 帰着まで%d時間" % c().get("returnHours",0)
		"arrival","delivery":
			ui.action_button(b(actions,"都市に入る" if journey_.get("destination")=="astaris" else "村に入る",ui.act.bind("arrive",[])),"md")
	if not crisis.is_empty():
		crate_crisis_choices(route,crisis)
	elif phase=="road":
		var choices=row(route);choices.name="RouteChoices"
		choices.custom_minimum_size.y=grid_height(action_cell+2)-grid_height(action_cell+1)
		var bandit_routes: Dictionary=c().get("banditRoutes",{})
		if not bandit_routes.is_empty() and int(journey_.stage)==1:
			preload("res://ganza.gd").prepare()
		for choice in [["short","峠の近道"],["safe","川沿いの道"]]:
			if beacon_trip and choice[0]=="safe":continue
			var caption = "%s\n移動 %d時間" % ["狼煙の火床へ" if beacon_trip else choice[1], int(timing[choice[0]])]
			if bandit_routes.is_empty() and not sluice_trip:
				var enemies=int(c().routeEnemies[choice[0]])
				var road_info: Dictionary=c().get("roadConditions",{}).get(choice[0],{})
				if road_info.has("encounterPercent"):
					caption+="　遭遇%d%%" % int(road_info.encounterPercent)
					caption+="（交戦時 敵%d人・＋%d時間）" % [enemies,int(road_info.get("battleHours",1))] if enemies>0 else ""
				else:caption+="　敵%d人" % enemies if enemies>0 else "　交戦なし"
			if c().get("rescueDetour",false):
				caption+="\n射手は迎え先のそば" if choice[0]=="short" else "\n射手は右上。下側から回れる"
			if choice[0]=="short" and c().get("westPassWatch",false):
				caption+="\n下端に見張り。護衛か迂回を"
			if not bandit_routes.is_empty():
				var first=int(journey_.stage)==0
				var threat="見張りの弓手・切り込みの斥候" if choice[0]=="short" else "切り込みの斥候"
				if not first:threat="頭目ガンザが突破を封鎖" if choice[0]=="short" else "頭目を迂回・交戦なし"
				var estimate=bandit_routes[choice[0]]
				caption+="　"+threat+"\n%s配達 %d時間・%dG見込み" % ["以降最短で " if first else "",estimate.hours,estimate.reward]
			if sluice_trip:
				var threat="陣形の外にいる味方が射手に狙われる" if choice[0]=="short" else "番人が巻上機を塞ぐ"
				var estimate=sluice_routes[choice[0]]
				caption="%s（移動%d時間）\n%s\n配達見込み 計%d時間　%dG・%dRP" % [choice[1],timing[choice[0]],threat,estimate.hours,estimate.reward,estimate.rp]
			var crossing=c().get("roadPassage")
			var wade=crossing is Dictionary and crossing.id=="brace" and choice[0]=="short"
			if wade:caption+="\n渡河・%s HP−5" % crossing.carrier
			var fork: Variant=c().get("roadChoiceEvent")
			var eligible: bool=fork is Dictionary and fork.has("key") and fork.get("choices",[]).any(func(option):return option.get("routes",{}).has(choice[0]))
			var entry_caption=caption+road_conditions_text(choice[0])
			if eligible:entry_caption="%s\n方針・到着見込みを比較" % choice[1]
			var choose = b(choices, entry_caption, open_road_choice.bind(str(choice[0])) if eligible else ui.act.bind("travel", [choice[0]]))
			if wade and not crossing.canWade:choose.disabled=true
			choose.name = "RouteChoice_" + choice[0]
			choose.custom_minimum_size = Vector2(400, 100) if sluice_trip or not bandit_routes.is_empty() or c().get("rescueDetour",false) else Vector2(260, 80)
			choose.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var passage = c().get("roadPassage")
		if passage is Dictionary:
			var guide = passage.get("guide")
			var caption = "%s（川沿い）\n%s　移動%d時間" % [passage.label, guide if guide != null else passage.requirement, int(passage.hours)]
			if passage.id=="brace":caption="綱を張る・%d時間（HP消費なし）\n%s：%s" % [passage.hours,passage.requirement,guide if guide!=null else "該当者なし"]
			var option = b(choices, caption+road_conditions_text(passage.id), ui.act.bind("travel", [passage.id]))
			option.name = "RouteChoice_passage"
			option.disabled = guide == null
			option.tooltip_text = passage.requirement
		if sluice_trip:
			var gate_note = "守護者が通常移動で巻上機に入ると開門。離脱・撃破で閉門。"
			gate_note += "\n舟守の合図は一戦一度。開門後、味方が道を空けてポーターが一手で出口に届くと、次はポーターの手番。"
			if int(journey_.get("stage", 0)) == 0:
				gate_note += "\n最初の区間で川沿いの舟守を助けると、次の戦闘の出口が近くなる。"
			var note_panel=PanelContainer.new();note_panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL;note_panel.size_flags_vertical=Control.SIZE_SHRINK_CENTER
			note_panel.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_XS))
			map_row.add_child(note_panel);map_row.move_child(note_panel,0)
			var note=l(note_panel,gate_note)
			note.add_theme_font_size_override("font_size",Tokens.FONT_SM)
			note.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		var road_clue: Variant = c().get("roadChoiceEvent")
		if road_clue is Dictionary and not road_clue.is_empty():
			var clue_text: String = "納期を優先するか、隊を整えて育成するか。経路を選んで比較できます。"
			var clue_panel: PanelContainer = PanelContainer.new()
			clue_panel.name = "RoadChoiceClue"
			clue_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			clue_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			clue_panel.add_theme_stylebox_override("panel", Tokens.surface_box(Tokens.SURFACE, false, Tokens.RADIUS_SM, Tokens.SPACE_XS))
			map_row.add_child(clue_panel)
			map_row.move_child(clue_panel, 0)
			var clue_label: Label = l(clue_panel, clue_text)
			clue_label.add_theme_font_size_override("font_size", Tokens.FONT_SM)
			clue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if phase=="camp":
		var inventory=row(route);inventory.name="CampInventoryBar";inventory.alignment=BoxContainer.ALIGNMENT_END
		inventory.custom_minimum_size.y=grid_height(action_cell+2)-grid_height(action_cell+1)
		b(inventory,"インベントリ",party_view.open_camp_inventory,false,"md")
	if travel_map_expanded:
		route.hide()
		add_travel_map(parent,journey_)

func toggle_travel_map(_parent,_map_row,_journey_):
	travel_map_expanded=not travel_map_expanded
	ui.render()

func add_travel_map(parent,journey_):
	var chart=preload("res://town_map.gd").new();chart.name="TravelFullMap";chart.read_only=true
	chart.towns=c().get("locations",[]);chart.current=str(journey_.get("origin",c().get("location","")));chart.selected=str(journey_.get("outboundDestination",journey_.get("destination","")))
	chart.available=chart.towns.map(func(place):return place.id);chart.routes=c().get("routes",{});chart.icons=ui.icons
	chart.set_quest(c().get("activeQuest"))
	parent.add_child(chart);parent.move_child(chart,0)
	chart.custom_minimum_size.y=ui.mock_shell.content_height()-ui.mock_shell.grid_cell().y;chart.size_flags_vertical=Control.SIZE_FILL
	if c().has("crateRoutes"):
		var comparison_box=add_crate_routes(parent)
		parent.move_child(comparison_box,1)
		chart.custom_minimum_size.y-=grid_height(2)
	return chart

func party(parent):
	if not facility_entry.render_top(parent,"party"):
		if facility_entry.supported("party"):facility_entry.render_dialogue()
		party_view.render(parent)
func reset_items():item_stage="entry";item_id=""
func show_items(stage: String,id: String=""):
	if ui.locked or ui.presenting or ui.closing:return
	var previous=item_id;item_stage=stage;item_id=id
	if stage=="entry":ui.memory.request_focus("campaign_item_entry",true)
	elif stage=="list":ui.memory.request_focus("campaign_item_"+(previous if not previous.is_empty() else "potion"),true)
	else:
		for item in ItemMenu.definitions(c()):
			if item.id!=id:continue
			for u in roster():
				if c().selected.has(u.id) and ItemMenu.camp_reason(item,u,c().inventory).is_empty():
					ui.memory.request_focus("item_target_"+str(u.id),true);break
	ui.render()
func close_items() -> bool:
	if c().get("phase") not in ["town","camp"] or item_stage=="entry":return false
	show_items("list" if item_stage=="target" else "entry");return true
func use_selected_item(uid: String):
	if item_stage!="target" or item_id.is_empty():return
	await ui.act("useItem",[item_id,uid])
func item_members(parent) -> GridContainer:
	var body=ui.scroller(parent)
	var members: GridContainer=ui.member_grid(body,"CampParty" if c().phase=="camp" else "ItemParty")
	var fit=func():
		var cell=ui.size.y/ScreenGrid.DIVISIONS
		if cell>0:members.custom_minimum_size.y=grid_height(maxi(1,ceili(members.get_minimum_size().y/cell)))
	members.minimum_size_changed.connect(fit,CONNECT_DEFERRED)
	fit.call_deferred()
	return members

func items(parent):
	if c().phase not in ["town","camp"]:l(parent,"町・野営で使用できます");return
	parent.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	if c().has("inventoryByCharacter"):
		var selected_ids: Array=c().get("selected",[])
		var cell_y=ui.mock_shell.grid_cell().y
		var body_rows=clampi(ceili((selected_ids.size()*60.0+16.0)/cell_y),2,6)
		var panel=PanelContainer.new();panel.name="CampaignItems"
		panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL;panel.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
		panel.custom_minimum_size.y=cell_y*(body_rows+2)
		panel.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_NONE))
		parent.add_child(panel)
		var layout=VBoxContainer.new();layout.add_theme_constant_override("separation",Tokens.SPACE_NONE)
		layout.size_flags_horizontal=Control.SIZE_EXPAND_FILL;layout.size_flags_vertical=Control.SIZE_EXPAND_FILL;panel.add_child(layout)
		var header_box=VBoxContainer.new();header_box.add_theme_constant_override("separation",Tokens.SPACE_NONE)
		header_box.custom_minimum_size.y=cell_y;layout.add_child(header_box)
		var header_margin=MarginContainer.new();header_margin.size_flags_vertical=Control.SIZE_EXPAND_FILL
		header_margin.add_theme_constant_override("margin_left",Tokens.SPACE_MD);header_margin.add_theme_constant_override("margin_right",Tokens.SPACE_MD)
		header_margin.add_theme_constant_override("margin_top",Tokens.SPACE_SM);header_margin.add_theme_constant_override("margin_bottom",Tokens.SPACE_XS)
		header_box.add_child(header_margin)
		var header_copy=VBoxContainer.new();header_copy.size_flags_vertical=Control.SIZE_EXPAND_FILL;header_copy.add_theme_constant_override("separation",Tokens.SPACE_SM);header_margin.add_child(header_copy)
		l(header_copy,"所持品一覧",true)
		var cols=row(header_copy)
		var col_member=muted(cols,"メンバー");col_member.custom_minimum_size.x=180;col_member.size_flags_horizontal=Control.SIZE_FILL;col_member.add_theme_font_size_override("font_size",Tokens.FONT_SM)
		var col_items=muted(cols,"所持品");col_items.size_flags_horizontal=Control.SIZE_EXPAND_FILL;col_items.add_theme_font_size_override("font_size",Tokens.FONT_SM)
		var col_action=muted(cols,"操作");col_action.custom_minimum_size.x=Tokens.BUTTON_W_MD;col_action.size_flags_horizontal=Control.SIZE_SHRINK_END;col_action.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;col_action.add_theme_font_size_override("font_size",Tokens.FONT_SM)
		var header_divider=ColorRect.new();header_divider.name="CampaignItemsHeaderDivider";header_divider.color=Tokens.BORDER;header_divider.custom_minimum_size.y=Tokens.BORDER_WIDTH;header_divider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;header_divider.mouse_filter=Control.MOUSE_FILTER_IGNORE;header_box.add_child(header_divider)
		var body_list=ui.scroller(layout)
		var body_scroll=body_list.get_parent()
		body_scroll.name="CampParty" if c().phase=="camp" else "ItemParty"
		body_scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
		body_scroll.custom_minimum_size.y=cell_y*body_rows
		var body_pad=StyleBoxEmpty.new();body_pad.content_margin_left=Tokens.SPACE_MD;body_pad.content_margin_right=Tokens.SPACE_MD;body_pad.content_margin_top=Tokens.SPACE_XS;body_pad.content_margin_bottom=Tokens.SPACE_XS
		body_scroll.add_theme_stylebox_override("panel",body_pad)
		body_list.add_theme_constant_override("separation",Tokens.SPACE_XS)
		var by_character: Dictionary=c().get("inventoryByCharacter",{})
		var rendered_rows=0
		for uid in selected_ids:
			var matches=roster().filter(func(member):return member.id==uid)
			if matches.is_empty():continue
			if rendered_rows>0:body_list.add_child(HSeparator.new())
			rendered_rows+=1
			var u=matches[0]
			var member=row(body_list);member.name="ItemMember_"+str(uid);member.custom_minimum_size.y=52
			var name_box=VBoxContainer.new();name_box.custom_minimum_size.x=180;name_box.size_flags_vertical=Control.SIZE_SHRINK_CENTER;name_box.add_theme_constant_override("separation",2);member.add_child(name_box)
			var name_label=l(name_box,u.name);name_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT;ui.short_name(name_label,str(u.name))
			var role_label=muted(name_box,str(u.get("role","")));role_label.add_theme_font_size_override("font_size",Tokens.FONT_XS)
			if u.hp<=0:
				var ko=l(name_box,ui.mock_shell.member_condition(u) if u.get("rescueHours")!=null else "戦闘不能");ko.add_theme_font_size_override("font_size",Tokens.FONT_XS);ko.add_theme_color_override("font_color",Tokens.DANGER)
			var entries: Array=by_character.get(str(uid),{}).get("entries",[])
			var items_flow=HFlowContainer.new();items_flow.size_flags_horizontal=Control.SIZE_EXPAND_FILL;items_flow.size_flags_vertical=Control.SIZE_SHRINK_CENTER
			items_flow.add_theme_constant_override("h_separation",Tokens.SPACE_MD);items_flow.add_theme_constant_override("v_separation",Tokens.SPACE_XS);member.add_child(items_flow)
			if entries.is_empty():
				var empty_lbl=muted(items_flow,"所持品なし");empty_lbl.autowrap_mode=TextServer.AUTOWRAP_OFF;empty_lbl.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;empty_lbl.add_theme_font_size_override("font_size",Tokens.FONT_SM)
			else:
				for entry in entries:
					var item_row=HBoxContainer.new();item_row.add_theme_constant_override("separation",Tokens.SPACE_XS);items_flow.add_child(item_row)
					var icon_key=ui.icons.equipment(entry) if entry.get("kind")=="equipment" else "items" if entry.get("kind")=="quest" else str(entry.id)
					ui.icons.add(item_row,icon_key,24)
					var item_label=l(item_row,"%s ×%d" % [str(entry.get("name",entry.id)),int(entry.get("count",1))])
					item_label.autowrap_mode=TextServer.AUTOWRAP_OFF;item_label.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;item_label.add_theme_font_size_override("font_size",Tokens.FONT_SM)
			var open_inventory=b(member,"インベントリ",party_view.open_inventory.bind(str(uid)),false,"md")
			open_inventory.name="InventoryOwner_"+str(uid);open_inventory.size_flags_horizontal=Control.SIZE_SHRINK_END
		var footer_box=VBoxContainer.new();footer_box.add_theme_constant_override("separation",Tokens.SPACE_NONE)
		footer_box.custom_minimum_size.y=cell_y;layout.add_child(footer_box)
		var footer_divider=ColorRect.new();footer_divider.name="CampaignItemsFooterDivider";footer_divider.color=Tokens.BORDER;footer_divider.custom_minimum_size.y=Tokens.BORDER_WIDTH;footer_divider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;footer_divider.mouse_filter=Control.MOUSE_FILTER_IGNORE;footer_box.add_child(footer_divider)
		var footer_margin=MarginContainer.new();footer_margin.size_flags_vertical=Control.SIZE_EXPAND_FILL
		footer_margin.add_theme_constant_override("margin_left",Tokens.SPACE_MD);footer_margin.add_theme_constant_override("margin_right",Tokens.SPACE_MD)
		footer_box.add_child(footer_margin)
		var footer_row=row(footer_margin);footer_row.name="CampaignItemsActions";footer_row.alignment=BoxContainer.ALIGNMENT_END
		var return_target="map" if c().get("phase")=="camp" else "hub"
		var back=b(footer_row,"戻る",ui.navigate.bind(return_target),false,"md");back.name="ItemsReturn"
		return
	var catalog=ItemMenu.definitions(c());var inventory: Dictionary=c().inventory
	var selected_item={}
	for item in catalog:
		if item.id==item_id:selected_item=item
	if item_stage=="target" and selected_item.is_empty():reset_items()
	var controls=card(parent)
	var panel=controls.get_parent();panel.name="CampaignItems";panel.custom_minimum_size.y=grid_height(2)
	if item_stage=="entry":
		var entry=ui.icons.apply(b(controls,"アイテム",show_items.bind("list")),"items");entry.name="CampaignItemEntry";ui.memory.key(entry,"campaign_item_entry")
	elif item_stage=="list":
		l(controls,"アイテム / 種類を選択",true)
		var choices=row(controls);choices.name="CampaignItemList"
		for item in catalog:
			var control=ui.icons.apply(b(choices,"%s %s / %d個" % [item.name,ItemMenu.effect(item),inventory.get(item.id,0)],show_items.bind("target",item.id),int(inventory.get(item.id,0))<=0 or item.has("effect")),str(item.id))
			preload("res://equipment_tooltip.gd").bind_hover(control,{"name":item.name,"kind":"item","definition":item},c())
			ui.memory.key(control,"campaign_item_"+str(item.id))
		b(controls,"戻る",show_items.bind("entry"))
	else:
		ui.icons.line(ui,controls,str(selected_item.id),"%s / 対象を選択" % selected_item.name,true)
		l(controls,"%s / 残り%d個。生存している編成中の仲間に使用します。" % [ItemMenu.effect(selected_item),inventory.get(item_id,0)])
		b(controls,"アイテム一覧へ",show_items.bind("list"))
	var members=item_members(parent)
	for u in roster():
		if not c().selected.has(u.id):continue
		var member=card(members);member.name="ItemMember_"+str(u.id);member.get_parent().size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var portrait=ui.portrait(member,u,false,64);portrait.name="FullBodyPortrait";portrait.custom_minimum_size=Vector2(64,160 if ui.ui_size_mode=="standard" else 48);portrait.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var name_label=l(member,u.name);name_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT;ui.short_name(name_label,str(u.name));name_label.add_theme_font_size_override("font_size",Tokens.FONT_SM)
		var hp=ui.icons.line(ui,member,"hp","HP %d/%d" % [u.hp,u.max]);ui.emphasize_low_hp(hp,u)
		ui.icons.line(ui,member,"mp","MP %d/%d" % [u.mp,u.maxMp])
		if u.hp<=0:l(member,ui.mock_shell.member_condition(u) if u.get("rescueHours")!=null else "戦闘不能")
		if item_stage=="target":
			var reason=ItemMenu.camp_reason(selected_item,u,inventory)
			var target=b(member,"使う" if reason.is_empty() else reason,use_selected_item.bind(u.id),not reason.is_empty());target.name="ItemTarget_"+str(u.id);ui.memory.key(target,"item_target_"+str(u.id))
			target.theme_type_variation=&"ActionButton"
func inn(parent):inn_view.render(parent)
func shop(parent):
	if facility_entry.render_top(parent,"shop"):return
	facility_entry.render_dialogue()
	if not facility_entry.supported("shop"):l(parent,"この拠点にお店はありません");return
	shop_view.render(parent)
func select_slot(slot: String):await shop_view.select_slot(slot)
func purchase(_q: Dictionary):shop_view.confirm_purchase()
func buy(id: String):
	await shop_view.confirm_purchase(id)
func return_to_town(parent):
	parent.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	var actions=row(parent);actions.name="TownReturnRow";actions.alignment=BoxContainer.ALIGNMENT_END
	actions.custom_minimum_size.y=grid_height(9)-grid_height(8)
	var back=b(actions,"広場に移動",acknowledge.bind("hub"),ui.page=="party" and guild_view.busy())
	Tokens.apply_button_size(back)
	back.name="GuildReturn" if ui.page=="party" else "InnReturn" if ui.page=="inn" else "TownReturn"

func result(parent):
	var result_: Dictionary=c().get("result",{});var outcome=result_.get("outcome","")
	if result_.get("firstDeath",false):
		l(parent,result_.reason,true)
		return
	var delivery_status: String=ui.results_view.delivery_status(result_)
	var freight_failure: bool=result_.get("freightFailed",false)
	var heading="戦闘勝利 ／ 配送失敗" if freight_failure and result_.get("battleWon",false) else "配送失敗" if freight_failure else {"failed":"クエスト失敗 / 出発前へ","travel":"目的地に到着"}.get(outcome,"旅の結果")
	l(parent,delivery_status if not delivery_status.is_empty() else heading,true).name="JourneyResultHeading"
	quest_board.render_sluice_story(parent,result_)
	if result_.get("crewLine","")!="":l(parent,result_.crewLine).name="DeliveryCrewLine"
	if outcome=="failed":
		l(parent,result_.get("reason","護送隊が敗北しました"))
		if result_.has("workDetail"):l(parent,result_.workDetail)
		if freight_failure and result_.get("battleWon",false):
			l(parent,"荷担当が戦闘不能となったため配送報酬はありません。戦闘の成果は保持されます。")
			l(parent,"戦利品 %dG ／ 戦闘経験値 %d EXP（救命可能な戦闘不能者を含む同行者）" % [int(result_.get("battleGold",0)),int(result_.get("battleXp",0))]).name="FreightFailureBattleReward"
		else:l(parent,"受注直前の状態へ戻しました。自由移動の場合は出発直前へ戻ります。")
		muted(parent,"旅で進んだ世界時刻は、そのまま引き継ぎます。")
	elif result_.get("scenario")=="outpost-recon":l(parent,"詰所の工兵へ報告しました。")
	elif result_.get("scenario")=="old-bridge-defense":l(parent,"支柱を守り、アスタリスへ帰還しました。")
	elif result_.get("scenario")=="outpost-beacon":l(parent,"避難隊が古橋を渡りました。")
	elif result_.get("scenario")=="seal-forger":l(parent,"イースの門で賞金を受け取りました。")
	elif result_.get("scenario")=="north-rescue":l(parent,"運び屋を救出し、アスタリスへ帰還しました。")
	elif outcome=="travel":l(parent,"依頼を受けずに移動しました。配達報酬はありません。戦闘の経験値は保持されます。")
	else:l(parent,"荷物を届けました。報酬と成長を持ち越して、次の依頼や買い物へ進めます。")
	ui.icons.line(ui,parent,"money",("護衛報酬 %dG" if result_.get("scenario")=="outpost-beacon" else "賞金 %dG" if result_.get("scenario")=="seal-forger" else "救出報酬 %dG" if result_.get("scenario")=="north-rescue" else "偵察報酬 %dG" if result_.get("scenario")=="outpost-recon" else "防衛報酬 %dG" if result_.get("scenario")=="old-bridge-defense" else "今回の配達報酬 %dG") % result_.get("gold",0),true)
	if result_.get("scenario") in ["outpost-recon","north-rescue","outpost-beacon"]:l(parent,"獲得RP %d" % result_.get("rp",0))
	elif result_.get("scenario") not in ["old-bridge-defense","seal-forger"]:ui.icons.line(ui,parent,"experience",("生存同行者の配達経験値 %d" if result_.get("xpRecipients") is Array else "各同行者の配達経験値 %d") % result_.get("xp",0))
	var decision: Variant=result_.get("roadDecision")
	if decision is Dictionary:
		l(parent,road_decision_text(decision)).name="RoadDecisionResult"
	ui.icons.line(ui,parent,"money","所持金 %dG" % c().gold)
	if result_.get("hours")!=null:l(parent,"所要時間 %d時間" % result_.hours)
	l(parent,"現在地: "+town(c().location)+"。ここで施設を利用し、次の出発を選べます。")

func road_decision_text(decision: Dictionary) -> String:
	if decision.get("choice")=="speed":return "街道の判断：急いで進む（移動%d時間短縮）" % -int(decision.get("hoursDelta",0))
	return "街道の判断：隊を整える ／ %s 各＋%d EXP ／ 絆＋1：%d組" % [road_choice_member_names(decision.get("recipients",[])),int(decision.get("xpEach",0)),int(decision.get("bondPairs",0))]

func acknowledge(page: String):
	if ui.results_view.active and ui.results_view.current.get("acknowledge",false):await ui.results_view.advance_to(page);return
	ui.page=page;await ui.act("acknowledge",[])

func select_party(id: String):
	if not ui.can_inspect_member(id):return
	if id!=party_uid and not party_view.guard_leave(select_party.bind(id)):return
	party_uid=id;ui.memory.request_focus("party_"+id);ui.render()
func change_membership(id: String):
	if not c().get("guildAvailable",false):return
	party_uid=id
	await ui.toggle_member(id)
	ui.memory.request_focus("party_"+id,true);ui.memory.restore()
func offered() -> Array:
	return shop_view.offered()
func selection_key(id: String) -> String:
	var character=c().get("characters",{}).get(ui.shop_uid,{}).duplicate(true)
	for key in ["inventory","hp","mp"]:character.erase(key)
	return JSON.stringify([epoch,ui.engine.connection_generation,c().get("location"),ui.shop_uid,ui.shop_slot,id,c().get("gold"),character,c().get("selected")])
func quote_valid() -> bool:
	return not quote_pending and not ui.gear_preview.is_empty() and quote_stamp==selection_key(gear_id)
func invalidate_quote(clear_id:=false):
	quote_generation+=1;quote_pending=false;quote_stamp="";ui.gear_preview={}
	if clear_id:gear_id=""
func reset_context():
	party_view.workspace.hiring={}
	warehouse_view.reset()
	quest_board.reset();inn_view.reset();ui.mock_shell.roster_jobs.clear()
	hub_view.reset()
	facility_art.reset()
	if ui.hud!=null:ui.hud.reset_context()
	reset_items();facility_entry.reset();shop_view.reset();guild_view.reset();party_view.reset()
	epoch+=1;invalidate_quote(true);trial_return={};cached_quotes={}
func request_quote(id: String):await shop_view.select_product(id)
func select_member(uid: String):await shop_view.select_member(uid)
func remember_trial(args: Array):
	shop_view.stage="S8";shop_view.background.clear()
	ui.memory.capture()
	trial_return={"epoch":epoch,"location":c().get("location"),"uid":args[0],"gear":args[1],"slot":args[2],"filter":shop_view.filter_slot,"scrolls":ui.memory.scrolls.duplicate(true),"focus":"product_"+str(args[1])}
func start_trial():await shop_view.start_trial()
func restore_trial():
	if trial_return.is_empty() or trial_return.get("epoch")!=epoch:return
	var previous=trial_return.duplicate(true);trial_return={}
	if c().get("location")!=previous.location:ui.notice="試用前の店が変わったため選択を解除しました";invalidate_quote(true);return
	ui.page="shop";ui.shop_uid=previous.uid;party_uid=previous.uid;ui.shop_slot=previous.slot;shop_view.filter_slot=previous.get("filter","all")
	if not c().get("selected",[]).has(ui.shop_uid) or not offered().any(func(g):return g.id==previous.gear):
		invalidate_quote(true);ui.notice="試用前の人物・商品を確認できないため選択を解除しました";ui.render();return
	ui.memory.scrolls.merge(previous.scrolls,true)
	shop_view.back_list()
	ui.memory.scrolls.merge(previous.scrolls,true);ui.memory.request_focus(previous.focus);ui.memory.restore()

func describe_gear(parent,gear: Dictionary,party_detail:=false):
	var comparison=shop_view.comparison_view
	comparison.gear_summary(parent,gear,comparison.equipment_rows(gear,gear)[0])
	if not party_detail and gear.has("price"):l(parent,"購入価格 %dG" % int(gear.price))
	for key in ["str","int","agi"]:
		if int(gear.get(key,0))>0:l(parent,"必要%s：%d" % [key.to_upper(),int(gear[key])])
	var grants=preload("res://equipment_grants.gd").list(gear)
	if not grants.is_empty():
		var icons=HFlowContainer.new();parent.add_child(icons)
		for grant in grants:
			var id=str(grant.id);var level=int(grant.level);var title=str(c().skillNames.get(id,id))
			var button=ui.button(icons,"Lv%d" % level,ui.show_skill_details.bind(id,title,level,gear))
			button.icon=comparison.skill_texture(id,level);button.expand_icon=true;button.custom_minimum_size.x=96;button.add_theme_constant_override("icon_max_width",40)
			button.accessibility_name=title+" Lv%d" % level
			preload("res://comparison_skill_icon.gd").bind_hover(button,id,title,level,c(),gear)
	comparison.equipment_notes(parent,gear)
