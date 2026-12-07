extends "res://tests/battle_review_regression.gd"

var presentation_frames: Array = []

func assert_owner(expected: String, message: String):
	var unit: Dictionary = game.hud.unit(expected)
	check("focus", game.board.control_actor_id == expected and game.header.text == "操作中：%s" % unit.get("name",""), message)

func count_openings() -> int:
	return game.hud.animation_trace.filter(func(event):return event.stage=="command_open").size()

func track_focus():
	var phase = game.data.get("presentation")
	if phase is Dictionary:
		var side: String = str(game.hud.unit(phase.get("actor_id")).get("side",""))
		presentation_frames.append([side, game.board.control_actor_id, game.header.text])

func run():
	create_timer(120).timeout.connect(func():print("FAIL watchdog");quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	var output: Array=[]
	var code=OS.execute(OS.get_environment("NATIVE5525_NODE"),PackedStringArray([ProjectSettings.globalize_path("res://tests/battle_review_fixtures.cjs")]),output)
	fixtures=JSON.parse_string("".join(output))
	if code!=0 or not fixtures is Dictionary or not fixtures.has("other"):
		print("FAIL fixtures")
		quit(2)
		return
	await restore("other")
	var first: String = str(game.state().actor)
	assert_owner(first,"header and board agree on initial ally")
	var label: Label = game.header
	check("focus",root.get_visible_rect().encloses(label.get_global_rect()) and label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x<=label.size.x,"initial label fits inside the 1920×1080 viewport")
	var before = await snapshot()
	var enemy: Dictionary = game.state().units.filter(func(u):return u.side=="enemy")[0]
	game.hud.inspect_hover(str(enemy.id),game.board)
	await settle()
	assert_owner(first,"mouse hover does not replace the input owner")
	check("focus",game.hud.person_box.find_child("BattleHoverName",true,false)!=null and game.hud.person_box.find_child("ElementalCombatProfile",true,false)==null,"hover shows a short noninteractive summary")
	game.hud.inspect_hover("",game.board)
	await settle()
	check("focus",not game.hud.person_box.has_meta("inspected_unit"),"leaving hover removes the summary")
	await game.on_cell(int(enemy.pos))
	await settle()
	assert_owner(first,"click inspection does not replace the input owner")
	check("focus",game.hud.person_box.find_child("ElementalCombatProfile",true,false)!=null,"click inspection retains the full combat profile")
	game.hud.inspect_hover(first,game.board)
	await settle()
	check("focus",str(game.hud.person_box.get_meta("inspected_unit",""))==str(enemy.id),"hover does not overwrite pinned details")
	check("focus",await snapshot()==before,"inspection did not mutate campaign state")

	game.choose_command("action_move")
	await settle()
	var dest := int(game.data.choices.action_move[0])
	await game.on_cell(dest)
	await settle()
	check("focus",game.can_commit(),"move was executable through the regular controls")
	var openings_before := count_openings()
	await game.commit()
	await settle()
	check("focus",int(game.hud.unit(first).pos)==dest,"movement reached chosen cell")
	check("focus",str(game.state().actor)==first,"movement fixture can return to the same ally after resolution")
	assert_owner(first,"same ally remains focused after moving")
	check("focus",count_openings()==openings_before,"same actor did not reopen the flying command panel")

	# Keep the return-to-same fixture unchanged; use a different valid,
	# newly prepared fixture to force an enemy before a different ally.
	var handoff: Dictionary = fixtures.other.duplicate(true)
	var units: Array = handoff.state.battle.units
	var next_ally: String = str(units.filter(func(u):return u.side=="ally" and u.id!=first)[0].id)
	for u in units:
		if u.id==next_ally:u.next=2.1
	await game.update({"op":"campaign_load","data":handoff})
	await settle()
	assert_owner(first,"handoff fixture starts with the original ally")
	game.checks_fast=false
	process_frame.connect(track_focus)
	game.choose_command("action_defend")
	await settle()
	check("focus",game.can_commit(),"defend was executable through the regular controls")
	await game.commit()
	await settle()
	process_frame.disconnect(track_focus)
	var next: String = str(game.state().actor)
	check("focus",next==next_ally,"engine advanced to the expected next ally")
	assert_owner(next,"after defending, header and board show the engine's next ally")
	check("focus",presentation_frames.any(func(f):return f[0]=="enemy" and f[2]=="敵の行動中"),"enemy presentation was visibly identified")
	check("focus",not presentation_frames.is_empty() and presentation_frames.all(func(f):return f[1].is_empty() and not f[2].begins_with("操作中")),"no playable actor announced while animation was running")

	game.checks_fast=true
	await restore("finish")
	game.choose_command("action_attack")
	await settle()
	var target = game.data.choices.action_attack[0]
	await game.on_cell(int(game.hud.unit(target).pos))
	await settle()
	check("focus",game.can_commit() and game.pending==target,"valid target is chosen before commit")
	var preview: Dictionary = game.preview.duplicate(true)
	var action_state = await snapshot()
	var other = game.state().actor
	game.hud.inspect_hover(str(other),game.board)
	await settle()
	check("focus",game.hud.person_box.get_meta("inspected_unit","")==target and game.pending==target and game.preview==preview,"hovering another unit keeps the chosen target and its preview")
	var empty := 0
	while not game.board.unit_at(empty).is_empty():empty+=1
	await game.on_cell(empty)
	await settle()
	await game.on_cell(int(game.hud.unit(other).pos))
	await settle()
	check("focus",game.can_commit() and game.pending==target and game.preview==preview,"clicking an empty or invalid cell preserves the confirmed preview")
	check("focus",await snapshot()==action_state,"hover and invalid clicks never execute the action")
	await game.commit()
	await settle()
	check("focus",game.state().get("result")!=null and game.board.control_actor_id.is_empty() and not game.header.text.begins_with("操作中"),"winning action clears player control marker")
	game.closing=true
	await game.audio.finish_audio()
	await game.engine.finish_diagnostics()
	game.engine.close_engine()
	game.queue_free()
	for i in range(8):await process_frame
	quit(0 if failures.is_empty() else 1)
