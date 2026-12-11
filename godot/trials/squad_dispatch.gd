extends Control

const T = preload("res://ui_tokens.gd")
const Shell = preload("res://mock_shell.gd")
const BattleScene = preload("res://main.tscn")
const BattleEngine = preload("res://trials/squad_battle_engine.gd")
const TOWNS = {"astaris":"アスタリス","east":"イース","west":"ウエス"}
const STATUS = {"dispatch":"出発待ち","road":"経路選択待ち","crisis":"負傷者への対応待ち","deployment":"配置待ち","battle":"戦闘中","camp":"野営中","delivery":"精算待ち"}
const CTA = {"dispatch":"出発を指示","road":"経路を選ぶ","crisis":"対応を選ぶ","deployment":"配置へ","battle":"戦闘へ","camp":"野営の指示","delivery":"納品・精算へ"}

var pipe = preload("res://pipe_transport.gd").new()
var current: Dictionary = {}
var token := ""
var busy := false
var selected := 0
var selecting_party := false
var board_game
var gameplay_mode := ""
var shell := Control.new()
var top_clock: Label
var world_clock := preload("res://world_clock.gd").new()
var overview := VBoxContainer.new()
var detail := VBoxContainer.new()
var party_list := VBoxContainer.new()
var roster_buttons: Array[Button] = []
var banner: Label
var resume: Button
var title: Label
var detail_crest := TextureRect.new()
const TEAM_CRESTS = [
	preload("res://assets/ui_icons/icons64/sheet_shield.png"),
	preload("res://assets/ui_icons/icons64/sheet_spear.png")
]
const TEAM_COLORS = [Color("#70b7e8"), Color("#ecab61")]

func mark_team(control: Button, number: int):
	control.icon = TEAM_CRESTS[number - 1]
	control.add_theme_constant_override("icon_max_width", 28)
	for state in ["icon_normal_color","icon_hover_color","icon_pressed_color","icon_focus_color","icon_disabled_color","icon_hover_pressed_color"]:
		control.add_theme_color_override(state, TEAM_COLORS[number - 1])

var description: Label
var choice_text: Label
var back: Button
var party: Button
var funds: Label
var town_entry: Button
var notice: Label
var heading_font: FontVariation
var pack_row: HBoxContainer
var pack_buttons: Array[Button] = []
var handoff_row: HBoxContainer
var handoff_from: OptionButton
var handoff_to: OptionButton
var handoff_send: Button
var active_squad := 1
var active_buttons: Array[Button] = []
var squads: Array[Dictionary] = []
var orders: Array[Dictionary] = []
var choices: Array[Button] = []
var options: Array = []

func region(parent: Control, box: Rect2, color: Color, margin: int) -> PanelContainer:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	panel.anchor_left=box.position.x
	panel.anchor_top=box.position.y
	panel.anchor_right=box.end.x
	panel.anchor_bottom=box.end.y
	panel.add_theme_stylebox_override("panel",T.surface_box(color,false,T.RADIUS_SM,margin))
	return panel

func label(parent: Control, value := "", points := 0) -> Label:
	var item := Label.new()
	item.text=value
	item.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	if points: item.add_theme_font_size_override("font_size",points)
	if points>=T.FONT_HEADING:item.add_theme_font_override("font",heading_font)
	parent.add_child(item)
	return item

func button(parent: Control, text_: String, fn: Callable, id: String, primary := false) -> Button:
	var item := Button.new()
	item.name=id
	item.text=text_
	item.custom_minimum_size.y=T.BUTTON_MD
	if primary: item.theme_type_variation=&"ActionButton"
	parent.add_child(item)
	item.pressed.connect(fn)
	return item

func hbox(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",T.SPACE_MD)
	parent.add_child(row)
	return row

func _ready():
	var sheet := Theme.new()
	heading_font=T.apply_typefaces(sheet)
	sheet.default_font_size=T.FONT_BODY if size.x>=1600 else T.FONT_SM
	sheet.set_color("font_color","Label",T.INK)
	Shell.apply_button_theme(sheet)
	theme=sheet
	add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var art := TextureRect.new()
	shell.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.texture=preload("res://assets/towns/bg_town_astaris.png")
	art.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var surface := Color(T.SURFACE,0.96)
	var head := hbox(region(shell,Rect2(0,0,1,0.1),surface,T.SPACE_LG))
	top_clock=label(head,"",T.FONT_HEADING)
	head.add_child(world_clock)
	label(head,"アスタリス",T.FONT_HEADING)
	var center := label(head,"ギルド本部",T.FONT_HEADING)
	center.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	center.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	funds=label(head)
	var frame := region(shell,Rect2(0.1,0.2,0.8,0.6),surface,T.SPACE_LG)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)
	var page := VBoxContainer.new()
	page.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(page)
	page.add_child(overview)
	page.add_child(detail)
	page.add_child(party_list)
	overview.add_theme_constant_override("separation",T.SPACE_SM)
	detail.add_theme_constant_override("separation",T.SPACE_MD)
	label(overview,"派遣部隊",T.FONT_DISPLAY)
	var active_row := hbox(overview)
	label(active_row,"操作中の隊",T.FONT_SM)
	for number in [1,2]:
		var ab := button(active_row,"",select_active_squad.bind(number),"ActiveSquad%d"%number)
		mark_team(ab, number)
		active_buttons.append(ab)
	var table := GridContainer.new()
	table.columns=5
	table.add_theme_constant_override("h_separation",T.SPACE_MD)
	table.add_theme_constant_override("v_separation",T.SPACE_XS)
	overview.add_child(table)
	for column in ["部隊・依頼","現在地","目的地","到着見込み・締切","状態"]:
		var heading := label(table,column,T.FONT_SM)
		heading.add_theme_color_override("font_color",T.MUTED_INK)
		heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	for number in [1,2]:
		var open := button(table,"",inspect_team.bind(number),"Team%d"%number)
		var loc := label(table)
		var dest := label(table)
		var eta := label(table)
		var status := label(table)
		mark_team(open, number)
		squads.append({"open":open,"loc":loc,"dest":dest,"eta":eta,"status":status})
	overview.add_child(HSeparator.new())
	var header := hbox(overview)
	banner=label(header,"",T.FONT_HEADING)
	banner.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	resume=button(header,"時計を再開",advance_clock,"Resume",true)
	for number in [1,2]:
		var row := hbox(overview)
		var reason := label(row)
		reason.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var action := button(row,"",inspect_team.bind(number),"Order%d"%number,true)
		mark_team(action, number)
		orders.append({"row":row,"reason":reason,"action":action})
	pack_row=hbox(overview)
	label(pack_row,"出発前の薬配分",T.FONT_SM)
	for count in range(3):
		pack_buttons.append(button(pack_row,"第1隊 %d ／ 第2隊 %d"%[count,2-count],change_pack.bind(count),"Pack%d"%count))
	handoff_row=hbox(overview)
	label(handoff_row,"同町1個移送（操作中と別）",T.FONT_SM)
	label(handoff_row,"送り手",T.FONT_SM)
	handoff_from=OptionButton.new();handoff_from.name="HandoffFrom";handoff_row.add_child(handoff_from)
	handoff_from.item_selected.connect(func(_idx):sync_handoff_targets())
	label(handoff_row,"→ 受け手",T.FONT_SM)
	handoff_to=OptionButton.new();handoff_to.name="HandoffTo";handoff_row.add_child(handoff_to)
	handoff_send=button(handoff_row,"ポーション1個を移送",send_handoff,"HandoffSend")
	var detail_head := hbox(detail)
	detail_crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	detail_crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	detail_crest.custom_minimum_size = Vector2(28,28)
	detail_crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_head.add_child(detail_crest)
	title=label(detail_head,"",T.FONT_HEADING)
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	back=button(detail_head,"本部に戻る",show_hq,"Back")
	description=label(detail)
	description.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	choice_text=label(detail,"",T.FONT_HEADING)
	for index in range(3):
		var item := button(detail,"",choose.bind(index),"Choice%d"%index,true)
		item.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		choices.append(item)
	var roster_head := hbox(party_list)
	var roster_title := label(roster_head,"パーティ情報",T.FONT_HEADING)
	roster_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	button(roster_head,"本部に戻る",show_hq,"RosterBack")
	for id in [1,2]:
		var member_button := button(party_list,"",open_game.bind(id,"roster"),"Roster%d"%id)
		mark_team(member_button,id)
		roster_buttons.append(member_button)
	var foot := hbox(region(shell,Rect2(0,0.9,1,0.1),surface,T.SPACE_LG))
	party=button(foot,"パーティ情報",show_party,"DispatchParty")
	town_entry=button(foot,"アスタリスの街へ",open_active_town,"DispatchTown")
	town_entry.hide()
	notice=label(foot)
	notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	notice.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	detail.hide()
	party_list.hide()
	var args := OS.get_cmdline_user_args()
	if args.size()!=2:
		notice.text="条件セーブと試遊専用フォルダを指定してください。"
		return
	var err=preload("res://runtime_paths.gd").apply(ProjectSettings.globalize_path("res://..").simplify_path())
	if not err.is_empty():
		notice.text=err
		return
	var exe := OS.get_environment("NATIVE5525_NODE")
	var script := ProjectSettings.globalize_path("res://../native/trials/two-squads.cjs").simplify_path()
	if not pipe.start(exe if not exe.is_empty() else "node",PackedStringArray([script,args[0],args[1]])):
		notice.text="ゲーム処理を起動できませんでした。"
		return
	await exchange({"op":"status"})

func exchange(request: Dictionary) -> Dictionary:
	if busy: return {"ok":false,"error":"処理中です"}
	busy=true
	request.token=token
	var reply: Dictionary=await pipe.exchange(request,self,15000)
	if reply.get("ok",false):
		current=reply.view
		token=reply.token
		notice.text=""
	else:
		notice.text=str(reply.get("error",reply.get("transport_error","読込失敗")))
		if not reply.has("transport_error"):
			var latest: Dictionary=await pipe.exchange({"op":"status"},self,15000)
			if latest.get("ok",false):
				current=latest.view
				token=latest.token
	busy=false
	if shell.visible and not current.is_empty(): render_hq()
	return reply

func town(value) -> String:
	return str(TOWNS.get(str(value),str(value))) if value!=null else "—"

func status_text(s: Dictionary) -> String:
	if s.result is Dictionary:
		return {"success":"納品済み","late":"遅配・納品済み","failed":"依頼失敗"}.get(str(s.result.outcome),"終了")
	return STATUS.get(str(s.status),"出発前" if s.acceptedAt==null else "移動中")

func eta_text(s: Dictionary) -> String:
	var text_ := "—"
	if s.arrivedAt!=null: text_="到着済み　%s"%world_clock.hour_text(int(s.arrivedAt))
	elif s.estimated!=null:
		text_="%s頃（あと%d時間）"%[world_clock.hour_text(int(s.estimated)),maxi(0,int(s.estimated)-int(current.worldTime))]
	if s.deadline!=null: text_+="\n締切　%s"%world_clock.hour_text(int(s.deadline))
	elif s.get("limit")!=null: text_+="\n締切　受注から%d時間"%int(s.limit)
	return text_

func short_quest_label(i: int, s: Dictionary) -> String:
	if str(s.get("quest",""))=="astaris-east-0-0": return "包帯便"
	if str(s.get("quest",""))=="astaris-west-0-1": return "部品箱便"
	return str(s.get("name","包帯便" if i==0 else "部品箱便"))

func render_hq():
	top_clock.text="経過時間：%d時間"%int(current.worldTime)
	world_clock.set_world_time(int(current.worldTime),true)
	funds.text="%d G　%d RP"%[int(current.gold),int(current.rp)]
	var waiting: int=current.pending.size()
	banner.text="時計停止中　指示待ち %d件"%waiting if waiting else ("指示待ち 0件" if current.canAdvance else "両隊の旅が終了しました")
	resume.disabled=not current.canAdvance
	resume.text="時計を再開"
	for i in range(2):
		var s: Dictionary=current.squads[i]
		var is_active := active_squad==i+1
		var where_txt := town(s.destination)+"街道" if s.travelling else town(s.location)
		var st_txt := status_text(s)
		var q_label := short_quest_label(i,s)
		if i<active_buttons.size():
			active_buttons[i].text=("%s第%d隊 %s｜%s｜%s"%["【操作中】" if is_active else "",i+1,q_label,where_txt,st_txt])
			active_buttons[i].theme_type_variation=&"SelectedButton" if is_active else &"Button"
		var row := squads[i]
		row.open.text="%s第%d隊　%s"%["【操作中】" if is_active else "",i+1,q_label]
		row.open.theme_type_variation=&"SelectedButton" if is_active else &"Button"
		row.loc.text=where_txt
		row.dest.text=town(s.destination)
		row.eta.text=eta_text(s)
		row.status.text=st_txt
		var order := orders[i]
		order.row.visible=s.status in STATUS
		if order.row.visible:
			var reason_base: String={"delivery":town(s.destination)+"に到着","crisis":"街道で護衛が負傷"}.get(str(s.status),st_txt)
			if is_active:
				order.reason.text="第%d隊　%s"%[i+1,reason_base]
			else:
				order.reason.text="【別隊割込】第%d隊　%s（操作中：第%d隊）"%[i+1,reason_base,active_squad]
			order.action.text="第%d隊　%s"%[i+1,CTA[s.status]]
	pack_row.visible=current.canPack
	if current.canPack:
		for i in range(3):
			pack_buttons[i].theme_type_variation=&"SelectedButton" if int(current.squads[0].potions)==i else &"Button"
	var both_finished: bool=current.squads[0].result is Dictionary and current.squads[1].result is Dictionary
	handoff_row.visible=not both_finished and bool(current.get("canHandoff",false))
	town_entry.visible=current.canPack and current.pending.is_empty() and not selected and not selecting_party
	if handoff_row.visible:
		refresh_handoff_options()
	overview.visible=not selecting_party and selected==0
	detail.visible=not selecting_party and selected!=0
	party_list.visible=selecting_party
	for i in range(2):
		var team: Dictionary=current.squads[i]
		var names: Array[String]=[]
		for member in team.members:names.append(str(member.name))
		var where: String=town(team.destination)+"街道" if team.travelling else town(team.location)
		roster_buttons[i].text="%s第%d隊　%s　／　%s（%s）"%["【操作中】" if active_squad==i+1 else "",i+1,"・".join(names),where,status_text(team)]
	if selected: render_detail()

func render_detail():
	var s: Dictionary=current.squads[selected-1]
	detail_crest.texture = TEAM_CRESTS[selected - 1]
	detail_crest.self_modulate = TEAM_COLORS[selected - 1]
	title.text=("第%d隊　%s"%[selected,s.name]) if selected==active_squad else ("別隊の対応：第%d隊　%s（操作中：第%d隊）"%[selected,s.name,active_squad])
	var people: Array[String]=[]
	var carrier := ""
	for member in s.members:
		people.append(str(member.name))
		if member.id==s.carrier:carrier=str(member.name)
	var lines: Array[String]=["%s → %s　　%s"%[town(s.location),town(s.destination),status_text(s)],"・".join(people)+"　／　ポーション %d個"%int(s.potions)]
	if s.cargo is Dictionary:lines.append("%s Wt%d（%s）"%[s.cargo.name,int(s.cargo.weight),carrier])
	if s.acceptedAt!=null:lines.append("人員・装備は%sに滞在中" % town(s.location) if s.result is Dictionary else "人員・装備は第%d隊が携行中"%selected)
	if s.result is Dictionary:
		if s.result.outcome=="failed":lines.append(str(s.result.get("reason","依頼失敗")))
		else:lines.append("納品 %dG　各人 %d EXP　%d RP"%[int(s.result.gold),int(s.result.xp),int(s.result.rp)])
	elif s.status in ["road","dispatch","crisis"]:
		lines.append("1区間の移動　近道 %d時間 ／ 安全な道 %d時間"%[int(s.costs.short),int(s.costs.safe)])
	lines.append(eta_text(s).replace("\n","　／　"))
	description.text="\n".join(lines)
	choice_text.text=STATUS.get(str(s.status),"")
	options=s.options
	for i in range(choices.size()):
		choices[i].visible=i<options.size()
		if choices[i].visible:choices[i].text=str(options[i].label)

func select_active_squad(id: int):
	if busy or current.is_empty(): return
	active_squad=id
	render_hq()

func inspect_team(id: int):
	if busy or current.is_empty(): return
	var s: Dictionary=current.squads[id-1]
	if s.status in ["deployment","battle"]:
		open_game(id,"board")
		return
	selected=id
	render_hq()
	back.grab_focus()

func show_hq():
	selected=0
	selecting_party=false
	render_hq()
	active_buttons[active_squad-1].grab_focus()

func advance_clock():
	if not busy and current.canAdvance:await exchange({"op":"advance"})

func change_pack(count: int):
	if not busy and current.canPack:await exchange({"op":"pack","east":count})
func refresh_handoff_options():
	var prev_from=handoff_from.get_item_metadata(handoff_from.selected) if handoff_from.selected>=0 else null
	handoff_from.clear()
	for i in range(2):
		var s: Dictionary=current.squads[i]
		for m in s.members:
			var pot:=int(m.inventory.get("potion",0))
			handoff_from.add_item("第%d隊 %s (%d)"%[i+1,str(m.name),pot])
			handoff_from.set_item_metadata(handoff_from.item_count-1,{"squad":i+1,"member":str(m.id),"pot":pot})
			if prev_from is Dictionary and prev_from.get("squad")==i+1 and prev_from.get("member")==str(m.id):
				handoff_from.select(handoff_from.item_count-1)
	if handoff_from.selected<0 and handoff_from.item_count>0:
		for idx in range(handoff_from.item_count):
			if int(handoff_from.get_item_metadata(idx).pot)>0:
				handoff_from.select(idx);break
		if handoff_from.selected<0:handoff_from.select(0)
	sync_handoff_targets()
func sync_handoff_targets():
	if handoff_from.selected<0:handoff_to.clear();handoff_send.disabled=true;return
	var from_meta: Dictionary=handoff_from.get_item_metadata(handoff_from.selected)
	var prev_to=handoff_to.get_item_metadata(handoff_to.selected) if handoff_to.selected>=0 else null
	handoff_to.clear()
	var other_idx:=1 if int(from_meta.squad)==1 else 0
	var other_s: Dictionary=current.squads[other_idx]
	for m in other_s.members:
		var pot:=int(m.inventory.get("potion",0))
		handoff_to.add_item("第%d隊 %s (%d)"%[other_idx+1,str(m.name),pot])
		handoff_to.set_item_metadata(handoff_to.item_count-1,{"squad":other_idx+1,"member":str(m.id)})
		if prev_to is Dictionary and prev_to.get("squad")==other_idx+1 and prev_to.get("member")==str(m.id):
			handoff_to.select(handoff_to.item_count-1)
	if handoff_to.selected<0 and handoff_to.item_count>0:handoff_to.select(0)
	handoff_send.disabled=int(from_meta.pot)<1 or handoff_to.selected<0
func send_handoff():
	if busy or not handoff_row.visible or not current.get("canHandoff",false) or handoff_from.selected<0 or handoff_to.selected<0:return
	var f: Dictionary=handoff_from.get_item_metadata(handoff_from.selected)
	var t: Dictionary=handoff_to.get_item_metadata(handoff_to.selected)
	var fs: Dictionary=current.squads[int(f.squad)-1]
	var ts: Dictionary=current.squads[int(t.squad)-1]
	await exchange({"op":"handoff","fromSquad":int(f.squad),"fromRevision":int(fs.revision),"fromMember":str(f.member),"toSquad":int(t.squad),"toRevision":int(ts.revision),"toMember":str(t.member),"item":"potion"})

func choose(index: int):
	if busy or not selected or index>=options.size():return
	var id:=selected
	var opt: Dictionary=options[index]
	var s: Dictionary=current.squads[id-1]
	var reply=await exchange({"op":"perform","id":id,"revision":s.revision,"action":opt.action,"args":opt.args})
	if reply.get("ok",false):show_hq()

func show_party():
	if busy or current.is_empty():return
	if selected:
		open_game(selected,"roster")
	else:
		selecting_party=true
		render_hq()

func open_active_town():
	if not busy and not current.is_empty() and town_entry.visible:
		open_game(active_squad,"town")

func open_game(id: int,mode: String):
	if busy or is_instance_valid(board_game):return
	selected=0
	gameplay_mode=mode
	shell.hide()
	var engine=BattleEngine.new()
	engine.headquarters=self
	engine.squad=id
	engine.mode=mode
	if mode=="town":engine.menu_label="派遣本部"
	engine.leave_requested.connect(close_board)
	board_game=BattleScene.instantiate()
	board_game.embedded_engine=engine
	if mode=="roster":board_game.page="character"
	if mode=="town":board_game.dispatch_requested=close_board
	add_child(board_game)

func board_request(id: int,command: Dictionary,mode: String) -> Dictionary:
	var r: Dictionary=await exchange({"op":mode,"id":id,"revision":current.squads[id-1].revision,"command":command})
	return r.board if r.get("ok",false) else r

func close_board():
	var game=board_game
	while is_instance_valid(game) and game==board_game and (busy or game.engine.busy or game.locked or game.presenting or game.loading_screen.active):
		await get_tree().process_frame
	if not is_instance_valid(game) or game!=board_game:return
	board_game.closing=true
	remove_child(board_game)
	board_game.queue_free()
	board_game=null
	gameplay_mode=""
	shell.show()
	show_hq()
	get_tree().auto_accept_quit=true

func _exit_tree():
	pipe.close()
