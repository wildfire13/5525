extends "res://tests/ui_feedback_20261016.gd"

const PORTER := "character_yuno"
const RECIPIENT := "character_mirei"
const QUEST := "astaris-east-0-0"

func cargo_entry(uid: String, id: String) -> Dictionary:
	for entry in game.campaign().inventoryByCharacter[uid].entries:
		if entry.id==id:return entry
	return {}

func choose_dialog_button(caption: String):
	for button in game.dialog.window.find_children("*","Button",true,false):
		if button.text==caption:
			button.pressed.emit()
			await settle()
			return
	check(false,"quantity dialog offers "+caption)

func run():
	create_timer(100).timeout.connect(func():print("FAIL watchdog");quit(2))
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	var seed: Dictionary=await saved()
	seed.state.characters[PORTER].accessory2="empty-accessory2"
	seed.state.characters[PORTER].inventory={"potion":4}
	var loaded=await game.update({"op":"campaign_load","data":seed})
	check(loaded.get("ok",false),"isolated town fixture loads")
	game.navigate("board")
	await settle()
	if game.pages.quest_board.selected_id!=QUEST:await click("QuestChoice_"+QUEST)
	await click("QuestAccept")
	await click("QuestCargoOwner_"+PORTER)
	await click("QuestCargoConfirm")
	check(game.campaign().activeQuest.id==QUEST and game.campaign().activeQuest.cargoOwnerId==PORTER,"normal quest UI issued the cargo to selected porter")
	await click("Header_board")
	await click("HubMap")
	await settle()
	var baseline: Dictionary=await saved()
	var initial: String=node("DepartureTravelForecast").text
	var quest_caption: String=node("DepartureActiveQuest").text
	check(initial.contains("10時間") and initial.contains("移動2倍"),"pre-departure forecast shows the loaded slowdown")
	var bounds := Rect2(Vector2.ZERO,Vector2(root.size))
	for id in ["MapManageCargo","DepartButton","DepartureActiveQuest","DepartureTravelForecast"]:
		var control: Control=node(id)
		check(control.is_visible_in_tree() and bounds.encloses(control.get_global_rect()),id+" is inside FHD")
	var controls: Control=node("MapControls")
	var footer: Control=game.footer_panel
	check(bounds.encloses(controls.get_global_rect()) and not controls.get_global_rect().intersects(footer.get_global_rect()),"map actions and global footer do not overlap")
	check(not node("MapManageCargo").get_global_rect().intersects(node("DepartButton").get_global_rect()),"manage and depart are independently clickable")
	await click("Town_west")
	var route_caption: String=node("DepartureRouteTitle").text
	await click("MapManageCargo")
	check(game.page=="character" and game.pages.party_view.workspace.tab=="inventory" and game.pages.party_uid==PORTER,"map shortcut opens the overburdened member's inventory")
	check(node("FooterPartyButton").text=="地図に戻る","inventory has an explicit map return")
	check(await saved()==baseline,"opening inventory from the map makes no campaign change")

	var workspace=game.pages.party_view.workspace
	var entry: Dictionary=cargo_entry(PORTER,"potion")
	game.mock_shell.drop(workspace.payload(entry,"transfer",null),RECIPIENT)
	await settle()
	var preview: Label=node("InventoryTransferLoad")
	var warning: Label=node("InventoryTransferWarning")
	check(preview!=null and preview.is_visible_in_tree() and preview.text.contains("14/16 → 18/16") and preview.text.contains("15/14 → 11/14"),"quantity preview shows both parties' effective Wt for four items")
	check(warning!=null and warning.is_visible_in_tree() and warning.text.contains("上限を超えます"),"receiver crossing the limit is warned before transfer")
	var modal_scroll: ScrollContainer=node("ModalDetailScroll")
	check(modal_scroll.get_global_rect().encloses(preview.get_global_rect()) and modal_scroll.get_global_rect().encloses(warning.get_global_rect()),"preview and warning fit in the FHD quantity dialog")
	check(await saved()==baseline,"opening and quoting quantity leaves the save unchanged")
	await choose_dialog_button("キャンセル")
	check(await saved()==baseline,"cancelling an item transfer keeps inventory and world time unchanged")
	await click("FooterPartyButton")
	check(game.page=="map" and game.destination=="west" and node("DepartureRouteTitle").text==route_caption and node("DepartureActiveQuest").text==quest_caption and node("DepartureTravelForecast").text==initial,"return without transfer preserves selected destination, active quest and forecast")

	await click("Town_east")
	await click("MapManageCargo")
	entry=cargo_entry(PORTER,"potion")
	var receiver_before := int(cargo_entry(RECIPIENT,"potion").get("count",0))
	game.mock_shell.drop(workspace.payload(entry,"transfer",null),RECIPIENT)
	await settle()
	var amount: SpinBox=game.dialog.window.find_children("*","SpinBox",true,false)[0]
	amount.value=2
	amount.value=3
	amount.value=1
	await settle()
	check(node("InventoryTransferLoad").text.contains("14/16 → 15/16") and node("InventoryTransferLoad").text.contains("15/14 → 14/14"),"rapid quantity changes show the final selected amount for both parties")
	check(node("InventoryTransferWarning").text.is_empty(),"safe amount does not warn about a new receiver overload")
	check(await saved()==baseline,"changing the quoted amount does not move items")
	await choose_dialog_button("OK")
	check(int(cargo_entry(PORTER,"potion").count)==3 and int(cargo_entry(RECIPIENT,"potion").count)==receiver_before+1,"existing transfer moves exactly one potion")
	check(game.campaign().worldTime==baseline.state.worldTime and game.campaign().activeQuest.cargoOwnerId==PORTER and game.campaign().selected==baseline.state.selected,"transfer leaves the clock, quest cargo owner, and roster unchanged")
	await click("FooterPartyButton")
	check(game.page=="map" and game.destination=="east" and node("DepartureActiveQuest").text==quest_caption and node("DepartureTravelForecast").text.contains("6時間") and not node("DepartureTravelForecast").text.contains("移動2倍"),"map return recalculates forecast 10h to 6h without losing the quest")
	var transferred: Dictionary=await saved()
	await game.update({"op":"campaign_load","data":transferred})
	game.navigate("map")
	await settle()
	check(int(cargo_entry(PORTER,"potion").count)==3 and int(cargo_entry(RECIPIENT,"potion").count)==receiver_before+1 and node("DepartureTravelForecast").text.contains("6時間"),"save reload retains the transfer once and recomputes its forecast")
	await click("Town_east")
	await click("DepartButton")
	check(game.campaign().phase=="road" and game.campaign().journey.destination=="east" and game.campaign().activeQuest.id==QUEST,"existing depart action sends the same quest to the chosen destination")
	check(game.find_child("MapManageCargo",true,false)==null,"no town inventory shortcut during the road phase")

	# Single-item drag Wt preview (same-party, read-only quote, no confirmation dialog)
	await game.update({"op":"campaign_load","data":transferred})
	game.navigate("character")
	await settle()
	game.pages.party_view.workspace.tab="inventory"
	game.pages.party_uid=PORTER
	game.pages.party_view.workspace.refresh()
	await settle()
	var single_ws=game.pages.party_view.workspace
	# Move 2 of PORTER's 3 potions to character_rio via normal action so PORTER has exactly count==1
	await single_ws.perform(PORTER,"potion","transfer","character_rio",2,null)
	await settle()
	var single_entry: Dictionary=cargo_entry(PORTER,"potion")
	var single_payload: Dictionary=single_ws.payload(single_entry,"transfer",null)
	var single_before: Dictionary=await saved()
	check(int(single_payload.get("count",0))==1,"PORTER now holds a single-item stack (count==1)")
	check(game.mock_shell.can_drop(single_payload,RECIPIENT),"single-item drag allows safe recipient")
	for _i in range(20):
		await process_frame
		if node("InventoryDragLoadPreview")!=null and not node("InventoryDragLoadPreview").text.contains("確認中"):break
	await settle()
	var drag_box: Control=node("InventoryDragLoadBox")
	var drag_load: Label=node("InventoryDragLoadPreview")
	var drag_warn: Label=node("InventoryDragLoadWarning")
	check(drag_box.visible and drag_load.text.contains("→") and drag_load.text.contains("15/16 → 16/16") and drag_load.text.contains("12/14 → 11/14"),"single-item drag previews both parties' effective Wt: " + drag_load.text.replace("\n"," | "))
	check(drag_warn.text.is_empty(),"safe single-item recipient shows no overload warning")
	check(await saved()==single_before,"single-item drag preview does not mutate save")
	single_ws.clear_single_drag_preview()
	await settle()
	check(not drag_box.visible and drag_load.text.is_empty() and drag_warn.text.is_empty(),"leaving/cancelling single-item drag clears preview text immediately")
	# Boundary overload test: give RECIPIENT 1 more potion (Wt 16/16), then drag 1 potion from PORTER -> 17/16
	await single_ws.perform("character_rio","potion","transfer",RECIPIENT,1,null)
	await settle()
	single_entry=cargo_entry(PORTER,"potion")
	single_payload=single_ws.payload(single_entry,"transfer",null)
	var boundary_before: Dictionary=await saved()
	check(game.mock_shell.can_drop(single_payload,RECIPIENT),"single-item drag allows overloaded recipient without blocking")
	for _i in range(20):
		await process_frame
		if node("InventoryDragLoadPreview")!=null and not node("InventoryDragLoadPreview").text.contains("確認中"):break
	await settle()
	drag_box=node("InventoryDragLoadBox")
	drag_load=node("InventoryDragLoadPreview")
	drag_warn=node("InventoryDragLoadWarning")
	var over_preview: String=drag_load.text
	check(drag_box.visible and over_preview.contains("16/16 → 17/16") and drag_warn.text.contains("上限を超えます"),"boundary overloaded recipient shows warning during single-item drag: " + over_preview.replace("\n"," | "))
	check(await saved()==boundary_before,"boundary single-item preview does not mutate save")
	game.mock_shell.drop(single_payload,RECIPIENT)
	await settle()
	drag_box=node("InventoryDragLoadBox")
	drag_load=node("InventoryDragLoadPreview")
	check(game.dialog.window==null or not game.dialog.window.visible,"single-item drop commits directly with no extra dialog")
	check(int(cargo_entry(PORTER,"potion").get("count",0))==0 and int(cargo_entry(RECIPIENT,"potion").get("count",0))==3,"single-item drop moves exactly one potion")
	check(not drag_box.visible and drag_load.text.is_empty(),"single-item drop clears drag preview after commit")
	var after_single: Dictionary=await saved()
	await game.update({"op":"campaign_load","data":after_single})
	await settle()
	check(int(cargo_entry(PORTER,"potion").get("count",0))==0 and int(cargo_entry(RECIPIENT,"potion").get("count",0))==3,"reload retains single-item transfer once")

	game.closing=true
	await game.audio.finish_audio()
	await game.engine.finish_diagnostics()
	game.engine.close_engine()
	game.queue_free()
	await frames()
	quit(0 if checks.all(func(c):return c.passed) else 1)
