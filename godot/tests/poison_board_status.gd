extends SceneTree

func _initialize():
	call_deferred("run")

func member(game,id):
	for unit in game.state().get("units",[]):
		if unit.id==id:return unit
	return {}

func act(game,kind,target=null) -> bool:
	var result: Dictionary=await game.update({"op":"act","kind":kind,"target":target})
	return result.get("ok",false)

func matches(game, scout:String, guard_:String) -> bool:
	return game.board.poison_badge_text(member(game,"scout"))==scout and game.board.poison_badge_text(member(game,"guard"))==guard_ and game.board.poison_badge_text(member(game,"archer")).is_empty()

func run():
	if OS.get_environment("NATIVE5525_USER_DATA_DIR").is_empty():quit(2);return
	OS.set_environment("NATIVE5525_POISON_FIELD","1")
	OS.set_environment("NATIVE5525_AUDIO_OFF","1")
	root.size=Vector2i(1920,1080)
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	var deadline=Time.get_ticks_msec()+15000
	while (game.data.is_empty() or game.locked) and Time.get_ticks_msec()<deadline:await process_frame
	if not game.state().get("hardThreat",{}).get("poisonFog",false) or game.slot_enabled or not matches(game,"",""):fail(game,"initial clean board");return
	var first_threat: Dictionary=game.state().hardThreat
	var first_forecast: Dictionary=game.data.get("hardThreat",{}).get("default",{})
	var caption: String=game.board.poison_forecast_caption(first_threat,first_forecast)
	if not ("◆1" in caption and "黄色いマス" in caption and "毒になる" in caption):fail(game,"plain forecast before making a decision");return
	if not game.board.poison_forecast_caption({"active":true,"poisonFog":false},first_forecast).is_empty() or not game.board.poison_forecast_caption(first_threat,{"cells":[]}).is_empty():fail(game,"no poison legend for normal threat or empty forecast");return
	if not await act(game,"action_attack","enemy-mage") or not await act(game,"action_defend"):fail(game,"stay in fog");return
	if not game.board.poison_forecast_caption(game.state().hardThreat,game.data.get("hardThreat",{}).get("default",{})).is_empty():fail(game,"no poison legend once the attack resolves");return
	if game.state().actor!="archer" or not matches(game,"毒3","毒3"):fail(game,"both badges visible from a healthy ally turn");return
	if not await act(game,"action_attack","enemy-mage") or not await act(game,"action_defend"):fail(game,"poison turn");return
	if not matches(game,"毒2","毒3"):fail(game,"independent countdown");return
	if not game.board.poison_badge_text({"hp":0,"fogPoison":1}).is_empty() or not game.board.poison_badge_text({"hp":1,"fogPoison":0}).is_empty():fail(game,"no badge for KO or expired poison");return
	var reset: Dictionary=await game.update({"op":"reset","scenario":"poison-field"})
	if not reset.get("ok",false) or not matches(game,"",""):fail(game,"reset removes indicators");return
	if not await act(game,"action_move",15) or not await act(game,"action_move",33) or not matches(game,"",""):fail(game,"avoiding fog shows no badges");return
	print("PASS_POISON_BOARD_STATUS")
	await game.close_game()

func fail(game,stage):
	push_error("Poison board: "+stage)
	if is_instance_valid(game.engine):game.engine.close_engine()
	quit(1)
