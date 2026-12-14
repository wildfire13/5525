extends Node
## Run as a scene, not --script: exercise the real startup slot and autosaves.
## Requires an isolated pre-Gate-1 porter save. Never opens the normal profile.
var game
var folder: String
var failed := false

func _ready():
	folder = OS.get_environment("GATE1_QA_ROOT")
	if folder.is_empty() or not folder.is_absolute_path() or OS.get_environment("NATIVE5525_USER_DATA_DIR") != folder.path_join("gate1-profile") or not OS.get_user_data_dir().begins_with(folder+"/"):
		push_error("Gate 1 requires an isolated QA directory")
		get_tree().quit(2)
		return
	get_tree().create_timer(220).timeout.connect(func(): get_tree().quit(2))
	call_deferred("run")

func check(ok: bool, label: String):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok:
		failed = true
		get_tree().quit(1)

func settle():
	for i in range(3):await get_tree().process_frame
	while game.locked or game.presenting or game.saving_slot or game.engine.busy or game.loading_screen.active:
		await get_tree().process_frame

func capture(label: String):
	await RenderingServer.frame_post_draw
	check(get_viewport().get_texture().get_image().save_png(folder.path_join(label+".png")) == OK, label)

func run():
	game = preload("res://main.tscn").instantiate()
	add_child(game)
	while game.data.is_empty() and not game.slot_failed:await get_tree().process_frame
	await settle()
	check(game.slot_enabled and not game.slot_failed and game.campaign().get("dispatch",{}).get("parties",[]).size()==1,"single party from startup slot")
	if failed:return
	if game.campaign().completed==1:
		check(game.campaign().location=="east" and game.campaign().dispatch.parties[0].settlement.quest=="astaris-east-0-0","receipt persisted after restart")
		await capture("reopened")
	else:
		check(game.campaign().location=="astaris" and game.campaign().activeQuest==null and game.campaign().selected==["character_yuno"],"pre-delivery party retained")
		if failed:return
		await capture("loaded")
		game.checks_fast=true
		for step in [["accept","astaris-east-0-0","character_yuno"],["depart","east"],["travel","safe"],["begin"],["move",24],["move",26],["move",28],["move",29],["tutorialAction","skip"],["finishBattle"],["rest"],["onward"],["travel","safe"],["completeQuest"]]:
			if game.results_view.active:
				game.results_view.advance()
				await settle()
			var reply
			if step[0]=="move":
				reply=await game.update({"op":"act","kind":"action_move","target":step[1],"presentation":true})
			else:
				reply=await game.act(step[0],step.slice(1))
			await settle()
			check(reply is Dictionary and reply.get("ok", false) and not game.slot_failed,str(step)+" "+str(game.campaign().phase)+" "+str(game.campaign().worldTime))
			if failed:return
			if step[0]=="begin":await capture("battle")
		check(game.campaign().completed==1 and game.campaign().location=="east" and game.campaign().activeQuest==null,"delivered once")
		await capture("delivery")
	var campaign: Dictionary = game.campaign()
	var receipt: Dictionary = campaign.dispatch.parties[0].settlement
	check(campaign.completed==1 and campaign.worldTime==19 and campaign.gold==305 and receipt.gold==117 and receipt.rp==60,"same clock, wallet and one delivery credit")
	if failed:return
	print("FINAL ",campaign.worldTime," ",campaign.gold," ",campaign.dispatch)
	await game.close_game()
