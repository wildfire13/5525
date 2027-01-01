extends RefCounted
const PartyLoad = preload("res://party_load.gd")
const ElementBadges=preload("res://element_badges.gd")
const BattleText=preload("res://battle_text.gd")
const Tokens=preload("res://ui_tokens.gd")
const UiMotion=preload("res://ui_motion.gd")
const HelpBadge=preload("res://help_badge.gd")
## State-focused display. Choices, predictions and results remain engine-owned.
var ui
var middle: Control
var board_column: VBoxContainer
var dock: Control
var decision_footer: VBoxContainer
var tools: HBoxContainer
var camera_hint: Label
var actor_box: VBoxContainer
var command_box: VBoxContainer
var target_box: VBoxContainer
var details: PanelContainer
var tabs: TabContainer

var shifted_action := ""
var queue_distance := 0
var animation_trace: Array=[]
var queue_at_start: Array=[]
# Engine replies replace ui.data. Local selections and their previews share one snapshot.
var selection_snapshot: Dictionary
var selection_size: Vector2
var previous_menu := ""
var last_actor := ""
var comparison_enemy := ""
var comparison_hit := ""
var comparison_cell := -1
var last_action_count := -1
var last_ap_action_state: Array=[]
var selected_enemy := ""
var buttons: Dictionary={}
var presentation_action: Dictionary={}
var expanded_menu := ""
var animate_menu := false
var menu_transition := false
var menu_ticket := 0
var action_menu := true
var submission_text: String=""



var item_list := false
var skill_list := false
const ItemMenu=preload("res://item_menu.gd")
var selected_cell := -1
var range_reference := false
var reference_preview: Dictionary={}
var reference_generation := 0
var reference_pending := false
var reference_error := ""
var reference_kind := "action_attack"
var bottom_commands: VBoxContainer
var left_panel
var right_panel
var deployment_footer: PanelContainer
var deployment_instructions: Label
var deployment_formation: Label
var deployment_actions: HBoxContainer
var deployment_party_button: Button
var battle_party_button: Button
var party_overlay: PanelContainer
var party_overlay_open := false
var party_overlay_job := ""
var deployment_layout := false
var deployment_workspace=preload("res://deployment_workspace.gd").new()
var loadout_modal
var left_info: VBoxContainer
var person_box: VBoxContainer
var inspected_uid := ""
var inspection_pinned := false
var hover_generation := 0
var hover_stamp := ""
var skill_content_open := false
var _layout_sig: Array=[]
const QUEUE_VISIBLE=5
const QUEUE_ROW_HEIGHT=38
const QUEUE_GAP=2
const COMMANDS=[["action_attack","攻撃"],["action_move","移動"],["action_skill","スキル"],["items","アイテム"],["action_defend","防御"]]
const Grid=preload("res://screen_grid.gd")
func panel_rect(right: bool) -> Rect2:
	var rect=Grid.cell_rect(ui.size,8 if right else 0,1,2,8)
	rect.position-=middle.global_position
	return rect
func actor_panel_rect() -> Rect2:return panel_rect(false)
func target_panel_rect() -> Rect2:return panel_rect(true)
func set_panel_columns(count: int):
	for panel in [left_panel,right_panel]:panel.grid_columns=count
	ui.preferences.config.set_value("battle","panel_columns",count)
func _init(frontend):
	ui=frontend
	loadout_modal=preload("res://battle_loadout_modal.gd").new(ui)
func _format_number(value: float) -> String:
	return String.num(value, 1).trim_suffix(".0")
func l(parent,text,large:=false):
	var label=ui.label_(parent,str(text),large)
	if large:label.add_theme_color_override("font_color",Tokens.INK)
	return label
func b(parent,text,fn,disabled:=false):
	var control=ui.button(parent,text,fn,disabled);control.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;return control
func local(parent,text,fn):return ui.local_button(parent,text,fn)
func unit(id) -> Dictionary:
	for u in ui.state().get("units",[]):
		if u.id==id:return u
	return {}
func acting() -> Dictionary:
	var phase=ui.data.get("presentation")
	return unit(phase.get("actor_id",ui.state().get("actor"))) if phase is Dictionary else unit(ui.state().get("actor"))
func coord(pos) -> String:return BattleText.coord(pos)
func state_id() -> String:
	if ui.data.get("presentation") is Dictionary:return "B5" if ui.data.presentation.get("phase")=="action" else "B6"
	if range_reference:return "B2R"
	if action_menu:return "B0"
	if item_list:return "B3I"
	if ui.command=="action_move":return "B2" if ui.pending!=null else "B1"
	return "B4" if ui.pending!=null or ui.command in ["action_defend","action_cut_rope"] else "B3"
func clear_comparison():
	comparison_enemy=""
	comparison_hit=""
	comparison_cell=-1

# Only carry a confirmed forecast across command choices in this turn.
func remember_target():
	if action_menu and inspection_pinned and unit(inspected_uid).get("side")=="enemy":
		clear_comparison()
		comparison_enemy=inspected_uid
		return
	if not ui.preview_ready or not ui.pending is String or ui.command not in ["action_attack","action_skill"]:return
	if unit(ui.pending).get("side")!="enemy":return
	comparison_enemy=ui.pending
	comparison_hit=""
	for hit in ui.preview.get("damagePreview",[]):
		if hit.targetId!=comparison_enemy:continue
		comparison_hit="%s　%s　HP−%d" % [command_name(),hit.recipientName,int(hit.hpLoss)]
		if hit.has("accuracy"):comparison_hit+="　%d%%" % hit.accuracy.percent
		break

func restore_target():
	if not ui.preferences.confirm_battle_action:return
	if comparison_enemy.is_empty() or not ui.data.get("choices",{}).get(ui.command,[]).has(comparison_enemy):return
	var enemy=unit(comparison_enemy)
	if enemy.get("hp",0)>0:await ui.on_cell(int(enemy.pos))

func move_comparison(cell: int) -> String:
	var option=ui.data.get("moveOptions",{}).get(str(cell),{})
	if option.is_empty():return ""
	var origin=coord(cell)+"　"
	if option.breakthrough:return origin+"突破"
	for hit in option.targets:
		if hit.id==comparison_enemy:return origin+"%s　%dダメージ・%d%%" % [hit.name,hit.damage,hit.hit]
	return origin+"対象外"

func reset_context():
	submission_text=""
	clear_comparison()
	selection_snapshot={}
	expanded_menu="";menu_transition=false;menu_ticket+=1;shifted_action="";queue_distance=0;animation_trace.clear()
	inspected_uid="";inspection_pinned=false;invalidate_hover();skill_content_open=false
	discard_reference();item_list=false;skill_list=false;action_menu=true;selected_cell=-1;selected_enemy="";last_actor="";last_action_count=-1;presentation_action={};queue_at_start=[]
	party_overlay_open=false;party_overlay_job=""
	if is_instance_valid(party_overlay):party_overlay.hide()
func mount():
	selection_snapshot={}
	deployment_workspace.hud=self
	deployment_layout=false
	middle=Control.new();middle.name="BattleOverlay";middle.mouse_filter=Control.MOUSE_FILTER_IGNORE;middle.size_flags_vertical=Control.SIZE_EXPAND_FILL;ui.content.add_child(middle);middle.size=Vector2(ui.size.x-48,ui.size.y-130);ui.battle_row=middle
	if not is_instance_valid(ui.board):
		ui.board=preload("res://battle_board.gd").new();ui.board.preferences=ui.preferences;ui.board.portraits=ui.portraits;ui.board.name="BattleBoard";ui.board.deployment_ui=ui;ui.add_child(ui.board);ui.move_child(ui.board,0);ui.board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ui.memory.key(ui.board,"board");ui.board.cell_clicked.connect(ui.on_cell.bind(true));ui.board.cancel_requested.connect(cancel_selection);ui.board.deployment_assigned.connect(ui.deployment_assigned);ui.board.unit_hovered.connect(inspect_hover.bind(ui.board))
	left_panel=preload("res://floating_panel.gd").new();left_panel.viewport_bounds=true;middle.add_child(left_panel)
	left_panel.configure(ui.preferences,"battle_actor_b","行動者 / コマンド",actor_panel_rect())
	right_panel=preload("res://floating_panel.gd").new();right_panel.viewport_bounds=true;middle.add_child(right_panel)
	right_panel.configure(ui.preferences,"battle_target_b","対象 / 効果",target_panel_rect())
	for panel in [left_panel,right_panel]:
		panel.grid_columns=clampi(int(ui.preferences.config.get_value("battle","panel_columns",2)),2,5)
		panel.columns_changed.connect(set_panel_columns)
	dock=left_panel
	tools=HBoxContainer.new();tools.name="BattleTools";middle.add_child(tools)
	var guidance=Control.new();guidance.name="CameraGuideRegion";guidance.mouse_filter=Control.MOUSE_FILTER_IGNORE;middle.add_child(guidance)
	var hint_chip=PanelContainer.new();hint_chip.name="CameraGuideChip";hint_chip.mouse_filter=Control.MOUSE_FILTER_IGNORE
	hint_chip.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_XS))
	guidance.add_child(hint_chip)
	camera_hint=l(hint_chip,preload("res://battle_board.gd").CAMERA_HINT)
	camera_hint.name="BattleCameraHint";camera_hint.mouse_filter=Control.MOUSE_FILTER_IGNORE
	camera_hint.autowrap_mode=TextServer.AUTOWRAP_OFF
	camera_hint.add_theme_font_size_override("font_size",Tokens.FONT_SM)
	camera_hint.add_theme_color_override("font_color",Tokens.INK)
	camera_hint.add_theme_color_override("font_shadow_color",Color.TRANSPARENT)
	ui.battle_header=PanelContainer.new();ui.battle_header.name="BattleTurnFooter";ui.battle_header.mouse_filter=Control.MOUSE_FILTER_STOP
	ui.battle_header.add_theme_stylebox_override("panel",Tokens.surface_box())
	ui.battle_header.z_index=1
	middle.add_child(ui.battle_header)
	last_actor="";last_action_count=-1;action_menu=true;item_list=false;selected_cell=-1
	deployment_footer=PanelContainer.new();deployment_footer.name="DeploymentFooter";deployment_footer.mouse_filter=Control.MOUSE_FILTER_STOP
	deployment_footer.add_theme_stylebox_override("panel",Tokens.surface_box())
	deployment_footer.z_index=1
	middle.add_child(deployment_footer)
	var deploy_row=HBoxContainer.new();deploy_row.name="DeploymentFooterRow";deploy_row.size_flags_horizontal=Control.SIZE_EXPAND_FILL;deploy_row.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	deploy_row.add_theme_constant_override("separation",Tokens.SPACE_MD)
	deployment_footer.add_child(deploy_row)
	deployment_party_button=local(deploy_row,"パーティ情報",ui.mock_shell.toggle_character)
	deployment_party_button.name="DeploymentPartyButton"
	deployment_party_button.set_meta("base_variation",&"ActionButton")
	deployment_party_button.theme_type_variation=&"ActionButton"
	Tokens.apply_button_preset(deployment_party_button,"md")
	ui.memory.key(deployment_party_button,"battle_footer_party")
	deployment_instructions=Label.new();deployment_instructions.name="DeploymentInstructions"
	deployment_instructions.size_flags_horizontal=Control.SIZE_EXPAND_FILL;deployment_instructions.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	deployment_instructions.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	deployment_instructions.max_lines_visible=2
	deployment_instructions.add_theme_font_size_override("font_size",18)
	deployment_instructions.add_theme_constant_override("line_spacing",0)
	deployment_instructions.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	deployment_instructions.mouse_filter=Control.MOUSE_FILTER_PASS
	deployment_instructions.add_theme_color_override("font_color",Tokens.INK)
	var notes=VBoxContainer.new()
	notes.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	notes.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	notes.add_theme_constant_override("separation",0)
	deploy_row.add_child(notes)
	notes.add_child(deployment_instructions)
	deployment_formation=Label.new()
	deployment_formation.name="DeploymentFormationStatus"
	deployment_formation.clip_text=true
	deployment_formation.add_theme_font_size_override("font_size",18)
	deployment_formation.add_theme_color_override("font_color",Tokens.INK)
	notes.add_child(deployment_formation)
	var formation_badge=HelpBadge.attach(deploy_row,"配置と陣形リンク（黄色の破線）","・味方をドラッグするか、キャラ→マスの順にクリックして配置を変更できます。\n・金色の護衛候補を選び、金枠の空きマスに置きます。\n・味方同士を結ぶ黄色の破線は『陣形』の成立を示し、前衛・後衛の連携やポーターの陣形強化スキルの対象になります。","HelpDeploymentFormation")
	formation_badge.help_visible.connect(ui.board.show_formation_help)
	deployment_actions=HBoxContainer.new();deployment_actions.name="DeploymentActions";deployment_actions.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	deployment_actions.add_theme_constant_override("separation",Tokens.SPACE_SM)
	deploy_row.add_child(deployment_actions)
	party_overlay=PanelContainer.new();party_overlay.name="BattlePartyOverlay";party_overlay.mouse_filter=Control.MOUSE_FILTER_STOP
	party_overlay.add_theme_stylebox_override("panel",Tokens.box(Tokens.SURFACE))
	party_overlay.z_index=25;party_overlay.hide()
	middle.add_child(party_overlay)
	ui.board.party_overlay=party_overlay
	# Control input follows sibling order, independently of drawing z_index.
	middle.move_child(left_panel,-1);middle.move_child(right_panel,-1);middle.move_child(party_overlay,-1)
	_layout_sig=[]
	resize()
func layout_camera_guide():
	var region=Grid.cell_rect(ui.size,2,8,3,1)
	var chip: PanelContainer=camera_hint.get_parent()
	var guide: Control=chip.get_parent()
	guide.clip_contents=true
	camera_hint.autowrap_mode=TextServer.AUTOWRAP_OFF
	var chip_size=chip.get_combined_minimum_size()
	# Allow one more board column before wrapping the zoom instruction.
	if chip_size.x>region.size.x:region=Grid.cell_rect(ui.size,2,8,4,1)
	Grid.place(guide,region)
	if chip_size.x>region.size.x:
		camera_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		chip_size=Vector2(region.size.x,minf(region.size.y,chip.get_combined_minimum_size().y))
	else:
		chip_size.y=minf(chip_size.y,region.size.y)
	chip.position=Vector2(0.0,maxf(0.0,region.size.y-chip_size.y-float(Tokens.SPACE_SM)))
	chip.size=chip_size
func resize(force:=true):
	if not is_instance_valid(left_panel) or not is_instance_valid(ui.board) or ui.board.is_queued_for_deletion() or middle.size.x<100:return
	var strip_id: int=ui.deployment_party_strip.get_instance_id() if is_instance_valid(ui.deployment_party_strip) else 0
	var sig=[ui.size,middle.global_position,middle.size,left_panel.size,right_panel.size,deployment_layout,ui.board.get_instance_id(),strip_id,ui.battle_header.get_child_count()]
	if not force and _layout_sig==sig:return
	_layout_sig=sig
	# Keep movable panels inside the middle eight rows between header (y=0..1) and footer (y=9..10).
	var central=Grid.cell_rect(ui.size,0,1,10,8)
	for panel in [left_panel,right_panel]:
		panel.reserved_top=central.position.y
		panel.reserved_bottom=ui.size.y-central.end.y
	if deployment_layout:
		deployment_workspace.layout();return
	ui.board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	ui.board.position=Vector2.ZERO
	ui.board.size=ui.size
	ui.board.battle_play_width=maxf(1.0,ui.size.x-left_panel.size.x-right_panel.size.x-64.0)
	layout_camera_guide()
	Grid.place(ui.battle_header,Grid.cell_rect(ui.size,0,9,10,1))
	var queue_scroll=ui.battle_header.find_child("TurnOrderViewport",true,false)
	if queue_scroll!=null:
		# The transparent host follows the footer. Anchor the interactive list to the playfield.
		queue_scroll.global_position=Vector2(ui.size.x*.2+8,central.position.y+8)
		queue_scroll.size.x=ui.board.turn_order_width(ui.size.x)
	var order=ui.battle_header.find_child("TurnOrderControls",true,false)
	if order!=null:order.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	ui.board.deployment_bottom_limit=0.0
	ui.board.update_camera()
	left_panel.place_regions(ui.size,Grid.cell_rect(ui.size,0,1,2,8),Grid.cell_rect(ui.size,0,1,2,3),Grid.cell_rect(ui.size,0,4,2,5),Rect2(),true)
	right_panel.place_regions(ui.size,Grid.cell_rect(ui.size,8,1,2,8),Grid.cell_rect(ui.size,8,4,2,4),Grid.cell_rect(ui.size,8,1,2,3),Grid.cell_rect(ui.size,8,8,2,1),true)
	for panel in [left_panel,right_panel]:
		panel.z_index=10
	if is_instance_valid(party_overlay):
		party_overlay.z_index=25
		middle.move_child(party_overlay,-1)
		Grid.place(party_overlay,Grid.cell_rect(ui.size,0,1,2,8))
	Grid.place(tools,Grid.cell_rect(ui.size,6,1,2,1))

# Only the accepted act request owns this message. Forecast and playback
# remain driven by their existing states, including the immediate path.
func show_submission(request: Dictionary):
	var kind=request.get("kind","")
	var title="手番終了" if kind=="action_end_turn" else command_name()
	submission_text=title+"を処理中"
	if kind=="action_move" and request.get("target")!=null:
		submission_text+="　"+coord(int(request.target))
	invalidate_hover()
	if live_board():
		ui.board.move_hint=false
		ui.board.targeting=false
		ui.board.inspected_enemy=""
		ui.board.update_state(ui.data,{},"","",[])
		if kind=="action_move" and request.get("target")!=null:ui.board.submitted_cell=int(request.target)
	show_submission_panels()
	if ui.tutorial_guide!=null:ui.tutorial_guide.sync_battle_status()

func show_submission_panels():
	left_panel.find_child("DragHandle",true,false).text=submission_text.get_slice("　",0)+"  ⋮"
	if not is_instance_valid(target_box):return
	ui.clear(target_box);ui.clear(decision_footer);ui.clear(person_box)
	person_box.remove_meta("inspected_unit")
	l(target_box,submission_text).name="ActionAvailability"
	var message=ui.battle_header.find_child("BattleActionMessage",true,false)
	if message!=null:message.text="";message.tooltip_text=""

func render():
	if ui.locked and not submission_text.is_empty():
		show_submission_panels()
		return
	submission_text=""
	var opening=false

	var s=ui.state();var phase=ui.data.get("presentation");var a=acting()
	if not (phase is Dictionary) and not ui.presenting:queue_at_start=ui.data.get("queue",[]).duplicate(true)
	var ap_state: Array=ap_action_state()
	if not s.get("deploying",false) and s.get("result")==null and not ui.presenting and not phase is Dictionary and (a.get("id","")!=last_actor or int(s.get("actions",0))!=last_action_count or ap_state!=last_ap_action_state):
		opening=true
		clear_comparison()
		expanded_menu="";item_list=false;skill_list=false;action_menu=true;selected_cell=-1;selected_enemy="";inspected_uid="";inspection_pinned=false;range_reference=false;ui.invalidate_preview();last_actor=str(a.get("id",""));last_action_count=int(s.get("actions",0));last_ap_action_state=ap_state
		if not control_actor().is_empty():ui.memory.request_focus("command_attack")
	if ui.command=="orders" and not can_choose_order():action_menu=true
	# Orders spend the gauge without advancing the actor or action counter.
	if ui.data.get("orders",{}).has(ui.command) and s.get("commandGauge",0)==-1:action_menu=true
	if s.get("result")!=null or phase is Dictionary or ui.presenting:clear_inspection()
	var deploying=bool(s.get("deploying",false))
	deployment_instructions.visible=deploying
	camera_hint.add_theme_color_override("font_color",Tokens.INK)
	camera_hint.add_theme_color_override("font_shadow_color",Color.TRANSPARENT)
	if deploying!=deployment_layout:
		deployment_layout=deploying
		if not deploying:deployment_workspace.restore()
		for pair in [[left_panel,"deployment_ally" if deploying else "battle_actor_b",actor_panel_rect()], [right_panel,"deployment_enemy" if deploying else "battle_target_b",target_panel_rect()]]:
			var panel=pair[0];panel.layout_key=pair[1]
			panel.restore_rect(pair[2])
	var panel_title="行動者 / コマンド"
	if deploying:panel_title="配置する味方"
	elif ui.presenting or phase is Dictionary:panel_title="処理中・入力不可"
	elif ui.preview_pending and ui.pending!=null:panel_title=forecast_status()
	left_panel.find_child("DragHandle",true,false).text=panel_title+"  ⋮"
	right_panel.find_child("DragHandle",true,false).text="敵の情報  ⋮" if deploying else "対象 / 効果  ⋮"
	deployment_footer.visible=deploying;deployment_actions.visible=deploying;ui.battle_header.visible=not deploying
	ui.clear(deployment_actions)
	if is_instance_valid(deployment_party_button):
		deployment_party_button.name="BattleFooterPartyButton" if deploying else "DeploymentPartyButton"
	if deploying and phase==null and not ui.engine.disconnected:
		party_overlay_open=false
		if is_instance_valid(party_overlay):party_overlay.hide()
		ui.clear(ui.battle_header)
		selection_snapshot={}
		tools.hide()
		render_actor(a)
		render_deployment()
		update_board()
		deployment_workspace.render()
		ui.board.inspected_enemy=""
		refresh_hover()
		return
	update_board()
	render_actor(a)
	var selecting=not deploying and not ui.presenting and phase==null and s.get("result")==null and not ui.engine.disconnected and not range_reference
	var reuse=selecting and not opening and is_same(selection_snapshot,ui.data) and selection_size==ui.size
	if reuse:
		update_resource_preview(left_info,a)
		ui.clear(target_box)
		ui.clear(decision_footer)
		if expanded_menu.is_empty() and previous_menu.is_empty():
			for kind in buttons:
				var selected=command_selected(kind)
				if buttons[kind].get_meta("selected",false)!=selected:
					ui.mark_selected(buttons[kind],selected)
		else:
			ui.clear(bottom_commands)
			render_bottom_commands()
	else:
		build_panels(s,phase,a,deploying)
	var message=ui.battle_header.find_child("BattleActionMessage",true,false)
	if message!=null:
		message.text=str(phase.get("label","")) if phase is Dictionary else str(ui.notice)
		if message.text.is_empty() and s.get("result")==null and not deploying and ui.pending==null and not ui.presenting:
			message.text="移動先を選択" if ui.command=="action_move" and not action_menu else "対象を選択" if ui.board.targeting else ""
			if ui.command=="action_skill" and ui.data.get("skill")=="陣形強化" and not action_menu and not skill_list:message.text=formation_caption()
		message.tooltip_text=message.text if phase is Dictionary or not ui.notice.is_empty() else ""
		message.mouse_filter=Control.MOUSE_FILTER_PASS if not message.tooltip_text.is_empty() else Control.MOUSE_FILTER_IGNORE
	var trial_card=right_panel.body.get_node_or_null("HardThreatCard")
	if is_instance_valid(trial_card) and (s.has("accuracyTrial") or s.get("hardThreat",{}).get("poisonFog",false)):
		# Trial controls must not push the current decision below the fold.
		trial_card.visible=(selecting and action_menu) or (s.has("accuracyTrial") and s.get("result")!=null)
	selection_snapshot=ui.data if selecting else {}
	selection_size=ui.size
	previous_menu=expanded_menu
	if not deploying:
		refresh_campaign_threat(s)
		if s.get("result")!=null:party_overlay_open=false
		if not reuse:render_party_overlay()
		render_person()
	if ui.engine.disconnected:l(command_box,"接続が終了しました",true)
	elif phase is Dictionary:render_presentation(phase)
	elif s.get("deploying",false):render_deployment()
	elif s.get("result")!=null:render_result()
	elif range_reference:render_reference()
	elif not action_menu and not item_list and not skill_list:presentation_action={};render_target()
	if deploying:
		deployment_workspace.render()
		update_board()
	if selecting and action_menu and target_box.get_child_count()==0 and not inspection_pinned:
		var guidance=l(target_box,command_guidance())
		guidance.name="BattleTargetAwaitingCommand"
		guidance.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		sync_move_hint(ui.board.aim_cell)
		guidance.add_theme_color_override("font_color",Tokens.MUTED_INK)
	refresh_hover();resize()
func build_panels(s,phase,a,deploying):
	ui.clear(ui.battle_header);ui.clear(tools);ui.clear(left_panel.body);ui.clear(left_panel.lower);ui.clear(right_panel.body);ui.clear(right_panel.lower);ui.clear(right_panel.footer)
	render_queue()
	tools.visible=not deploying;tools.mouse_filter=Control.MOUSE_FILTER_IGNORE
	if ui.data.get("trial") is Dictionary:
		var end=b(tools,"試用終了",ui.act.bind("endTrial",[]),ui.presenting);end.name="EndTrial";Tokens.apply_button_preset(end,"md_lg")

	tools.tooltip_text=preload("res://battle_board.gd").CAMERA_HINT
	left_panel.visible=deploying or s.get("result")==null or phase is Dictionary or ui.engine.disconnected
	var processing=ui.presenting or phase is Dictionary or a.get("side")!="ally"
	left_panel.modulate.a=.72 if processing and not deploying else 1.0
	left_panel.section_with_handle.set_meta("ui_region","BattleActorInfoRegion")
	left_info=left_panel.body;left_info.name="BattleActorInfo"
	if a.get("side")=="ally":
		combat_portrait(left_info,a)
		combat_resources(left_info,a)
		var ap: Dictionary=ap_view()
		if not ap.is_empty() and ap.get("actorId")==a.get("id") and not deploying:
			var meter=preload("res://battle_ap_meter.gd").new()
			meter.setup(int(ap.current),int(ap.max),int(ap.recovery),str(ap.terrain) if ap.get("terrain")!=null else "",int(ap.get("lineBonus",0)))
			left_info.add_child(meter)
			update_resource_preview(left_info,a)
		var battle_stats=ui.row(left_info)
		ElementBadges.add(battle_stats,str(a.get("element","none")),28)
		battle_stats.tooltip_text=""
		var speed=l(battle_stats,"SPD %s" % _format_number(float(a.get("agi",0))))
		speed.mouse_filter=Control.MOUSE_FILTER_STOP
		speed.tooltip_text="行動速度。高いほど次の手番が早く回ります。"
		HelpBadge.attach(battle_stats,"SPDと重量（Wt）","SPDが高いほど手番が早く回ります。引き受けた分も含めてWtがSTRを超えると、SPDは半分になります。\n戦闘不能の仲間の装備・荷物は、次の戦闘から行動できる仲間全員で均等に分担します。死亡すると遺体1人につき10 Wtが加わり、荷物をすべて渡しても埋葬まで残ります。\n敵味方の装備は行動順カードから確認できます。","HelpBattleStats",24)
		if a.has("carriedWeight"):
			var carried := float(a.get("carriedWeight",0))+float(a.get("fallenWeightShare",0))
			var limit := float(a.get("weightLimit",0))
			var weight=l(battle_stats,PartyLoad.caption(carried,limit,a.get("fallenWeightShare",0),"\n"))
			weight.mouse_filter=Control.MOUSE_FILTER_STOP
			weight.tooltip_text="所持重量 / STR上限。上限を超えると行動速度が半減します。"
			if bool(a.get("overburdened",false)) or (limit>0.0 and carried>limit):
				weight.add_theme_color_override("font_color",Tokens.DANGER)
	left_panel.lower_scroll.name="BattleCommandRegion"
	left_panel.lower_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_RESERVE
	bottom_commands=left_panel.lower;bottom_commands.name="ActorCommands"
	if not deploying:render_bottom_commands()
	actor_box=left_info;command_box=left_info
	right_panel.section_with_handle.set_meta("ui_region","BattlePersonInfoRegion")
	person_box=VBoxContainer.new();person_box.name="BattlePersonInfo";right_panel.lower.add_child(person_box)
	right_panel.body_scroll.set_meta("ui_region","DecisionContentRegion")
	target_box=VBoxContainer.new();target_box.name="DecisionContent";right_panel.body.add_child(target_box);right_panel.body.move_child(target_box,0)
	decision_footer=right_panel.footer
	if s.has("hardThreat") and (not s.has("field") or s.hardThreat.active):
		render_hard_threat(s)

static func road_poison_damage(u: Dictionary) -> int:
	return maxi(1,floori(float(u.get("max",0))/10.0))

static func lethal_road_poison_units(s: Dictionary) -> Array:
	var result: Array=[]
	for u in s.get("units",[]):
		if u.get("side")=="ally" and int(u.get("hp",0))>0 and bool(u.get("roadPoison",false)):
			if int(u.get("hp",0))<=road_poison_damage(u):result.append(u)
	return result

static func collapse_history_log(entries: Array) -> Array[String]:
	var lines: Array[String]=[]
	var i:=0
	while i<entries.size():
		var text:=str(entries[i])
		if text.ends_with("は防御。"):
			var count:=1
			while i+count<entries.size() and str(entries[i+count])==text:count+=1
			lines.append("%s（連続%d回）" % [text,count] if count>1 else text)
			i+=count
		else:
			lines.append(text)
			i+=1
	return lines

func open_history():
	ui.dialog.open("戦闘履歴",func(body,actions):
		var raw: Array=[]
		for entry in ui.state().get("log",[]):raw.append(ui.display_log(str(entry)))
		var collapsed:=collapse_history_log(raw)
		for line in collapsed.slice(-40):l(body,line)
		ui.local_button(actions,"閉じる",ui.dialog.close),Callable(),Rect2(),preload("res://window_grid.gd").compact_modal_grid())
func porter_turn() -> bool:
	return control_actor().get("job")=="job_porter"

func finish_caption() -> String:
	var s=ui.state()
	return "結果を確認" if s.has("defense") or s.has("rescue") or s.has("beacon") else "戦闘を終えて街道へ"

func command_guidance() -> String:
	if porter_turn():return "ポーターは通常攻撃できません。敵をクリックで調べる。"
	if not ui.data.get("choices",{}).get("action_attack",[]).is_empty():
		return "射程内の敵にカーソルを合わせて攻撃予測"
	return "左のコマンドで行動を選択"

func sync_move_hint(cell: int):
	if not live_board() or not ui.board.move_hint or not action_menu:return
	var guidance=target_box.find_child("BattleTargetAwaitingCommand",false,false)
	var hint=ui.board.move_hint_text(cell)
	if is_instance_valid(guidance):
		guidance.text=hint if not hint.is_empty() else command_guidance()
	elif inspection_pinned and inspected_uid.is_empty():
		var pinned=person_box.find_child("EmptyCellHint",false,false)
		if is_instance_valid(pinned):
			if cell<0:hint=ui.board.move_hint_text(selected_cell)
			pinned.text=hint if not hint.is_empty() else "このマスに人物はいません。"

func update_board():
	if not ui.board.move_aim_changed.is_connected(sync_move_hint):ui.board.move_aim_changed.connect(sync_move_hint)
	ui.board.reference_mode=range_reference
	ui.board.move_hint=action_menu and not range_reference and not playing_result() and not ui.state().get("deploying",false) and control_actor().get("side")=="ally"
	ui.board.targeting=not playing_result() and not (ui.command=="action_skill" and ui.data.get("skill")=="陣形強化") and not (action_menu or skill_list or item_list or range_reference) and ui.command in ["action_attack","action_skill"]
	ui.board.update_state(ui.data,reference_preview if range_reference else ui.preview,ui.command,ui.selected if ui.state().get("deploying",false) else "",ui.chosen,str(control_actor().get("id","")))
func control_actor() -> Dictionary:
	# The committed engine state owns player input. Presentation actors and
	# inspected targets are display-only and must never become input owners.
	if ui.state().get("deploying",false) or ui.state().get("result")!=null or ui.presenting or ui.data.get("presentation") is Dictionary or ui.engine.disconnected:
		return {}
	var actor=unit(ui.state().get("actor"))
	return actor if actor.get("side")=="ally" and float(actor.get("hp",0))>0.0 else {}
func render_actor(a: Dictionary):
	var owner=control_actor()
	var caption="戦闘"
	if ui.state().get("deploying",false):caption="配置"
	elif not owner.is_empty():caption="操作中：%s" % owner.name
	elif not ui.engine.disconnected and ui.state().get("result")==null:
		if a.get("side")=="enemy":caption="敵の行動中"
		elif ui.presenting or ui.data.get("presentation") is Dictionary:caption="行動処理中"
	ui.header.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ui.header.add_theme_font_size_override("font_size", Tokens.FONT_HEADING)
	ui.header.text=caption
	ui.header.tooltip_text=caption+"\n"+preload("res://battle_board.gd").CAMERA_HINT
static func campaign_threat_readout(s: Dictionary, data_dict: Dictionary, show_detail: bool) -> String:
	var ht: Dictionary = s.get("hardThreat", {})
	if ht.is_empty() or not bool(ht.get("campaign", false)):
		return ""
	if not bool(ht.get("active", false)):
		if show_detail and str(ht.get("resolved", "")) == "interrupted":
			return "阻止成立：詠唱を解除"
		return ""
	if not show_detail:
		return ""
	var raw=data_dict.get("escapePreview")
	if not raw is Dictionary:return ""
	var escape: Dictionary=raw
	if escape.get("castRank")==null or escape.get("actorRank")==null:
		return "着弾との先後は予測範囲外・未確定"
	if not escape.get("actorBeforeCast",false):
		return "着弾が先：現在の手番では退避不可"
	var safe: Array[String]=[]
	for cell in escape.get("safeCells",[]):
		safe.append(preload("res://battle_text.gd").coord(int(cell)))
	var detail: String
	if safe.is_empty():
		detail="安全な退避先なし" if escape.get("inThreatCells",false) else "範囲外だが安全移動先なし"
	else:
		detail=("要退避：安全マス%d箇所（例：%s）" if escape.get("inThreatCells",false) else "範囲外：移動可能安全マス%d箇所（例：%s）") % [safe.size(),"・".join(safe.slice(0,3))]
	if escape.get("canCancel",false):
		var rope=escape.get("cancelCandidates",[]).any(func(candidate):return candidate.get("kind")=="action_caltrops")
		detail+=(" ／ 遅延・中断候補あり（命中・実効果で未確定）" if rope else " ／ 中断候補あり（命中等で未確定）")
	return detail

func refresh_campaign_threat(s: Dictionary):
	var readout=right_panel.body.find_child("CampaignThreatReadout",true,false)
	if not is_instance_valid(readout):return
	var show_detail=ui.presenting or ui.data.get("presentation") is Dictionary or (not action_menu and ui.command in ["action_move","action_skill","action_stun_grenade","action_caltrops"])
	readout.text=campaign_threat_readout(s,ui.data,show_detail)
	readout.visible=not readout.text.is_empty()

# Already computed by the single native CT projection. No client-side
# pathfinding or guarantee that an earlier turn can actually evade.
static func campaign_threat_targets(data_dict: Dictionary) -> String:
	var groups={"before":PackedStringArray(),"after":PackedStringArray(),"unknown":PackedStringArray()}
	for member in data_dict.get("threatTargets",[]):
		if not member is Dictionary:continue
		var timing=str(member.get("timing","unknown"))
		if not groups.has(timing):timing="unknown"
		var rank=member.get("rank")
		var entry=str(member.get("name",""))+(" #%d" % int(rank) if rank!=null else "")
		if not entry.is_empty():groups[timing].append(entry)
	var lines=PackedStringArray()
	for timing in ["after","before","unknown"]:
		if groups[timing].is_empty():continue
		var caption={"after":"着弾が先","before":"着弾前に手番あり","unknown":"先後未確定"}[timing]
		lines.append(caption+"："+ "・".join(groups[timing]))
	return "\n".join(lines)

func render_hard_threat(s: Dictionary) -> void:
	var responses: Dictionary=ui.data.get("hardThreat",{})
	var forecast: Dictionary=responses.get("default",{})
	var ink=Color("#685020")
	var card=PanelContainer.new();card.name="HardThreatCard"
	card.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_SM))
	right_panel.body.add_child(card);right_panel.body.move_child(card,0)
	var box=VBoxContainer.new();card.add_child(box);box.name="HardThreatPanel"
	box.add_theme_constant_override("separation",Tokens.SPACE_SM)
	var fog:bool=s.get("hardThreat",{}).get("poisonFog",false)
	var title=l(box,"◆1 毒霧の予告" if fog else "予兆 ◆1　確定着弾")
	title.add_theme_color_override("font_color",ink)
	if fog and ui.data.get("poisonFog") is Dictionary:render_poison_cost(box)
	if s.get("hardThreat",{}).get("campaign",false):
		title.text=preload("res://battle_text.gd").threat_rank_label(ui.data)+"　斜線のマスに着弾" if s.hardThreat.active else "詠唱終了"
		var targets=campaign_threat_targets(ui.data) if s.hardThreat.active else ""
		if not targets.is_empty():
			var target_label=l(box,"危険範囲内の味方（予測）\n"+targets)
			target_label.name="CampaignThreatTargets"
			target_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			target_label.add_theme_font_size_override("font_size",Tokens.FONT_SM)
			if ui.data.get("threatTargets",[]).any(func(u):return u.get("timing")=="after"):target_label.add_theme_color_override("font_color",Tokens.DANGER)
		var readout: Label = l(box, "")
		readout.name = "CampaignThreatReadout"
		readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		readout.hide()
		return
	var scenario="accuracy-trial" if s.has("accuracyTrial") else "poison-field" if fog else "hard-threat"
	var config: Dictionary=s.get("accuracyTrial",{})
	var retry=b(box,"毒霧戦をやり直す" if fog else "難所試作をやり直す",func(): ui.update({"op":"reset","scenario":scenario,"accuracyPolicy":config.get("policy"),"accuracyCase":config.get("index")}),ui.presenting);retry.name="HardThreatRetry"
	if not config.is_empty():render_accuracy_trial(box,config)
	if forecast.get("cells",[]).is_empty():
		title.text="◆1 中断済み" if forecast.get("outcome")=="interrupted" else "◆1 解決済み"
		return
	var info=l(box,hard_threat_text(ui.preview.get("hardThreat",forecast)));info.name="HardThreatForecast"
	info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	if fog:return
	var controls=ui.row(box)
	var actor=acting()
	if actor.get("side")!="ally" or ui.presenting:return
	for entry in [["action_trial_delay","遅延（1回）","canDelay"],["action_trial_interrupt","中断（残り%d）" % int(s.hardThreat.interrupts),"canInterrupt"]]:
		var kind: String=entry[0]
		var enabled: bool=forecast.get(entry[2],false)
		var response: Dictionary=responses.get(kind,{})
		var button=b(controls,entry[1],func(): ui.update({"op":"act","kind":kind,"target":forecast.caster,"presentation":true}),not enabled)
		button.name=kind
		button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		if not enabled:continue
		button.mouse_entered.connect(func(): set_hard_threat_hover(response,info))
		button.mouse_exited.connect(func(): set_hard_threat_hover(ui.preview.get("hardThreat",forecast),info))
		button.focus_entered.connect(func(): set_hard_threat_hover(response,info))
		button.focus_exited.connect(func(): set_hard_threat_hover(ui.preview.get("hardThreat",forecast),info))
func render_accuracy_trial(box: VBoxContainer, config: Dictionary) -> void:
	var policy: String=config.get("policy","flat")
	var index: int=config.get("index",0)
	var weather="濃霧" if config.get("weather")=="fog" else "晴天"
	var name_policy="A：80%固定" if policy=="flat" else "B：状況別"
	var title=l(box,"命中比較 %d/3・%s / %s" % [index+1,weather,name_policy]);title.name="AccuracyTitle"
	var guide=l(box,"通常攻撃と足払いを比較。切替で同じ初期盤面に戻ります。")
	guide.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var row=ui.row(box)
	var toggle=b(row,"Bへ切替" if policy=="flat" else "Aへ切替",func(): ui.update({"op":"reset","scenario":"accuracy-trial","accuracyPolicy":"situational" if policy=="flat" else "flat","accuracyCase":index}),ui.presenting)
	toggle.name="AccuracyPolicy";toggle.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var next=b(row,"次の条件",func(): ui.update({"op":"reset","scenario":"accuracy-trial","accuracyPolicy":policy,"accuracyCase":(index+1)%3}),ui.presenting)
	next.name="AccuracyNext";next.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	for attempt in config.get("last",[]):
		var result=l(box,"%s：%s（%d%%）" % [target_name(attempt.target),"成功" if attempt.hit else "外れ",int(attempt.percent)])
		result.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
func hard_threat_text(forecast: Dictionary) -> String:
	if forecast.get("outcome")=="interrupted":return "中断で◆1と着弾マスが消える"
	var earlier: Array=forecast.get("earlier",[])
	if not earlier.is_empty():return "◆1より先へ：%s（着弾マスは同じ）" % "、".join(earlier)
	var parts: PackedStringArray=[]
	for impact in forecast.get("impacts",[]):
		parts.append("%s HP %d→%d" % [impact.recipient,impact.hpBefore,impact.onHitHp])
	var text_="今の配置で発動（命中100%%）：%s" % ("着弾マスに味方なし" if parts.is_empty() else " ／ ".join(parts))
	if ui.state().get("hardThreat",{}).get("poisonFog",false) and not parts.is_empty():text_+="\n毒になると、次の3回の行動前にHPが減る。"
	return text_
func set_hard_threat_hover(forecast: Dictionary, label: Label) -> void:
	if not is_instance_valid(label) or label.is_queued_for_deletion():return
	label.text=hard_threat_text(forecast)
	if live_board():ui.board.set_hard_trial_hover(forecast)
func queue_entries() -> Array:
	var entries=[]
	var presenting=ui.data.get("presentation") is Dictionary or ui.presenting
	if presenting and not acting().is_empty():entries.append({"unit":acting(),"label":""})
	var queue_=ui.data.get("queue",[])
	for index in range(queue_.size()):
		if presenting and index==0 and queue_[index].id==acting().get("id"):continue
		var u=unit(queue_[index].id)
		if not u.is_empty() and u.get("hp",0)>0:entries.append({"unit":u,"label":"次回スキップ" if queue_[index].get("skip",false) else ("予兆#%d" % int(queue_[index].queuedAttack) if ui.state().get("hardThreat",{}).get("campaign",false) else "◆1 詠唱攻撃") if queue_[index].has("queuedAttack") else ""})
	return entries
func queue_marker(index: int, entry: Dictionary, animating: bool) -> String:
	# Do not label the outgoing card (or the card sliding into place) as the
	# stable turn. The queue includes skipped turns and repeated unit IDs.
	if animating:return ""
	if entry.label.begins_with("予兆#"):return entry.label
	if entry.label.begins_with("◆"):return "◆1"
	if index==0:return "今"
	if index==1:return "次・休み" if not entry.label.is_empty() else "次"
	return "休み" if not entry.label.is_empty() else ""
func open_order_details():
	HelpBadge.dismiss()
	ui.dialog.open("順番詳細",func(body,actions):
		var first_turns=ui.data.get("allyFirstTurns",{})
		if not first_turns.get("entries",[]).is_empty():
			l(body,"味方の最初の行動順（現在の盤面・CTが続く場合の予測）").name="FirstTurnHeading"
			for turn in first_turns.entries:
				var rank=turn.get("rank")
				var caption="第%d枠" % int(rank) if turn.get("status")=="predicted" and rank!=null else "%d枠外" % int(first_turns.get("limit",128)) if turn.get("status")=="outside" else "予測不能"
				l(body,"%s：%s" % [str(turn.get("name",turn.id)),caption]).name="FirstTurn_"+str(turn.id)
		for index in range(queue_entries().size()):
			var entry=queue_entries()[index];var u=entry.unit
			var line=l(body,"%d. %s / %s%s" % [index+1,str(u.name),"味方" if u.side=="ally" else "敵"," / "+entry.label if not entry.label.is_empty() else ""])
			line.name="OrderDetail_"+str(index)
		local(actions,"閉じる",ui.dialog.close),Callable(),Rect2(),preload("res://window_grid.gd").compact_modal_grid())
func fit_turn_order(band: VBoxContainer):
	# A wrapped name may need more than one row. Keep the sixth animation card clipped.
	var count=mini(QUEUE_VISIBLE,band.get_child_count())
	if count>0:
		var last=band.get_child(count-1)
		band.get_parent().size.y=last.position.y+last.size.y

func render_queue():
	var line=ui.row(ui.battle_header);line.name="TurnOrderControls";line.size_flags_horizontal=Control.SIZE_EXPAND_FILL;line.size_flags_vertical=Control.SIZE_SHRINK_CENTER;line.add_theme_constant_override("separation",Tokens.SPACE_MD)
	battle_party_button=local(line,"パーティ情報",toggle_party_overlay)
	battle_party_button.name="BattleFooterPartyButton"
	battle_party_button.set_meta("base_variation",&"ActionButton")
	Tokens.apply_button_preset(battle_party_button,"md")
	ui.mark_selected(battle_party_button,party_overlay_open)
	ui.memory.key(battle_party_button,"battle_footer_party")
	var ap: Dictionary=ap_view()
	if not ap.is_empty() and ui.state().get("result")==null and not ui.state().get("deploying",false):
		var end=b(line,"手番終了（AP%d温存）"%int(ap.current),ui.end_ap_turn,control_actor().is_empty() or not ap_action("action_end_turn").get("available",false))
		end.name="BattleAPEndTurn";Tokens.apply_button_preset(end,"md")
		end.tooltip_text="残りAPを持ち越して、次のユニットへ手番を渡す（AP消費なし）"
		ui.memory.key(end,"battle_ap_end_turn")
	var host=Control.new()
	host.mouse_filter=Control.MOUSE_FILTER_IGNORE
	ui.battle_header.add_child(host)
	var queue_scroll=ScrollContainer.new()
	queue_scroll.name="TurnOrderViewport"
	queue_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	queue_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
	host.add_child(queue_scroll)
	queue_scroll.focus_mode=Control.FOCUS_ALL
	ui.memory.key(queue_scroll,"turn_order")
	var band=VBoxContainer.new()
	band.name="TurnOrder"
	band.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	band.add_theme_constant_override("separation",QUEUE_GAP)
	queue_scroll.add_child(band)
	band.sort_children.connect(fit_turn_order.bind(band))
	# Keep horizontal shortcuts on the vertical timeline. The sixth card
	# belongs to the handoff tween, never to manual scrolling.
	queue_scroll.gui_input.connect(func(event):
		var direction:=0
		if event is InputEventKey and queue_scroll.has_focus() and event.pressed:
			if event.keycode in [KEY_LEFT,KEY_UP]:direction=-1
			if event.keycode in [KEY_RIGHT,KEY_DOWN]:direction=1
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index==MOUSE_BUTTON_WHEEL_LEFT:direction=-1
			if event.button_index==MOUSE_BUTTON_WHEEL_RIGHT:direction=1
		if direction==0:return
		queue_scroll.accept_event()
		if ui.presenting or ui.data.get("presentation") is Dictionary or band.get_child_count()<2:return
		var pitch=int(band.get_child(1).position.y-band.get_child(0).position.y)
		queue_scroll.scroll_vertical+=direction*pitch)
	var available=not ui.state().get("deploying",false) and (ui.state().get("result")==null or ui.data.get("presentation") is Dictionary)
	var entries=queue_entries() if available else []
	var presenting=ui.data.get("presentation") is Dictionary
	queue_scroll.visible=not entries.is_empty()
	# One off-screen successor supplies the vertical handoff animation.
	for index in range(mini(entries.size(),QUEUE_VISIBLE+int(presenting))):
		var entry: Dictionary=entries[index]
		var u=entry.unit
		var marker=queue_marker(index,entry,presenting or ui.presenting)
		var panel=PanelContainer.new();panel.custom_minimum_size.y=QUEUE_ROW_HEIGHT;panel.size_flags_vertical=Control.SIZE_SHRINK_CENTER;panel.name="TurnCard_"+str(index);panel.set_meta("unit_id",u.id);panel.mouse_filter=Control.MOUSE_FILTER_IGNORE;band.add_child(panel)
		panel.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
		panel.tooltip_text=str(u.name)+(" / "+str(entry.label) if not entry.label.is_empty() else "")
		var inspect=Button.new()
		inspect.name="InspectTurnMember"
		inspect.set_meta("read_only",true)
		inspect.tooltip_text=(marker+"： " if not marker.is_empty() else "")+str(u.name)+"の装備とインベントリ"
		if not entry.label.is_empty():inspect.tooltip_text+="\n"+str(entry.label)
		inspect.accessibility_name=inspect.tooltip_text
		inspect.pressed.connect(open_equipment_sheet.bind(str(u.id)))
		panel.add_child(inspect)
		ui.mark_selected(inspect,index==0)
		var row=ui.row(panel);row.mouse_filter=Control.MOUSE_FILTER_IGNORE
		ui.mock_shell.bind_button_text(inspect,row)
		# Faction color belongs to the portrait; the whole card is an inspect button.
		var badge=PanelContainer.new();badge.mouse_filter=Control.MOUSE_FILTER_IGNORE;row.add_child(badge)
		var badge_style=Tokens.box(Tokens.BTN_HOVER if u.side=="ally" else Color("#f0deda"),Color.TRANSPARENT,Tokens.RADIUS_SM,Tokens.SPACE_NONE,0)
		badge.add_theme_stylebox_override("panel",badge_style)
		ui.portrait(badge,u,true,28).mouse_filter=Control.MOUSE_FILTER_IGNORE
		var position_label=l(row,marker)
		position_label.custom_minimum_size.x=24
		position_label.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		position_label.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		position_label.autowrap_mode=TextServer.AUTOWRAP_OFF
		position_label.name="TurnCardPosition"
		position_label.set_meta("live_marker",marker)
		position_label.add_theme_font_size_override("font_size",Tokens.FONT_XS)
		position_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var label=l(row,str(u.name))
		label.name="TurnCardCaption"
		label.add_theme_constant_override("line_spacing",0)
		label.add_theme_font_size_override("font_size",Tokens.FONT_SM)
		label.mouse_filter=Control.MOUSE_FILTER_IGNORE
		label.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var message=l(line,"")
	message.name="BattleActionMessage"
	# Before the HBox assigns width, wrapping can inflate the fixed footer by one row per character.
	message.max_lines_visible=2
	message.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	message.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	message.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	message.add_theme_font_size_override("font_size",Tokens.FONT_SM)
	var all_=local(line,"順番詳細",open_order_details);all_.name="BattleOrderDetails";Tokens.apply_button_preset(all_,"md")
	var history=local(line,"戦闘履歴",open_history);history.name="BattleHistory";history.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;Tokens.apply_button_preset(history,"md")
	if presenting and str(ui.data.presentation.get("action_id",""))==shifted_action:queue_scroll.set_deferred("scroll_vertical",queue_distance)
func toggle_party_overlay():
	if ui.state().get("deploying",false):
		ui.mock_shell.toggle_character()
		return
	party_overlay_open=not party_overlay_open
	render_party_overlay()
	if is_instance_valid(battle_party_button):
		ui.mark_selected(battle_party_button,party_overlay_open)
	resize(true)
	if party_overlay_open and is_instance_valid(party_overlay):
		UiMotion.fade_in(party_overlay,ui,UiMotion.BASE)
func render_party_overlay():
	if not is_instance_valid(party_overlay):return
	ui.clear(party_overlay)
	if not party_overlay_open or ui.state().get("deploying",false):
		party_overlay.hide()
		if is_instance_valid(battle_party_button):ui.mark_selected(battle_party_button,false)
		return
	party_overlay.show()
	party_overlay.add_theme_stylebox_override("panel",Tokens.box(Tokens.SURFACE))
	if is_instance_valid(battle_party_button):ui.mark_selected(battle_party_button,true)
	var body=VBoxContainer.new()
	party_overlay.add_child(body)
	var allies=ui.state().get("units",[]).filter(func(u):return u.get("side")=="ally")
	ui.label_(body,"パーティメンバー     %d / %d" % [allies.size(),int(ui.campaign().get("partyLimit",12))])
	var filter=ui.mock_shell.job_filter(body,party_overlay_job,func(value):
		party_overlay_job=value
		for row in body.find_children("*","Button",true,false):
			if row.has_meta("roster_job"):row.visible=value.is_empty() or row.get_meta("roster_job")==value)
	filter.name="BattlePartyJobFilter"
	var list=ui.scroller(body)
	list.get_parent().name="BattlePartyOverlayScroll"
	list.get_parent().size_flags_vertical=Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",0)
	var inv_by_char=ui.campaign().get("inventoryByCharacter",{})
	for u in allies:
		var uid=str(u.id)
		var button=local(list,"",open_equipment_sheet.bind(uid))
		button.name="BattlePartyMember_"+uid
		button.set_meta("roster_job",str(u.get("job","")))
		button.visible=party_overlay_job.is_empty() or str(u.get("job",""))==party_overlay_job
		button.custom_minimum_size=Vector2(254,88)
		var campaign_member=ui.roster().filter(func(member):return member.id==uid)
		var shown: Dictionary=u
		if not campaign_member.is_empty():
			shown=u.merged({"dead":campaign_member[0].get("dead",false),"corpseWeight":campaign_member[0].get("corpseWeight",0),"rescueHours":campaign_member[0].get("rescueHours")},true)
		var line=ui.mock_shell.roster_member_line(button,shown)
		var info=line.get_node("MemberInfo")
		var inventory=inv_by_char.get(uid,{});var capacity=inventory.get("capacity",{})
		var detail_row=HBoxContainer.new();detail_row.mouse_filter=Control.MOUSE_FILTER_IGNORE;detail_row.add_theme_constant_override("separation",Tokens.SPACE_MD);info.add_child(detail_row)
		var cap_label=Label.new();cap_label.text="%s / %s" % [int(capacity.get("used",0)),int(capacity.get("limit",0)) if capacity.get("limit")!=null else "∞"];cap_label.add_theme_font_size_override("font_size",Tokens.FONT_SM);cap_label.autowrap_mode=TextServer.AUTOWRAP_OFF;cap_label.mouse_filter=Control.MOUSE_FILTER_IGNORE;detail_row.add_child(cap_label)
		if u.has("carriedWeight"):
			var carried := float(u.get("carriedWeight",0))+float(u.get("fallenWeightShare",0))
			var limit := float(u.get("weightLimit",u.get("str",0)))
			if u.get("fallenWeightShare",0)>0:button.custom_minimum_size.y=120
			var wt_label=Label.new();wt_label.text=PartyLoad.caption(carried,limit,u.get("fallenWeightShare",0),"\n");wt_label.add_theme_font_size_override("font_size",Tokens.FONT_SM);wt_label.autowrap_mode=TextServer.AUTOWRAP_OFF;wt_label.mouse_filter=Control.MOUSE_FILTER_IGNORE;detail_row.add_child(wt_label)
			if bool(u.get("overburdened",false)) or (limit>0.0 and carried>limit):wt_label.add_theme_color_override("font_color",Tokens.DANGER)
		if int(u.get("hp",0))<=0 and shown.get("rescueHours")==null:
			var ko=Label.new();ko.text="戦闘不能";ko.add_theme_font_size_override("font_size",Tokens.FONT_XS);ko.add_theme_color_override("font_color",Tokens.DANGER);ko.mouse_filter=Control.MOUSE_FILTER_IGNORE;line.add_child(ko)
		for child in info.get_children():child.mouse_filter=Control.MOUSE_FILTER_IGNORE
func target_name(id) -> String:
	return str(unit(id).get("name","対象不明"))
func item_action(kind: String) -> bool:
	return ItemMenu.definitions(ui.campaign()).any(func(item):return item.get("battleKind")==kind)
func has_field_tools() -> bool:
	return ItemMenu.definitions(ui.campaign()).any(func(item):return item.has("effect") and item_count(item.id)>0)
func command_selected(kind: String) -> bool:
	return not action_menu and (ui.command==kind or kind=="action_skill" and ui.command=="action_return" or kind=="items" and item_action(ui.command))
func can_choose_order() -> bool:
	for kind in ui.data.get("orders",{}):
		if not ui.data.choices.get(kind,[]).is_empty():return true
	return false
func ap_view() -> Dictionary:
	var value=ui.data.get("ap",{})
	return value if value is Dictionary else {}
func ap_action(kind: String) -> Dictionary:
	return ap_view().get("actions",{}).get(kind,{})
func ap_action_state() -> Array:
	var ap=ap_view()
	return [ap.get("actorId"),ap.get("current"),ap.get("used",[])] if not ap.is_empty() else []
func ap_label(kind: String) -> String:
	var rule=ap_action(kind)
	return "　AP%d" % int(rule.cost) if rule.has("cost") else ""
func ap_block_reason(kind: String) -> String:
	var rule=ap_action(kind)
	if rule.is_empty() or rule.get("available",false):return ""
	var why=str(rule.get("reason",""))
	return why if why.begins_with("AP不足") or why.contains("この手番で使用済み") else ""
func render_bottom_commands():
	buttons.clear()
	var a=acting()
	var commands=COMMANDS.duplicate()
	if not ui.data.get("orders",{}).is_empty():
		var gauge=int(ui.state().get("commandGauge",0))
		commands.append(["orders","号令 %d/3" % gauge if gauge>=0 else "号令 使用済み"])
	if ui.state().has("beacon"):commands.append(["action_cut_rope","吊り索を切る"])
	for pair in commands:
		var selected=command_selected(pair[0])
		var ap_reason=ap_block_reason(pair[0]) if pair[0] not in ["action_skill","items","orders"] else ""
		var caption=pair[1]+(ap_label(pair[0]) if pair[0] not in ["action_skill","items","orders"] else "")
		if pair[0]=="action_attack" and porter_turn():
			caption="攻撃不可（ポーター）"
			ap_reason="ポーターは通常攻撃できません。"
		if pair[0]=="action_defend" and not ap_view().is_empty():caption="防御・終了"+ap_label(pair[0])
		var control=ui.icons.apply(b(bottom_commands,caption,choose_command.bind(pair[0]),not ap_reason.is_empty() or (pair[0]=="orders" and not can_choose_order()) or a.get("side")!="ally" or ui.state().get("deploying",false) or ui.state().get("result")!=null or ui.data.get("presentation") is Dictionary or range_reference),ui.icons.command(pair[0]),40 if ui.size.x>=1800 else 24);control.size_flags_horizontal=Control.SIZE_EXPAND_FILL;Tokens.apply_button_size(control,Tokens.BUTTON_LG if ui.ui_size_mode=="standard" else Tokens.BUTTON_MD,false)
		control.tooltip_text="装備から得たスキルを選びます。アイコンを押すと効果を確認できます。" if pair[0]=="action_skill" else ui.command_hint(pair[0]);ui.memory.key(control,"command_"+pair[0]);buttons[pair[0]]=control
		if pair[0]=="action_cut_rope" and ui.data.get("choices",{}).get("action_cut_rope",[]).is_empty():control.disabled=true
		if pair[0]=="action_attack" and porter_turn():control.tooltip_text=ap_reason
		elif not ap_reason.is_empty():control.tooltip_text+="\n"+ap_reason
		control.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT
		control.add_theme_constant_override("h_separation",Tokens.SPACE_SM)
		ui.mark_selected(control,selected)
		if pair[0]=="items" and not ui.data.get("itemUseInfo") is Dictionary and not has_field_tools():
			control.tooltip_text="拳の効果がないため使用できません。クリックで説明"
		if pair[0]=="action_skill" and expanded_menu=="action_skill" and ui.command in ["action_skill","action_return"] and not action_menu:render_skills(bottom_commands)
		if pair[0]=="items" and expanded_menu=="items" and (ui.command=="items" or item_action(ui.command)) and not action_menu:render_items()
	# Conditional actions must never slide underneath the previous position of
	# attack/move/order. Keep both optional targets distinct when they coexist.
	var show_undo: bool=bool(ui.data.get("canUndoMove",false)) and not ui.presenting and not ui.data.get("presentation") is Dictionary
	var repair_choices: Array=ui.data.get("choices",{}).get("action_repair_cargo",[])
	var show_repair: bool=not repair_choices.is_empty() and not ui.presenting and not ui.data.get("presentation") is Dictionary and not range_reference
	if show_undo:
		var undo_button=b(bottom_commands,"移動をやり直す",ui.act.bind("undoMove",[]));undo_button.name="UndoMove"
		Tokens.apply_button_size(undo_button,Tokens.BUTTON_LG if ui.ui_size_mode=="standard" else Tokens.BUTTON_MD,false)
	elif show_repair:
		var undo_slot=Control.new();undo_slot.name="UndoMoveReserved";undo_slot.custom_minimum_size.y=Tokens.BUTTON_LG if ui.ui_size_mode=="standard" else Tokens.BUTTON_MD;undo_slot.mouse_filter=Control.MOUSE_FILTER_IGNORE;bottom_commands.add_child(undo_slot)
	if show_repair:
		var repair_btn: Button=b(bottom_commands,"荷守り補修（1回）",func(): ui.update({"op":"act","kind":"action_repair_cargo","target":null,"presentation":true}))
		repair_btn.name="RepairCargoButton"
		Tokens.apply_button_size(repair_btn,Tokens.BUTTON_LG if ui.ui_size_mode=="standard" else Tokens.BUTTON_MD,false)
		repair_btn.text+=ap_label("action_repair_cargo")
		repair_btn.tooltip_text=("AP消費" if not ap_view().is_empty() else "1行動消費")+"して荷品質の損傷のみ回復（HP・毒は回復しません）"
func cancel_selection():
	if not live_board() or ui.locked or ui.presenting or ui.menu.visible or ui.state().get("deploying",false):return
	if not close_detail() and not action_menu:ui.cancel()

func choose_command(kind: String):
	if kind=="action_attack" and porter_turn():return
	if menu_transition or ui.locked or ui.presenting or ui.closing or range_reference:return
	if kind in ["action_skill","items"] and expanded_menu==kind:
		close_menu();return
	if kind=="orders" and not can_choose_order():return
	var previous_command: String = ui.command
	var was_menu := action_menu
	if kind not in ["action_skill","items"]:expanded_menu=""
	if kind=="action_defend" and not ui.preferences.confirm_battle_action:
		if control_actor().is_empty():return
		ui.invalidate_preview()
		clear_inspection()
		clear_comparison()
		ui.command=kind
		action_menu=false
		item_list=false
		skill_list=false
		await ui.commit()
		return
	if kind=="action_skill":open_skills()
	else:ui.choose_command(kind)
	if not control_actor().is_empty() and not action_menu and (was_menu or ui.command!=previous_command):
		ui.audio.trial_confirm()
func open_skills():
	if menu_transition:return
	expanded_menu="action_skill";animate_menu=true
	if ui.locked or ui.presenting or ui.closing or range_reference:return
	remember_target()
	ui.invalidate_preview();action_menu=false;item_list=false;skill_list=true;selected_cell=-1;selected_enemy="";ui.command="action_skill";ui.render()
func back_to_commands():
	if ui.locked or ui.presenting or ui.closing:return
	clear_comparison()
	ui.invalidate_preview();expanded_menu="";item_list=false;skill_list=false;action_menu=true;selected_cell=-1;selected_enemy="";ui.audio.ui("cancel");ui.render()
func open_items():
	if menu_transition:return
	if not ui.data.get("itemUseInfo") is Dictionary and not has_field_tools():
		ui.notice="拳の効果がないためアイテムを使用できません。片手を空けるか、拳を装備してください。";ui.render();return
	expanded_menu="items";animate_menu=true
	if ui.locked or ui.presenting or ui.closing or range_reference:return
	clear_comparison()
	ui.invalidate_preview();action_menu=false;skill_list=false;item_list=true;selected_cell=-1;selected_enemy="";ui.command="items";ui.render()
func item_count(id: String) -> int:
	if ui.state().has("itemInventories"):return int(ui.state().itemInventories.get(acting().get("id",""),{}).get(id,0))
	return int(ui.state().get("ethers",0)) if id=="ether" else int(ui.state().get("potions",{}).get("ally",0))
func item_range_text() -> String:
	var info=ui.data.get("itemUseInfo")
	return BattleText.item_range(int(info.get("level",0)) if info is Dictionary else 0)
func skill_source_text(skill: Dictionary) -> String:
	var parts=[]
	for source in skill.get("sources",[]):
		parts.append(BattleText.source_name(source, ui.campaign().get("slots", {}), true))
	return " / ".join(parts)
func skill_source_short(skill: Dictionary) -> String:
	var slot=str(skill.get("slot",""))
	if slot.is_empty():return ""
	var label=str(ui.campaign().get("slots",{}).get(slot,slot))
	var options=ui.data.get("skillset",[])+ui.data.get("returnSkillset",[])
	var same_source=options.filter(func(other):return other.get("slot","")==slot and other.get("id","")==skill.get("id",""))
	if same_source.size()>1:label+="・付与%d" % int(skill.get("grantSlot",1))
	return label
func render_items():
	var list=menu_content(bottom_commands,"BattleItemList")
	var grants=ui.data.get("skillset",[]).filter(func(skill):return skill.id=="skill_item_use")
	var item_info=ui.data.get("itemUseInfo")
	if grants.size()>1:
		l(list,"使用するスキル")
		for grant in grants:
			var selected=item_info is Dictionary and item_info.get("key","")==grant.get("key","")
			var text="アイテム使用 Lv%d（" % int(grant.get("level",1))+skill_source_short(grant)+"）"
			if int(grant.get("cooldown",0))>0:text+="\nクールタイム中"
			var choice=b(list,text,ui.select_skill.bind(str(grant.get("key",grant.id))),int(grant.get("cooldown",0))>0)
			choice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			preload("res://comparison_skill_icon.gd").bind_hover(choice,str(grant.id),str(grant.name),int(grant.get("level",1)),ui.campaign())
			choice.tooltip_text+="\n"+skill_source_text(grant)
			ui.mark_selected(choice,selected)
			ui.memory.key(choice,"item_skill_"+str(grant.get("key",grant.id)))
	for item in ItemMenu.definitions(ui.campaign()):
		var kind=str(item.get("battleKind",""))
		if kind.is_empty():continue
		var count=item_count(str(item.id))
		var reason=""
		if not item.has("effect") and not item_info is Dictionary:reason="拳の効果なし"
		elif not item.has("effect") and item_info is Dictionary and int(item_info.get("cooldown",0))>0:reason="使用スキルはクールタイム中"
		elif item.get("battleRole","")=="job_porter" and acting().get("job")!="job_porter":reason="ポーター専用"
		elif count<=0:reason="在庫なし"
		elif ui.data.get("choices",{}).get(kind,[]).is_empty():reason="射程内に対象なし" if item.has("effect") else "回復できる生存味方なし"
		var ap_reason=ap_block_reason(kind)
		if not ap_reason.is_empty():reason=ap_reason
		var selected=not item_list and ui.command==kind
		var control=b(list,("%s / %d個" % [item.name,count])+ap_label(kind),ui.choose_command.bind(kind),not reason.is_empty())
		control.set_script(preload("res://equipment_tooltip.gd"))
		control.configure_entry({"name":item.name,"kind":"item","definition":item},ui.campaign())
		control.tooltip_text+="\n"+("射程3・必中" if item.has("effect") else item_range_text())+" / 1個・"+("AP%d"%int(ap_action(kind).cost) if ap_action(kind).has("cost") else "1行動")+(" / "+reason if not reason.is_empty() else "")
		control.name="BattleItem_"+str(item.id);ui.icons.apply(control,str(item.id));ui.mark_selected(control,selected)

func skill_unavailable_reason() -> String:
	if ui.command=="action_return":
		var selected=ui.data.get("returnSkillInfo")
		return "この付与元の帰還は使用済みです" if selected is Dictionary and selected.get("used",false) else ""
	if ui.command!="action_skill":return ""
	for option in ui.data.get("skillset",[]):
		if option.get("selected",false) and int(option.get("cooldown",0))>0:return "クールタイム中：次の行動機会から使用できます"
	var info=ui.data.get("skillInfo");var cost=int(info.get("cost",1)) if info is Dictionary else 1
	if int(acting().get("mp",0))<cost:return "MP不足（現在%d／必要%d）" % [acting().get("mp",0),cost]
	if ui.data.get("skill")=="陣形強化" and not ui.data.get("formed",{}).get("ally",false):return formation_unavailable_reason()
	return ""
func order_effect(kind):
	return {"assaultOrder":"攻撃 ×1.25","guardOrder":"被ダメージ×0.75（防御優先）","marchOrder":"移動距離 +1"}.get(ui.data.orders[kind].effect,"")
func order_scope():
	return "生存味方全員に適用\n各自の手番終了まで\nゲージ3消費・手番消費なし"+("・AP0" if not ap_view().is_empty() else "")
func formation_caption():
	var status=ui.data.get("formationStatus",{})
	if status.get("code")=="shortage":return str(status.reason)+"（移動では解消不可）"
	return str(status.get("reason",""))
func formation_unavailable_reason() -> String:
	var status=ui.data.get("formationStatus",{})
	if status is Dictionary and status.get("code","") in ["shortage","position","no_porter"]:
		return "護送陣が未成立："+str(status.get("reason",""))
	return "護送陣が未成立のため実行できません"
func render_poison_cost(parent) -> bool:
	var poison=ui.data.get("poisonFog")
	if not poison is Dictionary:return false
	var stopped:int=int(poison.hpAfter)
	var line=l(parent,"毒：行動前 −%d HP / 残り%d行動%s" % [int(poison.damage),int(poison.turns),"\nこの行動は実行できず戦闘不能" if stopped==0 else ""])
	line.name="PoisonFieldActionCost"
	line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_color_override("font_color",Color("#685020"))
	return stopped==0
func forecast_status() -> String:
	return command_name()+"の予測を取得中"

func render_target():
	if ui.command=="orders":
		l(target_box,order_scope())
		for kind in ui.data.orders:
			var option=b(target_box,ui.data.orders[kind].name+"\n"+order_effect(kind),ui.choose_command.bind(kind),ui.data.choices.get(kind,[]).is_empty())
			option.name=kind
			option.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			var changes=PackedStringArray()
			for change in ui.data.get("orderDeltas",{}).get(kind,[]):
				changes.append("%s%s%d" % [change.name,"▲" if change.delta>0 else "▼",absi(change.delta)])
			if not changes.is_empty():
				var ranks=l(target_box,"　".join(changes));ranks.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		b(decision_footer,"取消",back_to_commands)
		return
	var stage=state_id();var heading=ui.row(target_box) if ui.ui_size_mode!="standard" and ui.command=="action_skill" else target_box
	if stage=="B1" or (stage!="B2" and ui.command!="action_skill"):
		l(heading,"移動先を選択" if stage=="B1" else command_name(),true).name="DecisionTitle"
	var split=VBoxContainer.new();split.add_theme_constant_override("separation",Tokens.SPACE_MD);split.size_flags_vertical=Control.SIZE_EXPAND_FILL;target_box.add_child(split)
	var main=VBoxContainer.new();main.size_flags_horizontal=Control.SIZE_EXPAND_FILL;split.add_child(main)
	var facts=VBoxContainer.new();facts.size_flags_horizontal=Control.SIZE_EXPAND_FILL;split.add_child(facts)
	facts.add_theme_constant_override("separation",Tokens.SPACE_SM if ui.ui_size_mode=="standard" else Tokens.SPACE_XS)
	var stopped=render_poison_cost(main)
	if not stopped:
		if ui.command=="action_move":render_move(main)
		else:render_prediction(main,facts)
		if ui.preview_ready and ui.state().get("hardThreat",{}).get("poisonFog",false):
			var fog_preview:Dictionary=ui.preview.get("hardThreat",{})
			if not fog_preview.get("cells",[]).is_empty():
				var exposed=PackedStringArray(fog_preview.get("impacts",[]).map(func(hit):return str(hit.target)))
				var label=l(facts,"◆1 毒霧の範囲内："+("味方なし" if exposed.is_empty() else " / ".join(exposed)))
				label.name="PoisonFieldExposure"
				label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	if not ui.preferences.confirm_battle_action and ui.command=="action_skill" and ui.pending is String and ui.pending==ui.state().get("actor") and ui.data.get("skillInfo") is Dictionary and ui.data.skillInfo.get("target")=="self":
		l(main,"自分のマスをクリックして発動")
	var cost=l(main,cost_text());cost.name="ActionCost";cost.visible=ui.command!="action_skill" or not ap_view().is_empty()
	if not ap_view().is_empty():
		var ap_rule=ap_action(ui.command)
		if ap_rule.has("cost"):
			var text="AP %d消費"%int(ap_rule.cost)
			if ui.preview_ready and ui.preview.has("apAfter"):
				text+=" → 残%d"%int(ui.preview.apAfter)
				if ui.preview.get("endsTurn",false):text+="／手番終了"
			elif ap_rule.get("endsTurn",false):text+="／手番終了"
			var ap_cost=l(main,text);ap_cost.name="BattleAPActionCost";ap_cost.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			var recovery_bonus=int(ui.preview.get("nextRecoveryBonus",ap_rule.get("nextRecoveryBonus",0))) if ui.preview_ready else int(ap_rule.get("nextRecoveryBonus",0))
			if recovery_bonus>0:
				var bonus=l(main,"次の自分の手番：AP回復＋%d（上限まで）"%recovery_bonus);bonus.name="BattleAPNextRecovery";bonus.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var availability=l(main,"");availability.name="ActionAvailability"
	if ui.preview_pending:
		availability.text=forecast_status()
	elif ui.command=="action_skill" and ui.data.get("skill")=="陣形強化" and ui.can_commit():availability.text=formation_caption()
	elif ui.can_commit():availability.text="Ctrl＋Enter で通常攻撃" if ui.command=="action_attack" and ui.preferences.confirm_battle_action else ""
	elif not ap_block_reason(ui.command).is_empty():availability.text=ap_block_reason(ui.command)
	elif not skill_unavailable_reason().is_empty():availability.text=skill_unavailable_reason()
	elif ui.command=="action_skill" and ui.data.get("skill")=="陣形強化":availability.text=formation_caption()
	elif not ui.notice.is_empty():availability.text=ui.notice
	elif not action_menu and selected_cell>=0:
		var target=ui.board.unit_at(selected_cell)
		var reason=attack_reason(target) if ui.command=="action_attack" else ""
		availability.text=reason if not reason.is_empty() else "射程・条件を確認してください。"
	var formation_skill=ui.command=="action_skill" and ui.data.get("skill")=="陣形強化"
	availability.visible=ui.preview_pending or ui.command!="action_move" or not ap_block_reason(ui.command).is_empty()
	if ui.command=="action_skill":
		availability.visible=not availability.text.is_empty() and (formation_skill or not availability.text.begins_with("MP不足"))
		if formation_skill:availability.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	for fact in facts.get_children():
		if fact is Label:fact.add_theme_color_override("font_color",Tokens.MUTED_INK)
	ui.battle_actions=VBoxContainer.new();decision_footer.add_child(ui.battle_actions);ui.battle_actions.name="BattleConfirm"
	if stage=="B2":
		var reference=b(target_box,"仮位置の射程参考",open_range_reference)
		Tokens.apply_button_size(reference,Tokens.BUTTON_MD,false);ui.memory.key(reference,"range_reference")
	var controls=ui.row(ui.battle_actions)
	controls.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var optional_pair=ui.command=="action_skill" and ui.data.get("skillInfo") is Dictionary and ui.data.skillInfo.get("target")=="upToTwo" and ui.chosen.size()==1
	if optional_pair:
		availability.text="もう1人選ぶか、下のボタンで1人に実行"
		availability.visible=true
	var needs_button=ui.preferences.confirm_battle_action or optional_pair or ui.command=="action_cut_rope" or ui.data.get("orders",{}).has(ui.command)
	if needs_button and (stage in ["B2","B4"] or ui.can_commit()):
		var commit=ui.action_button(b(controls,"1人で実行" if optional_pair else "実行",ui.commit,not ui.can_commit()),"sm")
		commit.size_flags_horizontal=Control.SIZE_EXPAND_FILL;ui.memory.key(commit,"battle_commit")
		if not ap_view().is_empty() and ui.preview_ready and ui.preview.has("apAfter") and int(ui.preview.apAfter)>0 and not ui.preview.get("endsTurn",false) and not ui.data.get("orders",{}).has(ui.command):
			var both=ui.action_button(b(controls,"実行＋終了",ui.commit.bind(true),not ui.can_commit()),"sm")
			both.name="BattleAPCommitEndTurn";both.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			both.tooltip_text="行動を実行してAP%dを温存し、手番終了"%int(ui.preview.apAfter)
			ui.memory.key(both,"battle_ap_commit_end")
	var cancel=b(controls,"キャンセル",ui.cancel)
	cancel.size_flags_horizontal=Control.SIZE_EXPAND_FILL;Tokens.apply_button_preset(cancel,"sm");ui.memory.key(cancel,"battle_cancel")
func render_move(main):
	if not ui.preview_ready or ui.pending==null:return
	var option=ui.data.get("moveOptions",{}).get(str(int(ui.pending)),{})
	if ui.state().has("field") and option.get("breakthrough",false):l(main,"右端に到達・突破勝利")
	if option.has("hazard"):
		var event=option.hazard
		l(main,"薬草 HP＋%d" % int(event.heal) if event.has("pickup") else "跳ね罠 → %s%s　HP−%d" % [coord(int(event.to))," 衝突" if event.collision else "",int(event.loss)])
	if not comparison_enemy.is_empty():
		var now=move_comparison(int(ui.pending))
		if not now.is_empty():
			var previous=move_comparison(comparison_cell)
			var caption="移動後の通常攻撃の参考（%s）\n" % unit(comparison_enemy).get("name","")
			if comparison_cell!=ui.pending and not previous.is_empty():caption+="前　"+previous+"\n"
			var route=l(main,caption+"今　"+now)
			route.name="RouteComparison"
			route.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var gate_effect := sluice_move_effect(ui.state(), acting(), ui.preview, bool(option.get("breakthrough",false)))
	if gate_effect.is_empty():return
	var note = l(main, gate_effect)
	note.name = "SluiceMoveEffect"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
func sluice_move_effect(state: Dictionary, mover: Dictionary, preview: Dictionary, breakthrough: bool) -> String:
	var gate = state.get("sluice")
	if not gate is Dictionary or preview.get("kind") != "action_move" or mover.get("side") != "ally":
		return ""
	var lever_held := false
	# Preview units already include both ends of a swap.
	for member in preview.units:
		if member.side != "ally" or member.hp <= 0:
			continue
		if member.job != "job_porter" and member.pos == gate.lever:
			lever_held = true
	var opens: bool = not bool(gate.open) and mover.job != "job_porter" and preview.destination == gate.lever
	var stays_open: bool = lever_held and (bool(gate.open) or opens)
	var effects := PackedStringArray()
	if opens:
		effects.append("水門：開く")
	elif gate.open and not stays_open:
		effects.append("水門：閉じる")
	# Victory is the native moveOption result, including ownership and hazards.
	if breakthrough:
		effects.append("水門突破")
	return "　".join(effects)

func render_prediction(main,facts):
	var summary="クリックしてターゲットを選択してください。"
	if selected_cell>=0:
		var occupant=ui.board.unit_at(selected_cell)
		summary=coord(selected_cell)+" / "+str(occupant.get("name","空きマス"))
		if not occupant.is_empty():summary+=" HP%d/%d" % [occupant.hp,occupant.max]
	if ui.data.get("orders",{}).has(ui.command):summary=command_name()+" / 味方全員"
	elif ui.command=="action_cut_rope":summary="吊り索を切り、火床を落とす"
	elif ui.command=="action_defend":summary="防御 / 対象不要"
	elif ui.pending is String:
		var target=unit(ui.pending);summary=str(target.get("name",ui.pending))+" / "+coord(target.get("pos",0))+" HP%d/%d" % [target.get("hp",0),target.get("max",0)]
	elif ui.pending is Array or not ui.chosen.is_empty():summary="選択 %d人: " % ui.chosen.size()+" / ".join(ui.chosen.map(func(id):return ui.member_name(str(id))))
	if ui.command=="action_skill" and ui.data.get("skill")=="足払い":summary="対象：自分の周囲8マスの生存敵 / ダメージ0"
	if ui.command=="action_skill" and ui.data.get("skill")=="陣形強化":
		summary="護送陣成立・味方全員" if ui.data.get("formationStatus",{}).get("formed",false) else "護送陣未成立"
	var target=l(main,summary,true);target.name="TargetSummary";ui.short_name(target,summary)
	target.visible=ui.command!="action_defend" and (not ui.pending is String) and (ui.command!="action_skill" or selected_cell<0)
	var hits=ui.preview.get("damagePreview",[])
	if ui.preview_ready and ui.preview.get("trialAccuracy")!=null and not (ui.command=="action_skill" and ui.data.get("skill")=="足払い"):
		var missed_cost: String="AP%d"%int(ui.preview.actionCost) if ui.preview.has("actionCost") else "1行動"
		var accuracy=l(main,"成功率 %d%% / 外れても%s%sを消費" % [int(ui.preview.trialAccuracy),missed_cost,"とMP1" if ui.command=="action_skill" else ""])
		accuracy.name="AccuracyForecast";accuracy.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	if ui.preview_ready and ui.command in ["action_attack","action_skill"]:
		for hit in hits:
			var hp_before: int=unit(str(hit.recipientId)).get("hp",0)
			var remaining=maxi(0,hp_before-int(hit.hpLoss))
			var line=l(main,"%s\n命中時 HP−%d（残HP %d）" % [hit.recipientName,hit.hpLoss,remaining])
			if remaining==0 and hp_before>0:line.text+=" 命中時撃破"
			if hit.has("removedTurnIfKilled"):line.text+=" → 敵の手番#%d消滅" % int(hit.removedTurnIfKilled)
			if not field_hit(hit).is_empty():line.text+="\n"+field_hit(hit)
			if hit.has("accuracy"):line.text=accuracy_text(hit.accuracy)+"\n"+line.text
			if ui.pending is String and hit.targetId==comparison_enemy and ui.pending==comparison_enemy and not comparison_hit.is_empty() and not comparison_hit.begins_with(command_name()+"　"):
				line.text+="\n比較　"+comparison_hit
			line.name="HitForecast_"+str(hit.recipientId)
			line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		if ui.preview.get("trialAccuracy")==null and hits.any(func(h):return h.has("accuracy") and h.accuracy.percent<100) and (ui.command=="action_attack" or ui.data.get("skill") in ["奇襲","スナイプ"]):
			var cost=0 if ui.command=="action_attack" else int(ui.data.skillInfo.cost)
			var missed_cost: String="AP%d"%int(ui.preview.actionCost) if ui.preview.has("actionCost") else "1行動"
			l(facts,"外れても%sを消費"%missed_cost if cost==0 else "外れてもMP%d・%sを消費" % [cost,missed_cost]).name="AttackMissCost"
	if ui.preview_ready:
		for hit in hits:
			if hit.get("targetId")==hit.get("recipientId"):continue
			var detail=l(main,"%sを%sがかばう" % [hit.get("targetName",""),hit.get("recipientName","")],true)
			detail.name="RecipientSummary_"+str(hit.get("recipientId",""))
	if ui.command=="action_defend":ui.icons.line(ui,main,"defense_up","被ダメージ半減 / 次の本人の番まで")
	if ui.preview_ready:
		var effects=ui.preview.get("effectPreview",[])
		var group_skips=ui.size.x<1600 and effects.filter(func(e):return e.has("skipChance")).size()>=3
		if group_skips:l(main,"次の手番スキップ 成功率（対象ごとに判定）")
		for effect in effects:
			if effect.has("orderDelta"):l(main,tactical_text(effect)).name="TacticalForecast"
			if effect.has("mpAfter"):l(main,mp_change_text(effect))
			if effect.get("cast",false):l(main,"次の本人の行動で指定マスへ発動 / 構え開始時MP1（中断時も返却なし） / 対象は追尾しません")
			if effect.has("skipChance"):
				var pattern="%s：%d%%%s" if group_skips else "%s：次の手番スキップ 成功率%d%%（対象ごとに判定）%s"
				var note=" / すでに次回スキップ（重複なし）" if effect.get("alreadySkipping",false) else ""
				l(main,pattern % [target_name(effect.id),roundi(effect.skipChance*100),note]).name="SkipChance_"+str(effect.id)
			if effect.get("position")!=null:l(main,target_name(effect.id)+" → "+coord(int(effect.position)))
			if effect.get("boost",false):
				ui.icons.line(ui,main,"attack_up","味方全員の攻撃×1.75")
				ui.icons.line(ui,main,"defense_up","味方全員の被ダメージ×0.65")
	if ui.command=="action_skill":
		var info=ui.data.get("skillInfo",{});info=info if info is Dictionary else {}
		if info.get("target")=="pair" and not ui.preview_ready:l(facts,"異なる2人が必要 / 選択 %d/2" % ui.chosen.size())
		elif info.get("target")=="upToTwo":l(facts,"1〜2人を指定 / 選択 %d人" % ui.chosen.size())
		if ui.data.get("skill") in ["スタンプ","足払い"]:
			var spend=l(facts,"外れてもMP1・1行動を消費")
			spend.name="MissCost"
		if ui.data.get("skill")=="引き寄せ" and ui.preview_ready and not ui.preview.get("effectPreview",[]).any(func(e):return e.get("position")!=null):l(main,"引き寄せ先が占有中：移動なし / MP1・1行動を消費")
func accuracy_text(accuracy: Dictionary) -> String:
	var terms=[]
	for part in accuracy.parts:terms.append("%s%+d" % [part.label,int(part.points)])
	return "命中%d%%（%s）" % [int(accuracy.percent),"・".join(terms)]
func tactical_text(effect: Dictionary) -> String:
	var shift=int(effect.orderDelta)
	var order="順番変化なし" if shift==0 else ("▲" if shift>0 else "▼")+str(absi(shift))
	return "必中　%s　%s%s" % [ItemMenu.effect(effect),order,"　詠唱ブレイク！" if effect.castBreak else ""]
func mp_change_text(effect: Dictionary) -> String:
	return "%s　MP %d → %d%s" % [target_name(effect.id),int(effect.mpBefore),int(effect.mpAfter),"（回復に必要なMPを下回る）" if effect.stopsHeal else ""]
func cost_text() -> String:
	for item in ItemMenu.definitions(ui.campaign()):
		if item.get("battleKind")==ui.command:
			var stock=item_count(item.id)
			return ("1個消費" if not ap_view().is_empty() else "1個・1行動")+" / 所持%d個 → 残り%d個" % [stock,maxi(0,stock-1)]
	if ui.data.get("orders",{}).has(ui.command):return order_scope()+"\n"+order_effect(ui.command)
	var info=ui.data.get("skillInfo")
	return "消費MP: %d" % (info.get("cost",1) if info is Dictionary else 1) if ui.command=="action_skill" else "消費MP: 0"
func render_skills(parent):
	var list=menu_content(parent,"BattleSkillList")
	for skill in ui.data.get("skillset",[]):
		var line=ui.row(list)
		var key=str(skill.get("key",skill.id))
		var cooling=int(skill.get("cooldown",0))>0
		var selected=ui.command=="action_skill" and not skill_list and skill.get("selected",false)
		var text=str(skill.name)
		var level=int(skill.get("level",1))
		var has_level=not ui.icons.approved.skills.get(str(skill.id),{}).get("levels",{}).is_empty()
		if has_level:text+=" Lv%d" % level
		var source=skill_source_text(skill)
		var short_source=skill_source_short(skill)
		if not short_source.is_empty():text+="（"+short_source+"）"
		if cooling:text+="\nクールタイム中"
		var ap_short=skill.has("actionCost") and not ap_view().is_empty() and int(ap_view().current)<int(skill.actionCost)
		if skill.has("actionCost"):text+="　AP%d"%int(skill.actionCost)
		var ap_used=ap_block_reason("action_skill").contains("この手番で使用済み")
		if str(skill.id)=="skill_formation_boost":
			text+="\n"+formation_caption()
			if ap_used:text+="\nこの手番で使用済み"
			elif ap_short:text+="\nAP不足（必要%d／残り%d）" % [int(skill.actionCost),int(ap_view().current)]
		var control=b(line,text,ui.select_skill.bind(key),cooling or ap_short or ap_used)
		control.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		control.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		control.name="BattleSkill_"+str(skill.id);ui.mark_selected(control,selected)
		preload("res://comparison_skill_icon.gd").bind_hover(control,str(skill.id),str(skill.name),level,ui.campaign())
		var reasons:=PackedStringArray()
		if cooling:reasons.append("クールタイム中：次の行動機会から使用できます")
		if ap_short:reasons.append("AP不足（必要%d／残り%d）" % [int(skill.actionCost),int(ap_view().current)])
		if ap_used:reasons.append("この手番で使用済み")
		if str(skill.id)=="skill_formation_boost" and not ui.data.get("formed",{}).get("ally",false):reasons.append(formation_unavailable_reason())
		control.tooltip_text+="\n"+source
		if not reasons.is_empty():
			var detail="\n"+"\n".join(reasons)
			control.tooltip_text+=detail
			control.hover_body+=detail
		ui.memory.key(control,"battle_skill_"+key)
		var info=skill_info_icon(line,str(skill.id),str(skill.name),level)
		if not reasons.is_empty():info.set("hover_body",str(info.get("hover_body"))+"\n"+"\n".join(reasons))
		ui.memory.key(info,"battle_skill_details_"+key)
	for skill in ui.data.get("returnSkillset",[]):
		var line=ui.row(list)
		var key=str(skill.key)
		var source=skill_source_text(skill)
		var selected=ui.command=="action_return" and not skill_list and skill.get("selected",false)
		var text="帰還（"+skill_source_short(skill)+"）"
		if skill.get("used",false):text+="\n使用済み"
		text+=ap_label("action_return")
		var control=b(line,text,ui.select_return_skill.bind(key),skill.get("used",false) or not ap_block_reason("action_return").is_empty());control.name="BattleSkill_skill_return_home";ui.mark_selected(control,selected)
		control.size_flags_horizontal=Control.SIZE_EXPAND_FILL;control.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		preload("res://comparison_skill_icon.gd").bind_hover(control,"skill_return_home","帰還",1,ui.campaign())
		control.tooltip_text+="\n"+source+"\nこの付与元は1戦闘に1回"
		ui.memory.key(control,"battle_return_"+key)
		var info=skill_info_icon(line,"skill_return_home","帰還",1)
		ui.memory.key(info,"battle_return_details_"+key)
func skill_info_icon(line,id: String,title: String,level: int) -> Button:
	var info=ui.local_button(line,"",ui.show_skill_details.bind(id,title,level))
	info.name="BattleSkillDetails_"+id
	preload("res://comparison_skill_icon.gd").bind_hover(info,id,title,level,ui.campaign())
	ui.icons.apply(info,ui.icons.skill(id,level),32);line.move_child(info,0)
	return info
func has_return() -> bool:return acting().get("effects",[]).has("skill_return_home")
func command_name() -> String:
	if ui.data.get("orders",{}).has(ui.command):return str(ui.data.orders[ui.command].name)
	if ui.command=="action_cut_rope":return "吊り索を切る"
	if ui.command=="action_return":return "帰還"
	for item in ItemMenu.definitions(ui.campaign()):
		if item.get("battleKind")==ui.command:return str(item.name)
	for pair in COMMANDS:
		if pair[0]==ui.command:return str(ui.data.get("skill","スキル")) if ui.command=="action_skill" else pair[1]
	return ui.command
func discard_reference():
	reference_generation+=1;range_reference=false;reference_preview={};reference_pending=false;reference_error=""
func open_range_reference():
	if ui.command!="action_move" or ui.pending==null or not ui.preview_ready:return
	discard_reference();range_reference=true;reference_kind="action_attack";reference_preview=ui.preview.duplicate(true)
	ui.render()
func close_reference():
	if not range_reference:return
	discard_reference();ui.memory.request_focus("range_reference");ui.render()
func request_reference(which: String):
	if not range_reference:return
	reference_generation+=1;reference_pending=true;reference_error="";reference_kind=which
	reference_preview=ui.preview.duplicate(true);reference_preview.ranges=[];reference_preview.targets=[];reference_preview.cells=[]
	var token=reference_generation;var generation=ui.generation;var epoch=ui.pages.epoch;var connection=ui.engine.connection_generation
	var destination=ui.pending;var actor=ui.state().get("actor");var actions=ui.state().get("actions");var skill=ui.data.get("skill")
	ui.render()
	while ui.engine.busy and not ui.closing:
		await ui.get_tree().process_frame
		if token!=reference_generation:return
	if ui.closing or token!=reference_generation:return
	var reply=await ui.engine.request({"op":"preview","kind":"action_move","target":destination,"previewKind":which})
	if ui.handle_connection_loss(reply,connection):return
	# Reference responses own no movement decision or old UI nodes. Closure/reopen,
	# new/load, actor/skill changes and connection replacement all invalidate them.
	if ui.closing or token!=reference_generation or not range_reference or generation!=ui.generation or epoch!=ui.pages.epoch or connection!=ui.engine.connection_generation:return
	if destination!=ui.pending or actor!=ui.state().get("actor") or actions!=ui.state().get("actions") or skill!=ui.data.get("skill"):return
	reference_pending=false
	if reply.get("ok",false):reference_preview=reply.preview
	else:
		reference_error=str(reply.get("error","射程参考を取得できませんでした"))
	ui.render()
func render_reference():
	var compact=ui.ui_size_mode!="standard"
	if compact:target_box.add_theme_constant_override("separation",Tokens.SPACE_XS)
	var position_text="仮位置: "+coord(ui.pending)+" / "+("通常攻撃" if reference_kind=="action_attack" else "スキル")+" / 参考%dマス" % reference_preview.get("ranges",[]).size()
	l(target_box,"仮位置からの射程参考"+(" / "+position_text if compact else ""),not compact)
	l(target_box,"移動で手番終了・ここでは攻撃不可。次の本人の番まで状況は変わります。")
	var values=VBoxContainer.new();values.name="ReferenceValues";target_box.add_child(values)
	if not compact:l(values,position_text)
	l(values,"対象候補: "+("取得中…" if reference_pending else reference_error if not reference_error.is_empty() else " / ".join(reference_preview.get("targets",[]))))
	ui.battle_actions=VBoxContainer.new();decision_footer.add_child(ui.battle_actions);ui.battle_actions.name="BattleConfirm"
	var choices=ui.row(target_box)
	for entry in [["通常攻撃の参考","action_attack"],["スキルの参考","action_skill"]]:
		var option=b(choices,entry[0],request_reference.bind(entry[1]))
		option.size_flags_horizontal=Control.SIZE_EXPAND_FILL;Tokens.apply_button_size(option,Tokens.BUTTON_MD)
	var back=local(ui.battle_actions,"仮置きに戻る",close_reference)
	Tokens.apply_button_size(back,Tokens.BUTTON_MD,false);ui.memory.key(back,"reference_back")
func render_presentation(phase: Dictionary):
	if phase.get("phase")=="action":presentation_action=phase.duplicate(true)
	elif presentation_action.get("action_id")!=phase.get("action_id"):presentation_action={}
	var action=l(target_box,str(presentation_action.get("label",phase.get("label",""))));action.name="PresentationAction"
	var phase_label=str(phase.get("label",""))
	if phase_label!=action.text:l(target_box,phase_label)
	if phase.get("unit_id")!=null and phase.get("phase") in ["hurt","heal"]:
		var u=unit(phase.unit_id);ui.icons.line(ui,target_box,"healing" if phase.phase=="heal" else "damage","実受領者: "+str(u.get("name","対象不明"))+" / 現在HP%d/%d" % [u.get("hp",0),u.get("max",0)])
	var target=presentation_action.get("target");var names=[]
	for id in (target if target is Array else [target]):
		if id is String:names.append(target_name(id))
		elif id is int or id is float:names.append(coord(id))
	if presentation_action.get("skill_id")=="skill_formation_boost" or str(presentation_action.get("label","")).contains("陣形強化"):
		l(target_box,"効果対象: 味方全員 / 陣形成立中のみ")
		ui.icons.line(ui,target_box,"attack_up","攻撃×1.75");ui.icons.line(ui,target_box,"defense_up","被害×0.65")
	elif presentation_action.get("skill_id")=="skill_leg_sweep":
		var affected := PackedStringArray()
		for entry in presentation_action.get("resolved_status",[]):
			affected.append(target_name(str(entry.unit_id)))
		var effect_target=l(target_box,"効果対象："+("周囲に敵なし" if affected.is_empty() else " / ".join(affected)))
		effect_target.name="SweepEffectTargets"
		effect_target.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	elif not names.is_empty():l(target_box,"指定対象: "+" / ".join(names))
	ui.battle_actions=VBoxContainer.new();decision_footer.add_child(ui.battle_actions);ui.battle_actions.name="BattleConfirm"
func deployment_formation_note(status: Dictionary,can_begin: bool) -> String:
	var start="／このまま開戦可" if can_begin else "／開戦不可"
	if status.get("formed",false):return "護送陣成立"+start
	var reason=str(status.get("reason",""))
	if status.get("code")=="shortage":reason="護衛あと%d人" % int(status.missingGuards)
	if status.get("code")=="position":
		# A legal individual slot does not mean all three fit at this anchor.
		var slots=ui.data.get("formationSlots",{}).get("ally",[])
		var walls=ui.state().get("field",{}).get("walls",[])
		if slots.any(func(cell):return int(cell)<0):reason="盤端・ポーター位置を調整"
		elif slots.any(func(cell):return walls.has(cell)):reason="岩・ポーター位置を調整"
		elif ui.state().units.any(func(u):return u.side=="enemy" and u.hp>0 and slots.has(u.pos)):reason="敵が占有・ポーター位置を調整"
		else:reason="ポーター位置を調整" if status.candidates.is_empty() else "護衛の配置を調整・？で候補"
	return "護送陣は未成立（%s）" % reason+start

func render_deployment():
	var s=ui.state()
	var lethal_units:=lethal_road_poison_units(s)
	deployment_instructions.text="人物をドラッグ、または人物と配置先を順にクリック"
	if s.has("deploymentHint"):
		if lethal_units.is_empty():deployment_instructions.text+="\n"+str(s.deploymentHint)
		else:deployment_instructions.text=str(s.deploymentHint)
	if not lethal_units.is_empty():
		var names:=PackedStringArray()
		for u in lethal_units:
			names.append("%s(HP%d/毒−%d)" % [str(u.name),int(u.hp),road_poison_damage(u)])
		deployment_instructions.text="警告：最初の手番で毒死の見込み — %s\n%s" % ["、".join(names),deployment_instructions.text]
		deployment_instructions.add_theme_color_override("font_color",Tokens.DANGER)
	else:
		deployment_instructions.add_theme_color_override("font_color",Tokens.INK)
	var formation=ui.data.get("formationStatus",{})
	var can_begin=ui.campaign().get("deploymentRoster",{}).get("canBegin",true)
	deployment_formation.visible=not formation.is_empty()
	deployment_formation.text=deployment_formation_note(formation,can_begin) if not formation.is_empty() else ""
	deployment_instructions.tooltip_text=deployment_instructions.text
	if not s.units.any(func(u):return u.id==ui.selected and u.side=="ally" and u.hp>0):
		ui.selected=""
		for u in s.units:
			if u.side=="ally" and u.hp>0:ui.selected=u.id;break
	ui.battle_actions=deployment_actions
	if s.has("field"):
		var forward=s.formationKind=="flank"
		var preset=ui.button(deployment_actions,"前進配置へ" if not forward else "護送配置へ",ui.act.bind("chooseFormation",["convoy" if forward else "flank"]),false,"md_lg")
		preset.name="RoadFormation"
	var reset_btn=b(deployment_actions,"配置リセット",reset_deployment)
	reset_btn.name="DeploymentReset"
	Tokens.apply_button_preset(reset_btn,"md_lg")
	var retreat=ui.campaign().get("deploymentRetreat")
	if retreat is Dictionary:
		var retreat_btn=b(deployment_actions,"撤退",confirm_deployment_retreat.bind(retreat))
		retreat_btn.name="DeploymentRetreat"
		Tokens.apply_button_preset(retreat_btn,"md_lg")
		ui.icons.apply(retreat_btn,"retreat",32)
	if ui.campaign().has("deploymentRecovery"):
		var offers: Array=ui.campaign().deploymentRecovery
		var recover=b(deployment_actions,"回復・解毒",open_deployment_recovery,offers.is_empty())
		recover.name="DeploymentRecovery"
		if not lethal_units.is_empty():
			recover.tooltip_text="使用可能な回復薬がありません（毒で倒れる見込みの味方あり）" if offers.is_empty() else "最初の手番で毒死の見込みの味方を優先して回復・解毒"
			recover.add_theme_color_override("font_color",Tokens.DANGER)
		else:
			recover.tooltip_text="使用可能な回復薬がありません" if offers.is_empty() else "戦闘を始める前に所持品から回復・解毒"
		Tokens.apply_button_preset(recover,"md")
	var begin_btn=ui.action_button(b(deployment_actions,"戦闘開始",ui.act.bind("begin",[]),not can_begin),"md_lg")
	begin_btn.name="DeploymentBegin"
	var owner=preload("res://battle_board.gd").freight_owner_id(s)
	if begin_btn.disabled and not owner.is_empty() and not s.units.any(func(u):return u.id==owner and u.hp>0):
		begin_btn.tooltip_text="荷物担当：%s を配置・回復してから戦闘開始してください。" % ui.member_name(owner)
func open_deployment_recovery(preferred_target: String = ""):
	if ui.locked or ui.presenting or ui.modal_open() or not ui.state().get("deploying",false):return
	var offers: Array=ui.campaign().get("deploymentRecovery",[])
	if offers.is_empty():return
	var lethal_ids: Array[String]=[]
	for u in lethal_road_poison_units(ui.state()):lethal_ids.append(str(u.id))
	var focus_target:=preferred_target
	if focus_target.is_empty():
		for id in lethal_ids:
			if offers.any(func(q):return str(q.targetId)==id):
				focus_target=id;break
	var ordered: Array=[]
	if not focus_target.is_empty():
		for q in offers:
			if str(q.targetId)==focus_target:ordered.append(q)
		for q in offers:
			if str(q.targetId)!=focus_target:ordered.append(q)
	else:
		ordered=offers
	var epoch=ui.pages.epoch
	var connection=ui.engine.connection_generation
	ui.dialog.open("配置中の回復・解毒",func(body,actions):
		var last_target=""
		var first_focus: Button=null
		for q in ordered:
			var tid:=str(q.targetId)
			if tid!=last_target:
				last_target=tid
				var is_lethal:=lethal_ids.has(tid)
				var heading=ui.label_(body,str(q.targetName)+("（最初の手番で毒死の見込み）" if is_lethal else ""),true)
				if is_lethal:heading.add_theme_color_override("font_color",Tokens.DANGER)
			var row=ui.row(body)
			var resource="HP" if q.resource=="hp" else "MP"
			var summary=ui.label_(row,"%sの%s（残%d個）　%s %d → %d%s" % [q.ownerName,q.name,int(q.available),resource,int(q.before),int(q.after),"　解毒" if q.get("curesPoison",false) else ""])
			summary.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			var use=local(row,"1個使う",func():
				if ui.locked or ui.presenting or ui.pages.epoch!=epoch or ui.engine.connection_generation!=connection or not ui.state().get("deploying",false):return
				ui.dialog.close(false)
				ui.act("deploymentRecovery",[q.ownerId,q.itemId,q.targetId,q.token]))
			use.name="DeploymentRecovery_%s_%s_%s" % [q.ownerId,q.itemId,q.targetId]
			Tokens.apply_button_preset(use,"md")
			if first_focus==null and (focus_target.is_empty() or tid==focus_target):
				first_focus=use
		local(actions,"閉じる",ui.dialog.close)
		if is_instance_valid(first_focus) and not focus_target.is_empty():
			first_focus.call_deferred("grab_focus"))

func confirm_deployment_retreat(retreat: Dictionary):
	var lines := PackedStringArray(["撤退して%sへ戻ります。" % ui.town_name(retreat.town)])
	if retreat.canReaccept != null:
		lines.append("依頼は解除され、掲示板で受け直せます。" if retreat.canReaccept else "依頼は解除され、掲載期限を過ぎているため受け直せません。")
	lines.append("旅で経過した%d時間はそのままです。" % int(ui.campaign().journey.hours))
	var dialog = ui.confirm("\n".join(lines),ui.act.bind("retreat",[]))
	dialog.ok_button_text = "撤退する"

func deployment_changed() -> bool:
	for initial in ui.state().get("deploymentInitial",[]):
		if unit(initial.id).get("pos")!=initial.pos:return true
	return false
func reset_deployment():
	if deployment_changed():ui.confirm("配置を初期位置へ戻します。よろしいですか？",ui.act.bind("deployment_reset",[]))
	else:ui.act("deployment_reset",[])
func render_result():
	if ui.state().get("hardThreat",{}).get("poisonFog",false):
		l(target_box,"毒霧戦の結果",true)
		l(target_box,str(ui.state().result)).autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		var finishers=VBoxContainer.new();decision_footer.add_child(finishers)
		var retry=b(finishers,"もう一度遊ぶ",func(): ui.update({"op":"reset","scenario":"poison-field"}))
		retry.name="PoisonFieldRetry"
		Tokens.apply_button_size(retry,Tokens.BUTTON_MD,false)
		return
	l(target_box,"木人の結果" if ui.data.get("trial") is Dictionary else "戦闘結果",true);l(target_box,str(ui.state().result))
	ui.battle_actions=VBoxContainer.new();decision_footer.add_child(ui.battle_actions);ui.battle_actions.name="BattleConfirm";var finish=ui.action_button(b(ui.battle_actions,finish_caption(),ui.act.bind("finishBattle",[]),ui.data.get("trial")!=null));Tokens.apply_button_size(finish,Tokens.BUTTON_MD,false)
func open_equipment_sheet(uid: String):
	await loadout_modal.open(uid)
func open_loadout(uid: String):
	await loadout_modal.open(uid)
func draw_loadout(body,member: Dictionary,tab: String):
	loadout_modal.draw(body,member,tab)

func close_detail() -> bool:
	if range_reference:close_reference();return true
	if is_instance_valid(ui.dialog.window):ui.dialog.close();return true
	if party_overlay_open:
		party_overlay_open=false
		render_party_overlay()
		return true
	return false
func live_board(source_id: int=0) -> bool:
	return not ui.closing and is_instance_valid(ui.board) and ui.board.is_inside_tree() and not ui.board.is_queued_for_deletion() and (source_id==0 or source_id==ui.board.get_instance_id())
func render_person(hover_only := false):
	if not submission_text.is_empty():return
	if ui.state().get("deploying",false):return
	if not live_board() or not is_instance_valid(person_box) or not person_box.is_inside_tree() or person_box.is_queued_for_deletion():return
	ui.clear(person_box)
	person_box.remove_meta("inspected_unit")
	if inspection_pinned and inspected_uid.is_empty():
		var hint=ui.board.move_hint_text(selected_cell)
		l(person_box,hint if not hint.is_empty() else "このマスに人物はいません。").name="EmptyCellHint";return
	var focused={}
	if not inspection_pinned and not ui.state().get("deploying",false) and ui.board.has_focus():
		focused=ui.board.unit_at(ui.board.keyboard_cell)
	if hover_only and inspected_uid.is_empty() and focused.is_empty() and ui.pending==null:
		return
	var u=focused if not focused.is_empty() else unit(inspected_uid)
	var heading="選択中" if inspection_pinned else "カーソル先"
	var detailed=inspection_pinned
	if ui.pending is String and not inspection_pinned:
		u=unit(str(ui.pending))
		heading="使用者" if ui.command=="action_skill" and ui.data.get("skill")=="足払い" else "選択中"
		detailed=true
		# Guarding means the chosen enemy and the recipient can differ. Keep
		# the preview's recipient visible but name that distinction explicitly.
		for hit in ui.preview.get("damagePreview",[]):
			if hit.get("targetId")!=ui.pending:continue
			var recipient=unit(str(hit.get("recipientId",ui.pending)))
			if not recipient.is_empty() and recipient.id!=ui.pending:
				u=recipient
				heading="効果を受ける相手"
			break
	var phase=ui.data.get("presentation")
	if phase is Dictionary and phase.get("unit_id") is String:
		u=unit(phase.unit_id)
		heading="使用者" if phase.get("phase")=="action" and phase.get("skill_id")=="skill_leg_sweep" else "行動結果"
		detailed=true
	if u.is_empty() and selected_cell>=0 and not hover_only:u=ui.board.unit_at(selected_cell)
	if u.is_empty():
		if not ui.board.inspected_enemy.is_empty():
			ui.board.inspected_enemy=""
			ui.board.overlay.queue_redraw()
		return
	var next_inspected_enemy := str(u.id) if u.get("side")=="enemy" else ""
	if ui.board.inspected_enemy!=next_inspected_enemy:
		ui.board.inspected_enemy=next_inspected_enemy
		ui.board.overlay.queue_redraw()
	person_box.set_meta("inspected_unit",u.id)
	l(person_box,heading).name="InspectedPersonHeading"
	if detailed:
		render_person_content(person_box,u,true)
	else:
		var name_text=l(person_box,str(u.name),true)
		name_text.name="BattleHoverName"
		combat_resources(person_box,u)
		render_inspected_ap(person_box,u)
		if u.get("guard",false):l(person_box,"防御中")
		elif u.get("skipNextTurn",false):l(person_box,"次の手番をスキップ")
func combat_portrait(parent,u: Dictionary):
	var hero=ui.row(parent)
	var face=local(hero,"",open_equipment_sheet.bind(str(u.id)));face.name="BattleFace_"+str(u.id)
	face.custom_minimum_size=Vector2(64,64);face.icon=ui.portraits.texture(u,true);face.expand_icon=true
	face.tooltip_text=str(u.name)+"の装備・インベントリ"
	var name_text=l(hero,str(u.name),true)
	if str(u.id)==preload("res://battle_board.gd").freight_owner_id(ui.state()):
		name_text.text+="（荷担当）";name_text.name="BattleFreightOwner"
func combat_resources(parent,u: Dictionary):
	var resources=ui.row(parent) if ui.ui_size_mode!="standard" else parent
	for resource in ["hp","mp"]:
		var bar=preload("res://battle_resource_bar.gd").new()
		resources.add_child(bar);bar.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		bar.setup(resource,int(u.get(resource,0)),int(u.get("max" if resource=="hp" else "maxMp",0)))
	update_resource_preview(parent,u)
func update_resource_preview(parent,u: Dictionary):
	var changes={"hp":0,"mp":0}
	if ui.preview_ready:
		for effect in ui.preview.get("effectPreview",[]):
			if effect.id==u.get("id"):
				for resource in changes:changes[resource]+=int(effect.get(resource,0))
	for resource in changes:
		var bar=parent.find_child("Inspect_"+resource,true,false)
		if bar!=null:bar.preview(changes[resource])
	var ap_meter=parent.find_child("BattleAPMeter",true,false)
	if ap_meter!=null:ap_meter.preview_remaining(ui.preview.get("apAfter") if ui.preview_ready and ui.preview.has("apAfter") else null)
func enemy_role_hint(parent: Control, u: Dictionary) -> Label:
	var journey=ui.campaign().get("journey")
	if u.get("side")!="enemy":return null
	var icon: String
	var caption: String
	if u.id==ui.state().get("reconMedicId"):
		icon=ui.icons.skill("skill_heal");caption="衛生兵／ヒール 残%d回" % (1 if u.hp>0 and u.mp>0 else 0)
	elif journey is Dictionary and journey.get("banditAmbush",false) and not journey.get("returning",false) and journey.get("stage")==0 and journey.get("outboundRoute")=="short":
		match u.id:
			"enemy-archer":
				icon="sheet_bow";caption="弓手／遠距離"
			"enemy-scout":
				icon="dagger";caption="斥候／直線奇襲"
			_:return null
	else:return null
	var row=ui.row(parent)
	row.mouse_filter=Control.MOUSE_FILTER_IGNORE
	ui.icons.add(row,icon,32).size_flags_vertical=Control.SIZE_SHRINK_CENTER
	var label=ui.label_(row,caption)
	label.name="FirstPassRole"
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return label

func render_inspected_ap(parent,u: Dictionary):
	if not ui.state().get("deploying",false) and u.has("ap"):
		var current_ap=ap_view()
		var active=current_ap.get("actorId")==u.get("id")
		var ap_readout=l(parent,"AP %d%s" % [int(u.ap),"/%d（現在）"%int(current_ap.max) if active else "（持越し）"])
		ap_readout.name="BattleInspectedAP"
		ap_readout.tooltip_text="手番開始前の持越しAP。次の手番開始時に回復が加算されます。" if not active else "現在の行動可能AP"
func render_person_content(parent,u: Dictionary,expanded:=false):
	combat_portrait(parent,u)
	var character={}
	for member in ui.roster():
		if member.id==u.id:character=member;break
	if expanded:
		enemy_role_hint(parent,u)
		if u.id==ui.state().get("reconMedicId"):l(parent,"2マス以内の仲間がHPを30以上失うと、一度だけ最大60回復。" if ui.state().has("beacon") else ui.state().deploymentHint)
		var identity=character if not character.is_empty() else u
		if u.side=="enemy":
			var jobs={"job_warrior":"戦士","job_scout":"スカウト","job_mage":"魔法使い","job_porter":"ポーター"}
			var current_job=str(u.job)
			if jobs.has(current_job):identity=identity.merged({"role":jobs[current_job]},true)
		ui.pages.party_view.identity(parent,identity)
	combat_resources(parent,u)
	render_inspected_ap(parent,u)
	var poison_turns:=int(u.get("fogPoison",0))
	if poison_turns>0 and int(u.get("hp",0))>0:
		var status=l(parent,"毒：残り%d行動" % poison_turns)
		status.name="PoisonCurrentStatus"
		status.add_theme_color_override("font_color",Color("#542373"))
	if u.get("roadPoison",false) and int(u.get("hp",0))>0:
		var poison_dmg:=road_poison_damage(u)
		var lethal:=int(u.get("hp",0))<=poison_dmg
		var road_status=l(parent,"毒：最初の手番で −%d HP（戦闘不能の見込み・戦闘後も継続）" % poison_dmg if lethal else "毒：手番ごとに −%d HP（戦闘後も継続）" % poison_dmg)
		road_status.name="RoadPoisonStatus"
		road_status.add_theme_color_override("font_color",Tokens.DANGER if lethal else Color("#542373"))
	if u.get("skipNextTurn",false):l(parent,"次の1手番をスキップ")
	var durations={"blindTurns":"暗闇","slowTurns":"スロウ","hawkTurns":"鷹の目"}
	for key in durations:
		var turns=int(u.get(key,0))
		if turns>0:l(parent,"%s　残り%d手番" % [durations[key],turns])
	var stats=character.get("stats",{});var breakdown=stats.get("attributeBreakdown",{})
	var profile=GridContainer.new()
	profile.name="ElementalCombatProfile"
	profile.tooltip_text=ElementBadges.MATCHUP_TIP
	profile.columns=5
	profile.add_theme_constant_override("h_separation",Tokens.SPACE_SM)
	parent.add_child(profile)
	for stat in ["atk","def"]:
		var title=l(profile,stat.to_upper())
		title.tooltip_text=ElementBadges.MATCHUP_TIP
		title.autowrap_mode=TextServer.AUTOWRAP_OFF
		for element in ["","fire","water","earth"]:
			var cell=ui.row(profile)
			cell.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			cell.add_theme_constant_override("separation",Tokens.SPACE_XS)
			if element.is_empty():
				ui.icons.add(cell,"attack" if stat=="atk" else "defend",20)
				cell.tooltip_text="物理攻撃力" if stat=="atk" else "物理防御力"
			else:ElementBadges.add(cell,element,20)
			var amount=int(u.get(stat+element.capitalize(),0))
			if stat=="def" and element.is_empty():amount+=int(ui.data.get("standardDefense",{}).get(u.id,0))
			var value=l(cell,str(amount))
			value.tooltip_text=ElementBadges.MATCHUP_TIP
			value.autowrap_mode=TextServer.AUTOWRAP_OFF
	if u.has("carriedWeight"):
		var carried=float(u.get("carriedWeight",0))+float(u.get("fallenWeightShare",0));var limit=float(u.get("weightLimit",0))
		var weight_line=l(parent,"Wt %s / STR上限 %s%s" % [_format_number(carried),_format_number(limit),"（超過: SPD 50%）" if u.get("overburdened",false) else ""])
		if bool(u.get("overburdened",false)) or (limit>0.0 and carried>limit):
			weight_line.add_theme_color_override("font_color",Tokens.DANGER)
		if float(u.get("fallenWeightShare",0))>0:
			l(parent,"うち搬送 %s Wt" % _format_number(float(u.fallenWeightShare)))
	for pair in [["str","STR","strength"],["int","INT","intelligence"],["speed","SPD（行動速度）","speed"]]:
		var value=u.get("agi") if pair[0]=="speed" else stats.get(pair[0],u.get(pair[0]))
		var part=breakdown.get(pair[0],{});var suffix="補正：未取得"
		if part.has("growth"):
			suffix="成長＋%d / 基礎%d" % [part.growth,part.base]
			if int(part.get("equipment",0))!=0:suffix+=" / 装備%+d" % int(part.equipment)
		elif part.has("equipment"):suffix="装備%+d / AGI%d" % [part.equipment,part.agi]
		ui.icons.line(ui,parent,pair[2],pair[1]+" "+("未取得" if value==null else String.num(float(value),1).trim_suffix(".0"))+"（"+suffix+"）")
	if ui.state().get("formationVersion")==1:l(parent,"旧戦闘の陣形条件を継続中")
func pin_inspection(pos: int):
	inspection_pinned=true
	inspected_uid=str(ui.board.unit_at(pos).get("id",""))
	render_person()
func clear_inspection():
	if not inspection_pinned:return
	inspection_pinned=false;inspected_uid="";selected_cell=-1
	if not ui.board.inspected_enemy.is_empty():
		ui.board.inspected_enemy=""
		ui.board.overlay.queue_redraw()
	render_person(true)
func inspect_hover(uid: String,source=null):
	# A queued callback may carry an already freed Node. Validate this Variant
	# before calling any method or passing it through an Object-typed argument.
	if typeof(source)!=TYPE_NIL and not is_instance_valid(source):return
	var source_id: int=source.get_instance_id() if typeof(source)!=TYPE_NIL else 0
	if not live_board(source_id) or not submission_text.is_empty():return
	if not inspection_pinned:
		inspected_uid=uid;render_person(true)
	refresh_hover()
func show_skip_preview(effects: Array=[]) -> void:
	if not is_instance_valid(ui.battle_header):return
	var chances: Dictionary={}
	for effect in effects:
		if effect.has("skipChance") and not effect.get("alreadySkipping",false):
			chances[str(effect.id)]=roundi(effect.skipChance*100)
	var band=ui.battle_header.find_child("TurnOrder",true,false)
	if band==null:return
	for card in band.get_children():
		if not card.has_meta("unit_id"):continue
		var label: Label=card.find_child("TurnCardPosition",true,false)
		if label==null:continue
		var marker: String=label.get_meta("live_marker","")
		var id: String=str(card.get_meta("unit_id"))
		label.text=marker if not marker.is_empty() else " "
		if chances.has(id):
			label.text="次・休み予測 %d%%" % chances[id] if marker=="次" else "休み予測 %d%%" % chances[id]
			chances.erase(id) # Only the first upcoming occurrence can be skipped.

func invalidate_hover():
	hover_generation+=1;hover_stamp="";show_skip_preview()
	if is_instance_valid(ui.board):ui.board.hover_caption=""
func playing_result() -> bool:
	return ui.presenting or ui.data.get("presentation") is Dictionary or ui.state().get("result")!=null
func enemy_click_hint() -> String:
	if playing_result():return ""
	if action_menu:return "クリックで調べる"
	if ui.command!="action_attack" or item_list or skill_list or range_reference:return ""
	return "クリックで確認" if ui.preferences.confirm_battle_action else "クリックで即攻撃"

func attack_reason(target: Dictionary) -> String:
	if target.get("side")!="enemy":return ""
	var blocked=ap_block_reason("action_attack")
	if not blocked.is_empty():return blocked
	if porter_turn():return "ポーターは通常攻撃できません。"
	var cells=ui.data.get("ranges",{}).get("action_attack")
	if cells is Array and not cells.any(func(cell):return int(cell)==int(target.pos)):return "通常攻撃の射程外"
	return ""

func refresh_hover():
	if not live_board():return
	if not submission_text.is_empty() or playing_result() or ui.engine.disconnected or ui.preview_pending:
		if not hover_stamp.is_empty() or not ui.board.hover_caption.is_empty():invalidate_hover()
		return
	var uid=ui.board.hover_uid
	var stamp=JSON.stringify([uid,ui.generation,ui.engine.connection_generation,ap_view().get("token"),ui.command,ui.chosen,action_menu,item_list,skill_list,ui.state().get("actions"),ui.state().get("actor"),ui.data.get("skill")])
	if stamp==hover_stamp:return
	hover_stamp=stamp;hover_generation+=1;show_skip_preview()
	if uid.is_empty() or (ui.command=="action_move" and not action_menu):ui.board.hover_caption="";return
	var basic=action_menu and uid in ui.data.get("choices",{}).get("action_attack",[]) and not control_actor().is_empty()
	if (action_menu or ui.command=="action_attack") and not control_actor().is_empty() and not item_list and not skill_list and not range_reference and uid not in ui.data.get("choices",{}).get("action_attack",[]):
		var reason=attack_reason(unit(uid))
		if not reason.is_empty():
			ui.board.hover_caption="照準中　"+reason+("　"+enemy_click_hint() if action_menu else "")
			return
	var supported=ui.command in ["action_attack","action_skill"] or item_action(ui.command)
	if not basic and (action_menu or item_list or skill_list or ui.state().get("deploying",false) or not supported):
		ui.board.hover_caption="" if ui.state().get("deploying",false) else "行動を選択すると効果を予測" if action_menu else "命中：対象外";return
	ui.board.hover_caption="予測取得中…"
	request_hover(uid,hover_generation,ui.generation,ui.engine.connection_generation,ui.board.get_instance_id())
func request_hover(uid: String,token: int,generation: int,connection: int,source_id: int):
	var basic=action_menu
	var kind="action_attack" if basic else ui.command
	# Only a stable ID crosses awaits: an old board can be freed before either
	# the busy wait or transport response completes.
	while ui.engine.busy and not ui.closing:
		await ui.get_tree().process_frame
		if token!=hover_generation or not live_board(source_id):return
	if not live_board(source_id) or token!=hover_generation or ui.engine.disconnected or playing_result() or generation!=ui.generation or connection!=ui.engine.connection_generation:return
	var reply=await ui.engine.request({"op":"hover_preview","kind":kind,"uid":uid,"chosen":[] if basic else ui.chosen.duplicate()})
	if ui.handle_connection_loss(reply,connection):return
	if not live_board(source_id) or token!=hover_generation or generation!=ui.generation or connection!=ui.engine.connection_generation or ui.board.hover_uid!=uid or playing_result() or ui.preview_pending or basic!=action_menu:return
	if not reply.get("ok",false):ui.board.hover_caption="予測：未取得";return
	var prediction=reply.get("hover",{})
	if prediction.get("status")=="insufficient_mp":ui.board.hover_caption="実行不可（MP不足）";return
	if prediction.get("status")!="ready":ui.board.hover_caption="異なる2人の対象を指定" if prediction.get("status")=="needs_targets" else "対象外";return
	show_skip_preview(prediction.get("effectPreview",[]))
	var caption=("通常攻撃の" if basic else "")+hover_text(prediction)
	if kind=="action_attack":
		caption+="\n照準中　"+str(unit(uid).get("name",""))+"　"+enemy_click_hint()
	ui.board.hover_caption=caption

func field_hit(hit: Dictionary) -> String:
	if not ui.state().has("field"):return ""
	var parts=PackedStringArray()
	var focus=acting().get("focus",{})
	if focus.get("target")==hit.targetId:parts.append("%dC" % int(focus.count))
	if hit.has("push"):
		var push=hit.push
		parts.append("命中時 → %s%s%s HP−%d" % [coord(int(push.to))," 罠" if push.get("trap",false) else ""," 壁・岩に衝突" if push.get("wall",false) else " 衝突" if push.get("collision",false) else "",int(push.get("loss",0))])
		if push.get("interruptsCast",false):parts.append("命中すると詠唱中断")
		if push.has("removedTurnIfKilled"):parts.append("押し出しで撃破 → 敵の手番#%d消滅" % int(push.removedTurnIfKilled))
	return "　".join(parts)

func hover_text(prediction: Dictionary) -> String:
	var parts:=PackedStringArray()
	var has_accuracy:=false
	var has_status:=false
	for hit in prediction.get("damagePreview",[]):
		var remaining=maxi(0,int(unit(hit.recipientId).get("hp",0))-int(hit.hpLoss))
		if hit.has("accuracy"):
			parts.append(accuracy_text(hit.accuracy))
			has_accuracy=true
		var recipient=str(hit.recipientName)+("がかばう" if hit.get("targetId")!=null and hit.targetId!=hit.recipientId else "が受ける")
		parts.append("%s　%dダメージ（HP −%d → %d）" % [recipient,hit.get("damage",hit.hpLoss),hit.hpLoss,remaining])
		if remaining==0 and int(hit.hpLoss)>0:parts.append("命中時撃破")
		if hit.get("push") is Dictionary and int(hit.push.get("loss",0))>0:
			parts.append("衝突・罠適用後 HP %d" % maxi(0,remaining-int(hit.push.loss)))
		if hit.has("removedTurnIfKilled"):parts.append("倒せば敵の手番#%dが消える" % int(hit.removedTurnIfKilled))
		if not field_hit(hit).is_empty():parts.append(field_hit(hit))
	if prediction.get("fullHealth",false):parts.append("HP ＋0（HP満タン）")
	for effect in prediction.get("effectPreview",[]):
		if effect.has("orderDelta"):
			parts.append(tactical_text(effect))
			has_status=true
		if effect.has("mpAfter"):parts.append(mp_change_text(effect))
		if effect.get("cast",false):parts.append("次の本人の行動で指定マスへ発動・MP1")
		if effect.get("hp",0)>0:parts.append("HP ＋%d" % effect.hp)
		if effect.has("skipChance"):
			has_status=true
			var status="次回休み確定済み" if effect.get("alreadySkipping",false) else "次回休み %d%%" % roundi(effect.skipChance*100)
			parts.append("%s　%s" % [target_name(effect.id),status])
		if effect.get("position")!=null:parts.append(target_name(effect.id)+" → "+coord(int(effect.position)))
		if effect.get("mp",0)>0:parts.append("MP ＋%d" % effect.mp)
		if effect.get("boost",false):parts.append("攻撃×1.75 / 被害×0.65")
		if effect.get("cover")!=null or not effect.get("covers",[]).is_empty():parts.append("次の本人の番までかばう")
	if parts.is_empty():parts.append("効果なし")
	if not has_accuracy:
		parts.append("命中："+("%d%%" % int(prediction.accuracy) if prediction.get("accuracy")!=null else "対象外"))
	if not has_status and not prediction.get("damagePreview",[]).is_empty():parts.append("状態異常なし")
	return "予測　"+"\n".join(parts)

func menu_content(parent,kind: String) -> VBoxContainer:
	var wrapper=preload("res://sliding_menu.gd").new();wrapper.name=kind+"Slide";wrapper.opening=animate_menu;wrapper.fast=ui.checks_fast;animate_menu=false
	parent.add_child(wrapper);wrapper.content.name=kind;return wrapper.content
func close_menu():
	if ui.locked or ui.presenting or ui.closing or menu_transition:return
	menu_transition=true;menu_ticket+=1;var ticket=menu_ticket
	var wrapper=bottom_commands.find_child("BattleSkillListSlide" if expanded_menu=="action_skill" else "BattleItemListSlide",true,false)
	if wrapper!=null:wrapper.retract()
	await ui.get_tree().create_timer(.001 if ui.checks_fast else .2).timeout
	if ticket!=menu_ticket or ui.closing:return
	menu_transition=false;expanded_menu="";ui.invalidate_preview();item_list=false;skill_list=false;action_menu=true;ui.render()
func visual_only(control: Control):
	control.mouse_filter=Control.MOUSE_FILTER_IGNORE;control.focus_mode=Control.FOCUS_NONE
	control.process_mode=Node.PROCESS_MODE_DISABLED
	for child in control.get_children(true):
		if child is Control:visual_only(child)
func prepare_action(phase: Dictionary):
	var id=str(phase.get("action_id",""))
	if phase.get("phase")!="action" or id==shifted_action:return
	await ui.get_tree().process_frame
	if ui.closing or not live_board():return
	var band=ui.battle_header.find_child("TurnOrder",true,false)
	if band==null:return
	var first=band.find_child("TurnCard_0",false,false);var second=band.find_child("TurnCard_1",false,false)
	if first==null:return
	var scroll=band.get_parent();scroll.scroll_vertical=0
	queue_distance=int(second.position.y-first.position.y) if second!=null else int(first.size.y+QUEUE_GAP)
	if phase.get("kind")=="action_skip":
		var flying=first.duplicate(0);flying.name="TurnSkipFlight";middle.add_child(flying);flying.position=first.global_position-middle.global_position;flying.z_index=30;visual_only(flying)
		first.modulate.a=0
		animation_trace.append({"action":id,"stage":"skip_fly_right","actor":phase.get("actor_id")})
		var flight=ui.create_tween().bind_node(flying);flight.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS);flight.tween_property(flying,"position:x",middle.size.x+first.size.x,UiMotion.duration(UiMotion.FAST,ui)).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
		await flight.finished
		if is_instance_valid(flying):flying.queue_free()
	if ui.closing or not is_instance_valid(scroll):return
	animation_trace.append({"action":id,"stage":"queue_slide","distance":queue_distance})
	var slide=ui.create_tween();slide.tween_property(scroll,"scroll_vertical",queue_distance,UiMotion.duration(.055,ui)).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
	await slide.finished
	if ui.closing:return
	shifted_action=id;animation_trace.append({"action":id,"stage":"turn_skipped" if phase.get("kind")=="action_skip" else "character_action"})
	if animation_trace.size()>90:animation_trace=animation_trace.slice(-90)
