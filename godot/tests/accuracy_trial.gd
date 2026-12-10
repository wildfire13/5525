extends SceneTree
func _initialize(): call_deferred("run")

func settled(game) -> bool:
	var deadline=Time.get_ticks_msec()+15000
	while (game.locked or game.presenting or not game.state().has("accuracyTrial")) and Time.get_ticks_msec()<deadline:
		await process_frame
	await process_frame
	return not game.locked and not game.presenting and game.state().has("accuracyTrial")

func run():
	if OS.get_environment("NATIVE5525_USER_DATA_DIR").is_empty():
		quit(2)
		return
	OS.set_environment("NATIVE5525_ACCURACY_TRIAL","1")
	OS.set_environment("NATIVE5525_AUDIO_OFF","1")
	root.size=Vector2i(1920,1080)
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	if not await settled(game): fail(game,"initial load");return
	if game.slot_enabled or not game.campaign().is_empty():fail(game,"save isolation");return
	if game.state().accuracyTrial.policy!="flat":fail(game,"80 flat start");return
	var toggle=game.find_child("AccuracyPolicy",true,false)
	var next=game.find_child("AccuracyNext",true,false)
	if toggle==null or next==null or toggle.size.x<100 or next.size.x<100 or toggle.get_global_rect().intersects(next.get_global_rect()):fail(game,"A/B UI layout");return
	toggle.pressed.emit()
	if not await settled(game) or game.state().accuracyTrial.policy!="situational" or game.state().accuracyTrial.index!=0:fail(game,"B toggle");return
	next=game.find_child("AccuracyNext",true,false)
	next.pressed.emit()
	if not await settled(game) or game.state().accuracyTrial.weather!="fog" or game.state().accuracyTrial.index!=1:fail(game,"case toggle");return
	await game.update({"op":"act","kind":"action_attack","target":"enemy-mage"})
	if not await settled(game) or game.state().accuracyTrial.last[0].percent!=80:fail(game,"fog attack");return
	print("PASS_ACCURACY_TRIAL_GODOT_MAIN_SCENE")
	await game.close_game()

func fail(game,stage):
	push_error("Accuracy trial UI: "+stage)
	if is_instance_valid(game.engine):game.engine.close_engine()
	quit(1)
