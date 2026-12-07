extends "res://tests/battle_review_regression.gd"
var ui_cues: Array[String] = []
var phase_cues: Array[String] = []

func data_from(script: String) -> Dictionary:
	var output: Array=[]
	var code=OS.execute(OS.get_environment("NATIVE5525_NODE"),PackedStringArray([ProjectSettings.globalize_path("res://tests/"+script)]),output)
	var parsed=JSON.parse_string("".join(output))
	return parsed if code==0 and parsed is Dictionary else {}

func run():
	create_timer(120).timeout.connect(func():print("FAIL watchdog");quit(2))
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	game.audio.set_mute("se",false)
	game.audio.ui_sound_started.connect(func(id):ui_cues.append(id))
	game.audio.phase_sound_started.connect(func(id):phase_cues.append(id))
	check("sfx",game.audio.trial_effects.size()==6,"loaded the six intended private sounds")
	fixtures=data_from("battle_review_fixtures.cjs")
	var inventory = data_from("inventory_battle_fixtures.cjs")
	if fixtures.is_empty() or inventory.is_empty():quit(2);return
	await restore("other")
	var ally=game.hud.unit("character_mirei")
	phase_cues.clear()
	game.choose_command("action_skill")
	await game.on_cell(int(ally.pos));await settle()
	check("sfx",not phase_cues.has("heal_magic"),"preview does not play a heal cue")
	await game.commit();await settle()
	check("sfx",phase_cues.count("heal_magic")==1 and not phase_cues.has("heal_item"),"real spell recovery uses the magic sound once")

	await game.update({"op":"campaign_load","data":inventory.guard});await settle()
	phase_cues.clear()
	game.choose_command("items");await settle()
	game.choose_command("action_item");await settle()
	await game.on_cell(int(game.hud.unit("character_mirei").pos));await settle()
	await game.commit();await settle()
	check("sfx",phase_cues.count("heal_item")==1 and not phase_cues.has("heal_magic"),"actual healing potion uses the item sound once")

	await game.new_game();await settle()
	var town=await snapshot()
	var id="character_mirei"
	town.state.gold=300
	town.state.characters[id].hp=1
	await game.update({"op":"campaign_load","data":town});await settle()
	ui_cues.clear()
	await game.act("inn",[]);await settle()
	check("sfx",ui_cues==["confirm"],"normal rest never uses the revival sound")
	town.state.characters[id].hp=0
	town.state.characters[id].rescueUntil=int(town.state.worldTime)+12
	await game.update({"op":"campaign_load","data":town});await settle()
	ui_cues.clear()
	await game.act("inn",[]);await settle()
	var member=game.campaign().roster.filter(func(u):return u.id==id)[0]
	check("sfx",ui_cues==["inn_rescue"] and member.hp>0,"actual revival uses the inn cue once, not the confirm sound")
	ui_cues.clear()
	await game.act("inn",[]);await settle()
	check("sfx",ui_cues==["cancel"],"rejected stay does not replay revival")

	check("sfx",game.audio.campaign_trial_cue({"op":"campaign","action":"completeQuest"},{},{"ok":true,"campaign":{"result":{"outcome":"failed"}}})=="failure","confirmed failed delivery routes to the trial failure sound")
	check("sfx",game.audio.campaign_trial_cue({"op":"campaign","action":"completeQuest"},{},{"ok":true,"campaign":{"result":{"outcome":"late"}}}).is_empty(),"late but delivered does not use the failure sound")
	ui_cues.clear()
	var defeated={"campaign":{"phase":"battle"},"state":{"result":"defeat fixture","failure":"porter"}}
	game.audio.sync(defeated);game.audio.sync(defeated)
	check("sfx",ui_cues==["failure"] and game.audio.ui_player.stream==game.audio.trial_effects.failure,"defeat uses the shock sound once despite repeated render")
	game.closing=true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	for i in range(8):await process_frame
	quit(0 if failures.is_empty() else 1)
