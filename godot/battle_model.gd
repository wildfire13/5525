extends Node3D

var player: AnimationPlayer

func face_cell(destination: Vector3):
	var direction=destination-global_position
	direction.y=0
	if direction.length_squared()>.01:
		rotation.y=atan2(direction.x,direction.z)

func play_once(clip_name: String, duration:=0.0) -> float:
	var length=player.get_animation(clip_name).length
	player.play(clip_name,0.04,length/duration if duration>0 else 1.0)
	if clip_name not in ["Fall","Victory"]:player.queue("Idle")
	return duration if duration>0 else length

func pick(origin: Vector3, direction: Vector3) -> float:
	# The board uses dummy physics. Test volumes in model space, at any board angle.
	var local=to_local(origin)
	var end=to_local(origin+direction*100)
	var nearest=INF
	for center in [Vector3(0,.41,0),Vector3(0,.91,0),Vector3(0,1.39,0),Vector3(0,1.8,0)]:
		var hit=Geometry3D.segment_intersects_sphere(local,end,center,.22 if center.y>1.6 else .32)
		if not hit.is_empty():nearest=minf(nearest,origin.distance_to(to_global(hit[0])))
	return nearest
