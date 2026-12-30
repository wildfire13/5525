extends RefCounted
## Visit-scoped artwork; never alters campaign state or random battle outcomes.
var ui
var catalog: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/towns/manifest.json"))
var location := ""
var artwork: Dictionary={}
var rng=RandomNumberGenerator.new()
const Tokens=preload("res://ui_tokens.gd")
const UiMotion=preload("res://ui_motion.gd")
const MEETING_GAP=float(Tokens.SPACE_LG)
const Grid=preload("res://screen_grid.gd")
const FACILITIES={"warehouse":["アスタリスと共通の倉庫","party"],"firstAid":["応急手当　15G・2時間\nHP1以上のみ　HP＋60・MP＋2","relayAid"],"supply":["工兵の資材所","shop"],"board":["掲示板","board"],"guild":["ギルド","party"],"inn":["宿屋","inn"],"weapon":["武器店","shop"],"armor":["防具店","shop"],"items":["道具店","shop"],"accessory":["装飾品店","shop"]}
const HUB_ANCHORS={
	"relay_post":{"warehouse":Vector2(.15,.35),"firstAid":Vector2(.55,.35),"map":Vector2(.43,.70)},
	"astaris":{"guild":Vector2(.50,.48),"board":Vector2(.645,.48),"inn":Vector2(.885,.57),"map":Vector2(.485,.82)},
	"east":{"weapon":Vector2(.07,.40),"board":Vector2(.225,.41),"map":Vector2(.56,.49)},
	"west":{"armor":Vector2(.80,.47),"board":Vector2(.85,.60),"map":Vector2(.43,.56)},
	"south":{"items":Vector2(.82,.50),"board":Vector2(.12,.57),"map":Vector2(.54,.58)},
	"north":{"board":Vector2(.13,.49),"accessory":Vector2(.305,.46),"map":Vector2(.53,.51)},
}
func anchor_for(loc: String,id: String,fallback: Vector2) -> Vector2:
	var table: Dictionary=HUB_ANCHORS.get(loc,{})
	return table.get(id,fallback)
func _init(frontend):ui=frontend;rng.randomize()
func reset():location="";artwork={}
func select_art(id: String):
	if location==id:return
	location=id;artwork={}
	var variants=catalog.get(id,[]).filter(func(v):return v is Dictionary and ResourceLoader.exists(str(v.get("path",""))))
	if not variants.is_empty():artwork=variants[rng.randi_range(0,variants.size()-1)].duplicate()
func _fit_before_meeting(panel: Control):
	# Keep the artwork-relative position unless the meeting column needs room.
	# Recompute from the original anchor on resize, so offsets never accumulate.
	for button in panel.get_children():
		if button is Button and button.has_meta("hub_x_anchor"):
			var meeting_left=Grid.cell_rect(ui.size,7,1,3,8).position.x-panel.global_position.x
			button.position.x=minf(panel.size.x*float(button.get_meta("hub_x_anchor")),maxf(0,meeting_left-button.size.x-MEETING_GAP))
func open_relay_warehouse():
	ui.navigate("party")
	ui.pages.facility_entry.choose("warehouse")
func treat_party():
	var reply=await ui.act("relayAid",[])
	if reply is Dictionary and reply.get("ok",false):ui.save_notice.display("応急手当を終えました")
static func first_dispatch_focus(c: Dictionary) -> String:
	if c.get("location","")!="astaris" or c.get("phase","")!="town" or not c.get("playerProfile",{}).get("firstLife",false) or c.get("completed",0)!=0:
		return ""
	var quest: Variant=c.get("activeQuest")
	if quest==null:return "board"
	return "map" if quest is Dictionary and quest.get("id","")=="astaris-east-0-0" else ""

# Native derives this guide from real campaign state. This view never marks a
# step complete or unlocks an action. All shortcuts enter existing screens.
const OPENING_FEATURE_NAMES={
	"practice":"初便の振り返り","allocation":"能力配分","reserve_training":"控え訓練",
	"registration":"隊員登録書","dispatch_intro":"第2隊の導入便","dispatch":"複数隊"
}
static func opening_guidance(c: Dictionary) -> Dictionary:
	var guide=c.get("guidance")
	if c.get("phase")!="town" or not guide is Dictionary:return {}
	if guide.get("stage") in ["tutorial","inactive","legacy","skipped","complete"] or guide.get("nextAction","none")=="none":return {}
	if str(guide.get("title","")).is_empty() or str(guide.get("text","")).is_empty():return {}
	return guide

func open_guidance_features():
	if ui.locked or ui.presenting or ui.modal_open() or ui.page!="hub":return
	var guide=opening_guidance(ui.campaign())
	if guide.is_empty():return
	ui.dialog.open("使える機能と利用条件",func(body,actions):
		ui.label_(body,"今の状態で利用できるかを表示します。進行を強制するものではありません。")
		for feature in guide.get("features",[]):
			if not feature is Dictionary or not OPENING_FEATURE_NAMES.has(feature.get("id","")):continue
			var available: bool=feature.get("unlocked",false)
			var card=ui.card(body)
			var title=ui.label_(card,OPENING_FEATURE_NAMES[feature.id]+"　"+("利用可" if available else "利用条件あり"),true)
			title.name="OpeningFeature_"+str(feature.id)
			title.add_theme_color_override("font_color",Tokens.POSITIVE if available else Tokens.MUTED_INK)
			if not available:ui.label_(card,str(feature.get("reason","")))
		ui.local_button(actions,"閉じる",ui.dialog.close))

func guidance_shortcut_label(c: Dictionary,guide: Dictionary) -> String:
	match str(guide.get("nextAction","")):
		"return_load","accept_intro","review_board","review_quest","accept":return "掲示板へ"
		"return_home","depart":return "街道口へ"
		"select_porters":return "編成へ"
		"prepare_cargo":return "荷物・編成を確認"
		"deliver":
			var q=c.get("activeQuest",{})
			if q is Dictionary and not str(q.get("deliveryFacility","")).is_empty():return "納品先へ"
	return ""

func guidance_shortcut():
	if ui.locked or ui.presenting or ui.modal_open() or ui.page!="hub":return
	var c=ui.campaign()
	var guide=opening_guidance(c)
	if guide.is_empty():return
	match str(guide.nextAction):
		"return_load","accept_intro","review_board","review_quest","accept":
			var offer=guide.get("offerId")
			if offer is String and c.get("board",[]).any(func(q):return q.id==offer):
				ui.pages.quest_board.selected_id=offer
			ui.navigate("board")
		"return_home","depart":
			if guide.nextAction=="return_home":ui.destination="astaris"
			ui.navigate("map")
		"select_porters":
			ui.navigate("party")
			if ui.pages.facility_entry.supported("party"):ui.pages.facility_entry.choose("guild")
		"prepare_cargo":ui.navigate("party")
		"deliver":
			var q=c.get("activeQuest",{})
			if q is Dictionary:
				var facility=FACILITIES.get(str(q.get("deliveryFacility","")),[])
				if not facility.is_empty():ui.navigate(facility[1])

func render_opening_guidance(panel: Control,c: Dictionary):
	var guide=opening_guidance(c)
	if guide.is_empty():return
	var box=PanelContainer.new()
	box.name="OpeningGuidance"
	box.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_SM))
	panel.add_child(box)
	box.anchor_left=0.025;box.anchor_right=0.64
	box.anchor_top=0.018;box.anchor_bottom=0.018
	var column=VBoxContainer.new();column.add_theme_constant_override("separation",Tokens.SPACE_XS);box.add_child(column)
	var header=HBoxContainer.new();column.add_child(header)
	var title=ui.label_(header,"次の目標　"+str(guide.title),true)
	title.name="OpeningGuidanceTitle";title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	title.tooltip_text=title.text
	var more=ui.local_button(header,"利用条件",open_guidance_features,"sm")
	more.name="OpeningGuidanceFeatures"
	var label=guidance_shortcut_label(c,guide)
	if not label.is_empty():
		var next=ui.local_button(header,label,guidance_shortcut,"sm")
		next.name="OpeningGuidanceNext"
	var description=ui.label_(column,str(guide.text))
	description.name="OpeningGuidanceText"
	description.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	description.size_flags_horizontal=Control.SIZE_EXPAND_FILL

func render(parent):
	var c=ui.campaign();select_art(str(c.location))
	var place={}
	for entry in c.get("locations",[]):
		if entry.id==c.location:place=entry;break

	var panel=Control.new();panel.name="TownHub";panel.custom_minimum_size=Vector2(900,ui.mock_shell.content_height());panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL;parent.add_child(panel)
	if c.location=="bridge_outpost":
		var center=CenterContainer.new();center.mouse_filter=Control.MOUSE_FILTER_IGNORE;panel.add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var line=ui.label_(ui.card(center),"工兵「渡れたな。あんたらの守った橋だ」")
		line.name="OutpostGreeting";line.autowrap_mode=TextServer.AUTOWRAP_OFF
	var focus=first_dispatch_focus(c)
	var quest=c.get("activeQuest")
	var has_meeting=quest is Dictionary and quest.get("eventId","")=="wheel"
	var points={"board":Vector2(.58,.22),"guild":Vector2(.18,.22),"inn":Vector2(.64,.65),"weapon":Vector2(.18,.28),"armor":Vector2(.18,.28),"items":Vector2(.18,.28),"accessory":Vector2(.18,.28)}
	# Anchors are relative to the playable map beside the party list, aligned to each town's artwork landmarks.
	var stagger_index := 0
	for id in place.get("facilities",[]):
		if not FACILITIES.has(id):continue
		var spec=FACILITIES[id]
		var action=ui.navigate.bind(spec[1])
		if id=="warehouse":action=open_relay_warehouse
		if id=="firstAid":action=treat_party
		var button=ui.button(panel,spec[0],action,id=="firstAid" and not c.get("relayTravel",{}).get("aidAvailable",false));button.name="HubFacility_"+id;button.theme_type_variation=&"ActionButton" if focus.is_empty() or focus==id else &"";Tokens.apply_button_preset(button,"md_lg",false);ui.memory.key(button,"nav_"+spec[1])
		if c.get("tutorial",{}).get("active",false) and quest is Dictionary and c.location==quest.get("to") and id==quest.get("deliveryFacility"):
			button.text+="　◆ 納品先"
		if id=="board" and ui.roster().any(func(u):return u.get("practicePoints",0)>0):
			button.text="掲示板\n初便の振り返り"
		var point=anchor_for(str(c.location),id,points.get(id,Vector2(.2,.2)));button.anchor_left=point.x;button.anchor_top=point.y;button.anchor_right=point.x;button.anchor_bottom=point.y
		UiMotion.reveal(button,ui,UiMotion.BASE,0.96,stagger_index*UiMotion.STAGGER_STEP)
		stagger_index += 1
		if has_meeting:
			button.set_meta("hub_x_anchor",point.x);button.resized.connect(_fit_before_meeting.bind(panel))
	var map_point=anchor_for(str(c.location),"map",Vector2(.12,.82))
	var map=ui.button(panel,"出発の準備・街道口",ui.navigate.bind("map"));map.name="HubMap";map.theme_type_variation=&"ActionButton" if focus.is_empty() or focus=="map" else &"";map.anchor_left=map_point.x;map.anchor_top=map_point.y;map.anchor_right=map_point.x;map.anchor_bottom=map_point.y;Tokens.apply_button_preset(map,"lg",false);ui.memory.key(map,"nav_map")
	UiMotion.reveal(map,ui,UiMotion.BASE,0.96,stagger_index*UiMotion.STAGGER_STEP)
	if has_meeting:
		map.set_meta("hub_x_anchor",map_point.x);map.resized.connect(_fit_before_meeting.bind(panel))
		var fit=_fit_before_meeting.bind(panel);panel.resized.connect(fit);fit.call_deferred()
	if has_meeting:
		var box=PanelContainer.new();box.name="HubMeetingPanel";box.add_theme_stylebox_override("panel",ui.mock_shell.surface_style());panel.add_child(box)
		var place_meeting=func():
			if not is_instance_valid(box) or box.is_queued_for_deletion():return
			Grid.place(box,ui.pages.quest_board.meeting.panel_rect())
			_fit_before_meeting(panel)
		for container in [panel,parent,parent.get_parent()]:container.item_rect_changed.connect(place_meeting)
		place_meeting.call_deferred()
		var column=VBoxContainer.new();column.add_theme_constant_override("separation",Tokens.SPACE_MD);box.add_child(column)
		var details=ui.scroller(column);ui.pages.quest_board.meeting.render(details,quest,"Hub",true)
		var m: Dictionary=quest.get("meeting",{})
		if m.get("canWait",false):
			var wait_btn=ui.primary(ui.button(column,ui.pages.quest_board.meeting.wait_label(quest),ui.pages.quest_board.meeting.open_wait));wait_btn.name="HubWaitForMerchant";Tokens.apply_button_preset(wait_btn,"md",false)
		elif m.get("canDeliver",false) or m.get("canSettleFailure",false):
			var action="期限切れを確認して荷物を戻す" if m.get("canSettleFailure",false) else "荷物を届ける"
			var callback=ui.pages.quest_board.meeting.open_failure if m.get("canSettleFailure",false) else ui.act.bind("completeQuest",[])
			var deliver=ui.primary(ui.button(column,action,callback));deliver.name="HubDeliverCargo";Tokens.apply_button_preset(deliver,"md",false)
			deliver.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		elif m.get("reason")=="cargo_missing":
			var check_carrier=ui.button(column,"荷物担当を確認",ui.navigate.bind("party"));check_carrier.name="HubCheckCarrier";Tokens.apply_button_preset(check_carrier,"md",false)
		else:
			var meeting_map=ui.button(column,"移動先を確認",ui.navigate.bind("map"));meeting_map.name="HubMeetingMap";Tokens.apply_button_preset(meeting_map,"md",false)
	elif quest is Dictionary and c.location in quest.get("deliveryStops",[quest.get("to")]) and str(quest.get("deliveryFacility","")).is_empty():
		var column=VBoxContainer.new();panel.add_child(column);column.anchor_left=.7;column.anchor_top=.82
		var missing=not c.get("cargoAboard",false)
		var deliver=ui.primary(ui.button(column,"荷物を届ける",ui.act.bind("completeQuest",[]),missing));deliver.name="HubDeliverCargo";Tokens.apply_button_preset(deliver,"md_lg",false)
		if missing:ui.label_(column,"同行ポーターがこの依頼の荷物を持っていません。依頼は未完了です。")

	render_opening_guidance(panel,c)
	if artwork.is_empty():ui.label_(parent,"拠点画像は準備中です。施設は利用できます。")
