extends "res://tests/gate3_rescue.gd"

func _ready():
	folder=OS.get_environment("CAMPAIGN_456_QA_ROOT")
	if folder.is_empty() or not folder.is_absolute_path() or OS.get_environment("NATIVE5525_USER_DATA_DIR")!=folder.path_join("gate0-profile") or not OS.get_user_data_dir().begins_with(folder+"/") or OS.has_environment("NATIVE5525_GATE3_ROOT") or OS.has_environment("NATIVE5525_GATE2_ROOT"):
		get_tree().quit(2)
		return
	get_tree().create_timer(180).timeout.connect(func():get_tree().quit(2))
	call_deferred("run")

func run():
	game=preload("res://main.tscn").instantiate()
	add_child(game)
	while game.data.is_empty() and not game.slot_failed:await get_tree().process_frame
	await settle()
	check(game.slot_enabled and not game.slot_failed,"normal slot")
	var c=game.campaign()
	if c.has("desk"):
		if c.desk.parties.size()==1:
			await press("Header_dispatch")
			await press("Splitcharacter_teo")
			check(desk().parties.size()==2,"explicit split")
		else:
			check(game.page=="dispatch" and desk().parties[1].selected==["character_teo"],"normal split restored")
		await capture("opened")
	elif c.activeQuest is Dictionary:
		check(c.activeQuest.dispatchIntro and not c.dispatchAccess.open,"intro accepted once after restart")
	else:
		check(game.find_child("Header_dispatch",true,false)==null,"locked")
		game.navigate("board")
		await settle()
		var id=c.dispatchAccess.offer
		check(id!=null and "導入便" in game.find_child("DispatchHint",true,false).text,"introduction explained")
		await press("QuestChoice_"+id)
		await capture("board")
		await press("QuestAccept")
		await press("QuestCargoOwner_character_yuno")
		await press("QuestCargoConfirm")
		check(game.campaign().activeQuest.dispatchIntro,"regular board issued introduction cargo")
	await game.close_game()
