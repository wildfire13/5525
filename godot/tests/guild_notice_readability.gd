extends SceneTree

var game
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok: failures += 1
	print(("PASS " if ok else "FAIL ") + label)

func settle() -> void:
	for i in range(14): await process_frame
	while game.locked or game.engine.busy or game.presenting or game.pages.guild_view.stage == "animating":
		await process_frame
	for i in range(8): await process_frame

func press(control_name: String) -> bool:
	var button = game.find_child(control_name, true, false) as Button
	if button == null or not button.is_visible_in_tree() or button.disabled:
		check(false, "missing or disabled " + control_name)
		return false
	button.pressed.emit()
	await settle()
	return true

func run() -> void:
	create_timer(75).timeout.connect(func(): quit(2))
	if OS.get_environment("NATIVE5525_USER_DATA_DIR").is_empty():
		quit(2)
		return
	root.size = Vector2i(1920, 1080)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty(): await process_frame
	game.audio.fast_mode = true
	game.checks_fast = true
	await game.new_game()
	await settle()
	if not await press("HubFacility_guild") or not await press("FacilityChoice_guild"):
		quit(1)
		return
	var before: int = game.campaign().gold
	if not await press("GuildMember_character_gareth") or not await press("GuildAdd"):
		quit(1)
		return
	var notice = game.find_child("GuildNotice", true, false) as Label
	check(game.campaign().selected.has("character_gareth") and game.campaign().gold == before - 2, "hire commits once")
	check(notice != null and notice.is_visible_in_tree() and notice.size.x >= 120 and notice.get_line_count() <= 2, "FHD confirmation has readable width and at most two lines")
	if notice != null:
		check(not notice.text.contains("また一緒に"), "ordinary hire has no reunion line")
		print("GuildNotice width=", notice.size.x, " lines=", notice.get_line_count())
	var screenshot := OS.get_environment("GUILD_NOTICE_SCREENSHOT")
	if not screenshot.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		check(frame.get_size() == Vector2i(1920, 1080) and frame.save_png(screenshot) == OK, "FHD screenshot captured")
	if not await press("GuildReturn") or not await press("FacilityChoice_guild"):
		quit(1)
		return
	notice = game.find_child("GuildNotice", true, false) as Label
	check(notice != null and not notice.is_visible_in_tree(), "reentry does not show stale hire confirmation")
	game.navigate("hub")
	await game.update({"op":"campaign_start","returningPlayer":true,"predecessor":{"memberId":"character_yuno","name":"アソラ","hire":true}})
	await game.act("createPlayer",[{"job":"job_porter","name":"ミナト","skipTutorial":true}])
	await settle()
	for button in ["HubFacility_guild","FacilityChoice_guild","GuildMember_character_yuno","GuildAdd"]:
		if not await press(button):
			quit(1)
			return
	notice = game.find_child("GuildNotice",true,false) as Label
	check(notice != null and notice.is_visible_in_tree() and notice.text.contains("アソラ") and notice.text.count("また一緒に運べるね")==1, "inherited porter speaks once on successful hire")
	check(game.campaign().gold==179 and game.campaign().selected.size()==2, "reunion preserves the reduced fee and one addition")
	game.closing = true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	for i in range(8): await process_frame
	quit(0 if failures == 0 else 1)
