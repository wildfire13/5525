extends Node
## Run as a scene, not --script: exercise the real startup slot and autosaves.
## Requires an isolated pre-Gate-1 porter save. Never opens the normal profile.
var game
var folder: String
var failed := false

func _ready():
	folder = OS.get_environment("NATIVE5525_GATE3_ROOT")
	if folder.is_empty() or not folder.is_absolute_path() or OS.get_environment("NATIVE5525_USER_DATA_DIR") != folder.path_join("gate3-profile") or not OS.get_user_data_dir().begins_with(folder+"/"):
		push_error("Gate 3 requires an isolated QA directory")
		get_tree().quit(2)
		return
	get_tree().create_timer(460).timeout.connect(func(): get_tree().quit(2))
	call_deferred("run")

func check(ok: bool, label: String):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok:
		failed = true
		get_tree().quit(1)

func settle():
	for i in range(3):await get_tree().process_frame
	while not game.memory.layout_ready or game.dispatch_desk.busy or game.locked or game.presenting or game.saving_slot or game.engine.busy or game.loading_screen.active:
		await get_tree().process_frame

func capture(label: String):
	await RenderingServer.frame_post_draw
	check(get_viewport().get_texture().get_image().save_png(folder.path_join(label+".png")) == OK, label)

func press(id):
	await settle()
	var b=game.find_child(id,true,false)
	if not (b is Button and b.is_visible_in_tree() and not b.disabled):
		print("Blocked ",id," ",game.page," ",game.notice)
		check(false,id)
		await get_tree().process_frame
		return
	b.pressed.emit()
	await settle()
	check(not game.slot_failed and game.notice=="",id+" "+game.notice)

func desk():return game.campaign().desk
# Optional level-2 porter fixture. Take the west job only after the loss,
# so a two-hour error crosses the deadline instead of merely changing lateness.
func run():
	var light=OS.get_environment("NATIVE5525_GATE3_LIGHT")=="1"
	var pickup_at=8 if light else 10
	var delivered_at=18 if light else 24
	game=preload("res://main.tscn").instantiate()
	add_child(game)
	while game.data.is_empty() and not game.slot_failed:await get_tree().process_frame
	await settle()
	check(game.slot_enabled and not game.slot_failed and game.campaign().has("desk"),"dedicated profile")
	if failed:return
	if desk().parties.size()==1:
		await capture("town")
		check(game.find_child("Header_dispatch",true,false)!=null,"town entry")
		await press("HubFacility_board")
		await press("Header_dispatch")
		await press("Splitcharacter_teo")
		await press("Tabgoods")
		await press("Give_character_yuno_character_teo_bandage")
		await press("GiveConfirm")
		check(game.campaign().characters.character_teo.inventory.bandage==1,"handoff before dispatch")
		await press("Tabboard")
		if not light:
			await accept_west()
		await press("Focusparty-2")
		await press("Offerastaris-east-0-0")
		await press("Accept")
		await press("Taborders")
		await press("Moveeast")
		await press("Focusparty-1")
		await press("Rest")
		await press("Advance")
		check(desk().now==2 and desk().parties[1].remaining==8,"travel during rest")
		await press("Event1")
		await press("Advance")
		await press("Event2")
		await press("Fight")
		await capture("deployment")
		await press("DeploymentBegin")
		await capture("battle")
		for i in 60:
			if game.state().get("result")!=null:break
			var b=game.hud.buttons.get("action_defend")
			if not is_instance_valid(b) or b.disabled:
				check(false,"defend available")
				return
			b.pressed.emit()
			await settle()
		check(game.state().get("resultKind")=="defeat","natural defeat via guard")
		if failed:return
		await capture("defeat")
		var finish=game.find_child("BattleConfirm",true,false).get_child(0)
		finish.pressed.emit()
		await settle()
		check(desk().rescue.open and desk().now==6 and game.campaign().gold==178,"dispatch defeat charged once")
		if light:
			await press("Tabboard")
			await accept_west()
		await capture("loss")
	else:
		var r=desk().rescue
		check(r.lost=="party-2" and desk().focus=="party-1","preserved party and focus")
		check(game.campaign().activeQuest.id=="astaris-west-0-1" and desk().parties[1].quest==null and desk().parties[1].settlement.gold==0,"only failed contract closed")
		check(game.campaign().characters.character_teo.inventory.bandage==1 and not game.campaign().characters.character_yuno.inventory.has("bandage"),"same item across restart")
		await press("RescueMap")
		match r.people[0].status:
			"waiting":
				check(r.people[0].until==18 and desk().now==6,"deadline persisted")
				var plan=r.example
				var forecast=game.find_child("DeliveryForecast",true,false)
				var delay=game.find_child("DeliveryDelay",true,false)
				check(plan.id=="character_teo" and plan.carrier=="character_yuno" and plan.back==4,"specific carrier and loaded return")
				check(str(delivered_at)+"時間目" in forecast.text and str(2 if light else 14)+"時間遅れ" in delay.text,"visible arrival and lateness")
				if light:check(plan.total==41 and r.carriers[0].total==16 and r.slack==4 and r.detour==6,"return alone exceeds capacity")
				await capture("map")
				await press("Rescue")
				await press("Advance")
				await capture("meeting")
				await press("Pickupcharacter_teo_character_yuno")
				check(desk().rescue.people[0].remaining==18-pickup_at and desk().now==pickup_at,"pickup freezes grace")
				var selected=game.find_child("DeliveryForecast",true,false)
				check(desk().rescue.example==null and str(delivered_at)+"時間目" in selected.text,"actual manifest replaces example")
				await capture("pickup")
			"carried":
				var midway=OS.get_environment("WP_E_MIDPOINT")=="1"
				if r.trip.stage=="pick":
					check(r.people[0].remaining==18-pickup_at and desk().now==pickup_at,"pickup saved")
					await press("Return")
					if midway:
						await press("Advance")
						await capture("halfway")
						await game.close_game()
						return
				else:
					check(midway and r.trip.stage=="back" and r.interruption.hours==2 and r.interruption.count==1,"midpoint restart")
					check(r.comparison.direct.at==12 and r.comparison.via.at==18,"unchanged baseline and loaded arrival")
					var before=(await game.engine.request({"op":"campaign_save"})).data
					game.save_notice.display("再開　"+game.resume_summary())
					await press("Interrupt")
					var cost=game.find_child("InterruptionDetails",true,false)
					check(cost!=null and "＋2時間" in cost.text and "1人" in cost.text and "10時間" in cost.text and cost.is_visible_in_tree(),"visible interruption quote")
					check(not game.save_notice.visible or not game.save_notice.get_global_rect().intersects(cost.get_global_rect()),"resume banner clears before interruption")
					await capture("confirm-interrupt")
					await press("InterruptCancel")
					check((await game.engine.request({"op":"campaign_save"})).data==before,"interrupt cancellation is read only")
				while desk().rescue.trip!=null:await press("Advance")
				check(game.campaign().characters.character_teo.hp==0,"still down at inn")
				await capture("inn")
				await press("Lodge")
				check(game.campaign().gold==148 and game.campaign().characters.character_teo.hp>0,"one inn bill")
				check(game.find_child("Reform",true,false)==null and game.find_child("ReformRequires",true,false)!=null,"lodge separate from reform")
				await capture("recovered")
			"ready":
				check(game.campaign().gold==148 and desk().now==pickup_at+4 and game.campaign().characters.character_teo.hp>0,"recovered after restart")
				await press("Taborders")
				await press("Movewest")
				await press("Advance")
				await press("Event3")
				await press("Resolve")
				await press("Advance")
				await press("Event5")
				await press("Resolve")
				check(game.find_child("Event4",true,false)==null,"delivery notice retired")
				check(game.campaign().completed==1,"other contract settled")
				var payment=desk().parties[0].settlement
				check(payment.arrivedAt==delivered_at and payment.outcome=="late","arrival and settlement match forecast")
				await press("Moveastaris")
				await press("Advance")
				await press("Event6")
				await press("Resolve")
				await press("Advance")
				await press("Event7")
				await press("RescueMap")
				await press("Reform")
				check(desk().parties.size()==1 and game.campaign().selected.size()==2,"reformed at home")
				check(game.campaign().characters.character_teo.inventory.bandage==1 and game.campaign().completed==1,"one item and one delivery")
				await capture("reformed")
			_:check(false,"unexpected rescue state")
	print("FINAL ",desk().now," ",game.campaign().gold," ",game.campaign().completed)
	await game.close_game()


func accept_west():
	await press("Offerastaris-west-0-1")
	await press("Accept")
