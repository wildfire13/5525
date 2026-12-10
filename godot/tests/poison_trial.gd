extends SceneTree

const Rules = preload("res://trials/poison_rules.gd")
const Scene = preload("res://trials/poison_trial.tscn")
var game: Control
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS " + message)
	else:
		push_error(message)
		failures += 1

func press(action: String) -> void:
	var node: Button = game.find_child(action, true, false)
	check(node != null and node.is_visible_in_tree() and not node.disabled, "available button " + action)
	if node == null:
		return
	await process_frame
	var event := InputEventMouseButton.new()
	event.position = node.get_global_rect().get_center()
	event.global_position = event.position
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.pressed = true
	root.push_input(event)
	await process_frame
	var release := event.duplicate() as InputEventMouseButton
	release.pressed = false
	release.button_mask = 0
	root.push_input(release)
	await process_frame

func run() -> void:
	var dir := OS.get_environment("NATIVE5525_USER_DATA_DIR")
	if dir.is_empty() or FileAccess.file_exists(dir.path_join("poison-trial-v1.json")):
		push_error("Must provide a fresh isolated trial directory")
		quit(2)
		return
	root.size = Vector2i(1920, 1080)
	game = Scene.instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var exposure:Button=game.find_child("exposure",true,false)
	var avoid:Button=game.find_child("avoid",true,false)
	check(exposure!=null and exposure.text.contains("HP−13") and exposure.text.contains("毒3手番が次戦に残る"),"exposure and carryover visible before decision")
	check(avoid!=null and avoid.text.contains("毒なし"),"avoid branch explicitly safe")
	check(exposure!=null and Rect2(Vector2.ZERO,Vector2(root.size)).encloses(exposure.get_global_rect()),"exposure choice fits FHD")
	var evidence:=OS.get_environment("POISON_CLARITY_EVIDENCE")
	if not evidence.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(evidence.path_join("05_poison_before.png"))==OK,"pre-choice FHD screenshot")
	check(Rules.poison_damage(1) == 1 and Rules.poison_damage(49) == 4 and Rules.poison_damage(230) == 10, "10% floor, min 1, max 10")
	await press("exposure")
	check(game.state.hp == 97 and game.state.poison == 3 and game.state.phase == "route", "poison survives first battle")
	var travel:Button=game.find_child("travel",true,false)
	var bandage:Button=game.find_child("bandage",true,false)
	var rest:Button=game.find_child("rest",true,false)
	check(travel!=null and travel.text.contains("残り3手番"),"travel preview retains exact remaining poison")
	check(bandage!=null and bandage.text.contains("毒は残る") and rest!=null and rest.text.contains("毒は残る"),"healing choices name poison behavior")
	if not evidence.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(evidence.path_join("06_poison_route.png"))==OK,"route FHD screenshot")
	await press("bandage")
	check(game.state.hp == 109 and game.state.poison == 3 and game.state.hours == 2 and game.state.bandages == 0, "bandage heals, does not cure or tick poison")
	await press("rest")
	check(game.state.hp == 110 and game.state.poison == 3 and game.state.hours == 6, "rest heals, does not cure or tick poison")
	await press("travel")
	check(game.state.poison == 3 and game.state.hours == 9 and game.state.phase == "battle_two", "travel retains poison")
	var screenshot := OS.get_environment("POISON_TRIAL_SCREENSHOT")
	if not screenshot.is_empty():
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		check(img.get_size() == Vector2i(1920, 1080) and img.save_png(screenshot) == OK, "native Windows FHD screenshot")
	var at_entry: Dictionary = game.state.duplicate()
	game.queue_free()
	await process_frame
	game = Scene.instantiate()
	root.add_child(game)
	await process_frame
	check(game.state == at_entry, "fresh scene reopens saved poison, HP, items, clock")
	await press("attack")
	check(game.state.poison == 2 and game.state.hp == 100 and game.state.foe_hp == 2, "first action ticks before attacking")
	await press("guard")
	await press("guard")
	check(game.state.poison == 0 and game.state.hp == 80 and game.state.foe_hp == 2, "guard ticks too; exactly 3 owner actions")
	await press("attack")
	check(game.state.hp == 80 and game.state.foe_hp == 1, "expired poison stops damaging")
	await press("RestartTrial")
	await press("exposure")
	await press("antidote")
	check(game.state.poison == 0 and game.state.antidotes == 0 and game.state.hp == 97, "antidote consumed exactly once and heals no HP")
	check(Rules.step(game.state, "antidote") == game.state, "unavailable antidote is no-op")
	rest=game.find_child("rest",true,false)
	check(rest!=null and not rest.text.contains("毒"),"cured route does not claim poison remains")
	await press("travel")
	await press("attack")
	check(game.state.hp == 97, "antidote persists across travel and attack")
	await press("RestartTrial")
	await press("avoid")
	await press("travel")
	await press("attack")
	check(game.state.hp == 110 and game.state.antidotes == 1 and game.state.poison == 0, "avoidable exposure preserves HP and antidote")
	var lethal := Rules.initial()
	lethal.merge({"phase":"battle_two","hp":5,"poison":1,"foe_hp":3}, true)
	var stopped := Rules.step(lethal, "attack")
	check(stopped.phase == "result" and stopped.hp == 0 and stopped.foe_hp == 3, "lethal tick prevents chosen attack")
	check(game.get_child(1).get_child(0).get_rect().end.y <= root.size.y, "all controls fit FHD")
	if failures == 0:
		print("PASS_POISON_TRIAL_FHD_ENTRY")
	quit(0 if failures == 0 else 1)
