extends "res://tests/battle_review_regression.gd"

var presentation_frames: Array = []

func assert_owner(expected: String, message: String):
	var unit: Dictionary = game.hud.unit(expected)
	check("focus", game.board.control_actor_id == expected and game.header.text == "操作中：%s" % unit.get("name",""), message)

func track_focus():
	var phase = game.data.get("presentation")
	if phase is Dictionary:
		var side: String = str(game.hud.unit(phase.get("actor_id")).get("side",""))
		presentation_frames.append([side, game.board.control_actor_id, game.header.text])

func assert_order_labels():
	var entries: Array = game.hud.queue_entries()
	var top=game.find_child("TurnOrderViewport",true,false).get_global_rect().position.y
	var expected := ["今", "次・休み" if not entries[1].label.is_empty() else "次"]
	for index in range(2):
		var card: Control = game.find_child("TurnCard_%d" % index, true, false)
		var caption: Label = card.find_child("TurnCardCaption", true, false)
		var position_label: Label = card.find_child("TurnCardPosition", true, false)
		var viewport: Control = game.find_child("TurnOrderViewport", true, false)
		check("order", is_equal_approx(card.global_position.y,top),"current first, vertically adjacent cards")
		top=card.get_global_rect().end.y+game.hud.QUEUE_GAP
		var measured := caption.get_theme_font("font").get_string_size(caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, caption.get_theme_font_size("font_size")).x
		check("order", position_label.text==expected[index] and card.get_meta("unit_id")==entries[index].unit.id and caption.text==str(entries[index].unit.name), "card %d labels the correct queue position and unit" % index)
		check("order", viewport.get_global_rect().encloses(card.get_global_rect()) and card.get_global_rect().encloses(position_label.get_global_rect().merge(caption.get_global_rect())) and measured<=caption.size.x, "card %d caption fits in the unscrolled FHD queue" % index)

func assert_camp_copy():
	var camp_fixture: Dictionary = preload("res://tests/ui_current_fixture.gd").fixtures()["synthetic-one-hit-victory"]
	await game.update({"op":"campaign_load","data":camp_fixture})
	await settle()
	game.choose_command("action_attack")
	await game.on_cell(35)
	await game.commit()
	await settle()
	await game.act("finishBattle", [])
	await settle()
	if game.results_view.active:
		game.results_view.continue_button.pressed.emit()
		await settle()
	var state: Dictionary = game.campaign()
	var tip: Dictionary = game.tutorial_guide._current_step(state)
	var camp_actions=game.find_child("CampActions",true,false)
	check("camp",state.phase=="camp" and is_instance_valid(camp_actions),"victory opens the camp controls")
	if not is_instance_valid(camp_actions):return
	var buttons: Array = camp_actions.find_children("*", "Button", true, false)
	var onward: Button
	for button in buttons:
		if button.text=="次の区間へ":onward=button
	check("camp", state.phase=="camp" and tip.badge=="STEP 5/6" and is_instance_valid(onward) and not onward.disabled and tip.text.contains("『"+onward.text+"』"), "camp guide names the enabled onward button")
	var rest_buttons := buttons.filter(func(button):return button.text.begins_with("休息する"))
	if game.pages.is_first_camp(state):
		var entry: Button=game.content.find_child("CampCareEntry",true,false)
		check("camp", is_instance_valid(entry) and tip.text.contains("『"+entry.text+"』"),"first camp names the care entry")
		var care: Control=game.content.find_child("CampCareChoices",true,false)
		check("camp", is_instance_valid(care) and not care.visible,"care choices start closed")
		entry.pressed.emit();await settle()
		care=game.content.find_child("CampCareChoices",true,false)
		onward=game.content.find_children("*","Button",true,false).filter(func(button):return button.text=="次の区間へ")[0]
		check("camp", care.visible and care.find_child("CampRest",true,false)!=null and care.find_child("CampCareItem",true,false)!=null,"first camp offers rest and existing recovery item")
		check("camp",game.campaign().hours==state.hours and game.campaign().inventory==state.inventory,"opening care has no time or inventory cost")
		var comparison: Button=care.find_child("CampCareCompare",true,false)
		check("camp", is_instance_valid(comparison) and not comparison.disabled,"rest and bandage comparison is reachable")
		comparison.pressed.emit();await settle()
		check("camp",game.campaign().hours==state.hours and game.campaign().inventory==state.inventory,"opening the bandage comparison is read-only")
		game.dialog.close();await settle()
	else:
		check("camp", rest_buttons.size()==1 and tip.text.contains("『"+rest_buttons[0].text+"』"), "camp guide uses the actual rest button including time cost")
	var rested_copy := state.duplicate(true)
	rested_copy.journey.rested=true
	var after_rest: Dictionary = game.tutorial_guide._current_step(rested_copy)
	check("camp", not after_rest.text.contains("休息する") and after_rest.text.contains("『"+onward.text+"』"), "already-rested copy does not offer the disabled rest action")
	onward.pressed.emit()
	await settle()
	check("camp", game.campaign().phase=="road" and not game.campaign().journey.rested and game.campaign().hours==state.hours, "continuing without rest still works with no rest time spent")

func assert_bandage_action():
	await restore("woundedCamp")
	var before: Dictionary=game.campaign()
	var comparison: Button=game.content.find_child("CampCareCompare",true,false)
	check("camp", is_instance_valid(comparison) and not comparison.disabled,"a wounded party can open the rest/bandage comparison")
	if not is_instance_valid(comparison):return
	comparison.pressed.emit();await settle()
	var option: Button=game.find_child("CampFocusConfirm",true,false)
	check("camp",is_instance_valid(option) and not option.disabled and game.campaign().campCare.focus.bandages==1 and game.campaign().hours==before.hours,"opening comparison exposes usable bandage without consumption")
	if not is_instance_valid(option) or option.disabled:return
	option.pressed.emit();await settle()
	var care: Dictionary=game.campaign().campCare
	var porter: Dictionary=care.members.filter(func(m):return m.id=="character_yuno")[0]
	check("camp",care.rested and care.focus.bandages==0 and game.campaign().hours==before.hours+1 and porter.hp==100 and porter.hp<porter.max,"one bandage restores 70 HP to the selected member in one hour")

func assert_attack_outcome(expected_hit: bool, attacker: String, target: String, before_hp: int) -> bool:
	var after: Dictionary = (await snapshot()).state.battle
	var target_hp := -1
	for unit in after.get("units", []):
		if unit.id == target:
			target_hp = int(unit.hp)
			break
	var rolls: Array = after.get("accuracyTrial", {}).get("last", [])
	var roll: Dictionary = rolls[0] if not rolls.is_empty() else {}
	var actual_result = after.get("result")
	var ok: bool = roll.get("actor") == attacker and roll.get("target") == target \
		and roll.get("hit") == expected_hit and before_hp == 1 \
		and target_hp == (0 if expected_hit else before_hp) \
		and (actual_result != null) == expected_hit
	check("focus-attack", ok, JSON.stringify({
		"expected_hit": expected_hit, "actor": attacker, "target": target,
		"hp_before": before_hp, "hp_after": target_hp, "accuracy_roll": roll,
		"result": actual_result, "control_actor": game.board.control_actor_id
	}))
	return ok

func assert_missed_attack():
	await restore("focusMiss")
	game.choose_command("action_attack")
	await settle()
	var targets: Array = game.data.choices.action_attack
	if targets.is_empty():
		check("focus-attack", false, "miss fixture has no selectable target")
		return
	var target := str(targets[0])
	var actor := str(game.state().actor)
	var recipient: Dictionary = game.hud.unit(target)
	await game.on_cell(int(recipient.pos))
	await settle()
	await game.commit()
	await settle()
	await assert_attack_outcome(false, actor, target, int(recipient.hp))

func run():
	create_timer(120).timeout.connect(func():print("FAIL watchdog");quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game);game.preferences.confirm_battle_action=true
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
	assert_order_labels()
	var second_card: Control=game.find_child("TurnCard_1",true,false)
	var prediction_label: Label=second_card.find_child("TurnCardPosition",true,false)
	var after_second: Control=game.find_child("TurnCard_2",true,false)
	var after_label: Label=after_second.find_child("TurnCardPosition",true,false)
	var old_after: String=after_label.text
	var old_queue: Array=game.hud.queue_entries()
	game.hud.show_skip_preview([{"id": second_card.get_meta("unit_id"), "skipChance": 0.65}])
	await process_frame
	check("order", prediction_label.text=="次・休み予測 65%" and after_label.text==old_after and old_queue==game.hud.queue_entries() and second_card.get_global_rect().encloses(prediction_label.get_global_rect()), "skip preview fits in the targeted turn without changing other turns")
	game.hud.invalidate_hover()
	check("order",prediction_label.text=="次","clearing hover restores the real queue")
	var skip_case: Dictionary = fixtures.other.duplicate(true)
	var queued_id: String = str(game.hud.queue_entries()[1].unit.id)
	for candidate in skip_case.state.battle.units:
		if candidate.id==queued_id:candidate.skipNextTurn=true
	await game.update({"op":"campaign_load","data":skip_case})
	await settle()
	check("order", not game.hud.queue_entries()[1].label.is_empty(),"forced skip is present in the live queue")
	assert_order_labels()
	await restore("other")
	var label: Label = game.header
	check("focus",root.get_visible_rect().encloses(label.get_global_rect()) and label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x<=label.size.x,"initial label fits inside the 1920×1080 viewport")
	var before = await snapshot()
	var threat_all: Array = game.board.enemy_threat_cells(game.state())
	check("threat", not threat_all.is_empty(), "enemy threat cells are populated during ally turn")
	var enemy: Dictionary = game.state().units.filter(func(u):return u.side=="enemy")[0]
	game.hud.inspect_hover(str(enemy.id),game.board)
	await settle()
	assert_owner(first,"mouse hover does not replace the input owner")
	var threat_single: Array = game.board.enemy_threat_cells(game.state())
	check("threat", not threat_single.is_empty() and threat_single.size() <= threat_all.size(), "hovering one enemy narrows threat cells to that enemy")
	check("focus",game.hud.person_box.find_child("BattleHoverName",true,false)!=null and game.hud.person_box.find_child("ElementalCombatProfile",true,false)==null,"hover shows a short noninteractive summary")
	game.hud.inspect_hover("",game.board)
	await settle()
	check("focus",not game.hud.person_box.has_meta("inspected_unit"),"leaving hover removes the summary")
	await game.on_cell(int(enemy.pos))
	await settle()
	assert_owner(first,"click inspection does not replace the input owner")
	check("threat", game.board.inspected_enemy == str(enemy.id), "pinning enemy syncs inspected_enemy for single-enemy threat display")
	check("focus",game.hud.person_box.find_child("ElementalCombatProfile",true,false)!=null,"click inspection retains the full combat profile")
	game.hud.inspect_hover(first,game.board)
	await settle()
	check("focus",str(game.hud.person_box.get_meta("inspected_unit",""))==str(enemy.id),"hover does not overwrite pinned details")
	game.hud.clear_inspection()
	await settle()
	check("threat", game.board.inspected_enemy.is_empty(), "clearing inspection restores full enemy threat view")
	check("focus",await snapshot()==before,"inspection did not mutate campaign state")

	game.choose_command("action_move")
	await settle()
	var move_cells: Array = game.board.legal_target_cells()
	if not move_cells.is_empty():
		game.board.follow_aim(int(enemy.pos),enemy)
		game.board.follow_aim(int(move_cells[0]),{})
		check("move",game.board.aim_enemy==enemy.id and game.data.moveOptions.has(str(int(move_cells[0]))),"movement retains the target and has a projection for the hovered cell")
	check("threat", threat_all.any(func(p): return move_cells.has(p)) or not move_cells.is_empty(), "ally move candidates remain intact alongside enemy threat cells")

	game.choose_command("action_move")
	await settle()
	var dest := int(game.data.choices.action_move[0])
	await game.on_cell(dest)
	await settle()
	check("focus",game.can_commit(),"move was executable through the regular controls")
	var persistent_panel=game.hud.left_panel
	await game.commit()
	await settle()
	check("focus",int(game.hud.unit(first).pos)==dest,"movement reached chosen cell")
	check("focus",str(game.state().actor)==first,"movement fixture can return to the same ally after resolution")
	assert_owner(first,"same ally remains focused after moving")
	check("focus",game.hud.left_panel==persistent_panel and persistent_panel.visible,"same actor did not reopen the flying command panel")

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
	assert_order_labels()
	check("focus",presentation_frames.any(func(f):return f[0]=="enemy" and f[2]=="敵の行動中"),"enemy presentation was visibly identified")
	check("focus",not presentation_frames.is_empty() and presentation_frames.all(func(f):return f[1].is_empty() and not f[2].begins_with("操作中")),"no playable actor announced while animation was running")

	game.checks_fast=true
	await restore("focusWin")
	game.choose_command("action_attack")
	await settle()
	check("threat",game.board.enemy_threat_cells(game.state()).is_empty(),"attack selection hides ordinary enemy reach")
	var target_id=game.data.choices.action_attack[0]
	game.board.set_hover(str(target_id),true)
	await settle()
	var forecast=game.board.hover_caption
	check("hover",forecast.contains("命中") and forecast.contains("%") and forecast.contains("ダメージ") and forecast.contains("状態異常なし"),"hover shows hit, damage and status")
	check("threat",game.board.enemy_threat_cells(game.state()).is_empty(),"enemy hover cannot override attack range")
	game.board.set_hover("")
	var caption=game.find_child("TurnCardCaption",true,false)
	var old_name=caption.text
	caption.text="雪道の見張りを務める長い名前の弓使い"
	await settle()
	var turns=game.find_child("TurnOrderViewport",true,false).get_global_rect()
	var fifth=game.find_child("TurnCard_4",true,false)
	check("order",caption.get_line_count()>1 and turns.encloses(fifth.get_global_rect()),"wrapping first name never clips fifth card")
	caption.text=old_name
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
	var target_hp := int(game.hud.unit(str(target)).hp)
	await game.commit()
	await settle()
	await assert_attack_outcome(true, str(other), str(target), target_hp)
	check("focus",game.state().get("result")!=null and game.board.control_actor_id.is_empty() and not game.header.text.begins_with("操作中"),"winning action clears player control marker")
	await assert_camp_copy()
	await assert_bandage_action()
	await assert_missed_attack()
	game.closing=true
	await game.audio.finish_audio()
	await game.engine.finish_diagnostics()
	game.engine.close_engine()
	game.queue_free()
	for i in range(8):await process_frame
	quit(0 if failures.is_empty() else 1)
