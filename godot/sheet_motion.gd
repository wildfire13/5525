extends Node
## Reuse the board's Sprite3D for depth, picking and camera scaling.
const ANIMATIONS := ["idle", "walk", "run", "attack", "guard", "hurt", "down"]
const PORTER_ANIMATIONS := ["idle", "walk", "run", "guard", "hurt", "down"]
const CELL := 384
const COLUMNS := 8
# Enemy sheets store shared poses only once. Each clip uses the same eight
# time slots as the player, including the impact at slot 6.
const ENEMY_GRID := 5
const ENEMY_POSES := {
	"idle":   [0, 0, 1, 0, 0, 0, 0, 0],
	"walk":   [5, 5, 6, 7, 8, 8, 9, 9],
	"run":    [10, 10, 11, 12, 12, 13, 14, 14],
	"attack": [15, 16, 16, 17, 17, 18, 18, 19],
	"guard":  [0, 2, 2, 2, 2, 2, 2, 0],
	"hurt":   [3, 3, 3, 4, 4, 4, 0, 0],
	"down":   [20, 20, 21, 21, 22, 23, 24, 24],
}
const FLOOR_HEIGHT := 96
const FRAME_SCALE := 384.0 / 280.0 # feet at y=332, exactly half a body below centre
const IDLE_ENDS := [.64, .80, .93, 1.01, 1.15, 1.38, 1.61, 1.85]
static var library := {}
var frames: SpriteFrames
var includes_guard_effect: bool
var includes_attack_effect: bool
var step_limit: float

var sprite: Sprite3D
var dropped := Sprite3D.new()
const CONTACT_STOP := .04
var hold_left := 0.0
var awaiting_result := false
var recoil := 0.0
var reach := 0.0
var clip := "idle"
var age := 0.0
var length := 1.85
var drawn_left := false
var mirrored := false

static func _load_frames(path: String, enemy: bool, porter: bool) -> SpriteFrames:
	if not ResourceLoader.exists(path): return null
	var resource = load(path)
	if not resource is Texture2D: return null
	var clips := PORTER_ANIMATIONS if porter else ANIMATIONS
	var width := CELL * (ENEMY_GRID if enemy else COLUMNS)
	var height := CELL * (ENEMY_GRID if enemy else clips.size())
	var loose: bool = not enemy and resource.get_height() == height + FLOOR_HEIGHT
	if resource.get_width() != width or (resource.get_height() != height and not loose):
		push_warning("Unexpected battle atlas dimensions: " + path)
		return null
	# The short last row contains loose props aligned to the final down frames.
	var bank := SpriteFrames.new()
	bank.remove_animation("default")
	for row in range(clips.size() + (1 if loose else 0)):
		var floor_row := row == clips.size()
		var key: String = "floor" if floor_row else clips[row]
		bank.add_animation(key)
		bank.set_animation_loop(key, key == "idle")
		for col in COLUMNS:
			var region := AtlasTexture.new()
			region.atlas = resource
			var cell := Vector2i(col, row)
			if enemy:
				var index: int = ENEMY_POSES[key][col]
				cell = Vector2i(index % ENEMY_GRID, floori(float(index) / ENEMY_GRID))
			region.region = Rect2(cell * CELL, Vector2i(CELL, FLOOR_HEIGHT if floor_row else CELL))
			bank.add_frame(key, region)
	return bank

static func for_unit(unit: Dictionary, catalog: Dictionary) -> SpriteFrames:
	var enemy: bool = unit.side == "enemy"
	var key: String
	var porter := false
	if enemy:
		# An enemy slot ID can have a different appearance in the next battle.
		var portrait := str(unit.get("portraitKey", ""))
		if portrait.is_empty() or not portrait.is_valid_filename(): return null
		key = "enemy/" + portrait
	elif unit.side == "ally":
		var id := str(unit.id).trim_suffix("_successor")
		if not catalog.has(id): return null
		key = id.trim_prefix("character_")
		porter = catalog[id].job == "job_porter"
	else:
		return null
	var bank: SpriteFrames = library[key].get_ref() if library.has(key) else null
	if not bank:
		bank = _load_frames("res://assets/battle_motion/%s_atlas.webp" % key, enemy, porter)
		if bank: library[key] = weakref(bank)
	return bank

func _init(target: Sprite3D, bank: SpriteFrames, unit_id: String, enemy := false):
	name = "SheetMotion"
	drawn_left = enemy
	frames = bank
	var id := unit_id.trim_suffix("_successor")
	includes_guard_effect = id == "character_mirei"
	includes_attack_effect = id in ["character_gareth", "character_rio", "character_mirei"]
	step_limit = 87.0 if id == "character_rio" else 62.0
	sprite = target
	dropped.visible = false
	dropped.top_level = true
	dropped.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.add_child(dropped)
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	sprite.scale = Vector3.ONE * FRAME_SCALE
	reset()

func detach():
	set_process(false)
	dropped.hide()
	dropped.queue_free()
	sprite.remove_child(self)
	sprite.offset = Vector2.ZERO
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.scale = Vector3.ONE
	sprite.flip_h = false
	queue_free()

func reset():
	_play("idle", IDLE_ENDS.back(), false)

func _play(key: String, seconds: float, flip: bool):
	awaiting_result = false
	hold_left = 0.0
	recoil = 0.0
	clip = key
	age = 0.0
	length = seconds
	mirrored = flip
	_show(0)
	return seconds

func _show(index: int):
	var image := frames.get_frame_texture(clip, index)
	if sprite.texture != image: sprite.texture = image
	sprite.flip_h = mirrored
	sprite.offset.x = reach * [0.0, 0.0, 0.0, .28, .83, 1.0, .32, 0.0][index] if clip=="attack" else 0.0
	dropped.visible = clip == "down" and frames.has_animation("floor")
	if dropped.visible:
		# The loose prop lies on the board instead of raising the whole body off the ground.
		var right := sprite.get_viewport().get_camera_3d().global_basis.x
		var forward := right.cross(Vector3.UP)
		dropped.texture = frames.get_frame_texture("floor", index)
		dropped.pixel_size = sprite.pixel_size * FRAME_SCALE
		dropped.flip_h = mirrored
		dropped.global_transform = Transform3D(Basis(right,-forward,Vector3.UP),sprite.get_parent().global_position + forward*.39 + Vector3.UP*.025)

# Keep the sixth pose through the bridge round trip, then recover during hurt.
func release_strike():
	if not awaiting_result: return
	awaiting_result = false
	age = length * 5.0 / COLUMNS
	_show(5)

func contact(horizontal: float):
	if clip not in ["attack", "hurt"]: return
	hold_left = CONTACT_STOP
	if clip == "hurt":
		recoil = -5.0 if horizontal > 0 else 5.0
		sprite.offset.x = recoil

func cancel_contact():
	if awaiting_result or hold_left > 0.0 or recoil != 0.0:
		reset()

func _process(delta):
	if not sprite.is_visible_in_tree(): return
	if hold_left > 0.0:
		# A slow frame can include the previous packet's latency. Show the
		# contact pose at least once without extending the phase timer.
		hold_left = maxf(0.0, hold_left - delta)
		return
	age += delta
	if awaiting_result and age >= length * 5.0 / COLUMNS:
		_show(5)
		return
	if clip == "idle":
		age = fmod(age, length)
		_show(IDLE_ENDS.bsearch(age))
	elif age >= length:
		if clip == "down": _show(7)
		else: reset()
	else:
		_show(int(age * 8.0 / length))
		if recoil != 0.0:
			sprite.offset.x = -recoil * .5 * (1.0 - clampf(age / .055, 0.0, 1.0))
			if age >= .055: recoil = 0.0

func _mirror_for(horizontal: float) -> bool:
	return horizontal > 0.0 if drawn_left else horizontal < 0.0

func _strike(horizontal: float, impact: float, ranged := false) -> float:
	if not frames.has_animation("attack"): return 0.0
	reach = 0.0 if ranged else clampf(horizontal * 180.0, -step_limit, step_limit)
	# Reach frame 6 at the existing hit time. Recovery overlaps the target's reaction.
	_play("attack", impact * COLUMNS / 5.0, _mirror_for(horizontal))
	return impact

func present(p: Dictionary, horizontal: float, effect: Dictionary, visual_duration: float) -> float:
	var flip := _mirror_for(horizontal)
	var impact := minf(.35, visual_duration) if visual_duration > 0.0 else .35
	match p.phase:
		"move":
			if effect.get("skill_id") == "skill_ambush" and effect.get("actor_id") == p.unit_id: return _strike(horizontal, impact)
			var distance := absi(int(p.to) % 10 - int(p.from) % 10) + absi(floori(p.to / 10.0) - floori(p.from / 10.0))
			return _play("run" if distance > 1 else "walk", .32 if p.get("jump", false) else .24, flip)
		"action":
			# Wind-up and move announcements precede the actual impact/move packet.
			if p.kind == "action_move": return .22
			if p.kind == "action_cast" and p.get("skill_id") == "skill_stamp":
				return .42
			if p.kind == "action_defend": return _play("guard", .58, flip)
			var adjacent = absi(int(effect.get("origin",-1)) - int(effect.get("recipient",-1))) in [1,10]
			var skill = p.get("skill_id", "")
			if p.kind == "action_attack":
				var duration := _strike(horizontal, impact, effect.get("attack_style") in ["staff", "bow"])
				awaiting_result = duration > 0.0
				return duration
			if skill == "skill_ambush" and adjacent: return _strike(horizontal, impact)
			if skill in ["skill_heal", "skill_healing_cross", "skill_snipe", "skill_split_shot"]:
				return _strike(horizontal, impact, true)
			if skill in ["skill_leg_sweep", "skill_stamp", "skill_knockback", "skill_pincer", "skill_retreat_slash"]:
				return _strike(horizontal, impact)
			if visual_duration == 0.0: return .42
		"hurt":
			if p.to <= 0: return _play("down", .84, flip)
			return _play("hurt", visual_duration if visual_duration > 0.0 else .42, flip)
	return 0.0
