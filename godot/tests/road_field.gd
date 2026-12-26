extends "res://tests/ui_feedback_20261016.gd"
func run():
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true;await settle()
	await game.update({"op":"campaign_start","returningPlayer":false})
	await game.act("createPlayer",[{"job":"job_porter","race":"human","skipTutorial":true,"difficulty":"hard"}])
	var id=game.campaign().playerProfile.memberId
	await game.act("select",[[id,"character_mirei","character_shion","character_merina","character_rio"]])
	await game.act("depart",["east"]);await game.act("travel",["safe"]);await settle()
	check(game.campaign().phase=="deployment" and node("RoadFormation")!=null,"road deployment")
	if node("RoadFormation")!=null:
		for key in ["RoadFormation","DeploymentBegin","DeploymentInstructions"]:
			var control=node(key)
			check(Rect2(Vector2.ZERO,Vector2(root.size)).encloses(control.get_global_rect()),key+" fits the FHD road footer")
		await click("RoadFormation")
		check(game.state().formationKind=="flank","flank")
		await game.act("begin");await settle()
		var first=game.state().actor
		await game.choose_command("action_move");await game.on_cell(33,true);await settle()
		check(node("UndoMove")!=null,"clean move may be undone")
		if node("UndoMove")!=null:
			await click("UndoMove")
			check(game.state().actor==first and game.state().actions==0 and node("UndoMove")==null,"back to original actor")
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	quit(0 if checks.all(func(c_):return c_.passed) else 1)
