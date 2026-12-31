extends Control
signal move_aim_changed(cell: int)
signal cell_clicked(pos: int)
signal deploy_drag(uid: String, pos: int)
signal deployment_assigned(uid: String, pos: Variant)
const Ganza=preload("res://ganza.gd")
const Rio=preload("res://rio.gd")
const SheetMotion=preload("res://sheet_motion.gd")
const DeploymentDrag=preload("res://deployment_drag.gd")
const ScreenGrid=preload("res://screen_grid.gd")
const Tokens=preload("res://ui_tokens.gd")
var tutorial_placement: Dictionary={}
var deployment_ui
var battle_play_width := 0.0
var deployment_bottom_limit := 0.0
var suppress_deployment_release := false
signal cancel_requested
signal unit_hovered(uid: String)
const CELL = 1.35
var units: Array = [] # Demo scenery consumes an empty visual roster; gameplay is below.
var camera_mode := 0
var preferences
var camera_pan := Vector2.ZERO
var camera_yaw := 0.0
var camera_pitch := 0.7
var camera_drag := 0
var orbit_start := Vector2.ZERO
var orbit_dragged := false
var right_panel: Control
var party_overlay: Control
var world
var defense_marker: Node3D
var sluice_works: Node3D
var grille_motion: Tween
var grille_open := false
var view: SubViewport
var viewport_container: SubViewportContainer
var prediction_region: Control
var overlay: Control
var skill_effects: Control
var effect_action: Dictionary = {}
var last_animated_phase := ""
var portraits
var data: Dictionary = {}
var preview: Dictionary = {}
const MOVE_RANGE := Color("#58e78a")
const ALLY_RANGE := Color("#35e6ff")
const ENEMY_RANGE := Color("#ff6269")
var targeting := false
var legend_height := 0.0

static func turn_order_width(view_width: float) -> float:
	return clampf(view_width*.2,248,308)

var kind := "action_attack"
var reference_mode := false
var selected := ""
var control_actor_id := ""
var targets: Array = []
var actors: Dictionary = {}
var ghost: Sprite3D
const CAMERA_HINT = "左ドラッグ: 移動 / 右ドラッグ: 角度 / ホイール: 拡大縮小"
var pressed_cell := -1
# The trial consumes only a fresh pointer gesture. Keyboard activations,
# drags and presses already in flight cannot confirm a later forecast.
var pointer_epoch := 0
var pointer_pressed_at := 0
var pointer_release := false
var pointer_origin := Vector2.ZERO
var clean_press := false
var unit_press := false
var pan_distance := Vector2.ZERO
var pan_started := false
var pulse := 0.0
var hit_tween: Tween
var fall = preload("res://battle_fall.gd").new()
var low_hp_font: FontVariation
var inspected_enemy := ""
var hover_uid := ""
var formation_help := false
func show_formation_help(enabled):
	formation_help=enabled
	if is_instance_valid(overlay):overlay.queue_redraw()

var move_hint := false
var aim_cell := -1
var aim_enemy := ""

# JSON numbers can arrive as floats, while pointer cells are integers.
func hinted_move_cells() -> PackedInt32Array:
	if not move_hint or data.get("presentation") is Dictionary or reference_mode:return PackedInt32Array()
	return PackedInt32Array(data.get("choices",{}).get("action_move",[]))

func move_hint_text(cell: int) -> String:
	return "「移動」を選び、このマスを指定" if cell in hinted_move_cells() and unit_at(cell).is_empty() else ""

func follow_aim(p: int, unit: Dictionary):
	var deploying: bool = bool(data.get("state",{}).get("deploying",false))
	if not deploying and not move_hint and kind not in ["action_move","action_skill","action_return"]:return
	if reference_mode:return
	if not deploying and kind=="action_move" and unit.get("side")=="enemy" and unit.get("hp",0)>0:aim_enemy=str(unit.id)
	if aim_cell!=p:
		aim_cell=p
		if move_hint:move_aim_changed.emit(p)
		overlay.queue_redraw()

static func deployment_hover_summary(data_dict: Dictionary, ally_id: String, cell: int) -> Dictionary:
	var st: Variant = data_dict.get("state", {})
	if not (st is Dictionary) or cell < 0 or cell >= 50 or ally_id.is_empty():
		return {}
	var units: Array = st.get("units", [])
	var ally: Dictionary = {}
	for entry in units:
		var u: Dictionary = entry
		if str(u.get("id", "")) == ally_id and u.get("side") == "ally" and int(u.get("hp", 0)) > 0:
			ally = u
			break
	if ally.is_empty():
		return {}
	var q: Array = data_dict.get("queue", [])
	var turn_rank: int = -1
	var enemy_first: int = -1
	for i in range(q.size()):
		var row: Dictionary = q[i]
		if turn_rank < 0 and str(row.get("id", "")) == ally_id and not row.get("skip",false):
			turn_rank = i + 1
		if enemy_first < 0 and str(row.get("side", "")) == "enemy":
			enemy_first = i + 1
	var status: String="predicted" if turn_rank>0 else "unavailable"
	var first_turns=data_dict.get("allyFirstTurns",{})
	for entry in first_turns.get("entries",[]):
		if entry.get("id")==ally_id:
			status=str(entry.get("status","unavailable"))
			turn_rank=int(entry.rank) if entry.get("rank")!=null and status=="predicted" else -1
			break
	var reaches: Dictionary = {}
	for info_item in data_dict.get("enemyInfo", []):
		var info: Dictionary = info_item
		reaches[str(info.get("id", ""))] = int(info.get("normalReach", 1))
	var cx: int = cell % 10
	var cy: int = floori(float(cell) / 10.0)
	var attackers: Array[String] = []
	var reachable_enemies: Array[String] = []
	var deployment=data_dict.get("deployment",{}).get(ally_id,{})
	var ally_move: int = int(deployment.get("moveReach",-1))
	var ally_reach: int = int(deployment.get("normalReach",-1))
	var known_reach: bool = ally_move>=0 and ally_reach>=0
	var is_porter: bool = str(ally.get("job", "")) == "job_porter"
	for entry in units:
		var e: Dictionary = entry
		if e.get("side") != "enemy" or int(e.get("hp", 0)) <= 0:
			continue
		var ep: int = int(e.get("pos", -1))
		if ep < 0 or ep >= 50:
			continue
		var dist: int = absi(cx - (ep % 10)) + absi(cy - floori(float(ep) / 10.0))
		var e_reach: int = int(reaches.get(str(e.get("id", "")), int(e.get("reach", 1))))
		if dist <= e_reach:
			attackers.append(str(e.get("id", "")))
		if not is_porter and known_reach and dist <= ally_move + ally_reach:
			reachable_enemies.append(str(e.get("id", "")))
	return {
		"allyId": ally_id,
		"cell": cell,
		"turnRank": turn_rank,
		"turnRankStatus": status,
		"turnRankLimit": int(first_turns.get("limit",128)),
		"knownReach": known_reach,
		"enemyFirstRank": enemy_first,
		"inEnemyRange": not attackers.is_empty(),
		"isBlindSpot": attackers.is_empty(),
		"attackers": attackers,
		"reachableEnemies": reachable_enemies,
		"porter": is_porter,
	}

static func deployment_hover_caption(summary: Dictionary) -> String:
	if summary.is_empty():
		return ""
	var turn_part: String = "開戦#%d" % int(summary.turnRank) if int(summary.get("turnRank", -1)) > 0 else "開戦%d枠外" % int(summary.get("turnRankLimit",128)) if summary.get("turnRankStatus")=="outside" else "開戦順位?"
	var foe_part: String = "敵初手#%d" % int(summary.enemyFirstRank) if int(summary.get("enemyFirstRank", -1)) > 0 else "敵初手なし"
	var range_part: String = "敵射程外・移動後は注意" if bool(summary.get("isBlindSpot", false)) else "被弾注意・敵%d体の射程内" % (summary.get("attackers", []) as Array).size()
	var reach_count: int = (summary.get("reachableEnemies", []) as Array).size()
	var reach_part: String = "ポーターは攻撃不可" if summary.get("porter",false) else "自分の移動＋射程内 %d体" % reach_count if summary.get("knownReach",false) else "移動＋射程未確定"
	return "%s / %s ｜ %s ｜ %s" % [turn_part, foe_part, range_part, reach_part]

func next_attack(option: Dictionary) -> Dictionary:
	var target=inspected_enemy if not inspected_enemy.is_empty() else aim_enemy
	for attack in option.get("targets",[]):
		if attack.id==target:return attack
	return {}

func move_outlook() -> String:
	if reference_mode or not preview.is_empty() or data.get("presentation") is Dictionary:return ""
	if kind in ["action_skill","action_return"] and aim_cell>=0:
		var info=data.get("skillInfo")
		if kind=="action_return" or (info is Dictionary and info.get("target")=="cell") or data.get("skill")=="スタンプ":
			if aim_cell in legal_target_cells():
				var cost="　MP %d" % int(info.cost) if kind=="action_skill" and info is Dictionary and info.has("cost") else ""
				return "対象　"+preload("res://battle_text.gd").coord(aim_cell)+cost
	if kind!="action_move":return ""
	var option=data.get("moveOptions",{}).get(str(aim_cell),{})
	if option.is_empty():return ""
	if option.has("hazard"):
		var event=option.hazard
		if event.has("pickup"):return "薬草 HP＋%d・やり直し不可" % int(event.heal)
		return "跳ね罠 → %s%s　HP−%d" % [preload("res://battle_text.gd").coord(int(event.to))," 衝突" if event.collision else "",int(event.loss)]
	if option.breakthrough:return "突破勝利" if data.state.has("field") else "突破"
	var hit=next_attack(option)
	if not hit.is_empty():return "次の通常攻撃　%s\n%dダメージ　命中率%d%%" % [hit.name,hit.damage,hit.hit]
	return "移動先　"+preload("res://battle_text.gd").coord(aim_cell)
var hover_caption := "":
	set(value):
		if hover_caption!=value:
			hover_caption=value
			if is_instance_valid(overlay):overlay.queue_redraw()
var keyboard_cell := 24
var placement_keyboard := false

func sync_placement_cursor():
	if not data.get("state") is Dictionary or not data.state.get("deploying",false):
		placement_keyboard=false
		return
	for u in data.state.units:
		if u.id==selected and u.get("pos")!=null and int(u.pos)>=0:
			keyboard_cell=int(u.pos)
			return

var last_visual_phase := ""
var projected_pitch := Vector2(64,48)
var visual_height := 1.55
var visual_width := 1.55
var portrait_images: Dictionary = {}
func _ready():
	low_hp_font=FontVariation.new();low_hp_font.base_font=ThemeDB.fallback_font;low_hp_font.variation_embolden=1.0
	custom_minimum_size=Vector2(120,80)
	focus_mode=Control.FOCUS_ALL;clip_contents=true
	size_flags_horizontal=Control.SIZE_EXPAND_FILL;size_flags_vertical=Control.SIZE_EXPAND_FILL
	right_panel=self
	viewport_container=SubViewportContainer.new()
	viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_container.stretch=true
	viewport_container.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(viewport_container)
	view=SubViewport.new();view.own_world_3d=true;view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	viewport_container.add_child(view)
	world=load("res://demo_courtyard.gd").new();world.lab=self;view.add_child(world)
	world.selection.visible=false
	if preferences!=null:
		var saved=preferences.camera();camera_pan=saved.get("pan",Vector2.ZERO);camera_yaw=float(saved.get("yaw",0.0));camera_pitch=clampf(float(saved.get("pitch",0.7)),0.2,1.4);world.zoom=clampf(float(saved.get("zoom",16.5)),10,24)
	ghost=Sprite3D.new();ghost.billboard=BaseMaterial3D.BILLBOARD_ENABLED;ghost.modulate=Color(1,1,1,.4)
	ghost.no_depth_test=true;ghost.visible=false;world.add_child(ghost)
	skill_effects=preload("res://skill_effect_layer.gd").new();skill_effects.name="SkillEffects";skill_effects.board_ref=weakref(self)
	skill_effects.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(skill_effects)
	overlay=Control.new();overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(overlay);overlay.draw.connect(draw_overlay)
	prediction_region=Control.new();prediction_region.name="BattlePredictionRegion"
	prediction_region.mouse_filter=Control.MOUSE_FILTER_IGNORE;prediction_region.hide();overlay.add_child(prediction_region)
	resized.connect(func():call_deferred("update_camera"))
	call_deferred("update_camera")
	gui_input.connect(input_event)
	mouse_exited.connect(func():follow_aim(-1,{});set_hover(""))
	focus_entered.connect(func():set_hover(str(unit_at(keyboard_cell).get("id","")),true))
	focus_exited.connect(func():set_hover("",true))
	visibility_changed.connect(_sync_visibility)
	_sync_visibility()
func _has_pulse() -> bool:
	var formed=data.get("formed",{})
	if formed is Dictionary and (bool(formed.get("ally",false)) or bool(formed.get("enemy",false))):
		return true
	return kind=="action_move" and preview.has("formationSlots") and bool(preview.get("formationAfter",false))
func _sync_visibility():
	var active=is_visible_in_tree()
	if is_instance_valid(view):
		view.render_target_update_mode=SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if not active:
		placement_keyboard=false
		reset_animation();effect_action.clear();last_animated_phase=""
	set_process(active and _has_pulse())
	if active and is_instance_valid(overlay):overlay.queue_redraw()
func set_hover(uid: String,focus_changed:=false):
	if uid==hover_uid and not focus_changed:return
	# A focus refresh over the same unit reuses the current forecast.
	if uid!=hover_uid or uid.is_empty():hover_caption=""
	hover_uid=uid;tooltip_text="";unit_hovered.emit(uid);overlay.queue_redraw()
func cell_world(c: Vector2i) -> Vector3:
	return Vector3((c.x-4.5)*CELL,.15,(c.y-2.0)*CELL)
func point(p: int) -> Vector3: return cell_world(Vector2i(p%10,p/10))
func project(v: Vector3) -> Vector2:
	return world.camera.unproject_position(v)*size/Vector2(view.size)
func project_cell(p: int) -> Vector2: return project(point(p)+Vector3(0,.03,0))
func cell_at(at: Vector2) -> int:
	var scaled=at*Vector2(view.size)/size
	var origin=world.camera.project_ray_origin(scaled)
	var direction=world.camera.project_ray_normal(scaled)
	var hit=Plane(Vector3.UP,.15).intersects_ray(origin,direction)
	if hit==null: return -1
	var x=int(floor(hit.x/CELL+5.0));var y=int(floor(hit.z/CELL+2.5))
	return y*10+x if x>=0 and x<10 and y>=0 and y<5 else -1
func unit_at(p: int) -> Dictionary:
	for u in (data.get("state",{}) as Dictionary).get("units",[]):
		if int(u.pos)==p and u.hp>0: return u
	return {}
func sprite_unit_at(at: Vector2) -> Dictionary:
	# Compare visible sprite pixels and models in camera depth order.
	if not Rect2(Vector2.ZERO,size).has_point(at) or size.x<=0 or size.y<=0:return {}
	var camera: Camera3D=world.camera
	var scaled=at*Vector2(view.size)/size
	var origin=camera.project_ray_origin(scaled);var direction=camera.project_ray_normal(scaled)
	var normal=camera.global_basis.z;var denominator=direction.dot(normal)
	if absf(denominator)<.00001:return {}
	var nearest=INF;var result={}
	for u in data.get("state",{}).get("units",[]):
		if u.hp<=0 or not actors.has(u.id):continue
		var model=actors[u.id].get("chief",actors[u.id].get("rio"))
		if model:
			var depth=model.pick(origin,direction)
			if depth<nearest:
				nearest=depth
				result=u
			continue
		var sprite: Sprite3D=actors[u.id].sprite
		if not sprite.is_visible_in_tree() or sprite.texture==null:continue
		var distance=(sprite.global_position-origin).dot(normal)/denominator
		if distance<0 or distance>=nearest:continue
		var relative=origin+direction*distance-sprite.global_position
		var scale_=sprite.global_basis.get_scale();var pixel_size=Vector2(scale_.x,scale_.y)*sprite.pixel_size
		if pixel_size.x<=0 or pixel_size.y<=0:continue
		var dimensions=Vector2(sprite.texture.get_size())
		var pixel=Vector2(relative.dot(camera.global_basis.x),-relative.dot(camera.global_basis.y))/pixel_size+dimensions*.5
		pixel-=Vector2(sprite.offset.x,-sprite.offset.y)
		if not Rect2(Vector2.ZERO,dimensions).has_point(pixel):continue
		var sample=Vector2i(floori(pixel.x),floori(pixel.y))
		if sprite.flip_h:sample.x=int(dimensions.x)-1-sample.x
		if sprite.flip_v:sample.y=int(dimensions.y)-1-sample.y
		if not portrait_images.has(sprite.texture):
			var image=sprite.texture.get_image()
			if image==null:continue
			if image.is_compressed() and image.decompress()!=OK:continue
			portrait_images[sprite.texture]=image
		if portrait_images[sprite.texture].get_pixelv(sample).a<sprite.alpha_scissor_threshold:continue
		nearest=distance;result=u
	return result
func hover_unit_at(at: Vector2) -> Dictionary:
	# Hover and click both resolve the floor cell, regardless of portrait overlap.
	return unit_at(cell_at(at))
func input_event(event):
	if reference_mode and event is InputEventKey and event.keycode in [KEY_ENTER,KEY_KP_ENTER]:accept_event();return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER] and data.get("state",{}).get("deploying",false):
			if not placement_keyboard:sync_placement_cursor()
			placement_keyboard=true
			overlay.queue_redraw()
		var x=keyboard_cell%10;var y=int(keyboard_cell/10)
		match event.keycode:
			KEY_LEFT:x=maxi(0,x-1)
			KEY_RIGHT:x=mini(9,x+1)
			KEY_UP:y=maxi(0,y-1)
			KEY_DOWN:y=mini(4,y+1)
			KEY_ENTER,KEY_KP_ENTER:cell_clicked.emit(keyboard_cell);accept_event();return
			_:return
		keyboard_cell=y*10+x;follow_aim(keyboard_cell,unit_at(keyboard_cell));set_hover(str(unit_at(keyboard_cell).get("id","")),true);accept_event();overlay.queue_redraw();return
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_RIGHT:
			if event.pressed:
				camera_drag=MOUSE_BUTTON_RIGHT
				orbit_start=event.position
				orbit_dragged=false
				pressed_cell=-1
			accept_event();return
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			world.zoom=clampf(world.zoom+(-.6 if event.button_index==MOUSE_BUTTON_WHEEL_UP else .6),10,24);update_camera();persist_camera();accept_event();return
		if event.button_index==MOUSE_BUTTON_LEFT:
			var pos=cell_at(event.position)
			if event.pressed:
				suppress_deployment_release=false
				keyboard_cell=pos if pos>=0 else keyboard_cell
				if has_focus():set_hover(str(unit_at(keyboard_cell).get("id","")),true)
				elif focus_mode!=FOCUS_NONE:grab_focus()
				var occupant=sprite_unit_at(event.position)
				if occupant.is_empty():occupant=unit_at(pos)
				unit_press=not occupant.is_empty()
				pressed_cell=pos
				pointer_origin=event.position
				pointer_pressed_at=Time.get_ticks_msec()
				clean_press=not event.double_click
				pan_started=false;pan_distance=Vector2.ZERO
				camera_drag=MOUSE_BUTTON_LEFT if occupant.is_empty() else 0
			elif suppress_deployment_release or get_viewport().gui_is_dragging():
				# Native D&D alone owns release once a drag began, including cancel.
				unit_press=false;suppress_deployment_release=false;accept_event();return
			else:
				unit_press=false
				if camera_drag==MOUSE_BUTTON_LEFT:camera_drag=0
				if pan_started:persist_camera();pan_started=false
				elif not reference_mode:
					pointer_release=clean_press and pos==pressed_cell and event.position.distance_to(pointer_origin)<drag_threshold()
					if pressed_cell>=0:cell_clicked.emit(pressed_cell)
					pointer_release=false
					clean_press=false
				pressed_cell=-1
	if event is InputEventMouseMotion:
		if unit_press and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
			pan_distance+=event.relative
			if pan_distance.length()>=drag_threshold():pressed_cell=-1
		if camera_drag!=0:
			if camera_drag==MOUSE_BUTTON_LEFT:
				var delta=event.relative
				if not pan_started:
					pan_distance+=delta
					if pan_distance.length()<drag_threshold():return
					pan_started=true;delta=pan_distance
				camera_pan=(camera_pan+delta*world.zoom/maxf(1,size.x)).clamp(Vector2(-12,-8),Vector2(12,8))
			else:
				var delta=event.relative
				if not orbit_dragged:
					delta=event.position-orbit_start
					if delta.length()<drag_threshold():return
					orbit_dragged=true
				camera_yaw-=delta.x*.008
				camera_pitch=clampf(camera_pitch+delta.y*.008,0.2,1.4)
			update_camera();accept_event();return
		var u=hover_unit_at(event.position)
		follow_aim(cell_at(event.position),u)
		set_hover(str(u.get("id","")))
func drag_threshold() -> float:
	return float(ProjectSettings.get_setting("gui/common/default_drag_threshold",10))
func persist_camera():
	if preferences!=null and world!=null:preferences.store_camera({"pan":camera_pan,"yaw":camera_yaw,"pitch":camera_pitch,"zoom":world.zoom})
func _get_drag_data(at_position: Vector2):
	if not is_instance_valid(deployment_ui) or reference_mode or camera_drag!=0:return null
	var member=sprite_unit_at(at_position)
	if member.is_empty():member=unit_at(cell_at(at_position))
	if member.get("side")!="ally" or member.get("hp",0)<=0:return null
	var payload=DeploymentDrag.make_payload(deployment_ui,str(member.id),"board")
	if payload==null:return null
	suppress_deployment_release=true
	set_drag_preview(DeploymentDrag.preview(deployment_ui,str(member.id)))
	set_hover("")
	return payload
func _can_drop_data(at_position: Vector2,payload) -> bool:
	if not is_instance_valid(deployment_ui) or not DeploymentDrag.valid(deployment_ui,payload):return false
	var global_at=get_global_transform_with_canvas()*at_position
	if not Rect2(Vector2.ZERO,size).has_point(at_position) or not get_viewport_rect().has_point(global_at):return false
	var cell=cell_at(at_position)
	if cell<0:return payload.source=="board" and DeploymentDrag.can_remove(deployment_ui,str(payload.uid))
	if outside_deployment_side(str(payload.uid),cell):return false
	var occupant=unit_at(cell)
	if not occupant.is_empty() and occupant.get("side")!="ally":return false
	if payload.source=="board" or (payload.source=="roster" and DeploymentDrag.deployed(deployment_ui).has(payload.uid)):return true
	if not occupant.is_empty():return DeploymentDrag.can_remove(deployment_ui,str(occupant.id))
	var roster=deployment_ui.campaign().get("deploymentRoster",{})
	return int(roster.get("remaining",0))>0
func outside_deployment_side(uid: String,cell: int) -> bool:
	return cell%10>=5 and not can_deploy_enemy_side(uid)
func can_deploy_enemy_side(uid: String) -> bool:
	if deployment_ui.state().has("beacon"):return false
	for member in deployment_ui.state().get("units",[]):
		if str(member.get("id",""))==uid and member.get("side")=="ally":return bool(member.get("canDeployEnemySide",false))
	for member in deployment_ui.roster():
		if str(member.get("id",""))==uid:
			var stats=member.get("stats",{})
			var effects=stats.get("effects",[]) if stats is Dictionary else []
			return effects is Array and effects.has("skill_invasion")
	return false
func _drop_data(at_position: Vector2,payload):
	if not _can_drop_data(at_position,payload) or not DeploymentDrag.consume(deployment_ui,payload):return
	var cell=cell_at(at_position)
	suppress_deployment_release=true
	deployment_assigned.emit(str(payload.uid),null if cell<0 else cell)
func _input(event):
	if placement_keyboard and ((event is InputEventMouseButton and event.pressed) or (event is InputEventMouseMotion and event.relative!=Vector2.ZERO)):
		placement_keyboard=false
		overlay.queue_redraw()
	# A rebuilding HUD may intercept a press before board GUI dispatch.
	if event is InputEventKey or (event is InputEventMouseButton and event.pressed):
		pointer_epoch+=1
		clean_press=false
	if event is InputEventMouseMotion and clean_press and event.position.distance_to(pointer_origin)>=drag_threshold():
		clean_press=false
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and is_instance_valid(party_overlay) and party_overlay.is_visible_in_tree():
		var focus:=get_viewport().gui_get_focus_owner()
		if focus!=null and party_overlay.is_ancestor_of(focus):
			# Godot assigns mouse focus before gui_input. Keep keyboard navigation available after this click.
			focus_mode=FOCUS_NONE
			set_deferred("focus_mode",FOCUS_ALL)
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE and get_viewport().gui_is_dragging():
		var payload=get_viewport().gui_get_drag_data()
		if payload is Dictionary and payload.get("kind")=="deployment_member":
			suppress_deployment_release=true;get_viewport().gui_cancel_drag();get_viewport().set_input_as_handled();return
	if camera_drag!=0 and event is InputEventMouseButton and not event.pressed and event.button_index==camera_drag:
		camera_drag=0
		if pan_started:
			pan_started=false;persist_camera();get_viewport().set_input_as_handled()
		elif event.button_index==MOUSE_BUTTON_RIGHT:
			if orbit_dragged:persist_camera()
			else:cancel_requested.emit()
			get_viewport().set_input_as_handled()
func compact_board() -> bool:return size.y<300
func framing_bounds() -> Rect2:
	var result=Rect2();var first=true
	for x in [-7.2,7.2]:
		for z in [-3.8,3.8]:
			for y in [.15,1.15]:
				var screen=project(Vector3(x,y,z))
				if first:result=Rect2(screen,Vector2.ZERO);first=false
				else:result=result.expand(screen)
	return result
func update_camera():
	if world==null or world.camera==null or view.size.x<=0 or view.size.y<=0 or size.y<=0:return
	var camera: Camera3D=world.camera
	var pan=Vector3(-camera_pan.x,0,-camera_pan.y).rotated(Vector3.UP,camera_yaw)
	var target=Vector3(0,.6,-1.1)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL;camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.size=world.zoom*maxf(1.0,size.x/maxf(1,size.y)/1.62)
	if battle_play_width>0:
		camera.size=maxf(camera.size,world.zoom*(10*CELL/16.5)*size.x/battle_play_width)
	camera.position=target+Vector3(sin(camera_yaw)*cos(camera_pitch),sin(camera_pitch),cos(camera_yaw)*cos(camera_pitch))*22
	camera.look_at(target)
	# Reserve the new preparation footer without changing stored pan/zoom or battle framing.
	if bool(data.get("state",{}).get("deploying",false)) and deployment_bottom_limit>0:
		var bottom=-INF
		for pos in range(50):bottom=maxf(bottom,project_cell(pos).y)
		var pixels_per_unit=project(target+camera.global_basis.y).distance_to(project(target))
		if bottom>deployment_bottom_limit-20 and pixels_per_unit>0:
			camera.position+=camera.global_basis.y*((deployment_bottom_limit-20-bottom)/pixels_per_unit)
	camera.position+=pan
	projected_pitch=measure_cell_pitch();visual_height=1.55
	if compact_board():
		var max_pixels=1.0
		for pos in range(50):max_pixels=maxf(max_pixels,project(point(pos)+camera_up()).distance_to(project(point(pos))))
		visual_height=minf(1.55,projected_pitch.y*.78/max_pixels);visual_width=projected_pitch.x*.72/max_pixels
	refresh_actor_scale()
	if is_instance_valid(overlay):overlay.queue_redraw()
func cell_pitch() -> Vector2:return projected_pitch
func measure_cell_pitch() -> Vector2:
	var pitch=Vector2(INF,INF)
	for pos in range(50):
		if pos%10<9:pitch.x=minf(pitch.x,project_cell(pos).distance_to(project_cell(pos+1)))
		if pos<40:pitch.y=minf(pitch.y,project_cell(pos).distance_to(project_cell(pos+10)))
	return pitch
func sprite_height() -> float:return visual_height
func camera_up() -> Vector3:return world.camera.global_basis.y
func sprite_origin(sprite: Sprite3D=null) -> Vector3:
	if not compact_board():
		if sprite and sprite.has_node("SheetMotion"):return Vector3(0,visual_height*.5+.035,0)
		return Vector3(0,.75,0)
	var height=visual_height if sprite==null or sprite.texture==null else sprite.pixel_size*sprite.texture.get_height()
	return camera_up()*height*.5
func texture_pixel_size(texture: Texture2D) -> float:
	if texture==null:return .01
	var pixels=visual_height/texture.get_height()
	return minf(pixels,visual_width/texture.get_width()) if compact_board() else pixels
func refresh_actor_scale():
	for nodes in actors.values():
		if nodes.has("chief"):nodes.chief.scale=Vector3.ONE*visual_height*.59
		if nodes.has("rio"):nodes.rio.scale=Vector3.ONE*visual_height*.61
		if nodes.sprite.texture:nodes.sprite.pixel_size=texture_pixel_size(nodes.sprite.texture)
		if not hit_tween or not hit_tween.is_running():nodes.sprite.position=sprite_origin(nodes.sprite)
	if is_instance_valid(ghost) and ghost.visible and ghost.texture and preview.get("destination")!=null:
		ghost.pixel_size=texture_pixel_size(ghost.texture);ghost.position=point(int(preview.destination))+sprite_origin(ghost)
func update_state(d: Dictionary, pr: Dictionary, command: String, uid: String, chosen: Array, control_actor: String=""):
	submitted_cell=-1
	var phase_key=JSON.stringify(d.get("presentation"))
	if phase_key!=last_visual_phase:
		var same_action=d.get("presentation") is Dictionary and data.get("presentation") is Dictionary and d.presentation.get("action_id")==data.presentation.get("action_id")
		if same_action:
			for nodes in actors.values():
				if nodes.has("sheet"):nodes.sheet.release_strike()
			reset_portrait_animation()
			if is_instance_valid(skill_effects):skill_effects.end_phase()
		else:
			var prior=data.get("presentation")
			var following=d.get("presentation")
			var handoff=prior is Dictionary and ((following==null and prior.phase=="settled") or (following is Dictionary and following.id==prior.id))
			reset_animation(handoff)
	if not d.get("presentation") is Dictionary:
		effect_action.clear();last_animated_phase=""
	elif d.presentation.get("action_id")!=effect_action.get("action_id"):
		effect_action.clear()
	last_visual_phase=phase_key
	if d.has("hardThreat") and (d!=data or pr!=preview):hard_trial_hover={}
	if control_actor!=control_actor_id or command!=kind or d.get("state",{}).get("actions")!=data.get("state",{}).get("actions"):
		aim_cell=-1;aim_enemy=""
	var previous_selection=selected
	data=d;preview=pr;kind=command;selected=uid;targets=chosen;control_actor_id=control_actor
	var state: Dictionary=d.get("state") if d.get("state") is Dictionary else {}
	if not placement_keyboard or previous_selection!=selected or not state.get("deploying",false):
		sync_placement_cursor()
	var phase: Dictionary=d.get("presentation") if d.get("presentation") is Dictionary else {}
	sync_sluice_works(state.get("sluice"))
	sync_defense_marker(state.get("defense"))
	var live_ids=[]
	for u in state.get("units",[]):
		live_ids.append(u.id)
		if not actors.has(u.id):
			var root=Node3D.new();world.add_child(root)
			var sprite=Sprite3D.new();sprite.billboard=BaseMaterial3D.BILLBOARD_ENABLED;sprite.position.y=.75
			sprite.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			sprite.alpha_cut=SpriteBase3D.ALPHA_CUT_DISCARD;sprite.alpha_scissor_threshold=.15
			root.add_child(sprite)
			var label=Label3D.new();label.position.y=1.65;label.pixel_size=.0045;label.font_size=34
			label.billboard=BaseMaterial3D.BILLBOARD_ENABLED;label.no_depth_test=true;label.outline_size=8;root.add_child(label)
			actors[u.id]={"root":root,"sprite":sprite,"label":label}
		var nodes=actors[u.id]
		var is_chief=u.id==state.get("banditChiefId")
		if is_chief and not nodes.has("chief"):
			nodes.chief=Ganza.new()
			nodes.root.add_child(nodes.chief)
		elif not is_chief and nodes.has("chief"):
			nodes.chief.end_shot(self)
			nodes.chief.queue_free()
			nodes.erase("chief")
		var custom=portraits.overrides.has(u.id)
		var bank:SpriteFrames
		var animate_actor=not custom and not is_chief and not preload("res://ui_motion.gd").is_reduced(deployment_ui)
		if animate_actor:
			bank=SheetMotion.for_unit(u,portraits.characters)
		var is_rio=animate_actor and bank==null and u.id=="character_rio" and Rio.available(u,d.get("campaign",{}).get("roster",[]))
		if is_rio and not nodes.has("rio"):
			nodes.rio=Rio.new()
			nodes.root.add_child(nodes.rio)
		elif not is_rio and nodes.has("rio"):
			nodes.rio.hide()
			nodes.rio.queue_free()
			nodes.erase("rio")
		nodes.sprite.visible=not is_chief and not is_rio
		nodes.root.position=point(int(u.pos))
		nodes.root.visible=u.hp>0 or (phase.get("phase")=="hurt" and phase.get("unit_id")==u.id)
		if nodes.has("sheet") and nodes.sheet.frames!=bank:
			nodes.sheet.detach()
			nodes.erase("sheet")
		if bank:
			if not nodes.has("sheet"):
				nodes.sheet=SheetMotion.new(nodes.sprite,bank,u.id,u.side=="enemy")
				nodes.sprite.add_child(nodes.sheet)
			elif u.hp>0 and nodes.sheet.clip=="down":
				nodes.sheet.reset()
		else:
			nodes.sprite.texture=portraits.texture(u) if nodes.sprite.visible else null
			nodes.sprite.flip_h=false
		if nodes.sprite.texture:nodes.sprite.pixel_size=1.55/nodes.sprite.texture.get_height()
		nodes.label.text="%s\n%d/%d%s" % [u.name,u.hp,u.max," 防" if u.get("guard",false) else ""]
		var low=u.max>0 and u.hp*4<u.max
		nodes.label.modulate=Color("#ff9494") if low else Color("#a9ede0") if u.side=="ally" else Color("#f3b4b4")
		nodes.label.font=low_hp_font if low else ThemeDB.fallback_font
		nodes.label.visible=false # Fixed-size 2D callouts and bars replace overlapping world labels.
	for uid_ in actors.keys():
		if not live_ids.has(uid_):actors[uid_].root.queue_free();actors.erase(uid_)
	for texture in portrait_images.keys():
		if not actors.values().any(func(nodes):return nodes.sprite.texture==texture):portrait_images.erase(texture)
	ghost.visible=false
	if preview.get("destination")!=null:
		for u in state.get("units",[]):
			if u.id==state.get("actor"):
				var sheet=actors[u.id].get("sheet")
				ghost.texture=sheet.frames.get_frame_texture("idle",0) if sheet else portraits.texture(u)
				ghost.scale=Vector3.ONE*(SheetMotion.FRAME_SCALE if sheet else 1.0)
				if ghost.texture==null:break
				ghost.pixel_size=texture_pixel_size(ghost.texture)
				ghost.position=point(int(preview.destination))+Vector3(0,.75,0);ghost.visible=true
	refresh_actor_scale()
	set_process(is_visible_in_tree() and _has_pulse())
	overlay.queue_redraw()
func arrow(a: Vector2,b: Vector2,color: Color,width:=2.0):
	if a.distance_to(b)<4:return
	overlay.draw_line(a,b,color,width,true)
	var dir=(a-b).normalized()
	overlay.draw_line(b,b+dir.rotated(.5)*12,color,width,true)
	overlay.draw_line(b,b+dir.rotated(-.5)*12,color,width,true)
func dashed(a: Vector2,b: Vector2,color: Color):
	var n=maxi(1,int(a.distance_to(b)/10))
	for i in range(0,n,2):overlay.draw_line(a.lerp(b,float(i)/n),a.lerp(b,minf(float(i+1)/n,1)),color,2,true)
func cell_outline(p: int,color: Color,width:=2.0,dotted:=false):
	var points=PackedVector2Array()
	for offset in [Vector3(-.58,.05,-.58),Vector3(.58,.05,-.58),Vector3(.58,.05,.58),Vector3(-.58,.05,.58),Vector3(-.58,.05,-.58)]:points.append(project(point(p)+offset))
	if dotted:
		for i in range(4):dashed(points[i],points[i+1],color)
	else:overlay.draw_polyline(points,color,width,true)
func draw_cell_hatch(p: int,color: Color,width:=1.5):
	var tl=project(point(p)+Vector3(-.54,.042,-.54))
	var tr=project(point(p)+Vector3(.54,.042,-.54))
	var br=project(point(p)+Vector3(.54,.042,.54))
	var bl=project(point(p)+Vector3(-.54,.042,.54))
	for t in [0.28,0.5,0.72]:
		overlay.draw_line(tl.lerp(tr,t),tl.lerp(bl,t),color,width,true)
		overlay.draw_line(tr.lerp(br,t),bl.lerp(br,t),color,width,true)
func enemy_threat_cells(state: Dictionary) -> Array:
	# Committed attacks are rendered separately, even while picking an ally target.
	if targeting:return []
	if state.get("deploying",false) or state.get("result")!=null or data.get("presentation") is Dictionary or reference_mode:return []
	var reaches={}
	for info in data.get("enemyInfo",[]):
		reaches[str(info.get("id",""))]=int(info.get("normalReach",0))
	var units=state.get("units",[])
	var enemies=[]
	var focus_id=inspected_enemy if not inspected_enemy.is_empty() else hover_uid
	if not focus_id.is_empty():
		for u in units:
			if str(u.get("id",""))==focus_id and u.get("side")=="enemy" and int(u.get("hp",0))>0:
				enemies=[u];break
	if enemies.is_empty():
		if kind not in ["action_move","action_attack","action_skill"] and not state.has("hardThreat"):return []
		for u in units:
			if u.get("side")=="enemy" and int(u.get("hp",0))>0:enemies.append(u)
	var cells: Array=[]
	var seen={}
	for u in enemies:
		var reach=int(reaches.get(str(u.get("id","")),0))
		if reach<=0:continue
		var pos=int(u.get("pos",-1))
		if pos<0 or pos>=50:continue
		var ex=pos%10;var ey=pos/10
		for py in range(5):
			for px in range(10):
				var q=py*10+px
				if q==pos or abs(px-ex)+abs(py-ey)>reach or seen.has(q):continue
				seen[q]=true;cells.append(q)
	return cells
func legal_target_cells() -> Array:
	var result=[]
	if data.get("state",{}).get("deploying",false):return data.get("deployment",{}).get(selected,{}).get("ambush",[])
	for option in data.get("choices",{}).get(kind,[]):
		for target in option if option is Array else [option]:
			if target is float or target is int:result.append(int(target))
			else:
				for u in data.get("state",{}).get("units",[]):
					if u.id==target:result.append(int(u.pos))
	return result
func move_preview_caption() -> String:
	if kind=="action_move" and not reference_mode and not data.get("presentation") is Dictionary and preview.get("kind")=="action_move" and preview.get("destination")!=null:
		return "移動先"
	return ""
var hard_trial_hover: Dictionary={}
func set_hard_trial_hover(forecast: Dictionary) -> void:
	hard_trial_hover=forecast
	overlay.queue_redraw()
var submitted_cell := -1
var deploying_cell := -1
var deployment_receipt := ""
func mark_deploying(cell:int,receipt: String=""):
	deployment_receipt=receipt
	deploying_cell=cell
	if is_instance_valid(overlay):overlay.queue_redraw()

func draw_overlay():
	if world==null or data.is_empty():
		prediction_region.hide()
		return
	var resolving=data.get("presentation") is Dictionary
	var state: Dictionary=data.get("state") if data.get("state") is Dictionary else {}
	var ranges=preview.get("ranges",data.get("ranges",{}).get(kind,[]))
	if preview.is_empty() and kind in ["action_move","action_return"]:ranges=data.get("choices",{}).get(kind,[])
	if state.get("deploying",false): ranges=data.get("deployment",{}).get(selected,{}).get("ranges",[])
	if move_hint:ranges=[] # The idle command is not a selected range.
	var range_color=MOVE_RANGE if kind in ["action_move","action_return"] or state.get("deploying",false) else ALLY_RANGE
	for p in ranges:
		var w=point(int(p));var poly=PackedVector2Array()
		for offset in [Vector3(-.58,.04,-.58),Vector3(.58,.04,-.58),Vector3(.58,.04,.58),Vector3(-.58,.04,.58)]:poly.append(project(w+offset))
		overlay.draw_colored_polygon(poly,Color(range_color,.035 if resolving else .30))
	var threat_cells=enemy_threat_cells(state)
	for p in threat_cells:
		draw_cell_hatch(int(p),Color(ENEMY_RANGE,.16 if resolving else .8),1.5)
	if state.has("field"):
		var field=state.field
		for cell in field.walls:draw_coordinate(project_cell(int(cell)),"岩",Color.WHITE)
		draw_coordinate(project_cell(int(field.trap)),"跳ね罠",ENEMY_RANGE)
		if not field.looted:draw_coordinate(project_cell(int(field.cache)),"薬草",Color.LIGHT_GREEN)
	var forecast_caption: String=""
	if move_hint and not resolving and not reference_mode:
		for step in hinted_move_cells():cell_outline(step,Color(MOVE_RANGE,.55),2,true)
		forecast_caption=move_hint_text(aim_cell)
	elif kind=="action_move" and not resolving and not reference_mode and preview.is_empty() and not state.get("deploying",false) and not data.get("choices",{}).get("action_move",[]).is_empty():
		forecast_caption="移動先を選択"
	if state.get("deploying",false):
		for cell in state.get("bankVolley",[]):
			draw_cell_hatch(int(cell),ENEMY_RANGE,2.0)
			cell_outline(int(cell),ENEMY_RANGE,3.0)
			forecast_caption="予兆　射手の着弾範囲"
		if aim_cell>=0 and aim_cell<50 and not selected.is_empty() and not reference_mode:
			var hover_info: Dictionary = deployment_hover_summary(data, selected, aim_cell)
			if not hover_info.is_empty():
				var outline_col: Color = Color("#6fd6b6") if bool(hover_info.isBlindSpot) else ENEMY_RANGE
				cell_outline(aim_cell, outline_col, 3.0)
				var hover_line: String = deployment_hover_caption(hover_info)
				forecast_caption = hover_line if forecast_caption.is_empty() else forecast_caption + "\n" + hover_line
	if state.has("hardThreat") and (not state.has("field") or state.hardThreat.active):
		var reply: Dictionary=data.get("hardThreat",{})
		var committed: Dictionary=hard_trial_hover if not hard_trial_hover.is_empty() else preview.get("hardThreat",reply.get("default",{}))
		forecast_caption=attack_forecast_caption(state.hardThreat,committed)
		for cell in committed.get("cells",[]):
			var p=int(cell)
			draw_cell_hatch(p,ENEMY_RANGE,2.0)
			cell_outline(p,ENEMY_RANGE,3.0)
			draw_coordinate(project_cell(p)+Vector2(-20,-20),preload("res://battle_text.gd").threat_rank_label(data) if state.hardThreat.get("campaign",false) else "◆1",ENEMY_RANGE)
	if not reference_mode and not move_hint:
		for p in legal_target_cells():
			cell_outline(int(p),Color(range_color,.12 if resolving else .95))
			if kind=="action_move" and not resolving:
				var option=data.get("moveOptions",{}).get(str(int(p)),{})
				if option.get("breakthrough",false):cell_outline(int(p),Color("#ffdf79"),3.0)
				elif not next_attack(option).is_empty():cell_outline(int(p),MOVE_RANGE,3.0)
	for p in preview.get("cells",[]):cell_outline(int(p),range_color,3.0)
	if preview.get("target") is float or preview.get("target") is int:cell_outline(int(preview.target),range_color,3.0)
	if state.get("deploying",false) and not resolving and not reference_mode and formation_help:
		var marked={}
		for candidate in data.get("formationStatus",{}).get("candidates",[]):
			for ally in state.units:
				if ally.id in candidate.ids and not marked.has(ally.id):
					marked[ally.id]=true
					cell_outline(int(ally.pos),Color("#ffe197"),3.0)
			if int(candidate.pos)!=deploying_cell and (candidate.ids.has(selected) or not data.formationStatus.candidates.any(func(c):return selected in c.ids)):
				cell_outline(int(candidate.pos),Color("#ffe197"),4.0)
				overlay.draw_string(ThemeDB.fallback_font,project_cell(int(candidate.pos))+Vector2(-18,24),"護衛",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("#ffe197"))
	for side in ["ally","enemy"]:
		var slots=preview.get("formationSlots",data.get("formationSlots",{})).get(side,[])
		var active=data.get("formed",{}).get(side,false)
		if side=="ally" and kind=="action_move" and preview.has("formationSlots"):
			active=preview.formationAfter
		var color=Color("#ffe197") if active else Color(.82,.8,.62,.6)
		if resolving:color.a*=.25
		var valid_slots=slots.filter(func(pos):return int(pos)>=0 and int(pos)<50)
		for i in range(valid_slots.size()):
			var at=project_cell(int(valid_slots[i]));dashed(at,project_cell(int(valid_slots[(i+1)%valid_slots.size()])),color)
			if active:overlay.draw_circle(at,13+sin(pulse*3)*2,Color(1,.82,.35,.18))
			overlay.draw_circle(at,5,color)
	for u in state.get("units",[]):
		if u.hp<=0:continue
		if u.id==control_actor_id:
			var at=project_cell(u.pos)
			overlay.draw_arc(at,18,0,TAU,40,Tokens.OVERLAY_DARK,5,true)
			overlay.draw_arc(at,18,0,TAU,40,Tokens.SELECTED,2,true)
		elif u.id==selected:
			overlay.draw_arc(project_cell(u.pos),18,0,TAU,40,Tokens.DEST,2,true)
		if u.id==hover_uid:cell_outline(int(u.pos),Color("#a6ddff"),3.0)
		if targets.has(u.id):
			cell_outline(int(u.pos),range_color,4.0)
			overlay.draw_string(ThemeDB.fallback_font,project_cell(u.pos)+Vector2(-28,30),"選択中",HORIZONTAL_ALIGNMENT_LEFT,-1,18,range_color)

	if preview.get("destination")!=null:
		var actor={}
		for u in state.get("units",[]):
			if u.id==state.get("actor"):actor=u
		if not actor.is_empty():arrow(project_cell(actor.pos),project_cell(preview.destination),Color("#88ffd2"),3)
		overlay.draw_string(ThemeDB.fallback_font,project_cell(int(preview.destination))+Vector2(-8,-16),"仮",HORIZONTAL_ALIGNMENT_LEFT,-1,18,Color("#88ffd2"))
	for x in range(10):
		draw_coordinate(project(point(40+x)+Vector3(0,.02,.72)),str(x),Color("#83e9db") if x<5 else Color("#ffa4b5"))
	for y in range(5):
		draw_coordinate(project(point(y*10)+Vector3(-.85,.02,0)),str(4-y),Color.WHITE)
	if state.get("sluice") is Dictionary:
		draw_sluice(state)
	var objective_text:=""
	if state.get("defense") is Dictionary:
		var defense: Dictionary=state.defense
		var cell:=int(defense.anchor)
		var text:="残り%d手番" % int(defense.turnsLeft)
		if state.get("failure")=="bridge":text="破壊"
		elif state.get("resultKind") in ["defense","annihilation"]:text="防衛成功"
		objective_text="支柱（列%d・行%d）　%s" % [cell%10,4-cell/10,text]
		for scout in state.units:
			if not scout.get("bridgeHook",false) or scout.hp<=0 or state.get("result"):continue
			var ink:=Color("#fbc3bb")
			draw_coordinate(project_cell(int(scout.pos))+Vector2(22,-14),"鉤引",ink)
			objective_text+="　鉤引き役の手番：支柱の右2マスから右隣へ引く（MP1）"
			var guard:=unit_at(cell)
			if scout.mp<1:
				objective_text+="　MP不足"
			elif guard.get("side")!="ally":
				objective_text+="　支柱に守り役なし"
			elif not unit_at(cell+1).is_empty():
				objective_text+="　鉤の引き先は占有中"
			elif "skill_hook_resist" in guard.get("effects",[]):
				objective_text+="　踏み靴で鉤引きに抵抗"
			else:
				var start:=project_cell(cell)
				var landing:=project_cell(cell+1)
				arrow(start.lerp(landing,.28),start.lerp(landing,.73),ink,3)
				objective_text+="　%s：引き先は空き・%s" % [guard.name,"射程内" if int(scout.pos)==cell+2 else "射程外"]
	elif state.has("beacon"):
		var beacon: Dictionary=state.beacon
		var target: Dictionary=state.units.filter(func(u):return u.id==beacon.targetId)[0]
		var at:=project_cell(int(target.pos))+Vector2(14,-32)
		overlay.draw_line(at,at+Vector2(0,20),Color.WHITE,2,true)
		overlay.draw_colored_polygon(PackedVector2Array([at,at+Vector2(16,4),at+Vector2(0,9)]),Color("#ffb863"))
		draw_coordinate(at+Vector2(3,-2),"合図役",Color.WHITE)
		var rope:=project_cell(int(beacon.rope))
		overlay.draw_arc(rope,12,0,TAU,16,Color("#ffe494"),3,true)
		draw_coordinate(rope+Vector2(13,4),"吊り索",Color.WHITE)
		objective_text=str(state.result) if state.get("result") else "合図役を倒すか、索に隣接して切る　｜　着火まで合図役あと%d手番" % (3-int(beacon.turns))
	elif state.has("bounty"):
		var hunt: Dictionary=state.bounty
		var target: Dictionary=state.units.filter(func(u):return u.id==hunt.targetId)[0]
		var net:=int(hunt.net)
		var thread:=Color("#ffdb8e")
		for offset in [-0.35,0.0,0.35]:
			var center:=point(net)
			overlay.draw_line(project(center+Vector3(offset,.04,-.43)),project(center+Vector3(offset,.04,.43)),thread,2,true)
			overlay.draw_line(project(center+Vector3(-.43,.04,offset)),project(center+Vector3(.43,.04,offset)),thread,2,true)
		draw_coordinate(project_cell(net)+Vector2(-10,28),"網",thread)
		var exit_cell:=int(hunt.exit)
		draw_fugitive_exit(exit_cell)
		objective_text="印判屋の逃げ口（列%d・行%d）" % [exit_cell%10,4-exit_cell/10]
		if target.hp>0:
			var at:=project_cell(int(target.pos))
			draw_coordinate(at+Vector2(-26,-18),"印判屋",Color("#fff0ac"))
			var route: Array=data.get("fugitiveRoute",[])
			if not route.is_empty():
				var next:=project_cell(int(route[0]))
				arrow(at.lerp(next,.34),at.lerp(next,.72),Color("#fbc3bb"),3)
				objective_text+="　あと%d歩" % route.size() if int(route.back())==exit_cell else "　逃げ口は封鎖中"
			elif not state.get("result"):objective_text+="　進路なし"
	elif state.has("rescue"):
		var rescue: Dictionary=state.rescue
		if not rescue.carried:
			var pickup:=int(rescue.pickup)
			cell_outline(pickup,Color("#ffe4a5"),3)
			draw_coordinate(project_cell(pickup)+Vector2(-25,29),"迎え先",Color("#ffe4a5"))
		var exit_ink:=Color("#88ffd2") if rescue.carried else Color("#b6d7d0")
		for cell in range(0,50,10):
			var edge:=point(cell)
			arrow(project(edge+Vector3(-.12,.04,.32)),project(edge+Vector3(-.52,.04,.32)),exit_ink,3)
		draw_coordinate(project_cell(20)+Vector2(0,28),"帰還",exit_ink)
		for unit in state.units:
			if unit.side!="ally" or unit.job!="job_porter":continue
			if rescue.carried and unit.id!=rescue.carrierId:continue
			var load_wt=float(unit.carriedWeight)+float(unit.get("fallenWeightShare",0))
			objective_text=str(unit.name)+"　"+("搬送中　← 左端へ" if rescue.carried else "運び屋（列7・行2）→ 左端へ") + "　Wt %s/%s　SPD %s" % [str(snappedf(load_wt,0.1)),str(unit.weightLimit),str(unit.agi)]
			if not rescue.carried:objective_text+="　搬送時＋%d" % int(rescue.burden)
			break
	elif state.has("standardBearerId"):
		var protected_names:=PackedStringArray()
		var bearer_alive:=false
		for u in state.units:
			if u.id==state.standardBearerId:bearer_alive=u.hp>0
			if data.get("standardDefense",{}).has(u.id):protected_names.append(str(u.name))
		if bearer_alive:
			objective_text="旗持ちの上下左右：物理DEF＋4　対象：" + ("なし" if protected_names.is_empty() else "・".join(protected_names))
		else:objective_text="旗持ち戦闘不能　物理DEF補正なし"
	var freight_objective=freight_objective_text(state)
	if freight_objective.is_empty() and state.has("banditChiefId") and not state.get("result") and not state.units.any(func(u):return u.id==state.banditChiefId and u.hp>0):
		objective_text="主人公が右端に到達すれば突破"
	var legend_top: float=size.y*.1+12
	var legend_left: float=size.x*.2+12
	if not state.get("deploying",false):legend_left+=turn_order_width(size.x)+8
	var objective_lines=[objective_text]
	if not freight_objective.is_empty() and (not state.has("sluice") or state.get("freightFailed",false)):objective_lines.append(freight_objective)
	for line in objective_lines:
		if str(line).is_empty():continue
		var font:=get_theme_default_font()
		var tag_size:=Vector2(font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+12,26)
		var tag:=Rect2(Vector2(legend_left,legend_top),tag_size)
		legend_top=maxf(legend_top,tag.end.y+8.0)
		overlay.draw_rect(tag,Tokens.SURFACE)
		overlay.draw_string(font,tag.position+Vector2(6,19),line,HORIZONTAL_ALIGNMENT_LEFT,-1,18,Tokens.INK)
	var move_caption=move_preview_caption()
	if move_caption.is_empty():move_caption=move_outlook()
	legend_height=legend_top-(size.y*.1+12)+(40.0 if not forecast_caption.is_empty() else 0.0)+(34.0 if not threat_cells.is_empty() else 0.0)
	var prediction=draw_unit_labels(state,move_caption.is_empty())
	if state.get("deploying",false) and deploying_cell<0 and not tutorial_placement.is_empty() and not formation_help:
		var tip=tutorial_placement
		cell_outline(tip.origin,Color("#70f5dc"),3.0)
		if selected==tip.id:
			for cell in tip.cells:cell_outline(cell,Color("#70f5dc"),3.0,true)
	if state.get("deploying",false) and deploying_cell>=0:
		var fill=PackedVector2Array()
		for offset in [Vector3(-.58,.05,-.58),Vector3(.58,.05,-.58),Vector3(.58,.05,.58),Vector3(-.58,.05,.58)]:
			fill.append(project(point(deploying_cell)+offset))
		overlay.draw_colored_polygon(fill,Color("#ffe197",.25))
		cell_outline(deploying_cell,Color("#ffe197"),4.0)
		if not deployment_receipt.is_empty():prediction=draw_prediction_caption(deployment_receipt)
		draw_coordinate(project_cell(deploying_cell)+Vector2(-27,18),"配置中",Color("#ffe197"))
	if submitted_cell>=0:cell_outline(submitted_cell,MOVE_RANGE,4.0)
	if not move_caption.is_empty():
		prediction=draw_prediction_caption(move_caption,150)
	prediction_region.visible=prediction.has_area()
	if prediction_region.visible:
		var view_size=Vector2(get_tree().root.size)
		var step=view_size/ScreenGrid.DIVISIONS
		var first=Vector2i(((global_position+prediction.position)/step).floor())
		var end=Vector2i(((global_position+prediction.end)/step).ceil())
		ScreenGrid.place(prediction_region,ScreenGrid.cell_rect(view_size,first.x,first.y,end.x-first.x,end.y-first.y))
	if has_focus() and (not state.get("deploying",false) or placement_keyboard):
		cell_outline(keyboard_cell,Color("#78edce"),3.0)
	if not forecast_caption.is_empty():
		var font=ThemeDB.fallback_font
		var font_size=clampi(int((size.x*.8-legend_left-28)/maxi(1,forecast_caption.length())),14,19)
		var text_width=font.get_string_size(forecast_caption,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
		var pill=Rect2(Vector2(legend_left,legend_top),Vector2(text_width+20,34))
		overlay.draw_rect(pill,Tokens.OVERLAY_DARK)
		overlay.draw_rect(pill,ENEMY_RANGE,false,1.5)
		overlay.draw_string(font,pill.position+Vector2(10,24),forecast_caption,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,Color("#ffd6dc"))
		legend_top+=40.0
	if not threat_cells.is_empty():
		var font=ThemeDB.fallback_font
		var caption="敵射程（攻撃は未確定）"
		var text_size=font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,15)
		var pill=Rect2(Vector2(legend_left,legend_top),Vector2(text_size.x+38,28))
		overlay.draw_rect(pill,Color(0.11,0.14,0.18,0.88),true)
		overlay.draw_rect(pill,Color(0.95,0.42,0.46,0.65),false,1.5)
		var sw=Rect2(pill.position+Vector2(8,7),Vector2(14,14))
		overlay.draw_rect(sw,Color(0.95,0.42,0.46,0.75),false,1.2)
		overlay.draw_line(sw.position+Vector2(2,12),sw.position+Vector2(12,2),Color(0.95,0.42,0.46,0.9),1.5)
		overlay.draw_line(sw.position+Vector2(2,6),sw.position+Vector2(6,2),Color(0.95,0.42,0.46,0.9),1.5)
		overlay.draw_line(sw.position+Vector2(8,12),sw.position+Vector2(12,8),Color(0.95,0.42,0.46,0.9),1.5)
		overlay.draw_string(font,pill.position+Vector2(28,20),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color("#ffd6dc"))

func attack_forecast_caption(threat: Dictionary, forecast: Dictionary) -> String:
	if not threat.get("active",false):return ""
	if threat.get("campaign",false):
		if forecast.get("outcome")=="interrupted":return "詠唱中断"
		return "" if forecast.get("cells",[]).is_empty() else preload("res://battle_text.gd").threat_rank_label(data)+"　斜線のマスに着弾"
	if forecast.get("outcome")=="interrupted":return "◆1 中断すると、この攻撃は来ない"
	if forecast.get("cells",[]).is_empty():return ""
	if threat.get("poisonFog",false):return "◆1 毒の霧が出たとき、赤斜線のマスにいると毒になる"
	if forecast.get("isDelayPreview",false):return "◆1 遅らせても、攻撃が来る赤斜線のマスは同じ"
	return "◆1 敵の魔法が来る。赤斜線のマスにいるとダメージを受ける"

func draw_fugitive_exit(cell: int) -> void:
	var center:=point(cell)
	var ink:=Color("#a9ede0")
	for x_sign: int in [-1,1]:
		for z_sign: int in [-1,1]:
			var corner:=center+Vector3(x_sign*.50,.06,z_sign*.50)
			var bracket:=PackedVector2Array([project(corner-Vector3(x_sign*.22,0,0)),project(corner),project(corner-Vector3(0,0,z_sign*.22))])
			overlay.draw_polyline(bracket,Color("#20242b"),6,true)
			overlay.draw_polyline(bracket,ink,3,true)
	var anchor:=project_cell(cell)
	draw_coordinate(anchor+Vector2(-27,-8),"逃げ口",ink)
func draw_coordinate(at: Vector2, value: String, color: Color):
	var font=ThemeDB.fallback_font
	overlay.draw_string_outline(font,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,18,4,Color("#20242b"))
	overlay.draw_string(font,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,18,color)
func sync_defense_marker(defense) -> void:
	if not defense is Dictionary:
		if is_instance_valid(defense_marker):defense_marker.hide()
		return
	if not is_instance_valid(defense_marker):
		defense_marker=Node3D.new()
		world.add_child(defense_marker)
		var paint=world.material(Color("#fff0b3"),0.9,true)
		# Four inlaid corners stay inside the tile, behind sprites and selection overlays.
		for x in [-1,1]:
			for z in [-1,1]:
				world.box(Vector3(x*.43,.018,z*.55),Vector3(.30,.012,.07),paint,defense_marker)
				world.box(Vector3(x*.545,.018,z*.40),Vector3(.07,.012,.23),paint,defense_marker)
	defense_marker.position=point(int(defense.anchor))
	defense_marker.show()

func sync_sluice_works(gate) -> void:
	if not gate is Dictionary:
		world.set_riverside("")
		if is_instance_valid(sluice_works):
			sluice_works.hide()
		return
	world.set_riverside(str(gate.route), point(int(gate.exit)).x)
	var initial := not is_instance_valid(sluice_works) or not sluice_works.visible
	if not is_instance_valid(sluice_works):
		sluice_works = preload("res://sluice_works.tscn").instantiate()
		world.add_child(sluice_works)
	sluice_works.show()
	sluice_works.get_node("Winch").position = point(int(gate.lever)) + Vector3(-0.16, 0.015, -0.40)
	sluice_works.get_node("Gate").position = point(int(gate.exit)) + Vector3(0, 0.015, -0.45)
	if not initial and grille_open == bool(gate.open):
		return
	grille_open = bool(gate.open)
	if grille_motion:
		grille_motion.kill()
	var grille: Node3D = sluice_works.get_node("Gate/Grille")
	var height := 0.39 if grille_open else 0.0
	if initial:
		grille.position.y = height
	else:
		grille_motion = grille.create_tween()
		grille_motion.tween_property(grille, "position:y", height, 0.22)

# Delivery ownership belongs to the native battle, not to the roster's order.
static func freight_owner_id(state: Dictionary) -> String:
	var id=state.get("cargoOwnerId")
	if id is String and not id.is_empty():return id
	# Compatible with previous saves carrying an explicit marker but no owner field.
	for member in state.get("units",[]):
		if member.get("side")=="ally" and member.get("carriesFreight",false):return str(member.id)
	return ""
func freight_owner_name(state: Dictionary) -> String:
	var id=freight_owner_id(state)
	if id.is_empty():return ""
	var campaign=data.get("campaign",{})
	var roster=campaign.get("roster",[]) if campaign is Dictionary else []
	for member in state.get("units",[])+roster:
		if str(member.get("id",""))==id:return str(member.get("name",id))
	return id
func freight_objective_text(state: Dictionary) -> String:
	if state.get("result")!=null or state.has("rescue") or state.has("bounty") or state.has("beacon") or state.has("defense"):return ""
	var owner=freight_owner_id(state)
	if owner.is_empty():return ""
	var name_=freight_owner_name(state)
	var field_member=state.get("units",[]).filter(func(u):return str(u.get("id",""))==owner)
	if field_member.is_empty():return "荷物担当：%s（未配置・突破不可）" % name_
	if state.get("freightFailed",false):return "配送失敗確定：%s 戦闘不能 ／ 戦闘は続行" % name_
	if int(field_member[0].get("hp",0))<=0:return "荷物担当：%s（戦闘不能）" % name_
	var goal="水門の出口へ" if state.has("sluice") else "頭目撃破後に右端へ" if state.has("banditChiefId") and state.units.any(func(u):return u.id==state.banditChiefId and u.hp>0) else "右端へ・敵全滅も可"
	return "荷物担当：%s ／ %s" % [name_,goal]

func exit_hint(state: Dictionary) -> String:
	var gate=state.get("sluice")
	if not gate is Dictionary or kind!="action_move" or reference_mode:return ""
	if aim_cell!=int(gate.exit) and not targets.has(gate.exit):return ""
	var condition="開門中・巻上機を維持" if gate.open else "閉門中・守護者を巻上機へ"
	var owner=freight_owner_name(state)
	return condition+" → "+("ポーター" if owner.is_empty() else "荷物担当："+owner)+"が指定出口を突破 ／ 敵全滅でも勝利"

func draw_sluice(state: Dictionary) -> void:
	var gate: Dictionary = state.sluice
	var opened := bool(gate.open)
	var exit_color := Color("a4efcb") if opened else Color("ffb59c")
	var font := get_theme_default_font()
	for key in ["lever", "exit"]:
		var cell := int(gate[key])
		var ink := Color("ffe4a5") if key == "lever" else exit_color
		var caption := "巻上機" if key == "lever" else ("出口・開" if opened else "出口・閉")
		cell_outline(cell, ink, 3)
		var anchor := project_cell(cell) + Vector2(0, 18)
		var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 10
		var tag := Rect2(anchor - Vector2(width / 2, 0), Vector2(width, 23))
		if key == "lever":
			var center := project_cell(cell)
			# Place the tag beside the tile, clear of the bars at units' feet.
			for offset in [Vector2(26, -24), Vector2(-width-26, -24), Vector2(26, 12), Vector2(-width-26, 12)]:
				var candidate := Rect2(center + Vector2(offset), tag.size)
				if not Rect2(Vector2.ZERO, size).encloses(candidate):
					continue
				var overlaps := false
				for u in data.state.units:
					if u.hp > 0 and candidate.intersects(Rect2(project_cell(int(u.pos)) + Vector2(-28, 0), Vector2(56, 12))):
						overlaps = true
						break
				if not overlaps:
					tag = candidate
					break
			overlay.draw_line(center + Vector2(0, 10), tag.get_center(), ink, 2, true)
		overlay.draw_rect(tag, Tokens.SURFACE)
		overlay.draw_rect(tag, Tokens.BORDER_ACCENT, false, 1.0)
		var tag_ink := Tokens.INK if key == "lever" else (Tokens.POSITIVE if opened else Tokens.DANGER)
		overlay.draw_string(font, tag.position + Vector2(5, 17), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, tag_ink)
	if state.get("result") != null:
		return
	var tip := "守護者を巻上機に移動させよう"
	if state.get("deploying", false) and state.get("campaignStage") == 0:
		tip = "この戦場で突破できるのは、水門の出口だけ"
	elif opened:
		tip = "巻上機を押さえたまま、ポーターを出口へ"
	var owner=freight_owner_name(state)
	if not owner.is_empty():tip+=" ／ 荷物担当："+owner
	var hint=exit_hint(state)
	if not hint.is_empty():tip=hint
	var width := font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 16
	var safe_top := ScreenGrid.cell_rect(size, 2, 1, 6, 1).position
	var tip_pos := Vector2(safe_top.x + 8.0, safe_top.y + 8.0)
	var tip_rect := Rect2(tip_pos, Vector2(width, 26))
	overlay.draw_rect(tip_rect, Tokens.SURFACE)
	overlay.draw_rect(tip_rect, Tokens.BORDER_ACCENT, false, 1.0)
	overlay.draw_string(font, tip_pos + Vector2(8, 19), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Tokens.INK)

# Put encounter marks beside their owner. Reserve the feet for HP and selection.
func standard_marker_rect(foot: Vector2, extent: Vector2, reserved: Array[Rect2]) -> Rect2:
	var best:=Rect2()
	var least:=INF
	for offset in [Vector2(26,-56),Vector2(-26-extent.x,-56),Vector2(26,-86),Vector2(-26-extent.x,-86)]:
		var candidate:=Rect2((foot+Vector2(offset)).round(),extent)
		var overlap:=candidate.get_area()-candidate.intersection(Rect2(Vector2.ZERO,size)).get_area()
		for occupied in reserved:overlap+=candidate.intersection(occupied).get_area()
		if overlap<least:
			best=candidate
			least=overlap
			if is_zero_approx(overlap):break
	return best

func draw_standard_markers(state: Dictionary) -> void:
	var bearer=state.get("standardBearerId")
	if bearer==null:return
	var reserved: Array[Rect2]=[]
	var marked: Array=[]
	var defense: Dictionary=data.get("standardDefense",{})
	for unit in state.units:
		if unit.hp<=0:continue
		var foot:=project_cell(int(unit.pos))
		reserved.append(Rect2(foot-Vector2(25,20),Vector2(50,42)))
		if unit.id==bearer:marked.push_front(unit)
		elif defense.has(unit.id):marked.append(unit)
	for unit in marked:
		var flag: bool=unit.id==bearer
		var foot:=project_cell(int(unit.pos))
		var rect:=standard_marker_rect(foot,Vector2(40,30) if flag else Vector2(49,26),reserved)
		reserved.append(rect.grow(2))
		var side:=1 if rect.get_center().x>foot.x else -1
		var pin:=Vector2(rect.position.x+3 if side==1 else rect.end.x-3,rect.end.y-3)
		var tip:=foot+Vector2(17*side,-24)
		overlay.draw_line(pin,tip,Tokens.INK,4,true)
		overlay.draw_line(pin,tip,Tokens.INK_INVERSE,2,true)
		if flag:
			var start:=rect.position
			var pennant:=PackedVector2Array([start,start+Vector2(39,0),start+Vector2(33,12),start+Vector2(39,24),start+Vector2(0,24)])
			overlay.draw_colored_polygon(pennant,Color("#ffe197"))
			pennant.append(start)
			overlay.draw_polyline(pennant,Tokens.INK,2,true)
			overlay.draw_line(start,start+Vector2(0,30),Tokens.INK,3,true)
			overlay.draw_string(get_theme_default_font(),start+Vector2(7,20),"旗",HORIZONTAL_ALIGNMENT_LEFT,-1,19,Tokens.INK)
		else:
			overlay.draw_rect(rect,Tokens.INK)
			overlay.draw_rect(rect,Tokens.BORDER,false,1)
			overlay.draw_texture_rect(preload("res://assets/ui_icons/icons64/sheet_shield.png"),Rect2(rect.position+Vector2(1,1),Vector2(22,24)),false)
			overlay.draw_string(get_theme_default_font(),rect.position+Vector2(22,19),"+%d" % int(defense[unit.id]),HORIZONTAL_ALIGNMENT_LEFT,-1,16,Tokens.INK_INVERSE)

func road_poison_damage(unit: Dictionary) -> int:
	return maxi(1,floori(float(unit.get("max",0))/10.0))

func poison_badge_text(unit: Dictionary) -> String:
	var hp:=int(unit.get("hp",0))
	if hp<=0:return ""
	var turns:=int(unit.get("fogPoison",0))
	if turns>0:return "毒%d" % turns
	if bool(unit.get("roadPoison",false)):
		var dmg:=road_poison_damage(unit)
		return ("毒!−%d" if hp<=dmg else "毒−%d") % dmg
	return ""

func draw_poison_badge(at: Vector2, width: float, caption: String) -> void:
	var font:=get_theme_default_font()
	var lethal:=caption.begins_with("毒!")
	var text_w:=font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
	var extent:=Vector2(clampf(maxf(width,text_w+10.0),35,76),22)
	var x:=clampf(at.x-extent.x*.5,4,maxf(4,size.x-extent.x-4))
	var y:=at.y+8 if at.y+8+extent.y<=size.y-4 else at.y-extent.y-5
	var box:=Rect2(Vector2(x,y).round(),extent)
	overlay.draw_rect(box,Color("#6b1224") if lethal else Color("#3b1857"))
	overlay.draw_rect(box,Color("#ff9aa2") if lethal else Color("#e5c4ff"),false,1.0)
	overlay.draw_string(font,box.position+Vector2(0,17),caption,HORIZONTAL_ALIGNMENT_CENTER,extent.x,17,Color("#fff4ff"))

func draw_unit_labels(state: Dictionary,show_hover_caption: bool) -> Rect2:
	var prediction:=Rect2()
	draw_standard_markers(state)
	var actor=state.get("actor","")
	if data.get("presentation") is Dictionary:actor=data.presentation.get("actor_id",actor)
	for u in state.get("units",[]):
		if u.hp<=0:continue
		var compact=compact_board();var pitch=cell_pitch() if compact else Vector2(64,48)
		var width=minf(48,pitch.x*.72);var at=project_cell(int(u.pos))+Vector2(0,3)
		var color=Color("#a9ede0") if u.side=="ally" else Color("#f3b4b4")
		var low=u.get("max",0)>0 and u.hp*4<u.max
		if low:color=Color("#ff9494")
		at.x=clampf(at.x,width*.5+4,maxf(width*.5+4,size.x-width*.5-4));at.y=clampf(at.y,8,maxf(8,size.y-8))
		overlay.draw_rect(Rect2(at-Vector2(width*.5,0),Vector2(width,4 if compact else 5)),Color("#10202b"))
		overlay.draw_rect(Rect2(at-Vector2(width*.5,0),Vector2(width*clampf(float(u.hp)/maxf(1,u.max),0,1),4 if compact else 5)),color)
		if compact:
			var badge=at+Vector2(-width*.5-4,2)
			if u.side=="ally":overlay.draw_circle(badge,3,color)
			else:overlay.draw_colored_polygon(PackedVector2Array([badge+Vector2(0,-4),badge+Vector2(3,3),badge+Vector2(-3,3)]),color)
			if u.get("guard",false):overlay.draw_rect(Rect2(at-Vector2(width*.5+1,1),Vector2(width+2,6)),Color("#ffe197"),false,1)
		elif u.get("guard",false):overlay.draw_string(ThemeDB.fallback_font,at+Vector2(-24,-5),"防",HORIZONTAL_ALIGNMENT_LEFT,-1,16,color)
		if u.side=="ally" and str(u.id)==freight_owner_id(state):
			draw_coordinate(Vector2(clampf(at.x+width*.5-8,4,size.x-20),maxf(17,at.y-5)),"荷",Color("#ffe197"))
		var status:=poison_badge_text(u)
		if not status.is_empty():draw_poison_badge(at,width,status)
		if show_hover_caption and u.id==hover_uid and not hover_caption.is_empty():
			prediction=draw_prediction_caption(hover_caption)
	return prediction
func draw_prediction_caption(caption: String,max_width: float=330) -> Rect2:
	var font := get_theme_default_font()
	# Keep hover text out of the grid and the side panels, even on the outermost cells.
	var left=size.x*.2+20+turn_order_width(size.x)
	var top=size.y*.1+12
	var available=size.x*.8-left-16
	var paragraph=TextParagraph.new()
	paragraph.break_flags=TextServer.BREAK_MANDATORY|TextServer.BREAK_WORD_BOUND|TextServer.BREAK_ADAPTIVE
	paragraph.width=available-20
	paragraph.add_string(caption,font,18)
	var extent=paragraph.get_size()
	var box_size=Vector2(minf(available,maxf(max_width,ceilf(extent.x)+20)),ceilf(extent.y)+16)
	var origin=Vector2(left,top+legend_height)
	if origin.y+box_size.y>size.y*.9:
		origin.y=size.y*.9-box_size.y-8
	var rect=Rect2(origin,box_size)
	overlay.draw_rect(rect,Tokens.SURFACE)
	overlay.draw_rect(rect,Tokens.BORDER_ACCENT,false,1.0)
	paragraph.draw(overlay.get_canvas_item(),origin+Vector2(10,8),Tokens.INK)
	return rect
func cancel_contacts():
	for nodes in actors.values():
		if nodes.has("sheet"):nodes.sheet.cancel_contact()

func reset_animation(keep_results:=false):
	cancel_contacts()
	if is_instance_valid(skill_effects):skill_effects.clear(keep_results)
	for nodes in actors.values():
		if nodes.has("chief"):nodes.chief.end_shot(self)
	reset_portrait_animation()
func reset_portrait_animation():
	if hit_tween and hit_tween.is_running():hit_tween.kill()
	hit_tween=null
	fall.reset()
	for nodes in actors.values():
		nodes.sprite.position=sprite_origin(nodes.sprite);nodes.sprite.modulate=Color.WHITE
func effect_event(p: Dictionary) -> Dictionary:
	# Accepted packets only. These describe resolved outcomes, never predictions.
	var current=data.get("presentation")
	if not current is Dictionary or current.get("id")!=p.get("id") or current.get("index")!=p.get("index"):return {}
	if p.get("phase")=="action":
		effect_action.clear()
		var actor={}
		for u in data.get("state",{}).get("units",[]):
			if u.id==p.get("actor_id"):actor=u;break
		if actor.is_empty():return {}
		var kind=str(p.get("kind",""));var skill=str(p.get("skill_id","")) if kind in ["action_skill","action_return"] else kind
		var resolved=p.get("resolved",{});var targets=resolved.get("targets",[]);var cell=-1;var target_id=""
		if p.get("target") is int or p.get("target") is float:cell=int(p.target)
		if not targets.is_empty():cell=int(targets[0].cell);target_id=str(targets[0].unit_id)
		var cells=resolved.get("cells",[]).duplicate()
		if skill=="skill_healing_cross":cells=p.get("resolved_heals",[]).map(func(row):return int(row.cell))
		elif skill=="skill_leg_sweep":cells=data.get("ranges",{}).get("action_skill",[]).duplicate()
		elif skill=="skill_stamp":
			cell=int(p.get("target",-1))
			if cells.is_empty():cells=data.get("stampAreas",{}).get(str(cell),[]).duplicate()
		if kind=="action_attack":
			if p.get("attack_visual") is Dictionary:
				cell=int(p.attack_visual.get("target_cell",-1));target_id=str(p.attack_visual.get("target_unit_id") if p.attack_visual.get("target_unit_id")!=null else "")
			else:
				target_id=str(p.get("target",""))
				for u in data.get("state",{}).get("units",[]):
					if u.id==target_id:cell=int(u.pos);break
		if kind=="action_defend":cell=int(actor.pos)
		effect_action={"action_id":p.get("action_id"),"skill_id":skill,"kind":kind,"origin":int(actor.pos),"cells":cells,"recipient":cell,"target_id":target_id,"actor_id":str(actor.id),"resolved_status":p.get("resolved_status",[]).duplicate(true),"resolved_support":p.get("resolved_support",[]).duplicate(true),"resolved":resolved.duplicate(true)}
		if p.get("attack_visual") is Dictionary:effect_action.attack_style=attack_visual_style(actor,p.attack_visual)
		# Enemy equipment is not in the party roster. Keep ranged poses in place.
		if kind=="action_attack" and actor.side=="enemy" and actor.get("weapon") in ["bow","staff"]:
			effect_action.attack_style=actor.weapon
		var event=effect_action.duplicate(true);event.phase="action"
		if not skill_effects.is_painted(event) or (skill in ["skill_leg_sweep","skill_stamp"] and cells.is_empty()):return {}
		return event
	var same=p.get("action_id")==effect_action.get("action_id");var skill=str(effect_action.get("skill_id","")) if same else ""
	var phase=str(p.get("phase",""));var affected={}
	for u in data.get("state",{}).get("units",[]):
		if u.id==p.get("unit_id"):affected=u;break
	if affected.is_empty():return {}
	var event=effect_action.duplicate(true) if same else {}
	event.phase=phase;event.recipient=int(affected.pos);event.recipient_id=str(affected.id)
	if phase=="move":
		event.skill_id=str(p.get("source_skill",skill));event.origin=int(p.from);event.recipient=int(p.to);event.move_from=int(p.from);event.move_to=int(p.to)
		if not skill_effects.is_painted(event):return {}
		return event
	if phase=="resource":
		event.skill_id=str(p.get("skill_id",skill));event.resource=p.get("resource","");event.amount=int(p.to)-int(p.from);event.origin=int(p.get("source_cell",event.get("origin",affected.pos)));event.donor_amount=int(p.get("donor_amount",0))
		return event if event.amount>0 and skill_effects.is_painted(event) else {}
	if phase not in ["heal","hurt"] or p.get("to",0)==p.get("from",0):return {}
	# Use the actual recipient, including cover and each hit of an area attack.
	if phase=="hurt" and p.from>0 and p.to<=0 and affected.hp<=0:
		var opening_porter=data.state.has("banditChiefId") and affected.side=="ally" and affected.job=="job_porter"
		event.dissolve=affected.side=="enemy" or opening_porter
	var expanded=["skill_snipe","skill_ambush","skill_grapple","skill_retreat_slash","skill_knockback","skill_split_shot","skill_pincer","skill_healing_cross","action_item"]
	event.skill_id=skill if skill in expanded or skill=="skill_stamp" else "skill_heal" if phase=="heal" and skill=="skill_heal" else "impact"
	# Preserve existing fallback handling for ordinary item-less HP changes.
	if phase=="heal" and skill not in ["skill_heal","skill_healing_cross","action_item"]:return {}
	if skill=="skill_ambush" and phase=="hurt":
		for actor in data.get("state",{}).get("units",[]):
			if str(actor.id)==str(event.get("actor_id","")):event.origin=int(actor.pos);break
	event.amount=int(p.to)-int(p.from);event.guarding=affected.get("guard",false)
	event.redirected=phase=="hurt" and same and effect_action.get("kind")=="action_attack" and not str(effect_action.get("target_id","")).is_empty() and effect_action.target_id!=str(affected.id)
	return event
func passive_events(p: Dictionary) -> Array:
	var events=[];var current=data.get("presentation")
	if not current is Dictionary or current.get("id")!=p.get("id") or current.get("index")!=p.get("index"):return events
	for trigger in p.get("triggered_passives",[]):
		if trigger.get("skillId")=="skill_victory_breath" and p.get("phase")=="resource" and p.get("to",0)>p.get("from",0):continue
		var cell=int(trigger.get("cell",-1))
		if cell<0 or cell>=50:continue
		events.append({"action_id":p.get("action_id"),"skill_id":trigger.skillId,"kind":"passive","phase":"passive","origin":int(p.get("from",cell)) if trigger.skillId=="skill_first_stride" else cell,"recipient":cell,"actor_id":trigger.actorId,"recipient_id":trigger.actorId,"sequence":trigger.sequence,"amount":trigger.get("amount",0)})
	return events
func attack_visual_style(actor: Dictionary,visual: Dictionary) -> String:
	# Only the weapon(s) included by canonical reachFilteredPower may supply style.
	# The largest contributing base attack is a display choice, never another hit.
	var selected={}
	for weapon in visual.get("weapons",[]):
		if selected.is_empty() or float(weapon.get("atk",0))>float(selected.get("atk",0)):selected=weapon
	if selected.is_empty():return "abstract"
	for member in data.get("campaign",{}).get("roster",[]):
		if member.id!=actor.id:continue
		for detail in member.get("equipmentDetails",{}).values():
			if detail is Dictionary and detail.get("id")==selected.get("itemId"):return str(detail.get("type","abstract"))
	return "abstract"
func animate(p: Dictionary) -> float:
	var phase_key=JSON.stringify(p)
	if phase_key==last_animated_phase:return 0.0
	last_animated_phase=phase_key
	reset_portrait_animation()
	if is_instance_valid(skill_effects):skill_effects.end_phase()
	var extra_duration=0.0
	for passive in passive_events(p):
		var duration=skill_effects.phase_duration(passive);skill_effects.play(passive,duration);extra_duration=maxf(extra_duration,duration)
	if p.phase=="settled" and data.state.get("resultKind")=="defeat":
		var boss=actors.get(data.state.get("banditChiefId"),{})
		if boss.has("chief") and boss.root.visible:return boss.chief.victory(self)
	if p.get("kind")=="action_skip":return extra_duration
	if not actors.has(p.get("unit_id","")) or p.phase not in ["action","move","hurt","heal","resource"]:return extra_duration
	var root: Node3D=actors[p.unit_id].root
	var sprite: Sprite3D=actors[p.unit_id].sprite
	var effect=effect_event(p)
	if data.get("presentation")==p:
		skill_effects.impact(p,effect)
	var visual_duration:float=skill_effects.phase_duration(effect) if not effect.is_empty() else 0.0
	var chief=actors[p.unit_id].get("chief")
	var rio=actors[p.unit_id].get("rio")
	var sheet=actors[p.unit_id].get("sheet")
	if sheet:
		var origin=point(int(p.from)) if p.phase=="move" else root.position
		var target=int(p.to) if p.phase=="move" else int(effect_action.get("origin" if p.phase=="hurt" else "recipient",-1))
		var horizontal=(point(target)-origin).dot(world.camera.global_basis.x) if target>=0 else 0.0
		extra_duration=maxf(extra_duration,sheet.present(p,horizontal,effect_action,visual_duration))
		var damage=p.phase=="hurt" and effect.get("amount",0)<0 and effect.get("kind") in ["action_attack","action_skill"]
		if damage and root.visible and not preload("res://ui_motion.gd").is_reduced(deployment_ui):
			sheet.contact(horizontal)
			var source_sheet=actors.get(effect.actor_id,{}).get("sheet")
			if source_sheet and source_sheet.hold_left==0.0 and source_sheet.clip=="attack" and effect.kind=="action_attack":
				source_sheet.contact(0.0)
	var fall_time=extra_duration if sheet and p.phase=="hurt" else 0.0
	if chief or rio:
		var destination=root.position
		if p.phase=="move":destination=point(int(p.to))
		elif p.phase=="action" and int(effect_action.get("recipient",-1))>=0:
			destination=point(int(effect_action.recipient))
		if p.phase=="move":root.position=point(int(p.from))
		var clip_duration=chief.present(p,destination) if chief else rio.present(p,destination,effect_action)
		if p.phase=="hurt":fall_time=clip_duration
		extra_duration=maxf(extra_duration,clip_duration)
	if not effect.is_empty():
		skill_effects.play(effect,visual_duration)
		extra_duration=maxf(extra_duration,visual_duration)
	if effect.get("dissolve",false) and (chief or sprite.texture) and not preload("res://ui_motion.gd").is_reduced(deployment_ui):
		var attacker=actors.get(p.get("actor_id",""))
		var dx=project(root.position).x-project(attacker.root.position).x if attacker else 0.0
		# With a head-on hit, fall toward the outside of the formation.
		if absf(dx)<1.0:dx=root.position.x
		hit_tween=create_tween()
		var duration=fall.play(actors[p.unit_id],world.camera,signf(dx),hit_tween,fall_time)
		return maxf(extra_duration,duration)
	if not effect.is_empty() and skill_effects.is_painted(effect) and p.phase!="move":return extra_duration
	if (chief or rio or sheet) and p.phase!="move":return extra_duration
	hit_tween=create_tween()
	if p.phase=="move":
		root.position=point(int(p.from))
		if p.get("jump",false):
			var landing=point(int(p.to));var apex=root.position.lerp(landing,.5)+Vector3(0,1.4,0)
			hit_tween.tween_property(root,"position",apex,.16);hit_tween.tween_property(root,"position",landing,.16)
			return maxf(extra_duration,.32)
		hit_tween.tween_property(root,"position",point(int(p.to)),.24)
		return maxf(extra_duration,.30) if not effect.is_empty() else maxf(extra_duration,.24)
	if p.phase in ["action","hurt"]:
		# Legacy portrait-only shake. The caller waits before acknowledging the next phase.
		for dx in [0,-5,5,-4,4,-3,3,-2,2,0,0,0]:
			hit_tween.tween_property(sprite,"position",sprite_origin(sprite)+world.camera.global_basis.x*float(dx)*.018,.03)
		return .42
	sprite.modulate=Color(.6,1,.7)
	hit_tween.tween_property(sprite,"modulate",Color.WHITE,.3)
	return .3
func _process(delta):
	pulse+=delta
	if overlay:overlay.queue_redraw()
