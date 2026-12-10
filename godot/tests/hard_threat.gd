
extends SceneTree
func _initialize():call_deferred("run")

func run():
	if OS.get_environment("NATIVE5525_USER_DATA_DIR").is_empty():
		push_error("Set isolated user data before starting the trial UI test")
		quit(1)
		return
	OS.set_environment("NATIVE5525_HARD_THREAT_TRIAL","1")
	OS.set_environment("NATIVE5525_AUDIO_OFF","1")
	root.size=Vector2i(1920,1080)
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	var deadline=Time.get_ticks_msec()+15000
	while game.data.is_empty() and Time.get_ticks_msec()<deadline:await process_frame
	await process_frame
	if not game.state().has("hardThreat") or not game.campaign().is_empty() or game.slot_enabled:
		fail_test(game,"isolated launch")
		return
	for unit in game.state().units:
		if unit.side=="ally" and (not game.board.actors.has(unit.id) or game.board.actors[unit.id].sprite.texture==null):
			fail_test(game,"missing board portrait for "+unit.id)
			return
	var panel=game.find_child("HardThreatPanel",true,false)
	var marker=game.find_child("TurnCard_2",true,false)
	if panel==null or marker==null or marker.get_meta("unit_id","")!="enemy-mage" or marker.find_child("TurnCardPosition",true,false).text!="◆1":
		fail_test(game,"timeline tag")
		return
	var interrupt=panel.get_node_or_null("HBoxContainer/action_trial_interrupt")
	if interrupt==null:interrupt=panel.find_child("action_trial_interrupt",true,false)
	var delay=panel.find_child("action_trial_delay",true,false)
	var forecast=panel.find_child("HardThreatForecast",true,false)
	var snapshot=game.state().duplicate(true)
	var danger=game.board.enemy_threat_cells(game.state())
	if interrupt==null or delay==null or forecast==null or not (34 in danger and 36 in danger) or 36 in game.data.hardThreat.default.cells:
		fail_test(game,"ordinary and committed danger")
		return
	interrupt.mouse_entered.emit()
	if not forecast.text.contains("中断で") or not game.board.hard_trial_hover.get("cells",[1]).is_empty() or game.state()!=snapshot:
		fail_test(game,"interrupt hover")
		return
	interrupt.mouse_exited.emit()
	delay.mouse_entered.emit()
	if not forecast.text.contains("先へ") or game.board.hard_trial_hover.get("cells",[])!=game.data.hardThreat.default.cells or game.state()!=snapshot:
		fail_test(game,"delay hover")
		return
	delay.mouse_exited.emit()
	interrupt.pressed.emit()
	deadline=Time.get_ticks_msec()+15000
	while (game.state().hardThreat.active or game.locked or game.presenting) and Time.get_ticks_msec()<deadline:await process_frame
	if game.state().hardThreat.active or game.state().hardThreat.interrupts!=0 or game.state().actor!="guard":
		fail_test(game,"interrupt committed")
		return
	print("PASS_HARD_THREAT_GODOT_MAIN_SCENE")
	await game.close_game()

func fail_test(game,stage):
	push_error("Hard-threat UI: "+stage)
	if is_instance_valid(game.engine):game.engine.close_engine()
	quit(1)

