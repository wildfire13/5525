extends SceneTree

var checks: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks.append({"passed": ok, "label": label})
	print(("PASS " if ok else "FAIL ") + label)

func run() -> void:
	root.size = Vector2i(1920, 1080)
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():
		await process_frame
	game.checks_fast = true
	game.audio.fast_mode = true
	await game.new_game()
	for i in range(6):
		await process_frame

	# 1. Legacy state without Gate 4 keys loads & navigates Guild/Inn/Board cleanly (zero crashes)
	game.navigate("hub")
	for i in range(4):
		await process_frame
	var guild_btn: Node = game.find_child("HubFacility_guild", true, false)
	guild_btn.pressed.emit()
	for i in range(4):
		await process_frame
	var guild_choice: Node = game.find_child("FacilityChoice_guild", true, false)
	guild_choice.pressed.emit()
	for i in range(6):
		await process_frame
	var has_ws: bool = game.campaign().has("workshop")
	var has_tr: bool = game.campaign().has("reserveTraining") or has_ws
	check((game.find_child("GuildWorkshopButton", true, false) != null) == has_ws, "workshop button visibility matches Gate 4 bridge key")
	check((game.find_child("GuildTrainingButton", true, false) != null) == has_tr, "training button visibility matches Gate 4 bridge key")

	var screen:=Rect2(Vector2.ZERO,Vector2(root.size))
	var reserve: Button=game.find_child("GuildReserveScroll",true,false).find_children("GuildMember_*","Button",true,false)[0]
	reserve.pressed.emit()
	for i in range(6):await process_frame
	for control in [reserve,game.find_child("GuildAdd",true,false),game.find_child("GuildWorkshopButton",true,false),game.find_child("GuildReturn",true,false)]:
		check(control.is_visible_in_tree() and screen.encloses(control.get_global_rect()),str(control.name)+" fits FHD")
	var guild=game.pages.guild_view
	await guild.open_workshop_dialog()
	var wearer=game.find_child("LogisticsWearer",true,false)
	check(wearer!=null and wearer.text.contains(guild.person(guild.current_id).name) and wearer.text.contains("Wt"),"workshop uses active wearer and reports weight")
	game.dialog.close()
	var fit=guild.wearer_summary({"targetCanReceive":true,"targetEligible":false,"targetEligibilityReason":"必要STR12","targetWeight":{"before":10,"after":14,"limit":10}})
	check(fit.contains("受取可") and fit.contains("装備不可（必要STR12）") and fit.contains("10 → 14 / 10 超過"),"receipt and wearability differ, old armor stays in inventory")
	check(not guild.wearer_summary({"targetCanReceive":null,"targetEligible":null,"targetWeight":null}).contains("不可"),"unknown eligibility is not a rejection")
	var plan={"mode":"contract","offerId":null,"questToken":null,"reason":"掲示前","canAccept":false}
	check(guild.material_plan(plan)=="素材便　掲示前","no invented contract or rewards")
	plan.merge({"outboundHours":5,"returnHours":4,"craftHours":4,"hours":13,"price":90,"craftCost":90,"wages":6,"remainingGold":112,"materialReward":{"itemId":"north-silver","count":1},"reward":58,"rp":60,"creditTown":"north","creditDelta":0,"deadline":4,"elapsed":5,"late":true})
	plan.reason=null;plan.questToken=7
	var route=guild.material_plan(plan)
	check(route.contains("受注中") and route.contains("北の銀 ×1") and route.contains("遅配見込") and route.contains("信用 +0") and route.contains("残金112G"),"late material contract retains silver and actual credit")
	plan.questToken=null;plan.canAccept=true;plan.offerId="missing"
	check(guild.material_plan(plan).contains("受注不可"),"do not offer a missing contract")
	plan.mode="owned";plan.usableSilver=0
	check(guild.material_plan(plan).contains("回収") and not guild.material_plan(plan).contains("希望"),"owned remote silver has no purchase deadline")
	plan.mode="purchase";plan.purchaseCount=1;plan.materialPrice=60;plan.price=150
	check(guild.material_plan(plan).contains("自費購入　北の銀 ×1　60G"),"pay only for purchased units")
	var receipt={"materialReceipt":{"itemId":"north-silver","count":1,"creditTown":"north","creditDelta":1}}
	check(preload("res://journey_advice.gd").silver_reward(receipt)=="北の銀 ×1　ノース信用 +1","settled silver uses actual credit")
	check(game.icons.texture("north-silver")!=null,"north silver has an inventory icon")
	var results=game.results_view
	var state={"phase":"result","finalDeliveryCompleted":true,"finalDeliveryId":"q:1","clearRecordId":"clear:q:1","endgameSummary":{"phase":"cleared","finalDeliveryId":"q:1","clearRecordId":"clear:q:1"}}
	check(results.clear_record_id(state)=="clear:q:1","fixed delivery key accepted")
	state.finalDeliveryId="other"
	check(results.clear_record_id(state).is_empty(),"reject stale final delivery reference")
	state.finalDeliveryId="q:1"
	state.phase="town"
	check(results.clear_record_id(state).is_empty(),"reject outside live result")

	# 2. Inn view loads cleanly & hides cross-squad talk button when absent; attach_heal_effect works
	game.navigate("hub")
	for i in range(4):
		await process_frame
	game.find_child("HubFacility_inn", true, false).pressed.emit()
	for i in range(4):
		await process_frame
	game.find_child("FacilityChoice_inn", true, false).pressed.emit()
	for i in range(6):
		await process_frame
	check(game.find_child("InnCrossTalk", true, false) == null, "inn cross-talk hidden when bridge key absent")
	var dummy_face: Control = Control.new()
	root.add_child(dummy_face)
	game.pages.inn_view.attach_heal_effect(dummy_face, Time.get_ticks_msec(), 0.2)
	check(dummy_face.find_child("RecoveryHealEffect", true, false) != null, "inn_view.attach_heal_effect reuses inn_heal_effect.gd")
	dummy_face.queue_free()

	# 3. Character creator exposes optional founding aspiration selector on fresh 1st-gen creation
	game.character_creator.open(false)
	for i in range(6):
		await process_frame
	var asp_sel: Node = game.find_child("CreatorAspiration", true, false)
	check(asp_sel != null and asp_sel is OptionButton and (asp_sel as OptionButton).item_count == 4, "creator shows optional founding aspiration selector")
	var skip_btn: Control = game.find_child("CreatorStartSkip", true, false) as Control
	var start_btn: Control = game.find_child("CreatorStartTutorial", true, false) as Control
	var creator_panel: Control = game.find_child("CharacterCreatorPanel", true, false) as Control
	var skip_rect: Rect2 = skip_btn.get_global_rect() if skip_btn != null else Rect2()
	var start_rect: Rect2 = start_btn.get_global_rect() if start_btn != null else Rect2()
	var panel_rect: Rect2 = creator_panel.get_global_rect() if creator_panel != null else Rect2()
	print("CREATOR_RECTS panel=%s skip=%s start=%s" % [str(panel_rect), str(skip_rect), str(start_rect)])
	check(skip_btn != null and skip_rect.end.y <= 1040.0, "CreatorStartSkip stays visible inside 1080p (end.y <= 1040)")
	check(start_btn != null and start_rect.end.y <= 1040.0, "CreatorStartTutorial stays visible inside 1080p (end.y <= 1040)")
	check(creator_panel != null and panel_rect.end.y <= 1060.0, "CharacterCreatorPanel fits inside 1080p (end.y <= 1060)")
	game.character_creator.close()
	await check_silver(game)
	await check_receipt(game)

	game.closing = true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	await process_frame
	var all_ok: bool = checks.all(func(c): return bool(c.passed))
	print("GATE4_UI_CHECK_TOTAL=%d ALL_OK=%s" % [checks.size(), str(all_ok)])
	quit(0 if all_ok else 1)

func check_receipt(game) -> void:
	# Seed the completed chapter, then use the real delivery, modal button and bridge.
	await game.update({"op":"campaign_start"})
	var seed=(await game.engine.request({"op":"campaign_save"})).data
	for flag in ["bridgeDefenseCompleted","northRescueCompleted","outpostReconCompleted","signalCompleted","finalBattleWon"]:
		seed.state[flag]=true
	seed.state.completed=4
	await game.update({"op":"campaign_load","data":seed})
	await game.act("accept",["astaris-east-0-0","character_yuno"])
	var arrival=(await game.engine.request({"op":"campaign_save"})).data
	check(arrival.state.activeQuest is Dictionary,"delivery accepted")
	if not arrival.state.activeQuest is Dictionary:return
	arrival.state.location="east"
	arrival.state.activeQuest.elapsedHours=4
	await game.update({"op":"campaign_load","data":arrival})
	await game.act("completeQuest")
	for i in range(6):await process_frame
	var before=game.campaign()
	var button=game.find_child("ResultRecordClear",true,false)
	check(button!=null and not button.disabled and before.clearRecords.is_empty(),"first delivery offers explicit save with zero records")
	if button==null:return
	await game.act("acknowledge")
	check(game.campaign().phase=="result","unrelated actions stay blocked")
	button.pressed.emit()
	button.pressed.emit()
	while game.locked or game.engine.busy:await process_frame
	for i in range(6):await process_frame
	var saved=(await game.engine.request({"op":"campaign_save"})).data.state
	var records=saved.get("clearRecords",[])
	check(records.size()==1 and records[0].recordId=="clear:"+before.finalDeliveryId,"repeated press stores the fixed ID exactly once")
	check(button.disabled and button.text=="クリア記録済み","record status refreshes in place")
	check(saved.gold==before.gold and saved.partyRP==before.partyRP and saved.completed==before.completed,"recording cannot award the delivery again")

func check_silver(game) -> void:
	# Real board/quote, acceptance and settlement. Fixture only for unlock and arrival.
	await game.update({"op":"campaign_start"})
	var seed=(await game.engine.request({"op":"campaign_save"})).data
	seed.state.completed=2
	seed.state.gold=900
	await game.update({"op":"campaign_load","data":seed})
	var args={"targetItemId":"armor-silver-1","targetId":"character_rio","assistantId":"character_erne"}
	var quote=(await game.engine.request({"op":"campaign","action":"logisticsComparison","args":[args]})).logisticsComparison
	var plan=quote.contractDelivery
	var offers=game.campaign().board.filter(func(q):return q.id==plan.offerId)
	check(offers.size()==1 and plan.canAccept,"quote refers to one live board offer")
	if offers.size()!=1:return
	var offer=offers[0]
	check(game.dispatch_desk.cargo_label(offer).contains(offer.name) and game.dispatch_desk.cargo_label(offer).contains(offer.cargo),"dispatch identifies material job and cargo before selection")
	var guild=game.pages.guild_view
	check(guild.material_plan(plan).contains("受注可") and guild.material_plan(quote.selfPurchase).contains("自費購入"),"real contract and cash routes stay distinct")
	check(quote.targetCanReceive and not quote.targetEligible and guild.wearer_summary(quote).contains("10 → 14 / 10"),"Rio may carry but cannot equip this armor")
	await game.act("accept",[offer.id,"character_yuno"])
	var arrival=(await game.engine.request({"op":"campaign_save"})).data
	arrival.state.location=offer.to
	arrival.state.activeQuest.elapsedHours=plan.elapsed
	await game.update({"op":"campaign_load","data":arrival})
	await game.act("completeQuest")
	for i in range(6):await process_frame
	var label=game.find_child("ResultMaterialReceipt",true,false)
	var details=game.find_child("ResultMemberDetails",true,false)
	check(label!=null and label.text.contains("北の銀 ×1") and label.text.contains("信用 +1"),"silver receipt reports actual material and credit")
	check(label!=null and details!=null and label.get_index()<details.get_index() and label.get_global_rect().end.y<game.find_child("ResultActions",true,false).get_global_rect().position.y,"silver receipt precedes roster and fits above result actions")
	var result=game.campaign().result
	check(result.materialReceipt.offerId==offer.id and result.gold==plan.reward and result.rp==plan.rp and result.materialReceipt.creditDelta==plan.creditDelta,"receipt matches live quote")
	game.find_child("ResultContinue",true,false).pressed.emit()
	while game.locked or game.engine.busy:await process_frame
	for i in range(6):await process_frame
