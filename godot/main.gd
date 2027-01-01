extends Control
var engine
var embedded_engine: Node
var dispatch_requested := Callable()
var debug_view
var portraits=preload("res://portraits.gd").new()
var icons=preload("res://ui_icons.gd").new()
var audio
var loading_screen
var results_view
var deployment_party_strip
var data: Dictionary={}:
	set(value):
		# Only edit display projections. Never touch save envelopes, ids or tokens.
		var c=value.get("campaign")
		if c is Dictionary:
			for quest in c.get("board",[]):clean_display_names(quest)
			for key in ["activeQuest","result"]:clean_display_names(c.get(key))
			for item in c.get("itemDefinitions",[]):clean_display_names(item)
			for inventory in c.get("inventoryByCharacter",{}).values():
				for entry in inventory.get("entries",[]):clean_display_names(entry)
			for member in c.get("roster",[]):
				if not member.get("registered",false) and not member.get("isPlayer",false):clean_display_names(member)
			clean_battle_names(c.get("battle"))
		clean_battle_names(value.get("state"))
		data=value

static func clean_display_names(record):
	if record is Dictionary:
		for key in ["name","client","quest","sceneLabel"]:
			if record.get(key) is String:record[key]=record[key].replace("（仮）","")

static func clean_battle_names(battle):
	if battle is Dictionary:
		for unit in battle.get("units",[]):
			if unit.get("side")=="enemy":clean_display_names(unit)

var campaign_identity=preload("res://campaign_identity.gd").new()
var first_journey=preload("res://first_journey_flow.gd").new(self)
var preview: Dictionary={}
var pending=null
var chosen: Array=[]
var command := "action_attack"
var page := "hub"
var selected := ""
var shop_uid := ""
var shop_slot := "rightHand"
var formation := "convoy"
var destination := ""
var pages
var mock_shell
var campaign_theme: Theme
var battle_theme: Theme
var themes_ready := false
var parked_board
var parked_epoch := -1
var gear_preview: Dictionary={}
var notice := ""
var save_notice
var ui_labels
var locked := false
var presenting := false
var closing := false
var quit_requested := false
var slot_enabled := false
var slot_revision := ""
var slot_failed := false
var saving_slot := false
var checks_fast := false
var backdrop_layer: Control
var base: VBoxContainer
var top: PanelContainer
var top_bar: HBoxContainer
var battle_elapsed: Label
var header: Label
var content: VBoxContainer
var battle_row: Control
var board
var side: VBoxContainer
var battle_header: Control
var battle_actions: Control
var footer_panel: PanelContainer
var footer_party_button: Button
var footer: Label
var widgets: Array[Button]=[]
var view_kind := ""
var generation := 0
var stop_dialog: AcceptDialog
var low_hp_font: FontVariation
var heading_font: FontVariation
var memory
var preferences=preload("res://ui_preferences.gd").new()
var hud
var dialog
var status_override := ""
var modal_escape_frame := -1
var ui_size_mode := "standard"
var game_menu
var menu: PanelContainer
var menu_overlay: Control
var preview_pending := false
var preview_ready := false
var rendering := false
var layout_queued := false
var focus_hint := ""
var swallow_mouse_release := false
var skip_capture_once := false
var tracked_windows: Array[Window]=[]
const Tokens=preload("res://ui_tokens.gd")
const UiMotion=preload("res://ui_motion.gd")
const HelpBadge=preload("res://help_badge.gd")
var character_creator
var dispatch_desk=preload("res://dispatch_desk.gd").new(self)
var tutorial_guide
const ScreenGrid=preload("res://screen_grid.gd")
const BG=Tokens.BACKDROP_DARK
func _track_window(node: Node):
	if node is Window and is_ancestor_of(node) and not tracked_windows.has(node):
		tracked_windows.append(node)
func _untrack_window(node: Node):
	if node is Window:
		tracked_windows.erase(node)
func _exit_tree():
	preload("res://ganza.gd").finish_preparation()
	var tree=get_tree()
	if tree!=null:
		if tree.node_added.is_connected(_track_window):tree.node_added.disconnect(_track_window)
		if tree.node_removed.is_connected(_untrack_window):tree.node_removed.disconnect(_untrack_window)
func _ready():
	get_tree().node_added.connect(_track_window)
	get_tree().node_removed.connect(_untrack_window)
	loading_screen=preload("res://loading_screen.gd").new();loading_screen.name="LoadingScreen";add_child(loading_screen)
	results_view=preload("res://delivery_results.gd").new(self);add_child(results_view)
	pages=preload("res://campaign_panels.gd").new(self)
	pages.quest_board=preload("res://delivery_board.gd").new(pages)
	mock_shell=preload("res://mock_shell.gd").new(self)
	memory=preload("res://ui_memory.gd").new(self)
	hud=preload("res://battle_hud.gd").new(self)
	dialog=preload("res://ui_dialog.gd").new(self)
	character_creator=preload("res://character_creator.gd").new(self);add_child(character_creator)
	tutorial_guide=preload("res://tutorial_guide.gd").new(self);add_child(tutorial_guide)
	get_tree().auto_accept_quit=false
	get_tree().root.gui_embed_subwindows=true
	var theme_=Theme.new();theme_.default_font_size=Tokens.FONT_BODY
	heading_font=Tokens.apply_typefaces(theme_)
	theme_.set_color("font_color","Label",Tokens.INK)
	theme_.set_color("font_color","TooltipLabel",Tokens.INK)
	theme_.set_font_size("font_size","TooltipLabel",Tokens.FONT_SM)
	theme_.set_stylebox("panel","TooltipPanel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_MD))
	var focus=Tokens.box(Color.TRANSPARENT,Tokens.FOCUS,Tokens.RADIUS_SM,Tokens.SPACE_SM,Tokens.BORDER_WIDTH_EMPHASIS)
	theme_.set_stylebox("focus","ItemList",focus)
	mock_shell.apply_button_theme(theme_)
	theme=theme_
	campaign_theme=theme_
	battle_theme=theme_.duplicate(false)
	low_hp_font=FontVariation.new();low_hp_font.base_font=heading_font.base_font;low_hp_font.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):700}
	backdrop_layer=Control.new();backdrop_layer.name="SceneBackdrop";backdrop_layer.mouse_filter=Control.MOUSE_FILTER_IGNORE;backdrop_layer.clip_contents=true;add_child(backdrop_layer);backdrop_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base=VBoxContainer.new();base.hide();add_child(base);base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.add_theme_constant_override("separation",Tokens.SPACE_SM)
	base.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var header_parts=mock_shell.build_header_panel(base,"BattleHeader","BattleHeaderContent","BattleElapsedTime","")
	top=header_parts.panel
	top_bar=header_parts.bar
	battle_elapsed=header_parts.elapsed
	header=header_parts.title
	# Reserve the first three grid columns for time and the full actor name.
	var identity := VBoxContainer.new()
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	identity.add_theme_constant_override("separation", 0)
	top.add_child(identity)
	top_bar.reparent(identity, false)
	header.reparent(identity, false)
	header.clip_text = false
	header.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING

	var menu_region=Control.new();menu_region.name="BattleMenuRegion";menu_region.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(menu_region)
	menu_region.hide();menu_region.anchor_left=0.9;menu_region.anchor_right=1.0
	var menu_button=mock_shell.add_header_menu_button(menu_region,"CommonMenuButton")
	menu_button.z_index=61
	menu_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT);menu_button.offset_left=-Tokens.BUTTON_W_SM-12;menu_button.offset_top=-64;menu_button.offset_right=-12;menu_button.offset_bottom=-8
	audio=preload("res://audio.gd").new();add_child(audio)
	save_notice=preload("res://save_notice.gd").new();save_notice.name="SaveNotice";add_child(save_notice)
	debug_view=preload("res://debug_window.gd").new();debug_view.configure(self);add_child(debug_view)
	ui_labels=preload("res://ui_label_inspector.gd").new()
	add_child(ui_labels)
	ui_labels.setup(self)
	game_menu=preload("res://game_menu.gd").new(self)
	game_menu.build(menu_button)
	content=VBoxContainer.new();content.mouse_filter=Control.MOUSE_FILTER_IGNORE;content.size_flags_vertical=Control.SIZE_EXPAND_FILL;base.add_child(content)
	footer_panel=PanelContainer.new();footer_panel.name="StatusFooter";footer_panel.mouse_filter=Control.MOUSE_FILTER_STOP
	footer_panel.custom_minimum_size.y=mock_shell.grid_cell().y
	footer_panel.add_theme_stylebox_override("panel",mock_shell.surface_style())
	base.add_child(footer_panel)
	var footer_row=row(footer_panel);footer_row.name="FooterContent";footer_row.size_flags_horizontal=Control.SIZE_EXPAND_FILL;footer_row.size_flags_vertical=Control.SIZE_SHRINK_CENTER;footer_row.add_theme_constant_override("separation",Tokens.SPACE_MD)
	footer_party_button=button(footer_row,"パーティ情報",mock_shell.toggle_character,false,"md")
	footer_party_button.name="FooterPartyButton"
	footer_party_button.set_meta("base_variation",&"ActionButton")
	footer_party_button.theme_type_variation=&"ActionButton"
	memory.key(footer_party_button,"footer_party")
	footer=Label.new();footer.name="StatusFooterText";footer.size_flags_horizontal=Control.SIZE_EXPAND_FILL;footer.size_flags_vertical=Control.SIZE_SHRINK_CENTER;footer.custom_minimum_size.y=24;footer.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;footer.clip_text=true;footer.max_lines_visible=1;footer.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;footer_row.add_child(footer)
	footer.focus_mode=Control.FOCUS_ALL;footer.mouse_filter=Control.MOUSE_FILTER_STOP;footer.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND;memory.key(footer,"status_footer")
	footer.gui_input.connect(func(event):
		if (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT) or (event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER,KEY_SPACE]):
			show_status_details();footer.accept_event())
	engine=embedded_engine if embedded_engine!=null else preload("res://engine_bridge.gd").new();add_child(engine)
	engine.engine_stopped.connect(show_engine_stop,CONNECT_DEFERRED)
	if debug_view.is_enabled():engine.diagnostic_completed.connect(debug_view.request_finished)
	resized.connect(queue_layout)
	if not engine.start_engine():notice=engine.last_error;render();return
	if embedded_engine!=null:
		data=await engine.request({"op":"view"})
		if not data.get("ok",false):notice=str(data.get("error","戦闘を読み込めません。"))
		render()
		return
	if OS.get_environment("NATIVE5525_ACCURACY_TRIAL")=="1":
		await update({"op":"reset","scenario":"accuracy-trial"})
		return
	if OS.get_environment("NATIVE5525_POISON_FIELD")=="1":
		await update({"op":"reset","scenario":"poison-field"})
		return
	if OS.get_environment("NATIVE5525_HARD_THREAT_TRIAL")=="1":
		await update({"op":"reset","scenario":"hard-threat"})
		return
	var open_creator := true
	if _is_script_run():
		await update({"op":"campaign_start"})
	else:
		if not await first_journey.request("first_status"):
			stop_autosave(notice)
			return
		var slot: Dictionary = await engine.request({"op":"godot_io","action":"slot_read"})
		if not slot.get("ok",false):
			stop_autosave(str(slot.get("error","読込失敗")))
			return
		slot_revision = slot.data.sha256
		slot_enabled = true
		if slot.data.save is Dictionary and first_journey.status.get("phase") != "pending":
			open_creator = slot.data.save.state.has("playerProfile")
			if not await load_envelope(slot.data.save, "autosave.json"):
				stop_autosave(notice)
				return
		else:
			await update({"op":"campaign_start"})
	if DisplayServer.get_name()!="headless" and not closing:
		loading_screen.prefetch_battle_art()
	if open_creator:_maybe_open_character_creator()
func _is_script_run() -> bool:
	if DisplayServer.get_name()=="headless":return true
	for arg in OS.get_cmdline_args():
		if arg=="--script" or arg=="-s":return true
	return false
func _maybe_open_character_creator():
	if closing or checks_fast or _is_script_run() or first_journey.status.get("phase")=="pending":return
	if not bool(campaign().get("playerProfile",{}).get("created",false)) and character_creator!=null:
		character_creator.open()
func campaign() -> Dictionary: return data.get("campaign") if data.get("campaign") is Dictionary else {}
func state() -> Dictionary: return data.get("state") if data.get("state") is Dictionary else {}
func roster() -> Array: return campaign().get("roster",[])
func reserves_visible() -> bool:return campaign().get("phase")=="town" and campaign().get("location")=="astaris"
func active_member(uid: String) -> bool:return campaign().get("selected",[]).has(uid)
func visible_roster() -> Array:
	# Preserve the full roster for saves and portrait validation; filter presentation only.
	return roster() if reserves_visible() else roster().filter(func(u):return active_member(str(u.id)))
func can_inspect_member(uid: String) -> bool:return visible_roster().any(func(u):return u.id==uid)
func label_(parent: Node,text: String,large:=false) -> Label:
	var l=Label.new();l.text=text;l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	if parent is HBoxContainer:l.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	if large:
		l.add_theme_font_size_override("font_size",Tokens.FONT_DISPLAY if size.x>=1800 else Tokens.FONT_HEADING)
		l.add_theme_font_override("font",heading_font)
	parent.add_child(l);return l
func emphasize_low_hp(label: Label,unit: Dictionary):
	if unit.get("max",0)>0 and unit.get("hp",0)*4<unit.max:
		label.add_theme_color_override("font_color",Tokens.DANGER)
		label.add_theme_font_override("font",low_hp_font)
func row(parent: Node) -> HBoxContainer:
	var r=HBoxContainer.new();r.add_theme_constant_override("separation",Tokens.SPACE_SM);parent.add_child(r);return r
func button(parent: Node,text: String,fn: Callable,disabled:=false,preset: String="") -> Button:
	var b=Button.new();b.text=text
	if not preset.is_empty():
		Tokens.apply_button_preset(b,preset)
	else:
		var height=Tokens.BUTTON_LG if view_kind=="battle" and size.x>=1800 and size.y>=1000 else Tokens.BUTTON_MD
		Tokens.apply_button_size(b,height)
	b.set_meta("base_disabled",disabled);b.disabled=disabled or locked or presenting or (engine!=null and engine.disconnected)
	parent.add_child(b);widgets.append(b)
	UiMotion.bind_button(b,self)
	b.pressed.connect(func():
		if not closing and (b.get_meta("read_only",false) or (not locked and not presenting and not b.disabled)):
			if hud!=null:hud.clear_inspection()
			status_override="";fn.call())
	return b
func set_status(message: String):
	# Newlines and wrapping must never enlarge the fixed status row.
	footer.custom_minimum_size.y=maxf(footer.custom_minimum_size.y,ceilf(footer.get_theme_font("font").get_height(footer.get_theme_font_size("font_size"))))
	footer.text=message.replace("\r","").replace("\n"," / ")
	footer.tooltip_text=message;footer.set_meta("full_message",message)
	footer.focus_mode=Control.FOCUS_NONE if message.is_empty() else Control.FOCUS_ALL
	footer.mouse_filter=Control.MOUSE_FILTER_IGNORE if message.is_empty() else Control.MOUSE_FILTER_STOP
func show_help():
	dialog.open("操作説明",func(body,actions):
		for section in [
			["町・施設", "左の名簿で人物を選び、装備・インベントリ・能力・スキルのタブを切り替えます。ショップでは名簿で取引する人物を選びます。"],
			["編成・配置", "ギルドでは人物を選ぶかドラッグして編成を変更します。戦闘準備では控えを有効マスへドラッグして追加・交換、配置済みの人物を盤面外へドラッグして除外できます。"],
			["地図・出発", "行先を選んで『出発する』で移動します。地図内のホイールは上で縮小、下で拡大。『全体表示』で元に戻せます。"],
			["戦闘", ("行動を選んで対象マスを指定し、確認して実行します。" if preferences.confirm_battle_action else "カーソルを合わせて予測。クリックで実行。防御は即発動。")+"コマンド未選択で人物のマスをクリックすると右側に情報を固定します。空いているマスや背景を左ドラッグで盤面移動、右ドラッグで角度、ホイールで拡大縮小できます。"],
			["詳細・取消・保存", "アイコンや無効な操作にカーソルを合わせると説明を確認できます。戻る・キャンセル、またはEscで閉じます。未確定の編集は確認に従ってください。保存・読込はメニューから行います。"]]:
			label_(body,section[0],true);label_(body,section[1])
		local_button(actions,"通知の詳細",show_status_details)
		local_button(actions,"閉じる",dialog.close))
func show_status_details():
	var message=str(footer.get_meta("full_message",footer.text))
	var saved_notice=notice;var saved_hint=focus_hint;var epoch=pages.epoch;var generation=engine.connection_generation
	dialog.open("通知の詳細",func(body,actions):
		label_(body,message if not message.is_empty() else "現在の通知はありません。")
		local_button(actions,"閉じる",dialog.close),func():
		if not closing and pages.epoch==epoch and engine.connection_generation==generation and notice==saved_notice:
			focus_hint=saved_hint;status_override=message;set_status(message)
			dialog.origin="status_footer" if footer.is_visible_in_tree() and footer.focus_mode!=Control.FOCUS_NONE else "game_menu",Rect2(),preload("res://window_grid.gd").compact_modal_grid())

# Local interactions can refresh one panel without detaching the surrounding page.
func refresh_panel(draw: Callable):
	memory.capture()
	draw.call()
	widgets=widgets.filter(func(b):return is_instance_valid(b) and b.is_inside_tree())
	memory.restore()

func clear(node: Node):
	for child in node.get_children():node.remove_child(child);child.queue_free()
func portrait(parent: Node,u: Dictionary,face:=false,size_:=72) -> TextureRect:
	var p=TextureRect.new();p.custom_minimum_size=Vector2(size_,size_);p.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	p.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;p.texture=portraits.texture(u,face)
	parent.add_child(p);return p
func member_grid(parent: Node,grid_name: String,min_card_width:=170.0,max_columns:=6) -> GridContainer:
	var grid=GridContainer.new();grid.name=grid_name;grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",Tokens.SPACE_SM);grid.add_theme_constant_override("v_separation",Tokens.SPACE_SM);parent.add_child(grid)
	var fit=func():grid.columns=clampi(int(grid.size.x/min_card_width),1,max_columns)
	grid.resized.connect(fit);fit.call();return grid
func card(parent: Node) -> VBoxContainer:
	var p=PanelContainer.new()
	var ancestor=parent
	var nested=false
	while ancestor!=null and ancestor!=self:
		if ancestor is PanelContainer:nested=true;break
		ancestor=ancestor.get_parent()
	var style=mock_shell.surface_style(mock_shell.PAPER,nested)
	p.add_theme_stylebox_override("panel",style);parent.add_child(p)
	var v=VBoxContainer.new();p.add_child(v);return v
func scroller(parent: Node) -> VBoxContainer:
	var s=ScrollContainer.new();s.size_flags_vertical=Control.SIZE_EXPAND_FILL;s.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;parent.add_child(s)
	var v=VBoxContainer.new();v.size_flags_horizontal=Control.SIZE_EXPAND_FILL;s.add_child(v);return v
func receipt_line(body: Control,caption: String) -> Label:
	var line=row(body)
	label_(line,caption)
	var value=label_(line,"")
	value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	return value

func facility_receipt(title_: String,item: Dictionary,owner: String,fn: Callable,build: Callable,frame_title_only:=false):
	var window=confirm("",fn,func(scroll,d):
		d.title=title_
		var body=VBoxContainer.new()
		body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		body.add_theme_constant_override("separation",Tokens.SPACE_MD)
		var inset=MarginContainer.new()
		inset.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		for side in ["left","right"]:inset.add_theme_constant_override("margin_"+side,Tokens.SPACE_LG)
		inset.add_theme_constant_override("margin_top",0 if frame_title_only else Tokens.SPACE_LG)
		scroll.add_child(inset);inset.add_child(body)
		if not frame_title_only:label_(body,title_,true).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		var icon=icons.equipment(item) if item.get("kind")=="equipment" else str(item.id)
		icons.line(self,body,icon,"%s　（%s）" % [item.name,owner],true)
		body.add_child(HSeparator.new())
		build.call(body,d)
		var ok=d.get_ok_button();var cancel=d.get_cancel_button()
		ok.get_parent().move_child(ok,maxi(ok.get_index(),cancel.get_index())))
	var shade=ColorRect.new()
	shade.color=Color(Tokens.OVERLAY_DARK.r,Tokens.OVERLAY_DARK.g,Tokens.OVERLAY_DARK.b,0.38)
	shade.mouse_filter=Control.MOUSE_FILTER_IGNORE
	shade.z_index=100
	add_child(shade);shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.tree_exiting.connect(shade.queue_free,CONNECT_ONE_SHOT)
	return window

func confirm(text: String,fn: Callable,build: Callable=Callable()):
	pages.shop_view.cancel_pending()
	# Snapshot immediately before modal focus changes: wheels do not trigger a render.
	memory.capture()
	var scroll_state=memory.scrolls.duplicate(true)
	var epoch=pages.epoch;var generation=engine.connection_generation
	var origin=get_viewport().gui_get_focus_owner()
	var origin_key=str(origin.get_meta("ui_key","")) if origin!=null else memory.focus_key
	var d=preload("res://grid_confirmation.gd").new();d.exclusive=true;d.title="確認";d.dialog_text=text;d.ok_button_text="実行する";d.cancel_button_text="キャンセル"
	d.add_theme_stylebox_override("panel",mock_shell.surface_style())
	d.dialog_autowrap=true
	# Keep dialog_text for the confirmation contract; a scrollable copy prevents
	# long paths or explanations from forcing buttons outside a short window.
	d.get_label().hide()
	var confirm_box=preload("res://window_grid.gd").confirm_grid(build.is_valid() or text.length()>120 or text.count("\n")>=2)
	var contents=d.content("",confirm_box)
	if build.is_valid():build.call(contents,d)
	d.get_ok_button().theme_type_variation=&"ActionButton"
	for button_ in [d.get_ok_button(),d.get_cancel_button()]:
		Tokens.apply_button_preset(button_,"md")
	if is_instance_valid(dialog.window) and dialog.window.visible:dialog.window.add_child(d)
	else:add_child(d)
	d.confirmed.connect(func():
		if d.get_meta("submitted",false) or locked or presenting:return
		d.set_meta("submitted",true);d.hide();d.queue_free();fn.call())
	d.canceled.connect(func():
		record_debug_event("confirm","cancel")
		audio.ui("cancel");d.hide();d.queue_free()
		if not closing and pages.epoch==epoch and engine.connection_generation==generation:
			memory.scrolls.merge(scroll_state,true);memory.request_focus(origin_key);memory.restore())
	preferences.place_confirm_frame(d);d.popup();d.get_cancel_button().grab_focus()
	return d
func confirm_retreat():
	var quest=campaign().get("activeQuest")
	var sluice=quest is Dictionary and quest.id=="sluice-bell"
	var message="旅を中止し、受注・出発前の状態へ戻します。"
	if sluice:message="「水門の鐘」は一度限りです。撤退すると再受注不可になります。\n報酬を受け取らず、受注前の拠点へ撤退しますか？"
	var prompt=confirm(message,act.bind("retreat",[]))
	if sluice:
		prompt.ok_button_text="断念して撤退する"
		prompt.cancel_button_text="戻る"
		prompt.get_cancel_button().grab_focus()
	return prompt

func fullscreen():
	get_window().mode=Window.MODE_WINDOWED if get_window().mode==Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
func _unhandled_key_input(event):
	if file_dialog_open():get_viewport().set_input_as_handled();return
	if results_view.active:get_viewport().set_input_as_handled();return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_F11:fullscreen();get_viewport().set_input_as_handled()
		elif event.keycode == KEY_F8:
			pages.facility_art.effects_enabled = not pages.facility_art.effects_enabled
			pages.facility_art.render_background(backdrop_layer, self, view_kind == "battle")
			get_viewport().set_input_as_handled()
		elif event.keycode==KEY_ESCAPE:
			HelpBadge.dismiss()
			if modal_escape_frame==Engine.get_process_frames():get_viewport().set_input_as_handled();return
			if menu.visible:menu.hide()
			elif is_instance_valid(dialog.window):dialog.close()
			elif pages.shop_view.escape():pass
			elif pages.guild_view.escape():pass
			elif pages.close_items():pass
			elif campaign().get("phase")=="deployment" and page=="character":mock_shell.toggle_character()
			elif campaign().get("phase")=="town" and page!="hub" and not locked and not presenting:pages.facility_entry.back()
			elif hud.close_detail():pass
			elif not presenting and not locked and hud.action_menu and not hud.menu_transition and pending==null and not state().is_empty() and not state().get("deploying",false) and state().get("result")==null and data.get("trial")==null and campaign().get("phase")=="battle":
				confirm_retreat()
			elif not presenting:cancel()
			get_viewport().set_input_as_handled()
func _notification(what):
	if what==NOTIFICATION_WM_CLOSE_REQUEST and not closing:close_game()
func close_game():
	if closing or quit_requested:return
	quit_requested=true
	while slot_enabled and (locked or saving_slot or presenting or loading_screen.active or engine.busy):
		await get_tree().process_frame
	if is_instance_valid(board):board.persist_camera()
	closing=true;results_view.reset();loading_screen.finish(loading_screen.sequence);invalidate_preview()
	while engine.busy:await get_tree().process_frame
	if not engine.disconnected and data.get("presentation")!=null:await engine.request({"op":"presentation_finish","id":data.presentation.id})
	await audio.finish_audio()
	if engine.has_method("finish_diagnostics"):await engine.finish_diagnostics()
	engine.close_engine()
	await get_tree().process_frame
	get_tree().quit()
func loading_kind(request: Dictionary) -> String:
	if request.get("op")=="campaign_start" and data.is_empty() and DisplayServer.get_name()!="headless":return "startup"
	if request.get("op")=="campaign":
		if request.get("action") in ["travel","begin","trial"]:return "before"
		if request.get("action") in ["finishBattle","retreat","endTrial"]:return "after"
		if request.get("action")=="acknowledge" and campaign().get("phase")=="result":return "after"
	if request.get("op")=="campaign_load":
		var incoming=request.get("data",{}).get("state",{})
		if incoming is Dictionary and incoming.get("phase") in ["battle","deployment"]:return "before"
		if campaign().get("phase") in ["battle","deployment"] or data.get("trial")!=null:return "after"
	return ""
func update_request(request: Dictionary,click: Dictionary) -> Dictionary:
	if request.get("presentation",false):
		request=request.duplicate()
		request.batchPresentation=true
	if is_instance_valid(debug_view.click_trace) and "click_observer" in engine:
		return await engine.request(request,click)
	return await engine.request(request)

func update(request: Dictionary,frontend: Dictionary={}) -> Dictionary:
	var click: Dictionary=debug_view.click_trace.dispatch if is_instance_valid(debug_view.click_trace) else {}
	if locked or closing or quit_requested or slot_failed or saving_slot or loading_screen.active:
		record_debug_rejection(request);return {"ok":false,"error":"処理中です"}
	if request.get("op")=="act" and data.get("ap") is Dictionary and not request.has("apToken"):
		request=request.duplicate(true);request.apToken=data.ap.token
	pages.shop_view.cancel_pending()
	var incoming={}
	if request.get("op")=="campaign_start" and not (checks_fast or _is_script_run()):
		request=request.merged(first_journey.campaign_options(),true)
	if request.get("op")=="campaign_load":
		incoming=campaign_identity.prepare_load(request.get("data"),str(frontend.get("source_path","")))
		if incoming.ok and first_journey.ended(incoming.identity):incoming={"ok":false,"error":"この旅は初代の死亡により終了しました。"}
		if not incoming.ok:record_debug_rejection(request);notice=incoming.error;render();return {"ok":false,"error":incoming.error}
		request=request.duplicate(true);request.data=incoming.envelope
	locked=true;status_override=""
	var placement=request.get("action") in ["deploy","deployment_assign"] and request.get("args",[]).size()==2 and request.args[1]!=null and is_instance_valid(board)
	if placement:
		selected=str(request.args[0])
		mark_deployment_member()
		board.selected=selected
		board.aim_cell=-1
		var destination=int(request.args[1])
		var previous=hud.unit(selected).get("pos")
		var receipt="%s → %s 配置中" % [member_name(selected),hud.coord(destination)]
		if previous!=null and int(previous)>=0:receipt+="（移動前 %s）" % hud.coord(previous)
		board.mark_deploying(destination,receipt)
	if request.get("op")=="act" and is_instance_valid(hud.left_panel):
		hud.show_submission(request)
	var loading_token=0
	var kind=loading_kind(request)
	if not kind.is_empty():
		menu.hide()
		if is_instance_valid(dialog.window):dialog.close()
		for window in find_children("*","Window",true,false):
			if window!=debug_view.window:window.hide()
		var subdued=request.get("action") in ["retreat","endTrial"] or not str(state().get("result","")).begins_with("勝利")
		loading_token=loading_screen.begin(kind,subdued)
		await loading_screen.painted(loading_token)
		if kind=="startup" and not closing:loading_screen.prepare_battle_materials()
	while engine.busy and not closing:await get_tree().process_frame
	if closing:record_debug_rejection(request);locked=false;loading_screen.finish(loading_token);return {"ok":false,"error":"終了しています"}
	for b in widgets:
		if is_instance_valid(b) and not b.get_meta("read_only",false):b.disabled=true
	debug_view.refresh_state()
	var connection=engine.connection_generation
	var result_before=campaign().duplicate(true);var battle_before=state().duplicate(true);var receipts=[]
	var reply: Dictionary=await update_request(request,click)
	if placement and is_instance_valid(board):board.mark_deploying(-1)
	var first_receipt=results_view.receipt_for(str(request.get("action","")),result_before,battle_before,reply)
	if not first_receipt.is_empty():receipts.append(first_receipt)
	var arrived=false
	if reply.get("ok",false) and reply.get("campaign") is Dictionary:
		if reply.campaign.get("phase")=="arrival":
			var arrival_before=reply.campaign.duplicate(true)
			reply=await update_request({"op":"campaign","action":"arrive","args":[]},click);arrived=reply.get("ok",false)
			var arrival_receipt=results_view.receipt_for("arrive",arrival_before,{},reply)
			if not arrival_receipt.is_empty():receipts.append(arrival_receipt)
		if reply.get("ok",false) and reply.get("campaign") is Dictionary and reply.campaign.get("phase")=="result" and reply.campaign.get("result",{}).get("outcome")=="travel":
			reply=await update_request({"op":"campaign","action":"acknowledge","args":[]},click);arrived=reply.get("ok",false)
	if connection!=engine.connection_generation:
		var owns_loading=loading_token>0 and loading_screen.active and loading_screen.sequence==loading_token
		loading_screen.finish(loading_token)
		if owns_loading:
			locked=false
			if not closing:render()
		return {"ok":false,"obsolete_connection":true,"error":"古い接続の応答です"}
	locked=false
	if request.get("op")=="campaign" and request.get("action") not in ["begin","finishBattle","endTrial","trial","forecast","previewGear","inventoryQuote","purchaseQuote","saleQuote"] and reply.get("presentation")==null:
		var trial_cue: String = audio.campaign_trial_cue(request,result_before,reply)
		audio.ui(trial_cue if not trial_cue.is_empty() else "confirm" if reply.get("ok",false) else "cancel")
	if reply.get("ok",false):
		if reply.has("campaign"):
			if save_notice.visible and not save_notice.dismiss_after_action.is_empty() and request.get("action")==save_notice.dismiss_after_action:
				save_notice.dismiss()
			if request.get("op") in ["campaign_load","campaign_start"]:
				audio.reset_character_events()
				audio.suppress_result_voice_once=request.get("op")=="campaign_load"
			if request.get("op")=="campaign_load":
				portraits.activate(reply.get("nativePortraits",{"version":1,"characters":{}}))
			elif request.get("op")=="campaign_start" and first_journey.status.get("phase")=="hire" and first_journey.status.has("portrait"):
				portraits.assign(first_journey.status.memberId,first_journey.status.portrait)
			elif request.get("action")=="createPlayer" and frontend.has("portrait"):
				portraits.assign(reply.campaign.playerProfile.memberId,frontend.portrait)
			elif request.get("action")=="deleteRegisteredMember":
				portraits.clear_member(request.args[0])
				portraits.metadata.erase("wardrobe")
			elif request.get("action")=="editRegisteredMember" and frontend.has("portrait"):
				if frontend.portrait.is_empty():portraits.clear_member(reply.campaign.registeredMember.id)
				else:portraits.assign(reply.campaign.registeredMember.id,frontend.portrait)
			elif request.get("action")=="registerMember" and frontend.has("portrait"):
				portraits.assign(reply.campaign.registeredMember.id,frontend.portrait)
			elif frontend.has("images"):
				portraits.activate(frontend.images)
			if frontend.has("wardrobe") and request.get("action") in ["registerMember","editRegisteredMember"]:
				var wardrobe: Dictionary=frontend.wardrobe.duplicate()
				wardrobe.id=reply.campaign.registeredMember.id
				portraits.metadata.wardrobe=wardrobe
			if frontend.has("music"):audio.restore(frontend.music)
			if request.get("op")=="campaign_load":
				save_notice.dismiss();results_view.reset();campaign_identity.accept_load(incoming);pages.reset_context();memory.reset();skip_capture_once=true
			elif request.get("op")=="campaign_start":
				save_notice.dismiss();results_view.reset()
				campaign_identity.new_campaign();pages.reset_context()
				memory.reset();skip_capture_once=true
			if arrived or request.get("action")=="arrive" or (request.get("action")=="depart" and reply.campaign.phase=="town" and reply.campaign.location!=result_before.location):
				pages.hub_view.reset();page="hub"
			invalidate_preview();data=reply
			if request.get("op") in ["campaign_load","campaign_start"]:
				dispatch_desk.reset()
				if page=="dispatch":page="hub"
			if request.get("op")=="campaign" and not reply.campaign.get("playerDeath",false):
				var lost=preload("res://journey_advice.gd").new_losses(result_before,reply.campaign)
				if not lost.is_empty():save_notice.display("悲報　"+"・".join(lost)+"が戦死しました")
			for receipt in receipts:results_view.enqueue(receipt)
			if request.get("op")=="campaign_load":
				results_view.restore_quest(campaign())
				var q=campaign().get("activeQuest")
				if q is Dictionary and q.has("mapDestination"):destination=q.mapDestination
		elif reply.get("state") is Dictionary and reply.state.has("hardThreat"):
			invalidate_preview();data=reply
		notice=""
	else:
		notice=str(reply.get("error","操作できません"))
		if reply.get("connection_lost",false):invalidate_preview();pages.reset_context()
	if closing:loading_screen.finish(loading_token);return reply
	if request.get("op")=="campaign" and request.get("action")=="inn":
		pages.inn_view.finish_rest(result_before,reply.get("ok",false))
	render()
	if request.get("action")=="endTrial" and reply.get("ok",false):await pages.restore_trial()
	if loading_token>0:
		await loading_screen.painted(loading_token)
		loading_screen.finish(loading_token)
	if reply.get("ok",false) and reply.get("campaign") is Dictionary:
		mock_shell.clock.set_world_time(int(campaign().get("worldTime",0)),
			request.get("op") in ["campaign_start","campaign_load"] or UiMotion.is_reduced(self))
	results_view.present_pending()
	if request.get("op")=="campaign" and request.get("action")=="completeQuest" and reply.get("ok",false) and campaign().get("phase")=="result":
		audio.quest_completed(campaign())
	if arrived:
		var thanks=str(result_before.get("eastThanks","")) if campaign().location=="east" and not campaign().has("eastThanks") else ""
		var message=thanks if not thanks.is_empty() else town_name(campaign().get("location",""))+"に到着しました"
		save_notice.display(message)
	if data.get("presentation")!=null and not presenting and not engine.disconnected:
		if not await present():return {"ok":false,"error":notice}
	if reply.get("ok",false) and reply.get("campaign") is Dictionary and not presenting:
		var op = request.get("op")
		if slot_enabled and data.get("trial") == null and (op in ["act","select_skill","select_return_skill"] or (op=="campaign" and request.get("action") not in ["forecast","previewGear","inventoryQuote","purchaseQuote","saleQuote","warehouseQuote"]) or frontend.get("replace_slot",false)):
			if not await autosave():return {"ok":false,"error":notice}
		if embedded_engine==null:await first_journey.observe()
	return reply
func current_playback(owner,connection,scene,packet) -> bool:
	return not closing and is_inside_tree() and engine==owner and engine.connection_generation==connection and not engine.disconnected and board==scene and is_instance_valid(scene) and is_same(data.get("presentation"),packet)

func present() -> bool:
	var completed=false
	presenting=true
	hud.invalidate_hover()
	var owner=engine
	var connection=engine.connection_generation
	var scene=board
	var frames: Array=[]
	var first_index=-1
	while data.get("presentation")!=null and not closing:
		var p: Dictionary=data.presentation
		if first_index<0:
			first_index=int(p.index)
			frames=data.get("presentationFrames",[])
			data.erase("presentationFrames")
		render()
		await hud.prepare_action(p)
		if not current_playback(owner,connection,scene,p):break
		var visual_duration=scene.animate(p)
		audio.phase(p)
		var floor_time=.04 if p.phase=="settled" and state().get("result")==null else .11
		await get_tree().create_timer(.001 if checks_fast else maxf(floor_time,visual_duration)).timeout
		if not current_playback(owner,connection,scene,p):break
		scene.skill_effects.contact_results(p)
		if not frames.is_empty():
			var patch=frames.pop_front()
			var following=patch.get("changed",{}).get("presentation")
			if not following is Dictionary or following.get("id")!=p.id or following.get("action_id")!=p.action_id or following.get("index")!=p.index+1:
				notice="演出の順番が一致しません"
				break
			var next_data=data.duplicate()
			for key in patch.removed:next_data.erase(key)
			next_data.merge(patch.changed,true)
			if patch.get("syncBattle",false):
				next_data.campaign=data.campaign.duplicate()
				next_data.campaign.battle=next_data.state
			data=next_data
			continue
		var ack={"op":"presentation_next","id":p.id,"index":first_index,"batchPresentation":true}
		if p.index!=first_index:ack.through=p.index
		var response: Dictionary=await owner.request(ack)
		if not current_playback(owner,connection,scene,p):break
		if not response.get("ok",false):
			notice=response.get("error","演出を進められません")
			break
		first_index=-1
		data=response
		completed=data.get("presentation")==null
	if not completed and is_instance_valid(scene) and board==scene:
		scene.cancel_contacts()
		scene.skill_effects.clear()
	presenting=false
	if not closing:render()
	return completed
func act(action: String,args: Array=[]):
	if locked or presenting or closing or loading_screen.active or results_view.active:return
	if action=="trial":pages.remember_trial(args)
	invalidate_preview()
	var arranging=action in ["deploy","chooseFormation","deployment_reset"] and not data.get("formationStatus",{}).get("formed",false)
	var response=await update({"op":"campaign","action":action,"args":args,"presentation":action=="begin"})
	if arranging and response.get("ok",false) and data.get("formationStatus",{}).get("formed",false):
		save_notice.display("護送陣成立","","deploy")
	return response
func show_engine_stop():
	if closing or is_instance_valid(stop_dialog):return
	for window in find_children("*","Window",true,false):
		if window.visible:window.hide()
	menu.hide()
	var d=preload("res://grid_confirmation.gd").new()
	stop_dialog=d
	stop_dialog.name="EngineStopDialog"
	stop_dialog.title="ゲームを続けられません"
	stop_dialog.dialog_text=engine.last_error if not engine.last_error.is_empty() else notice
	d.get_label().hide();d.get_cancel_button().hide()
	d.content("EngineStopMessage")
	stop_dialog.ok_button_text="ゲームを終了"
	stop_dialog.dialog_hide_on_ok=false
	stop_dialog.exclusive=true
	add_child(stop_dialog)
	stop_dialog.confirmed.connect(close_game)
	stop_dialog.canceled.connect(close_game)
	preferences.place_confirm_frame(stop_dialog)
	stop_dialog.popup()
var reclick_trial := OS.get_environment("NATIVE5525_RECLICK_TRIAL")=="1"
var reclick_stamp := []
var reclick_ready_at := 0
func reclick_key(pos,epoch):
	return [board.get_instance_id(),epoch,pos,command,pending,generation,pages.epoch,engine.connection_generation,state().get("actor"),state().get("actions"),hud.ap_view().get("token")]
func reclick_allowed(pos):
	if not preferences.confirm_battle_action or not can_commit() or menu.visible or is_instance_valid(dialog.window):return false
	if command=="action_attack":return pending is String
	if command!="action_move" or preview.get("swap")!=null or state().has("rescue") or state().has("beacon") or state().has("sluice") or state().has("defense"):return false
	var move=data.get("moveOptions",{}).get(str(pos),{})
	return move.has("breakthrough") and not move.breakthrough and not move.has("hazard")
func invalidate_preview():
	reclick_stamp=[]
	if pages!=null:pages.shop_view.cancel_pending()
	if hud!=null:hud.discard_reference();hud.invalidate_hover()
	generation+=1;pending=null;chosen=[];preview={};preview_ready=false;preview_pending=false
func handle_connection_loss(reply: Dictionary,connection: int) -> bool:
	# Loss belongs to the connection, not to the preview that happened to detect it.
	if closing or connection!=engine.connection_generation or not reply.get("connection_lost",false):return false
	invalidate_preview();pages.reset_context();status_override=""
	notice=str(reply.get("error","ゲーム処理が停止しました。ゲームを起動し直してください。"))
	render();return true
func new_game():
	if saving_slot or slot_failed or closing or quit_requested:return
	invalidate_preview()
	portraits.activate({"version":1,"characters":{}});audio.restore({});gear_preview={};page="hub"
	await update({"op":"campaign_start"},{"replace_slot":true})
	_maybe_open_character_creator()
func record_debug_event(name: String,reason: String):
	if engine!=null and engine.has_method("debug_local_event"):engine.debug_local_event(name,reason)
func record_debug_rejection(request: Dictionary):
	if engine!=null and engine.has_method("debug_rejected_request"):engine.debug_rejected_request(request)
func navigate(value: String):
	if page=="party" and value!="party" and value!="character":pages.party_view.workspace.hiring={}
	if value=="character":
		if page!="character":mock_shell.toggle_character()
		return
	if not pages.party_view.guard_leave(navigate.bind(value)):return
	if page=="party" and not pages.guild_view.guard_leave():return
	if value=="map" and page!="map":
		var q=campaign().get("activeQuest")
		if q is Dictionary and q.has("mapDestination"):
			destination=q.mapDestination
	record_debug_event("navigate","success")
	pages.quest_board.meeting.reset()
	invalidate_preview();pages.facility_entry.navigate(value);page=value;pages.reset_items();pages.invalidate_quote(false);memory.focus_key="";render()
func sync_audio():
	var visit_key: String = str(pages.facility_art.visit_key)
	var route := ""
	if not visit_key.is_empty() and audio.bgm_catalog.has(visit_key):
		route = visit_key
	elif campaign().get("phase") == "town":
		route = "local_" + str(campaign().get("location", ""))
	audio.sync(data, route, first_journey.status.get("phase")=="pending")
func render():
	if engine!=null and engine.disconnected:
		show_engine_stop.call_deferred()
		return
	if rendering:return
	base.show()
	rendering=true
	if not skip_capture_once:memory.capture()
	skip_capture_once=false
	audio.follow_connection(engine.connection_generation)
	widgets=widgets.filter(func(b):return is_instance_valid(b) and (top.is_ancestor_of(b) or menu.is_ancestor_of(b) or (is_instance_valid(footer_panel) and footer_panel.is_ancestor_of(b)) or (view_kind=="battle" and is_instance_valid(hud.middle) and hud.middle.is_ancestor_of(b))))
	for b in widgets:
		b.disabled=bool(b.get_meta("base_disabled",false)) or ((locked or presenting) and not b.get_meta("read_only",false))
	var available=get_viewport_rect().size
	ui_size_mode="standard" if available.x>=1120 and available.y>=720 else "compact"
	var c=campaign();var s=state();var phase=c.get("phase","")
	if c.has("desk") and c.desk.parties.size()>1:page="dispatch"
	if not c.has("desk") and page=="dispatch":page="hub"
	footer_party_button.visible=page!="dispatch"
	var place=c.get("journey",{}).get("destination",c.get("location","")) if phase=="arrival" and c.get("journey") is Dictionary else c.get("location","")
	if page=="dispatch":place=c.desk.parties.filter(func(p):return p.id==c.desk.focus)[0].location
	header.text="配置" if phase=="deployment" and page=="character" else town_name(place)
	header.tooltip_text=header.text
	var inspecting_deployment=phase=="deployment" and page=="character"
	var battle=not inspecting_deployment and not s.is_empty() and (phase in ["deployment","battle"] or data.get("trial")!=null or s.has("hardThreat"))
	base.add_theme_constant_override("separation",0)
	content.add_theme_constant_override("separation",0)
	footer_panel.visible=not battle
	footer_panel.custom_minimum_size.y=mock_shell.grid_cell().y
	footer_panel.add_theme_stylebox_override("panel",mock_shell.surface_style())
	if is_instance_valid(footer_party_button):
		var party_blocked=pages.facility_entry.supported(page) and (pages.shop_view.busy() or pages.warehouse_view.pending)
		footer_party_button.set_meta("base_disabled",party_blocked)
		footer_party_button.disabled=party_blocked or locked or presenting or (engine!=null and engine.disconnected)
		var return_to_map=page=="character" and mock_shell.character_origin=="map" and phase=="town"
		var return_to_board=page=="character" and mock_shell.character_origin=="board" and phase=="town"
		footer_party_button.text="配置に戻る" if inspecting_deployment else "地図に戻る" if return_to_map else ("依頼に戻る" if return_to_board else "パーティ情報")
		footer_party_button.set_meta("base_variation",&"" if page=="hub" and not pages.hub_view.first_dispatch_focus(c).is_empty() else &"ActionButton")
		mark_selected(footer_party_button,page=="character")
	pages.facility_art.sync("disconnected" if engine.disconnected else "battle" if battle else phase,str(c.get("location","")),page)
	sync_audio()
	if not themes_ready:
		mock_shell.apply_theme()
		theme=battle_theme
		preload("res://battle_theme.gd").apply(self)
		themes_ready=true
	var next_theme=battle_theme if battle else campaign_theme
	if theme!=next_theme:theme=next_theme
	if menu_overlay.theme!=next_theme:menu_overlay.theme=next_theme
	if is_instance_valid(parked_board) and (parked_epoch!=pages.epoch or phase!="deployment"):
		parked_board.queue_free()
		parked_board=null
	top.visible=battle or engine.disconnected
	mock_shell.refresh_header_panel(top,battle_elapsed,header,available,battle)
	pages.facility_art.render_background(backdrop_layer,self,battle)
	var common_menu=find_child("CommonMenuButton",true,false)
	if common_menu!=null:
		var menu_region=common_menu.get_parent()
		menu_region.visible=battle
		menu_region.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		ScreenGrid.place(menu_region,ScreenGrid.cell_rect(available,9,0,1,1))
		var pad_x=float(Tokens.SPACE_MD if menu_region.size.x>=160 else Tokens.SPACE_XS)
		var menu_height=minf(menu_region.size.y,float(Tokens.BUTTON_MD))
		var target_width=minf(menu_region.size.x-pad_x*2.0,float(Tokens.BUTTON_W_SM))
		var menu_width=minf(menu_region.size.x,maxf(target_width,common_menu.get_combined_minimum_size().x))
		common_menu.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		common_menu.position=Vector2(maxf(0.0,menu_region.size.x-menu_width-pad_x),floorf((menu_region.size.y-menu_height)*0.5))
		common_menu.size=Vector2(menu_width,menu_height)
	if battle:
		if view_kind!="battle":
			clear(content)
			if is_instance_valid(parked_board):
				board=parked_board
				parked_board=null
				board.process_mode=Node.PROCESS_MODE_INHERIT
				board.show()
			hud.mount()
			view_kind="battle"
		render_battle()
		if is_instance_valid(deployment_party_strip):remove_child(deployment_party_strip);deployment_party_strip.queue_free()
		deployment_party_strip=null
		if phase=="deployment":
			deployment_party_strip=pages.party_view.face_bar(self)
			hud.deployment_workspace.layout()
	else:
		if is_instance_valid(deployment_party_strip):remove_child(deployment_party_strip);deployment_party_strip.queue_free()
		deployment_party_strip=null
		if is_instance_valid(board):
			if inspecting_deployment:
				parked_board=board
				parked_epoch=pages.epoch
				board.persist_camera()
				board.hide()
				board.process_mode=Node.PROCESS_MODE_DISABLED
			else:
				board.persist_camera()
				board.queue_free()
		board=null;clear(content);view_kind="page"
		mock_shell.navigation(content)
		var body: VBoxContainer=mock_shell.workspace(content)
		if phase=="town":
			match page:
				"dispatch":dispatch_desk.render(body)
				"hub":pages.hub(body)
				"map":pages.map(body)
				"inn":pages.inn(body)
				"party":render_party(body)
				"character":pages.party_view.render_page(body)
				"shop":render_shop(body)
				"items":render_items(body)
				_:render_town(body)
		elif page=="board" and c.get("activeQuest") is Dictionary:pages.board(body)
		elif page=="character":pages.party_view.render_page(body)
		elif phase=="camp" and page=="items":render_items(body)
		else:render_journey(body)
		if phase=="result" and not c.result.get("firstDeath",false):pages.return_to_town(body)
		var motion_scene="%s:%s:%s" % [phase,str(c.get("location","")),page]
		if motion_scene!=str(get_meta(&"last_motion_scene","")):
			set_meta(&"last_motion_scene",motion_scene)
			UiMotion.fade_in(body,self,UiMotion.BASE)

	set_status(notice if not notice.is_empty() else status_override)
	widgets=widgets.filter(func(b):return is_instance_valid(b) and b.is_inside_tree())
	rendering=false;memory.restore()
	if tutorial_guide!=null:
		if page=="dispatch" or c.get("dispatchField",false):tutorial_guide.hide_banner()
		else:tutorial_guide.sync()
	save_notice.place()

func town_name(id) -> String:
	for t in campaign().get("towns",[]):
		if t.id==id:return t.name
	return str(id)
func render_town(body):pages.board(body)
func render_journey(body):pages.journey(body)
func forecast_action(choice: String,action: String,args: Array):
	var r=await update({"op":"campaign","action":"forecast","args":[choice]})
	if r.get("ok",false):
		var f=r.get("forecast",{})
		if f.get("scenario",false) and (f.get("late",false) or not f.get("handoffAvailable",true)):
			confirm(pages.quest_board.meeting.forecast_text(f),act.bind(action,args))
		else:await act(action,args)
func render_party(body):pages.party(body)
func toggle_member(uid: String):
	var ids=campaign().selected.duplicate()
	if ids.has(uid):ids.erase(uid)
	else:ids.append(uid)
	await act("select",[ids])
func render_items(body):pages.items(body)
func member_name(uid: String) -> String:
	for u in roster()+state().get("units",[]):
		if u.id==uid:return u.name
	return uid
func display_log(line: String) -> String:
	var regex=RegEx.new();regex.compile("\\((\\d+),(\\d+)\\)")
	var found=regex.search(line)
	if found:
		var x=int(found.get_string(1));var y=int(found.get_string(2))
		if x>=1 and x<=10 and y>=1 and y<=5:line=line.replace(found.get_string(),"(X%d,Y%d)" % [x-1,5-y])
	return line
func render_shop(body):pages.shop(body)
func preview_gear(id: String):await pages.request_quote(id)
func inspect_movement(which: String):
	if command!="action_move" or pending==null:return
	await request_preview(which)
func render_battle():hud.render()
func command_hint(kind: String="") -> String:
	if kind.is_empty():kind=command
	var a={}
	for u in state().get("units",[]):
		if u.id==state().get("actor"):a=u
	if a.is_empty():return ""

	var skill=data.get("skillInfo")
	var hints={
		"action_attack":"通常攻撃: 縦横距離%d以内。対象に届く武器のATKを合算。" % data.get("normalAttackReach",0),
		"action_move":"移動: 経路%d以内。キャラを通り抜け不可。味方・敵陣どちらへも移動できます。" % data.get("moveReach",2)+("味方を選ぶと位置交換。MP消費なし。" if a.get("job")=="job_porter" else ""),
		"action_skill":skill.get("description","") if skill is Dictionary else legacy_skill_description(str(data.get("skill","")),1),
		"action_return":"帰還: 装備中のみ、1戦1回。自陣の空きマスを指定。MP0・1行動。",
		"orders":"ゲージが満タンの時に使用。手番を消費しません。",
		"items":"本人の所持品から使用する道具と対象を選びます。",
		"action_item":item_hint("potion"),
		"action_ether":item_hint("ether"),
		"action_cut_rope":"吊り索の上下左右から1手で切り、火床を落とします。",
		"action_defend":"防御: 次の本人の番まで被ダメージ半減。MP消費なし。"}
	var hint=str(hints.get(kind,""))
	if kind=="action_defend" and data.get("ap") is Dictionary and not data.ap.is_empty():hint+="\nAP1消費。残りAPを持ち越して手番終了。"
	if kind==command and not hud.skill_unavailable_reason().is_empty():hint+="\n"+hud.skill_unavailable_reason()
	elif kind not in ["action_defend","items","orders","action_skill"] and data.get("choices",{}).get(kind,[]).is_empty():hint+="\n現在は対象を選べません。"
	return hint
func choose_command(value: String):
	if value=="action_attack" and hud.porter_turn():return
	if locked or presenting or closing or hud.range_reference or hud.menu_transition:return
	if value in ["action_attack","action_move","action_skill"]:hud.remember_target()
	else:hud.clear_comparison()
	hud.clear_inspection()
	if value not in ["action_skill","items","action_return"] and not hud.item_action(value):hud.expanded_menu=""
	if value=="items":hud.open_items();return
	if value=="action_skill" and data.get("skillset",[]).is_empty() and hud.has_return():value="action_return"
	invalidate_preview();command=value;hud.action_menu=false;hud.item_list=false;hud.skill_list=false;hud.selected_cell=-1;hud.selected_enemy=""
	if value=="action_skill":await prepare_skill_preview()
	if value=="action_attack":await hud.restore_target()
	render()
func prepare_skill_preview():
	# The engine requires the porter ID, but the effect belongs to the whole side.
	if command=="action_skill" and data.get("skill")=="陣形強化" and data.get("choices",{}).get("action_skill",[]).has(state().get("actor")):
		pending=state().actor
		await request_preview("action_attack")
func select_skill(id: String):
	if locked or presenting or closing or hud.menu_transition:return
	if id=="skill_return_home":
		await select_return_skill(id);return
	invalidate_preview();command="action_skill";hud.action_menu=false;hud.item_list=false;hud.skill_list=false
	await update({"op":"select_skill","skillId":id})
	if not data.get("ok",false):return
	if hud.acting().get("selectedSkill","")=="skill_item_use":hud.open_items();return
	if data.get("skill")=="陣形強化" or (data.get("skillInfo") is Dictionary and data.skillInfo.get("target")=="self"):
		if data.get("choices",{}).get("action_skill",[]).has(state().get("actor")):
			pending=state().actor;await request_preview("action_attack")
	else:await hud.restore_target()
func select_return_skill(key: String):
	if locked or presenting or closing or hud.menu_transition:return
	invalidate_preview();command="action_return";hud.action_menu=false;hud.item_list=false;hud.skill_list=false
	await update({"op":"select_return_skill","skillId":key})
func mark_deployment_member():
	if not is_instance_valid(deployment_party_strip):return
	for card in deployment_party_strip.find_children("PartyFace_*","Button",true,false):
		var chosen_member=card.get_meta("member_id")==selected
		if card.get_meta("selected",false)!=chosen_member:mark_selected(card,chosen_member)
func deployment_assigned(uid: String,pos):
	if locked or presenting or closing or campaign().get("phase")!="deployment":return
	selected=uid
	await act("deployment_assign",[uid,pos])
func deploy_dragged(uid: String,pos: int):
	if locked or presenting:return
	selected=uid
	await act("deploy",[uid,pos])
# Restoring a previous comparison uses on_cell without a player activation.
func on_cell(pos: int, activate:=false):
	if locked or presenting or closing or hud.range_reference or hud.item_list or hud.skill_list:return
	var s=state();var u=board.unit_at(pos)
	var gesture=reclick_trial and activate and board.pointer_release and preferences.confirm_battle_action and command in ["action_attack","action_move"]
	var epoch=board.pointer_epoch
	if gesture and reclick_stamp==reclick_key(pos,epoch-1) and board.pointer_pressed_at>=reclick_ready_at and reclick_allowed(pos):
		reclick_stamp=[]
		await commit()
		return
	reclick_stamp=[]
	if reclick_trial and activate and preferences.confirm_battle_action and command in ["action_attack","action_move"] and preview_pending:return
	var previous_cell=hud.selected_cell
	var previous_enemy=hud.selected_enemy
	if is_instance_valid(debug_view.click_trace):debug_view.click_trace.board_action(pos,u)
	if s.get("deploying",false) and s.get("defense") is Dictionary and u.is_empty() and not selected.is_empty():
		if board.outside_deployment_side(selected,pos):
			save_notice.display("%sは敵陣に配置できません（「侵入」が必要）" % member_name(selected),"","deploy")
			return
	hud.selected_cell=pos
	if hud.action_menu and not s.get("deploying",false):hud.pin_inspection(pos);render();return
	if u.get("side")=="enemy":hud.selected_enemy=str(u.id)
	if s.get("deploying",false):
		if u.get("side")=="enemy":hud.open_equipment_sheet(str(u.id));return
		if u.get("side")=="ally" and u.get("hp",0)>0:
			hud.selected_enemy=""
			selected=u.id
			hud.update_board()
			refresh_panel(hud.deployment_workspace.render)
			mark_deployment_member()
			tutorial_guide.sync()
		elif not selected.is_empty():await act("deploy",[selected,pos])
		return
	var target=null
	if command in ["action_move","action_return"] or command=="action_skill" and (data.get("skill")=="スタンプ" or data.get("skillInfo") is Dictionary and data.skillInfo.get("target")=="cell"):target=pos
	elif not u.is_empty():target=u.id
	if command=="action_skill" and data.get("skill")=="足払い" and u.get("side")=="enemy" and pos in data.get("ranges",{}).get(command,[]):
		target=s.actor
	var options=data.get("choices",{}).get(command,[])
	if target is int:options=options.map(func(value):return int(value))
	var paired=command=="action_skill" and data.get("skillInfo")!=null and data.skillInfo.get("target") in ["pair","upToTwo"]
	# An invalid click must not erase an already chosen single target or its
	# in-flight forecast. Cancel is explicit, and a valid click can replace it.
	if pending!=null and not paired and (target==null or not options.has(target)):
		hud.selected_cell=previous_cell
		hud.selected_enemy=previous_enemy
		return
	if target==null:invalidate_preview();render();return
	if command=="action_move" and pending is int and target!=pending and preview_ready:hud.comparison_cell=pending
	generation+=1;preview={};preview_ready=false;preview_pending=false
	if paired:
		if chosen.has(target):chosen.erase(target)
		elif chosen.size()<2:chosen.append(target)
		target=chosen.duplicate()
		for option in options:
			if option.size()==chosen.size() and option.all(func(id):return chosen.has(id)):target=option;break
	if not options.has(target):
		pending=null
		if not paired:chosen=[]
		render();return
	if not paired and target is String:chosen=[target]
	var changed_target: bool = pending!=target
	pending=target
	var immediate=activate and not preferences.confirm_battle_action and (command in ["action_move","action_attack","action_skill","action_return"] or hud.item_action(command))
	# Optional second targets need a way to stop after one.
	if paired and chosen.size()<2:immediate=false
	var before_generation=generation
	await request_preview("action_attack",changed_target,immediate)
	if gesture and generation==before_generation+1 and preview_ready and board.pointer_epoch==epoch and reclick_allowed(pos):
		reclick_stamp=reclick_key(pos,epoch)
		reclick_ready_at=Time.get_ticks_msec()+350
func request_preview(which: String, confirm_trial:=false, immediate:=false):
	generation+=1;preview={};preview_ready=false;preview_pending=true
	var token=generation;var actor=state().get("actor");var action_count=state().get("actions");var kind=command
	var selected_target=pending.duplicate(true) if pending is Array else pending
	var target=JSON.stringify(selected_target);var skill=data.get("skill");var connection=engine.connection_generation;var epoch=pages.epoch
	render()
	while engine.busy and not closing:
		await get_tree().process_frame
		if token!=generation:return
	if closing or token!=generation:return
	var reply=await engine.request({"op":"preview","kind":kind,"target":selected_target,"previewKind":which})
	if handle_connection_loss(reply,connection):return
	if closing or token!=generation or epoch!=pages.epoch or connection!=engine.connection_generation:return
	preview_pending=false
	if reply.get("ok",false) and pending!=null and target==JSON.stringify(pending) and command==kind and state().get("actor")==actor and state().get("actions")==action_count and data.get("skill")==skill:
		preview=reply.preview;preview_ready=true;notice=""
		if immediate and not preferences.confirm_battle_action and not menu.visible and not is_instance_valid(dialog.window) and can_commit():
			await commit()
			return
		if confirm_trial:audio.trial_confirm()
	elif not reply.get("ok",false):
		notice=str(reply.get("error","予測を取得できませんでした"))
	render()
func cancel():
	if locked or presenting or closing:return
	if hud.range_reference:hud.close_reference();return
	hud.clear_comparison()
	if hud.item_list or hud.skill_list:hud.back_to_commands();return
	if command in ["action_skill","action_return"] and not hud.action_menu:
		if pending!=null or not chosen.is_empty():
			if data.get("skill")=="陣形強化" or (data.get("skillInfo") is Dictionary and data.skillInfo.get("target")=="self"):hud.open_skills()
			else:invalidate_preview();hud.selected_cell=-1;audio.ui("cancel");render()
		else:hud.open_skills()
		return
	if hud.item_action(command) and not hud.action_menu:hud.open_items();return
	var had_target=pending!=null or not chosen.is_empty()
	invalidate_preview();hud.selected_cell=-1;hud.selected_enemy=""
	if not had_target:hud.action_menu=true
	audio.ui("cancel");render()
func end_ap_turn():
	if hud.control_actor().is_empty() or locked or presenting or closing or hud.range_reference:return
	var ap: Dictionary=hud.ap_view()
	if ap.is_empty() or not hud.ap_action("action_end_turn").get("available",false):return
	var token=ap.token
	while saving_slot and not closing:
		await get_tree().process_frame
		if hud.ap_view().get("token")!=token or menu.visible:return
	if locked or presenting or closing or slot_failed:return
	invalidate_preview();audio.ui("confirm")
	await update({"op":"act","kind":"action_end_turn","target":null,"apToken":token,"presentation":true})
func commit(end_turn:=false):
	if not can_commit():return
	# Accept the first input after presentation, even if the last turn is still saving.
	var token=generation
	while saving_slot and not closing:
		await get_tree().process_frame
		if token!=generation or not can_commit() or menu.visible:return
	if slot_failed or closing:return
	var signal_used: bool = state().get("sluice", {}).get("relayUsed", false)
	var target=pending;invalidate_preview();audio.ui("confirm")
	var request={"op":"act","kind":command,"target":target,"presentation":true}
	if data.get("ap") is Dictionary:
		request.apToken=data.ap.token
		if end_turn and not data.get("orders",{}).has(command):request.endTurn=true
	await update(request)
	if not signal_used and state().get("sluice", {}).get("relayUsed", false):
		audio.sluice_signal()
func file_dialog(mode: FileDialog.FileMode, filters: PackedStringArray, callback: Callable, filename: String=""):
	if file_dialog_open():return
	pages.shop_view.cancel_pending()
	var d=FileDialog.new();d.access=FileDialog.ACCESS_FILESYSTEM;d.file_mode=mode;d.filters=filters
	# Let the OS provide its file chooser; Godot keeps a fallback on display
	# servers without native dialog support. Atomic overwrite approval remains
	# in write_snapshot, after the selected target has been inspected.
	d.use_native_dialog=true;d.exclusive=true;d.set_meta("file_dialog_active",true)
	if is_instance_valid(dialog.window) and dialog.window.visible and dialog.window.exclusive:dialog.window.add_child(d)
	else:add_child(d)
	d.title="保存先を選択" if mode==FileDialog.FILE_MODE_SAVE_FILE else "ファイルを選択"
	d.ok_button_text="保存" if mode==FileDialog.FILE_MODE_SAVE_FILE else "開く";d.cancel_button_text="キャンセル"
	d.current_dir=preload("res://user_data_paths.gd").base_dir()
	if not filename.is_empty():d.current_file=filename;d.title="保存先を選択";d.overwrite_warning_enabled=false
	var diagnostic_kind="file_save" if mode==FileDialog.FILE_MODE_SAVE_FILE else "file_open"
	record_debug_event(diagnostic_kind,"start")
	d.file_selected.connect(func(path):record_debug_event(diagnostic_kind,"success");d.set_meta("file_dialog_active",false);d.hide();d.queue_free();callback.call(path));d.canceled.connect(func():record_debug_event(diagnostic_kind,"cancel");d.set_meta("file_dialog_active",false);d.hide();d.queue_free())
	if ui_labels.enabled:d.title+="　"+str(ui_labels.CATALOG.data.surfaces.file.label)
	preferences.bind_window(d,"file_dialog",size,size*.85);d.popup()
	localize_file_dialog(d)
func localize_file_dialog(d: FileDialog):
	# Native dialogs are owned/localized by the OS; these are fallback children.
	var words={"Path:":"場所:","File:":"ファイル名:","Filter:":"種類:","All Files (*)":"すべてのファイル (*)","Create Folder":"フォルダーを作成","Show Hidden Files":"隠しファイルを表示","Favorites":"お気に入り","Favorites:":"お気に入り:","Recent":"最近使った場所","Recent:":"最近使った場所:","Directories & Files:":"フォルダーとファイル:","Name":"名前","Size":"サイズ","Type":"種類","Date Modified":"更新日時","Open":"開く","Save":"保存","Cancel":"キャンセル","Go to previous folder.":"前のフォルダーへ","Go to next folder.":"次のフォルダーへ","Go to parent folder.":"親フォルダーへ","Refresh files.":"更新"}
	for control in d.find_children("*","Control",true,false):
		if control is Label or control is Button:
			if words.has(control.text):control.text=words[control.text]
		if words.has(control.tooltip_text):control.tooltip_text=words[control.tooltip_text]
func write_snapshot(path: String,envelope: Dictionary,kind: String):
	var target=await update({"op":"godot_io","action":"write_target","path":path})
	if not target.get("ok",false):return
	if target.data.exists:
		var dialog=confirm("既存のファイルを"+kind+"で上書きしますか？\n"+path+"\n確認後に内容が変わった場合は保存を中止します。",publish_snapshot.bind(path,envelope.duplicate(true),kind,str(target.data.sha256),str(target.data.resolved_target)))
		dialog.name="OverwriteConfirmation"
	else:await publish_snapshot(path,envelope,kind,"",str(target.data.resolved_target))
func publish_snapshot(path: String,envelope: Dictionary,kind: String,expected_sha256: String="",resolved_target: String=""):
	var request={"op":"godot_io","action":"write","path":path,"data":envelope}
	if not resolved_target.is_empty():request.resolved_target=resolved_target
	if not expected_sha256.is_empty():request.overwrite=true;request.expected_sha256=expected_sha256
	var written=await update(request)
	if written.get("ok",false):
		notice="";save_notice.display(kind+"を保存しました",path);audio.ui("confirm");render()
func resume_summary() -> String:
	var c=campaign()
	var clear_records: Variant=c.get("clearRecords",[])
	var clear_suffix: String=""
	if clear_records is Array and not clear_records.is_empty():
		clear_suffix=" ／ クリア記録%d件" % clear_records.size()
	var prefix=""
	# The top-level campaign holds party 1 even when party 2 is in focus.
	if c.has("desk") and c.desk.parties.size()>1:
		for party in c.desk.parties:
			if party.id==c.desk.focus:
				prefix=dispatch_desk.team(party.id)+"　"
				c={"location":party.location,"selected":party.selected,"activeQuest":party.quest,"roster":roster()}
				break
	var job=c.get("activeQuest")
	var title=job.name if job is Dictionary else "なし"
	var limit="期限なし"
	if job is Dictionary and int(job.get("deadline",0))>0:
		limit=pages.quest_board.time_status(job)
	var member=mock_shell.urgent_member(c)
	if not member.is_empty() and not member.dead:
		limit+=" ／ 救命まで%d時間" % int(member.rescueHours)
	var party=c.get("selected",[])
	var leader=member_name(party[0]) if not party.is_empty() else "未編成"
	return prefix+"%s ／ %sの隊（%d人）\n依頼　%s ／ %s" % [town_name(c.location),leader,party.size(),title,limit]+clear_suffix

func load_game(path: String):
	invalidate_preview()
	var allowed=[]
	for u in roster():allowed.append(u.id)
	var r=await update({"op":"godot_io","action":"read","path":path,"allowed":allowed})
	if not r.get("ok",false):return
	await load_envelope(r.data,path)

func load_envelope(envelope: Dictionary,path: String) -> bool:
	var images: Dictionary=envelope.get("nativePortraits",{"version":1,"characters":{}})
	var music=envelope.get("godotFrontend",{})
	if not audio.valid_metadata(music):record_debug_event("load_metadata","failed");notice="旅曲の保存情報が不正です";render();return false
	envelope.erase("godotFrontend")
	var reply=await update({"op":"campaign_load","data":envelope},{"images":images,"music":music,"source_path":path})
	if reply.get("ok",false) and not results_view.active:save_notice.display("再開　"+resume_summary())
	return reply.get("ok",false)

func stop_autosave(reason: String):
	slot_failed=true
	notice="自動セーブを続けられません。"+reason
	show_engine_stop()

func autosave() -> bool:
	if not slot_enabled:return true
	while saving_slot:await get_tree().process_frame
	if slot_failed or closing:return false
	saving_slot=true
	while engine.busy:await get_tree().process_frame
	var saved: Dictionary=await engine.request({"op":"campaign_save","autosave":true})
	if saved.get("ok",false):
		var envelope: Dictionary=campaign_identity.save_metadata(saved.data)
		envelope.nativePortraits=portraits.metadata
		envelope.godotFrontend=audio.frontend_save()
		saved=await engine.request({"op":"godot_io","action":"slot_write","expected":slot_revision,"data":envelope})
	saving_slot=false
	if not saved.get("ok",false):
		stop_autosave(str(saved.get("error","保存失敗")))
		return false
	slot_revision=saved.data.sha256
	return true
# Legacy saves store prose, not quest IDs. Match the generated title and
# receipt separately so the recipient's chosen name is never normalized.
const LOG_DELIVERIES = [
	"イースへ、急ぎの鍛冶場の包帯（仮）","ウエスへ、急ぎの染料の小瓶（仮）",
	"サウスへ、急ぎの診療所の薬箱（仮）","ノースへ、急ぎの雪道の灯油（仮）",
	"アスタリスへ、急ぎの村からの修理部品（仮）","アスタリス帰還便・軽い修理部品（仮）",
	"イースへ、修理用の部品箱（仮）","ウエスへ、修理用の部品箱（仮）",
	"サウスへ、修理用の部品箱（仮）","ノースへ、修理用の部品箱（仮）",
	"アスタリスへ、修理用の部品箱（仮）"
]

static func action_log_line(entry: String) -> String:
	match entry:
		"アスタリスに到着。繰り返し遊べる試作を開始。":return "アスタリスに到着。運び屋の旅を開始。"
		"繰り返し遊べる試作を開始。":return "運び屋の旅を開始。"
		"イースへ、急ぎの鍛冶場の包帯（仮）":return "イースへ、急ぎの鍛冶場の包帯"
	var parts=entry.split("を受注。",true,1)
	if parts.size()!=2:return entry
	if parts[0]=="古橋の復旧防衛（仮）":
		if parts[1] not in ["","サウス街道の支柱を守ろう。"]:return entry
	elif parts[0] not in LOG_DELIVERIES or not (parts[1].is_empty() or parts[1].ends_with("が「荷物」を受け取りました。")):
		return entry
	var display={"name":parts[0]}
	clean_display_names(display)
	return display.name+entry.substr(parts[0].length())

func show_action_log():
	dialog.open("行動ログ",func(body,actions):
		var hours := label_(body,"世界の経過 %d時間　／　現在の旅の記録 %d時間" % [campaign().get("worldTime",0),campaign().get("hours",0)],false)
		hours.name="ActionLogHours"
		hours.add_theme_font_size_override("font_size",Tokens.FONT_SM)
		hours.add_theme_color_override("font_color",Tokens.MUTED_INK)
		hours.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		var hours_style := StyleBoxFlat.new()
		hours_style.bg_color=Color.TRANSPARENT
		hours_style.border_color=Tokens.BORDER
		hours_style.border_width_bottom=Tokens.BORDER_WIDTH
		hours_style.content_margin_left=Tokens.SPACE_LG
		hours_style.content_margin_right=Tokens.SPACE_LG
		hours_style.content_margin_top=Tokens.SPACE_SM
		hours_style.content_margin_bottom=Tokens.SPACE_SM
		hours.add_theme_stylebox_override("normal",hours_style)
		var separator=HSeparator.new();separator.name="ActionLogSeparator";separator.hide();body.add_child(separator)
		var entries="\n".join(campaign().get("history",[]).map(action_log_line))
		var history=label_(body,entries);history.name="ActionLogHistory"
		if history.text.is_empty():history.text="記録はまだありません。"
		var history_style := StyleBoxEmpty.new()
		history_style.content_margin_left=Tokens.SPACE_LG
		history_style.content_margin_right=Tokens.SPACE_LG
		history_style.content_margin_top=Tokens.SPACE_MD
		history_style.content_margin_bottom=Tokens.SPACE_MD
		history.add_theme_stylebox_override("normal",history_style)
		local_button(actions,"ログ保存",save_log).name="ActionLogSave"
		local_button(actions,"閉じる",dialog.close),Callable(),Rect2(),preload("res://window_grid.gd").compact_modal_grid())
func save_log():
	var r=await update({"op":"export"})
	if r.get("ok",false):
		file_dialog(FileDialog.FILE_MODE_SAVE_FILE,PackedStringArray(["*.json ; プレイログ（進行セーブとは別）"]),write_snapshot.bind(r.data,"プレイログ"),"5525-log-%d-%d.json" % [Time.get_unix_time_from_system(),Time.get_ticks_usec()])
func portrait_dialog():
	if data.get("trial")!=null or campaign().get("phase") in ["battle","deployment"]:notice="画像変更は戦闘・試用の終了後にできます";render();return
	pages.shop_view.cancel_pending()
	var d=Window.new();d.name="PortraitChooser";d.exclusive=true;d.title="キャラ画像";add_child(d)
	var layout=preload("res://window_grid.gd").new();d.add_child(layout);layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var heading=layout.title_label(d.title);heading.name="ModalHeading";layout.add_child(heading)
	var content=MarginContainer.new();content.name="ModalDetailScroll";layout.add_child(content)
	var body=scroller(content);var portrait_scroll: ScrollContainer=body.get_parent();portrait_scroll.name="PortraitChoices"
	var portrait_pad=StyleBoxEmpty.new()
	portrait_pad.content_margin_left=Tokens.SPACE_LG;portrait_pad.content_margin_right=Tokens.SPACE_LG
	portrait_pad.content_margin_top=Tokens.SPACE_SM;portrait_pad.content_margin_bottom=Tokens.SPACE_SM
	portrait_scroll.add_theme_stylebox_override("panel",portrait_pad)
	var actions=row(layout);actions.name="ModalActions";actions.alignment=BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation",Tokens.SPACE_MD)
	layout.set_regions(heading,content,actions)
	label_(body,"各キャラの画像を変更します。能力・装備は変わりません。")
	label_(body,"PNG / JPEG / WebP / BMP / GIF（先頭フレーム）、16MiBまで。透過・縦横比を保持し最大1024pxに正規化。")
	d.window_input.connect(func(event):
		if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:d.queue_free())
	for u in visible_roster():
		var r=row(body);r.set_meta("member_id",u.id);portrait(r,u,false,55);label_(r,u.name)
		button(r,"画像を選ぶ",func():
			d.queue_free()
			file_dialog(FileDialog.FILE_MODE_OPEN_FILE,PackedStringArray([preload("res://portraits.gd").FILE_FILTER]),func(path):
				await import_portrait(path,str(u.id))
				if active_member(str(u.id)):pages.party_view.workspace.open_portrait(u)),not active_member(str(u.id)))
		if portraits.metadata.get("characters",{}).has(u.id):
			button(r,"位置・ズーム",func():d.queue_free();pages.party_view.workspace.open_portrait(u),not active_member(str(u.id)))
		button(r,"元に戻す",func():reset_portrait(str(u.id));d.queue_free(),not active_member(str(u.id)) or not portraits.metadata.get("characters",{}).has(u.id))
	if reserves_visible():label_(body,"控えの画像を変更するには、先に編成へ加えてください。")
	local_button(actions,"閉じる",d.queue_free,"md")
	d.close_requested.connect(d.queue_free);preferences.place_detail_frame(d);d.popup()
func import_portrait(path: String,uid: String):
	if not active_member(uid):return
	var r=await read_portrait(path,uid)
	if r.get("ok",false) and active_member(uid):
		portraits.assign(uid,r.data)
		if await autosave():notice="画像を変更しました。";render()

func read_portrait(path: String,replace_id: String="",draft_chars := -1) -> Dictionary:
	var retained=maxi(0,draft_chars)
	var wardrobe: Dictionary=portraits.metadata.get("wardrobe",{})
	if draft_chars<0 or wardrobe.get("id","")!=replace_id:
		for entry in wardrobe.get("others",{}).values():retained+=entry.png.length()
	for id in portraits.metadata.characters:
		if id!=replace_id:retained+=portraits.metadata.characters[id].png.length()
	return await update({"op":"godot_io","action":"portrait","path":path,"retainedPortraitChars":retained})
func reset_portrait(uid: String):
	if not active_member(uid):return
	portraits.clear_member(uid)
	if await autosave():notice="元の画像に戻しました。";render()

func can_commit() -> bool:
	if locked or presenting or closing or engine.disconnected or preview_pending or hud.range_reference or hud.action_menu or hud.item_list or hud.skill_list:return false
	if state().is_empty() or state().get("deploying",false) or state().get("result")!=null:return false
	if hud.acting().get("side")!="ally":return false
	if data.get("ap") is Dictionary and not hud.ap_action(command).get("available",false):return false
	if data.get("orders",{}).has(command):return not data.choices[command].is_empty()
	if command=="action_cut_rope":return not data.get("choices",{}).get(command,[]).is_empty()
	return command=="action_defend" or (pending!=null and preview_ready and not preview.is_empty())
func local_button(parent: Node,text: String,callback: Callable,preset: String="") -> Button:
	var control=button(parent,text,callback,false,preset);control.set_meta("read_only",true);control.disabled=false;return control
func action_button(control: Button,preset: String="") -> Button:
	control.theme_type_variation=&"ActionButton"
	if not preset.is_empty():
		Tokens.apply_button_preset(control,preset)
	else:
		Tokens.apply_button_size(control,Tokens.BUTTON_MD)
	return control
func primary(control: Button,preset: String="") -> Button:
	control.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	return action_button(control,preset)
func mark_selected(control: Button,selected: bool):
	control.set_meta("selected",selected)
	var base_variation: StringName=control.get_meta("base_variation",&"")
	control.theme_type_variation=&"SelectedButton" if selected else base_variation
func short_name(control: Label,full: String):
	control.max_lines_visible=2;control.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;control.tooltip_text=full
	control.size_flags_horizontal=Control.SIZE_EXPAND_FILL
func open_menu():
	if embedded_engine!=null:
		if not locked and not presenting:embedded_engine.request_leave()
		return
	game_menu.open()
func menu_focus_controls() -> Array:
	return game_menu.focus_controls()
func fit_menu():
	game_menu.fit()
func file_dialog_open() -> bool:
	# Native dialogs live outside the scene and do not set Window.visible.
	for child in tracked_windows:
		if is_instance_valid(child) and child is FileDialog and child.get_meta("file_dialog_active",false) and not child.is_queued_for_deletion():return true
	return false
func modal_open() -> bool:
	if character_creator!=null and character_creator.is_open():return true
	if file_dialog_open():return true
	if menu.visible:return true
	for child in get_children():
		if child is Window and child.visible:return true
	return false
func queue_layout():
	if layout_queued or engine==null:return
	if memory!=null:skip_capture_once=true
	layout_queued=true;call_deferred("refresh_layout")
func refresh_layout():
	layout_queued=false
	if not closing:
		render()
func _process(_delta):
	if game_menu!=null:game_menu.sync_size()
	if not tracked_windows.is_empty():
		var stale:=false
		for child in tracked_windows:
			if not is_instance_valid(child):stale=true;continue
			if child.visible and child.get_meta("managed_layout",false):preferences.keep_visible(child,size)
		if stale:tracked_windows=tracked_windows.filter(func(w):return is_instance_valid(w))
	fit_battle_layout()
func fit_battle_layout():
	if closing or view_kind!="battle" or not is_instance_valid(hud.middle):return
	hud.resize(false)
func _input(event):
	if results_view.active:return
	if loading_screen.active:get_viewport().set_input_as_handled();return
	if menu.visible and event is InputEventKey:
		if event.pressed and not event.echo and event.keycode==KEY_TAB:
			var controls=menu_focus_controls()
			if not controls.is_empty():
				var index=controls.find(get_viewport().gui_get_focus_owner())
				var next=controls[posmod(index+(-1 if event.shift_pressed else 1),controls.size())]
				next.grab_focus()
				var scroll := menu.find_child("CommonMenuScroll",true,false) as ScrollContainer
				if scroll.is_ancestor_of(next):
					scroll.ensure_control_visible(next)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var explanation=find_child("SkillDetailsWindow",true,false)
		if explanation!=null and explanation.visible:return
		if event.pressed and event.ctrl_pressed and event.keycode in [KEY_ENTER,KEY_KP_ENTER] and command=="action_attack" and campaign().get("phase")=="battle" and not modal_open():
			get_viewport().set_input_as_handled()
			if not event.echo and can_commit() and data.choices.action_attack.has(pending):commit()
			return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		if pages!=null:pages.guild_view.outside_press(event.position)
	if event is InputEventKey and event.pressed and event.echo and event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
		var focus=get_viewport().gui_get_focus_owner()
		if focus is BaseButton or focus==board:get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if not event.pressed and page=="character" and get_viewport().gui_is_dragging():
			pages.party_view.workspace.outside_drop(get_viewport().gui_get_drag_data(),event.position)
		if event.double_click and event.pressed:
			var allow_repeated_drag=campaign().get("phase")=="deployment" and not modal_open()
			var bar=find_child("PartyFaceBar",true,false)
			var sale_card=pages.shop_view.sale_mode() and is_instance_valid(bar) and bar.get_global_rect().has_point(event.position)
			if not allow_repeated_drag and not sale_card:swallow_mouse_release=true;get_viewport().set_input_as_handled()
		elif not event.pressed and swallow_mouse_release:swallow_mouse_release=false;get_viewport().set_input_as_handled()

func legacy_skill_description(name_: String,stage:=1) -> String:
	return preload("res://skill_text.gd").legacy(name_,stage)
func item_hint(id: String) -> String:
	for item in preload("res://item_menu.gd").definitions(campaign()):
		if item.id==id:return "%s: %s / %s / 本人の所持品1個・1行動。" % [item.name,preload("res://item_menu.gd").effect(item),hud.item_range_text()]+(" ポーターのみ。" if item.get("battleRole")=="job_porter" else "")
	return ""
func show_skill_details(id: String,title_: String,level: int=1,gear: Dictionary={}):
	if locked or presenting or closing:return
	var existing=find_child("SkillDetailsWindow",true,false)
	if existing!=null and existing.visible:existing.grab_focus();return
	var host=dialog.window if is_instance_valid(dialog.window) else self
	var detail=preload("res://skill_details.gd").new();host.add_child(detail)
	var context=member_name(str(state().get("actor",""))) if view_kind=="battle" else member_name(pages.party_uid)
	if not gear.is_empty():context+=" / "+str(gear.get("name",""))
	detail.configure(self,preload("res://skill_text.gd").document(id,title_,level,campaign(),gear),context,str(gear.get("note","")),str(gear.get("flavor","")))
func show_equipment_details(entry: Dictionary,origin_name: String=""):
	if locked or presenting or closing:return
	var existing=find_child("SkillDetailsWindow",true,false)
	if existing!=null and existing.visible:existing.grab_focus();return
	var helper=preload("res://equipment_tooltip.gd").new();helper.configure_entry(entry,campaign())
	var doc=helper.detail_document(entry);helper.free()
	var host=dialog.window if is_instance_valid(dialog.window) else self
	var detail=preload("res://skill_details.gd").new();host.add_child(detail)
	detail.configure(self,doc,"",str(entry.get("definition",{}).get("note","")) if entry.kind=="equipment" else "",str(entry.get("definition",{}).get("flavor","")) if entry.kind=="equipment" else "")
	if not origin_name.is_empty():detail.origin_name=origin_name
	if origin_name.begins_with("WarehouseSlot_") and pages.warehouse_view.available():
		detail.link_action("WarehouseDepositEquipped")
	elif origin_name.begins_with("CharacterSlot_") and pages.party_view.workspace.packing():
		if mock_shell.character_origin == "board":
			detail.link_action("BoardItemGive")
		detail.link_action("BoardItemDeposit")
