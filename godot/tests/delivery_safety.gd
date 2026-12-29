extends "res://tests/independent_review_regression.gd"

var fixtures: Dictionary
var shots: String

func restore(key):
	var reply=await game.update({"op":"campaign_load","data":fixtures[key].duplicate(true)})
	await settle()
	check("load-"+key,reply.ok,str(reply.get("error","")))

func capture(key):
	if shots.is_empty() or DisplayServer.get_name()=="headless":return
	await create_timer(.32).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shots.path_join(key+".png"))

func labels(parent):
	var result=""
	if parent is Label:result=parent.text+" "
	for child in parent.get_children():result+=labels(child)
	return result

func bills():
	for key in ["bill0","bill37","bill205","bill-1","walletMoney","walletExp"]:
		await restore(key)
		await game.act("completeQuest")
		await settle()
		var result=game.campaign().result
		var original=labels(node("ResultSummary"))
		var detail=game.results_view.current.get("work_detail","")
		var snapshot=await saved()
		var expected=result.settlement
		var wallet=key.begins_with("wallet")
		if wallet:
			var delta="所持金の増減 −100 G" if key=="walletExp" else "所持金の増減 −25 G"
			check(key,game.results_view.active and original.contains(delta) and detail.contains(delta) and not (original+detail).contains("手取り") and node("ResultGold")==null,original+" "+detail)
			check("wallet change first",original.begins_with(delta),original)
			if key=="walletExp":check("EXP retained",original.contains("+150 EXP"),original)
		else:
			check(key,game.results_view.active and (original.contains("EXP") if key=="bill-1" else (original.contains("180 G") if key=="bill0" else detail.contains("手取り %d G" % int(expected.net)))),original+" "+detail)
		if key=="bill205":check("full-deduction",original.contains("手取り 0 G"),original)
		await capture(key)
		await game.update({"op":"campaign_load","data":snapshot})
		await settle()
		check("restored-"+key,labels(node("ResultSummary"))==original and game.results_view.current.get("work_detail","")==detail and game.campaign().gold==snapshot.state.gold and game.campaign().history.has(snapshot.state.history.filter(func(x):return x.contains(result.settlementText))[0]),labels(node("ResultSummary")))
		game.results_view.advance()
		await settle()
		while game.loading_screen.active:await process_frame
		game.results_view.reopen()
		await settle()
		check("review-"+key,labels(node("ResultSummary"))==original and game.results_view.current.get("work_detail","")==detail and game.campaign().gold==snapshot.state.gold,str([game.results_view.active,game.campaign().gold,snapshot.state.gold,labels(node("ResultSummary")),game.results_view.current.get("work_detail","")==detail]))
		game.results_view.advance()
		await settle()
		if wallet:
			game.show_action_log()
			await settle()
			var log_text=node("ActionLogHistory").text
			check("log-"+key,log_text.contains(result.settlementText) and not log_text.contains("手取り"),result.settlementText)
			await capture(key+"-log")
			game.dialog.close()
			await settle()
	await restore("legacy")
	check("unknown",node("ResultWorkDetail").text.contains("不明") and node("ResultGold")==null,node("ResultWorkDetail").text)
	game.results_view.advance()
	await settle()

func burial():
	await restore("bury")
	game.navigate("party")
	await settle()
	var guild=game.pages.guild_view
	guild.select_current(OWNER)
	guild.guild_action("remove",OWNER)
	await settle()
	var prompt=game.find_children("*","ConfirmationDialog",true,false).back()
	check("loss",prompt.dialog_text.contains("ポーション ×3"),prompt.dialog_text)
	await capture("burial")
	prompt.get_cancel_button().pressed.emit()
	await settle()
	check("recover",game.page=="character" and game.pages.party_uid==OWNER and game.campaign().characters[OWNER].inventory.potion==3,game.page+" "+game.pages.party_uid)
	await capture("recover")

func settings():
	var before=await saved()
	var path=game.preferences._path()
	var blocked=path+".blocked"
	# Only inject a failed path inside this runner's isolated temporary directory.
	var old=OS.get_environment("NATIVE5525_USER_DATA_DIR")
	DirAccess.make_dir_recursive_absolute(blocked.path_join("ui-layout-v1.cfg"))
	OS.set_environment("NATIVE5525_USER_DATA_DIR",blocked)
	var toggle=node("BattleConfirmationSwitch")
	game.open_menu()
	await settle()
	toggle.button_pressed=not toggle.button_pressed
	var retry=node("RetryBattleSetting")
	await settle()
	await capture("settings")
	var rect=retry.get_global_rect()
	check("failed-setting",retry.is_visible_in_tree() and not game.slot_failed and node("CommonMenuScroll").get_global_rect().encloses(rect),retry.text+str(rect))
	OS.set_environment("NATIVE5525_USER_DATA_DIR",old)
	retry.pressed.emit()
	game.menu.hide()
	var stored=preload("res://ui_preferences.gd").new()
	check("retry",not retry.visible and stored.confirm_battle_action==toggle.button_pressed and before==await saved(),"progress unchanged")

func run():
	var dest=OS.get_environment("INVENTORY_QA_ROOT")
	if dest.is_empty() or not OS.get_user_data_dir().begins_with(dest+"/") or not OS.get_environment("NATIVE5525_USER_DATA_DIR").begins_with(dest+"/"):quit(2);return
	shots=OS.get_environment("F2_SHOTS")
	var out=[]
	if OS.execute(OS.get_environment("NATIVE5525_NODE"),[ProjectSettings.globalize_path("res://").get_base_dir().path_join("../native/test_delivery_safety.cjs"),"--fixtures"],out)!=0:quit(2);return
	fixtures=JSON.parse_string("".join(out))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty() or game.loading_screen.active:await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	await settle()
	await bills()
	await settings()
	await restore("relay")
	game.navigate("board")
	await settle()
	var help=node("HelpQuestRewards")
	check("untimed",help.tooltip_text.is_empty() and help.accessibility_description.contains("RP") and not help.accessibility_description.contains("納期"),help.accessibility_description)
	help.mouse_entered.emit();await settle()
	check("one help",root.find_children("HelpBadgePopover","PanelContainer",true,false).size()==1,"one custom help and no stock tooltip")
	help.mouse_exited.emit();await settle()
	check("cutoff",labels(node("QuestDetail")).contains("受注中の依頼がない"),"two steps")
	await capture("relay")
	await game.act("inspectWaymarks",["walk"])
	await settle()
	game.results_view.advance()
	await settle()
	game.navigate("board")
	await settle()
	check("inspected",node("InspectionNotice").text.contains("点検達成"),node("InspectionNotice").text)
	await restore("aid")
	check("poison",not game.campaign().relayTravel.aidAvailable,"full HP/MP")
	await restore("shop")
	await enter_shop()
	shop().owner_pressed("character_rio")
	shop().open_comparison("potion")
	await settle()
	check("capacity",node("ProductBuy_potion_1").disabled,node("ShopRecipientStock").text)
	shop().owner_pressed("character_yuno")
	await settle()
	check("stock",not node("ProductBuy_potion_1").disabled and node("ShopRecipientStock").text.contains("98/99") and node("ProductBuy_potion_1").text.contains("購入へ"),node("ShopRecipientStock").text)
	await capture("shop")
	node("ProductBuy_potion_1").pressed.emit()
	await settle()
	check("purchase-confirm",node("PurchaseWeight").text.contains("Wt") and node("PurchaseDecline").is_visible_in_tree(),node("PurchaseWeight").text)
	node("PurchaseDecline").pressed.emit()
	await settle()
	check("decline",game.campaign().gold==180 and game.campaign().warehouse.potion==98,"unchanged")
	await burial()
	await restore("gate")
	check("resume",game.resume_summary().contains("水門の鐘") and game.resume_summary().contains("時間") and game.resume_summary().contains("隊"),game.resume_summary())
	game.open_menu()
	await settle()
	check("resume-menu",node("ResumeSummary").text.contains("水門の鐘"),node("ResumeSummary").text)
	node("WithdrawSluice").pressed.emit()
	await settle()
	var prompt=game.find_children("*","ConfirmationDialog",true,false).back()
	await settle()
	check("withdraw",prompt.dialog_text.contains("再受注不可") and prompt.get_cancel_button().has_focus(),prompt.dialog_text)
	await capture("retreat")
	prompt.get_cancel_button().pressed.emit()
	await settle()
	check("cancel",game.campaign().activeQuest.id=="sluice-bell","still active")
	var board=game.board
	board.kind="action_move"
	var gate=game.state().duplicate(true)
	board.aim_cell=20
	check("non-exit",board.exit_hint(gate)=="" and board.exit_hint({})=="","no extra hint")
	board.aim_cell=int(gate.sluice.exit)
	check("closed",board.exit_hint(gate).contains("閉門"),board.exit_hint(gate))
	gate.sluice.open=true
	check("open",board.exit_hint(gate).contains("開門") and board.exit_hint(gate).contains("敵全滅"),board.exit_hint(gate))
	game.closing=true
	game.dialog.close(false)
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	for i in range(8):await process_frame
	print("DELIVERY SAFETY ",checks.size())
	quit(0 if checks.all(func(c):return c.passed) else 1)
