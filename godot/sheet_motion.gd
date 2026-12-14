extends Node
## Reuse the board's Sprite3D for depth, picking and camera scaling.
const ANIMATIONS := ["idle", "walk", "run", "attack", "guard", "hurt", "down"]
const PORTER_ANIMATIONS := ["idle", "walk", "run", "guard", "hurt", "down"]
const CELL := 384
const COLUMNS := 8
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
var reach := 0.0
var clip := "idle"
var age := 0.0
var length := 1.85
var facing_left := false

static func _load_frames(person: Dictionary) -> SpriteFrames:
	var path := "res://assets/battle_motion/%s_atlas.webp" % str(person.id).trim_prefix("character_")
	if not ResourceLoader.exists(path): return null
	var resource = load(path)
	if not resource is Texture2D: return null
	var clips := PORTER_ANIMATIONS if person.job == "job_porter" else ANIMATIONS
	var height := CELL * clips.size()
	var loose: bool = resource.get_height() == height + FLOOR_HEIGHT
	if resource.get_width() != COLUMNS * CELL or (resource.get_height() != height and not loose):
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
			region.region = Rect2(col * CELL, row * CELL, CELL, FLOOR_HEIGHT if floor_row else CELL)
			bank.add_frame(key, region)
	return bank

static func for_unit(unit: Dictionary, catalog: Dictionary) -> SpriteFrames:
	if unit.side != "ally": return null
	var id := str(unit.id).trim_suffix("_successor")
	if not catalog.has(id): return null
	# Share frames with a successor without retaining every full-size atlas for the session.
	var bank: SpriteFrames = library[id].get_ref() if library.has(id) else null
	if not bank:
		bank = _load_frames(catalog[id])
		if bank: library[id] = weakref(bank)
	return bank

func _init(target: Sprite3D, bank: SpriteFrames, unit_id: String):
	name = "SheetMotion"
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
	clip = key
	age = 0.0
	length = seconds
	facing_left = flip
	_show(0)
	return seconds

func _show(index: int):
	var image := frames.get_frame_texture(clip, index)
	if sprite.texture != image: sprite.texture = image
	sprite.flip_h = facing_left
	sprite.offset.x = reach * [0.0, 0.0, 0.0, .28, .83, 1.0, .32, 0.0][index] if clip=="attack" else 0.0
	dropped.visible = clip == "down" and frames.has_animation("floor")
	if dropped.visible:
		# The loose prop lies on the board instead of raising the whole body off the ground.
		var right := sprite.get_viewport().get_camera_3d().global_basis.x
		var forward := right.cross(Vector3.UP)
		dropped.texture = frames.get_frame_texture("floor", index)
		dropped.pixel_size = sprite.pixel_size * FRAME_SCALE
		dropped.flip_h = facing_left
		dropped.global_transform = Transform3D(Basis(right,-forward,Vector3.UP),sprite.get_parent().global_position + forward*.39 + Vector3.UP*.025)

func _process(delta):
	if not sprite.is_visible_in_tree(): return
	age += delta
	if clip == "idle":
		age = fmod(age, length)
		_show(IDLE_ENDS.bsearch(age))
	elif age >= length:
		if clip == "down": _show(7)
		else: reset()
	else:
		_show(int(age * 8.0 / length))

func _strike(horizontal: float, impact: float, ranged := false) -> float:
	if not frames.has_animation("attack"): return 0.0
	reach = 0.0 if ranged else clampf(horizontal * 180.0, -step_limit, step_limit)
	# Reach frame 6 at the existing hit time. Recovery overlaps the target's reaction.
	_play("attack", impact * COLUMNS / 5.0, horizontal < 0)
	return impact

func present(p: Dictionary, horizontal: float, effect: Dictionary, visual_duration: float) -> float:
	var flip := horizontal < 0
	var impact := minf(.35, visual_duration) if visual_duration > 0.0 else .35
	match p.phase:
		"move":
			if effect.get("skill_id") == "skill_ambush" and effect.get("actor_id") == p.unit_id: return _strike(horizontal, impact)
			var distance := absi(int(p.to) % 10 - int(p.from) % 10) + absi(floori(p.to / 10.0) - floori(p.from / 10.0))
			return _play("run" if distance > 1 else "walk", .32 if p.get("jump", false) else .24, flip)
		"action":
			# Wind-up and move announcements precede the actual impact/move packet.
			if p.kind == "action_move" or (p.kind == "action_cast" and p.get("skill_id") == "skill_stamp"):
				return .42
			if p.kind == "action_defend": return _play("guard", .58, flip)
			var adjacent = absi(int(effect.get("origin",-1)) - int(effect.get("recipient",-1))) in [1,10]
			var skill = p.get("skill_id", "")
			if p.kind == "action_attack":
				return _strike(horizontal, impact, effect.get("attack_style") in ["staff", "bow"])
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
