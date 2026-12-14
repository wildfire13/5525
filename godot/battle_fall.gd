extends RefCounted
## Only the active hurt packet owns these overrides. Never edit a shared mesh material.
const DISSOLVE = preload("res://shaders/battle_dissolve.gdshader")
const FADE_TIME := 0.76
const LAND_TIME := 0.56
var sprite: Sprite3D
var mesh: MeshInstance3D
var materials: Array[ShaderMaterial] = []
var noise: Texture2D

func _init():
	var field := FastNoiseLite.new()
	field.frequency = 0.065
	noise = ImageTexture.create_from_image(field.get_image(128, 128))

func material(texture: Texture2D, color: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = DISSOLVE
	mat.set_shader_parameter("dissolve_texture", noise)
	mat.set_shader_parameter("dissolve_amount", 0.0)
	mat.set_shader_parameter("pattern", texture)
	mat.set_shader_parameter("pigment", color)
	mat.set_shader_parameter("portrait", sprite != null)
	materials.append(mat)
	return mat

func begin_model_fade():
	if not is_instance_valid(mesh):return
	for i in mesh.mesh.get_surface_count():
		var source: ShaderMaterial = mesh.mesh.surface_get_material(i)
		mesh.set_surface_override_material(i, material(source.get_shader_parameter("pattern"), source.get_shader_parameter("pigment")))

func begin_sheet_fade(camera: Camera3D):
	if not is_instance_valid(sprite):return
	# Use the last pose, after the sheet has finished falling. The Sprite3D UVs select the frame.
	sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	sprite.basis = camera.global_basis.scaled(Vector3.ONE * sprite.scale.x)
	sprite.material_override = material(sprite.texture.atlas, Color.WHITE)

func tilt(t: float, camera: Camera3D, direction: float, origin: Vector3):
	if not is_instance_valid(sprite):return
	var height := sprite.pixel_size * sprite.texture.get_height() if sprite.texture else 0.0
	var angle := t * PI * 0.5
	var right := camera.global_basis.x
	var up := camera.global_basis.y
	# Land along the field, keeping the silhouette legible at low camera angles.
	var pitch := minf(0.85, asin(clampf(up.y, 0.0, 1.0)))
	var ground := camera.global_basis.rotated(right, -pitch * t * t)
	sprite.basis = ground.rotated(ground.z, -direction * angle)
	sprite.position = origin * cos(angle) + (ground.y * 0.12 + right * direction * 0.26) * height * sin(angle)

func play(actor: Dictionary, camera: Camera3D, direction: float, tween: Tween, fall_time: float) -> float:
	if actor.has("chief"):
		mesh = actor.chief.find_children("*","MeshInstance3D",true,false)[0]
		tween.tween_interval(fall_time + 0.1)
		tween.tween_callback(begin_model_fade)
	elif actor.has("sheet"):
		sprite = actor.sprite
		tween.tween_interval(fall_time + 0.1)
		tween.tween_callback(begin_sheet_fade.bind(camera))
	else:
		sprite = actor.sprite
		sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		sprite.material_override = material(sprite.texture, Color.WHITE)
		var pose := tilt.bind(camera, direction, sprite.position)
		pose.call(0.0)
		tween.tween_method(pose, 0.0, 1.0, LAND_TIME - 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_method(pose, 1.0, 0.94, 0.05).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_method(pose, 0.94, 1.0, 0.07)
		tween.tween_interval(0.1)
		fall_time = LAND_TIME
	tween.tween_method(fade, 0.0, 1.0, FADE_TIME)
	return fall_time + 0.1 + FADE_TIME + 0.1

func fade(amount: float):
	for mat in materials:
		mat.set_shader_parameter("dissolve_amount", amount)

func reset():
	if is_instance_valid(sprite):
		sprite.material_override = null
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.basis = Basis.IDENTITY.scaled(sprite.scale)
	if is_instance_valid(mesh):
		for i in mesh.mesh.get_surface_count():
			mesh.set_surface_override_material(i, null)
	sprite = null
	mesh = null
	materials.clear()
