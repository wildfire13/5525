extends "res://tests/ui_feedback_20261016.gd"

func in_frame(control):
	return is_instance_valid(control) and control.is_visible_in_tree() and root.get_visible_rect().encloses(control.get_global_rect())

func load_case(seed):
	var response=await game.update({"op":"campaign_load","data":seed})
	await settle()
	check(response.get("ok",false),"Native AP fixture load "+str(response.get("error","")))
	if not response.get("ok",false):quit(3)

func pick_move():
	var target=-1
	for cell in game.data.choices.action_move:
		var opt=game.data.get("moveOptions",{}).get(str(int(cell)),{})
		if not opt.has("hazard") and not opt.get("breakthrough",false) and not opt.get("swap",false):
			target=int(cell)
			if not opt.get("targets",[]).is_empty():break
	assert(target>=0)
	game.hud.buttons.action_move.pressed.emit()
	await settle()
	await game.on_cell(target)
	await settle()
	check(game.preview_ready and int(game.preview.actionCost)==1 and int(game.preview.apAfter)==1,"move preview quotes native cost and remaining AP")
	check(node("BattleAPCaption").text.contains("2 → 1/4"),"AP gauge previews remaining native value")
	check(in_frame(node("BattleAPCommitEndTurn")),"FHD optional combined action and end button")
	return target

func run():
	create_timer(120).timeout.connect(func():quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	game.preferences.confirm_battle_action=true
	var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/ap_ui_fixtures.cjs")
	await load_case(f.old)
	check(node("BattleAPMeter")==null and node("BattleAPEndTurn")==null and game.hud.buttons.action_attack.text=="攻撃","legacy battle has no AP controls")
	await load_case(f.ap)
	var actor=game.state().actor
	var count=int(game.state().actions)
	var start=await saved()
	check(in_frame(node("BattleAPMeter")) and node("BattleAPCaption").text.contains("AP 2/4"),"FHD AP initial gauge")
	check(in_frame(node("BattleAPEndTurn")) and not node("BattleAPEndTurn").disabled,"FHD end turn button available")
	check(game.hud.buttons.action_move.text.contains("AP1") and game.hud.buttons.action_attack.text.contains("AP1"),"move and attack actual costs visible")
	var enemy=game.state().units.filter(func(u):return u.side=="enemy")[0]
	game.hud.pin_inspection(int(enemy.pos));await settle()
	check(node("BattleInspectedAP")!=null and node("BattleInspectedAP").text.contains("持越し"),"inspected enemy displays carried AP, not projected AP")
	await pick_move()
	game.cancel();await settle()
	check((await saved()).state==start.state,"cancel does not spend or advance")
	await pick_move()
	await game.commit();await settle()
	check(game.state().actor==actor and int(game.state().actions)==count and int(game.data.ap.current)==1,"movement keeps current actor and CT opportunity")
	check(game.hud.action_menu and node("BattleAPCaption").text.contains("AP 1/4"),"new command menu after action within same turn")
	game.hud.buttons.action_skill.pressed.emit();await settle()
	check(node("BattleSkill_skill_ambush")!=null and node("BattleSkill_skill_ambush").text.contains("AP2") and node("BattleSkill_skill_ambush").disabled,"insufficient AP skill has cost and disabled choice")
	game.hud.back_to_commands();await settle()
	var mid=await saved()
	await load_case(mid)
	check(int(game.data.ap.current)==1 and node("BattleAPCaption").text.contains("AP 1/4"),"save/reload no duplicate recovery")
	await click("BattleAPEndTurn")
	check(int(game.state().actions)>count and game.state().units.filter(func(u):return u.id==actor)[0].ap==1,"end turn carries unused AP exactly once")
	await click("BattleAPEndTurn")
	check(game.state().actor==actor and int(game.data.ap.current)==3,"next opportunity receives two AP once")
	await load_case(f.ap)
	await pick_move()
	await click("BattleAPCommitEndTurn")
	check(int(game.state().actions)>count and game.state().units.filter(func(u):return u.id==actor)[0].ap==1,"combined execution and end carries AP in one action")
	game.closing=true;game.invalidate_preview();await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	quit(0 if checks.all(func(c):return c.passed) else 1)
