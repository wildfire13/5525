extends "res://battle_model.gd"
## Only the first delivery's chief has this model. His unit ID is reused by ordinary enemies.
const MODEL_PATH := "res://assets/ganza.scn"
static var requested := false
static var model_scene: PackedScene
var shot: Camera3D
var cut: Tween

static func prepare():
	if not requested and model_scene==null:
		requested=ResourceLoader.load_threaded_request(MODEL_PATH,"PackedScene")==OK

# Each successful request needs one get, including when the player bypasses the chief.
static func finish_preparation():
	if not requested:return
	model_scene=ResourceLoader.load_threaded_get(MODEL_PATH)
	requested=false

func _ready():
	finish_preparation()
	if model_scene==null:
		model_scene=load(MODEL_PATH)
	var model=model_scene.instantiate()
	add_child(model)
	player=model.get_node("AnimationPlayer")
	rotation.y=-1.04
	play_once("Entrance")

func present(packet: Dictionary, destination: Vector3) -> float:
	face_cell(destination)
	match packet.phase:
		"move":return play_once("Stride",.32 if packet.get("jump",false) else .24)
		"hurt":return play_once("Fall" if packet.to<=0 else "Hurt")
		"action":
			match packet.kind:
				"action_defend":return play_once("Brace")
				"action_attack","action_skill":
					# Hand reaches full extension halfway through the clip. Let recovery overlap hurt.
					play_once("Rush",.78)
					return .42
	return 0.0

func victory(board) -> float:
	# The deciding blow can be another bandit's. Only stage this after native settles defeat.
	if preload("res://ui_motion.gd").is_reduced(board.deployment_ui):return 0.0
	var duration=play_once("Victory")
	shot=Camera3D.new()
	shot.fov=42
	# Extend the courtyard horizon only in the low-angle shot.
	var horizon=MeshInstance3D.new()
	horizon.mesh=QuadMesh.new()
	horizon.mesh.size=Vector2(100,48)
	horizon.position.z=-52
	horizon.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material=ShaderMaterial.new()
	material.shader=Shader.new()
	material.shader.code="""shader_type spatial;
render_mode unshaded, fog_disabled;
void fragment() {
	float h = (INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).y;
	ALBEDO = mix(vec3(1.0, .84, .62), vec3(.19, .28, .39), pow(clamp(h, 0., 1.), .63));
}"""
	horizon.material_override=material
	shot.add_child(horizon)
	board.world.add_child(shot)
	shot.make_current()
	board.overlay.hide()
	var focus=global_position+Vector3.UP*scale.y*1.37
	var start=global_position+global_basis.z.normalized()*2.2+Vector3.UP*.67
	var finish=focus+global_basis.z.normalized()*1.43+global_basis.x.normalized()*.52-Vector3.UP*.29
	shot.position=start
	shot.look_at(focus)
	cut=create_tween()
	cut.tween_method(func(t):
		shot.position=start.lerp(finish,t)
		shot.look_at(focus+Vector3.UP*t*.12)
	,0.,1.,duration).set_trans(Tween.TRANS_SINE)
	cut.tween_callback(end_shot.bind(board))
	return duration

func end_shot(board):
	if not is_instance_valid(shot):return
	if cut:cut.kill()
	board.world.camera.make_current()
	shot.queue_free()
	shot=null
	board.overlay.show()
