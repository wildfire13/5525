extends SceneTree

var checks: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks.append({"passed": ok, "label": label})
	print(("PASS " if ok else "FAIL ") + label)

func run() -> void:
	root.size = Vector2i(1920, 1080)
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():
		await process_frame
	game.checks_fast = true
	game.audio.fast_mode = true
	await game.new_game()
	for i in range(6):
		await process_frame

	# 1. Legacy state without Gate 4 keys loads & navigates Guild/Inn/Board cleanly (zero crashes)
	game.navigate("hub")
	for i in range(4):
		await process_frame
	var guild_btn: Node = game.find_child("HubFacility_guild", true, false)
	guild_btn.pressed.emit()
	for i in range(4):
		await process_frame
	var guild_choice: Node = game.find_child("FacilityChoice_guild", true, false)
	guild_choice.pressed.emit()
	for i in range(6):
		await process_frame
	var has_ws: bool = game.campaign().has("workshop")
	var has_tr: bool = game.campaign().has("reserveTraining") or has_ws
	check((game.find_child("GuildWorkshopButton", true, false) != null) == has_ws, "workshop button visibility matches Gate 4 bridge key")
	check((game.find_child("GuildTrainingButton", true, false) != null) == has_tr, "training button visibility matches Gate 4 bridge key")

	# 2. Inn view loads cleanly & hides cross-squad talk button when absent; attach_heal_effect works
	game.navigate("hub")
	for i in range(4):
		await process_frame
	game.find_child("HubFacility_inn", true, false).pressed.emit()
	for i in range(4):
		await process_frame
	game.find_child("FacilityChoice_inn", true, false).pressed.emit()
	for i in range(6):
		await process_frame
	check(game.find_child("InnCrossTalk", true, false) == null, "inn cross-talk hidden when bridge key absent")
	var dummy_face: Control = Control.new()
	root.add_child(dummy_face)
	game.pages.inn_view.attach_heal_effect(dummy_face, Time.get_ticks_msec(), 0.2)
	check(dummy_face.find_child("RecoveryHealEffect", true, false) != null, "inn_view.attach_heal_effect reuses inn_heal_effect.gd")
	dummy_face.queue_free()

	# 3. Character creator exposes optional founding aspiration selector on fresh 1st-gen creation
	game.character_creator.open(false)
	for i in range(6):
		await process_frame
	var asp_sel: Node = game.find_child("CreatorAspiration", true, false)
	check(asp_sel != null and asp_sel is OptionButton and (asp_sel as OptionButton).item_count == 4, "creator shows optional founding aspiration selector")
	var skip_btn: Control = game.find_child("CreatorStartSkip", true, false) as Control
	var start_btn: Control = game.find_child("CreatorStartTutorial", true, false) as Control
	var creator_panel: Control = game.find_child("CharacterCreatorPanel", true, false) as Control
	var skip_rect: Rect2 = skip_btn.get_global_rect() if skip_btn != null else Rect2()
	var start_rect: Rect2 = start_btn.get_global_rect() if start_btn != null else Rect2()
	var panel_rect: Rect2 = creator_panel.get_global_rect() if creator_panel != null else Rect2()
	print("CREATOR_RECTS panel=%s skip=%s start=%s" % [str(panel_rect), str(skip_rect), str(start_rect)])
	check(skip_btn != null and skip_rect.end.y <= 1040.0, "CreatorStartSkip stays visible inside 1080p (end.y <= 1040)")
	check(start_btn != null and start_rect.end.y <= 1040.0, "CreatorStartTutorial stays visible inside 1080p (end.y <= 1040)")
	check(creator_panel != null and panel_rect.end.y <= 1060.0, "CharacterCreatorPanel fits inside 1080p (end.y <= 1060)")
	game.character_creator.close()

	game.closing = true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	await process_frame
	var all_ok: bool = checks.all(func(c): return bool(c.passed))
	print("GATE4_UI_CHECK_TOTAL=%d ALL_OK=%s" % [checks.size(), str(all_ok)])
	quit(0 if all_ok else 1)
