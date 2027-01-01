extends "res://tests/ui_feedback_20261016.gd"

const PORTER := "character_yuno"
const RECIPIENT := "character_mirei"
const QUEST := "astaris-east-0-0"

# Startup and inventory previews can still own the single bridge when the
# widgets are ready. Serialize the test read without retrying failed replies.
func saved():
	while game.engine.busy:await process_frame
	return await super.saved()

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
	game.navigate("board")
	await settle()
	if game.pages.quest_board.selected_id!=QUEST:await click("QuestChoice_"+QUEST)
	await click("QuestManageCargo")
	check(game.pages.party_view.workspace.tab=="equipment","equipment-only overload opens equipped items")
	var current=node("CargoCurrentLoad")
	var projected=node("CargoProjectedLoad")
	check(current!=null and current.text=="現在 18 ／ 上限 14 Wt","equipment-only current weight breakdown")
	check(projected!=null and projected.text.ends_with("合計見込み　21 Wt"),"pending quest weight projection")
	var lines=node("CharacterEquipmentDetail").find_children("*","Label",true,false).map(func(line):return line.text)
	check("装備　18 Wt" in lines and "所持品　0 Wt" in lines and "依頼荷物　0 Wt" in lines,"equipment-only weight breakdown by source")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(evidence.path_join("equipment-only-load.png"))
	await click("CharacterSlot_upperBody")
	await click("DetailBoardItemGive")
	await click("BoardRecipient_"+RECIPIENT)
	var load_text=node("InventoryTransferLoad")
	var summary=load_text.text if load_text!=null else ""
	var weights=summary.get_slice("\n",1).contains("→") and summary.get_slice("\n",2).contains("→")
	var eta=summary.get_slice("最短到着　",1).get_slice("\n",0)
	check(weights and eta.contains("→") and summary.contains("最終期限なし"),"both loads and selected quest ETA before equipment handoff")
	if game.campaign().has("battleMvp"):
		check(summary.count("SPD")==2 and summary.count("DEF")==2,"both members have combat comparisons")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		if is_instance_valid(game.dialog.window):game.dialog.window.get_texture().get_image().save_png(evidence.path_join("handoff.png"))
	await choose_dialog_button("キャンセル")
	await click("FooterPartyButton")
	check(game.page=="board" and game.pages.quest_board.selected_id==QUEST,"one click return from equipment to same quest")
	var growth_seed=seed.duplicate(true)
	growth_seed.state.completed=1
	var carrier=growth_seed.state.characters[PORTER]
	carrier.level=2;carrier.xp=100;carrier.statPoints=2;carrier.skillPoints=1
	await game.update({"op":"campaign_load","data":growth_seed})
	game.navigate("board");await settle()
	await click("QuestChoice_north-rescue")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(evidence.path_join("rescue.png"))
	await click("RescueAbility_"+PORTER)
	var party=game.pages.party_view
	check(game.page=="character" and party.workspace.tab=="ability" and game.pages.party_uid==PORTER,"direct route to rescue porter abilities")
	await click("CharacterAllocate")
	var member=game.roster().filter(func(u):return u.id==PORTER)[0]
	party.change_draft(member,"str",1);await settle()
	var growth=node("GrowthForecast")
	var minus_buttons=game.find_children("*","Button",true,false).filter(func(b):return b.text=="−1")
	check(minus_buttons.size()==3 and minus_buttons.all(func(b):return node("CharacterLoadoutPanel").get_global_rect().encloses(b.get_global_rect())),"all three minus buttons fit inside ability panel")
	check(growth!=null and growth.text.contains("Wt上限") and growth.text.contains("SPD"),"draft shows rescue load and speed")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(evidence.path_join("growth.png"))
	party.clear_draft();party.workspace.allocating=false
	party.workspace.tab="inventory"
	seed.state.characters[PORTER].accessory2="empty-accessory2"
	seed.state.characters[PORTER].inventory={"potion":4}
	var loaded=await game.update({"op":"campaign_load","data":seed})
	check(loaded.get("ok",false),"isolated town fixture loads")
	game.navigate("board")
	await settle()
	if game.pages.quest_board.selected_id!=QUEST:await click("QuestChoice_"+QUEST)
	var pre_warn: Control=node("QuestPreAcceptCargoWarning")
	var pre_warn_text: Label=node("QuestPreAcceptCargoWarningText")
	var pre_fix_btn: Button=node("QuestManageCargo")
	var accept_btn: Button=node("QuestAccept")
	check(pre_warn!=null and pre_warn.is_visible_in_tree() and pre_warn_text.text.contains("が持つと上限超過") and pre_warn_text.text.contains("15 / 14") and pre_warn_text.text.contains("Wt超過だけなら受注・出発可。区間移動時間は2倍"),"single opening carrier can depart with Wt penalty")
	check(accept_btn!=null and not accept_btn.disabled,"pre-accept Wt warning does not block accepting the quest")
	# Multi-porter test: hire a 2nd porter via real Guild UI alongside overloaded Yuno -> assert 2 porters, only Yuno warned, accept enabled
	var extra_porters: Array=game.roster().filter(func(u): return u.job=="job_porter" and str(u.id)!=PORTER)
	check(not extra_porters.is_empty(),"a 2nd porter candidate exists in guild roster")
	var second_porter: String=str(extra_porters[0].id)
	var second_porter_name: String=str(extra_porters[0].name)
	game.navigate("hub");await settle()
	await click("HubFacility_guild");await click("FacilityChoice_guild")
	await click("GuildMember_"+second_porter);await click("GuildAdd")
	var active_porters: Array=game.roster().filter(func(u): return game.campaign().selected.has(u.id) and u.job=="job_porter")
	check(active_porters.size()==2 and game.campaign().selected.has(PORTER) and game.campaign().selected.has(second_porter),"party genuinely has 2 active porters after guild hire")
	game.pages.guild_view.cancel_selection();game.pages.facility_entry.reset();game.page="character";game.pages.party_uid=PORTER;game.pages.party_view.workspace.tab="inventory";game.render();await settle()
	# Transfer 1 potion from Yuno (12/14 -> 11/14, so +3 = 14/14 SAFE) while Theo remains 18/14 (+3 = 21/14 OVERLOADED)
	await game.pages.party_view.workspace.perform(PORTER,"potion","transfer",RECIPIENT,1,null)
	await settle()
	game.navigate("board");await settle()
	if game.pages.quest_board.selected_id!=QUEST:await click("QuestChoice_"+QUEST)
	var multi_warn_text: Label=node("QuestPreAcceptCargoWarningText")
	check(multi_warn_text!=null and multi_warn_text.text.contains(second_porter_name+"が持つと上限超過") and not multi_warn_text.text.contains("ユノ") and not multi_warn_text.text.contains("区間移動時間は2倍"),"multi-porter pre-accept warning names only the overloaded porter: " + (multi_warn_text.text if multi_warn_text!=null else "<null>"))
	check(node("QuestAccept")!=null and not node("QuestAccept").disabled,"multi-porter warning does not block accepting the quest")
	await click("QuestAccept")
	check(node("QuestCargoOwner_"+PORTER)!=null and node("QuestCargoOwner_"+second_porter)!=null,"picker lists both active porters")
	check(node("QuestCargoWeight_"+second_porter).text.contains("超過") and not node("QuestCargoWeight_"+PORTER).text.contains("超過"),"picker shows overload only on 2nd porter and safe Wt on Yuno: yuno=" + node("QuestCargoWeight_"+PORTER).text + " second=" + node("QuestCargoWeight_"+second_porter).text)
	await click("QuestCargoCancel")
	# Unknown Wt test: when weight.total is null (mocked view), must NOT treat as 0
	var saved_inv: Variant=game.campaign().inventoryByCharacter[PORTER].duplicate(true)
	game.campaign().inventoryByCharacter[PORTER]["weight"]={"total":null,"known":0}
	game.pages.quest_board.render(game.content) if false else game.navigate("board")
	await settle()
	if game.pages.quest_board.selected_id!=QUEST:await click("QuestChoice_"+QUEST)
	var unk_warn_text: Label=node("QuestPreAcceptCargoWarningText")
	check(unk_warn_text!=null and unk_warn_text.text.contains("現在Wt不明") and not unk_warn_text.text.contains("0 →"),"unknown Wt is not treated as 0 in pre-accept estimate")
	# Restore clean seed for remaining tests
	await game.update({"op":"campaign_load","data":seed})
	game.navigate("board")
	await settle()
	if game.pages.quest_board.selected_id!=QUEST:await click("QuestChoice_"+QUEST)
	var pre_baseline: Dictionary=await saved()
	await click("QuestManageCargo")
	check(game.page=="character" and game.pages.party_view.workspace.tab=="inventory" and game.pages.party_uid==PORTER,"pre-accept shortcut opens overburdened porter inventory")
	check(node("FooterPartyButton").text=="依頼に戻る","inventory opened from quest board offers explicit return to board")
	check(await saved()==pre_baseline,"opening inventory from quest board makes no save change")
	await click("FooterPartyButton")
	check(game.page=="board" and game.pages.quest_board.selected_id==QUEST and node("QuestPreAcceptCargoWarning")!=null,"returning without transfer keeps same quest and warning")
	await click("QuestManageCargo")
	for button in game.find_children("*","Button",true,false):
		if button.is_visible_in_tree() and button.tooltip_text=="ポーション":
			button.pressed.emit();await settle();break
	check(node("SkillDetailsWindow")==null and node("BoardItemGive").is_visible_in_tree() and node("PackingUse").is_visible_in_tree() and node("BoardItemDeposit").is_visible_in_tree(),"packing offers actions before optional item details")
	check(await saved()==pre_baseline,"selecting a potion does not consume or transfer it")
	await click("CharacterItemDetails")
	var details=node("SkillDetailsWindow")
	check(is_instance_valid(details) and details.visible,"optional potion explanation opens on demand")
	if not is_instance_valid(details):quit(1);return
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		details.get_texture().get_image().save_png(evidence.path_join("potion-details.png"))
	await click("SkillDetailsBack")
	check(not is_instance_valid(details),"close potion explanation before choosing recipient")
	await click("BoardItemGive")
	var recipient=node("BoardRecipient_"+RECIPIENT)
	check(recipient!=null and recipient.text.contains("空きWt"),"board recipient includes remaining Wt")
	await click("BoardRecipient_"+RECIPIENT)
	game.dialog.window.find_children("*","SpinBox",true,false)[0].value=1
	await settle()
	await choose_dialog_button("OK")
	await settle()
	await click("FooterPartyButton")
	check(game.page=="board" and game.pages.quest_board.selected_id==QUEST and node("QuestPreAcceptCargoWarning")==null,"returning after cargo reduction keeps same quest and clears overload warning")
	# Restore seed so the existing post-accept departure flow runs identically
	await game.update({"op":"campaign_load","data":seed})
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
	check(node("MapManageCargo").text=="荷物を整理" and "「荷物を整理」" in node("MapManageCargo").tooltip_text,"map packing shortcut matches the hint")
	await click("Town_west")
	var route_caption: String=node("DepartureRouteTitle").text
	var west: String=node("DepartureTravelForecast").text
	check(game.town_name("west") in west and west.contains("10時間") and game.town_name("east") in quest_caption,"map forecast names the selected town separately from the delivery")
	await click("MapManageCargo")
	check(game.page=="character" and game.pages.party_view.workspace.tab=="inventory" and game.pages.party_uid==PORTER,"map shortcut opens the overburdened member's inventory")
	check(node("FooterPartyButton").text=="地図に戻る","inventory has an explicit map return")
	check(await saved()==baseline,"opening inventory from the map makes no campaign change")

	var workspace=game.pages.party_view.workspace
	var potion_row=node("PackingRow_potion")
	check(potion_row is Button and "14 / 14 Wt" in potion_row.text and "10 → 6時間後" in potion_row.text,"map shows one deposit with issued cargo counted once and the actual ETA change")
	check(node("PackingRow_rightHand").disabled,"fixed whistle cannot be deposited")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(evidence.path_join("map-quotes.png"))
	await click("CharacterTab_equipment")
	await click("CharacterSlot_accessory1")
	var belt = node("DetailBoardItemDeposit")
	check(belt is Button and not belt.disabled, "equipped belt deposit from map detail")
	if not is_instance_valid(belt):
		quit(1)
		return
	await click("DetailBoardItemDeposit")
	check(node("PackingDepositPreview") != null, "map belt opens deposit quote")
	game.dialog.close()
	await settle()
	check(await saved() == baseline, "belt deposit cancel preserves inventory and quest")
	await click("CharacterTab_inventory")
	var old_key=workspace.packing_key()
	await click("PackingRow_potion")
	await click("BoardItemDeposit")
	var quantity=node("WarehouseQuantity")
	quantity.value=4
	quantity.value=2
	await settle()
	var deposit=node("PackingDepositPreview")
	var viewport=deposit.get_parent()
	while not viewport is ScrollContainer:viewport=viewport.get_parent()
	check("15/14 → 13/14" in deposit.text and "10 → 6時間後" in deposit.text,"latest deposit amount includes quest cargo once")
	check(viewport.get_global_rect().encloses(deposit.get_global_rect()),"weight and time visible with the quantity before scrolling")
	var receipt: Window=node("WarehouseDepositConfirmation")
	var ok: Button=node("WarehouseDepositConfirm")
	var cancel: Button=node("WarehouseDepositCancel")
	for count in [4,2,1]:
		quantity.value=count
		await settle()
		var labels=viewport.find_children("*","Label",true,false).filter(func(x):return x.is_visible_in_tree())
		var texts=labels.map(func(x):return x.text)
		var area: Rect2=viewport.get_global_rect()
		var client=Rect2(Vector2.ZERO,Vector2(receipt.size))
		check(viewport.scroll_vertical==0 and area.encloses(quantity.get_global_rect()) and labels.all(func(x):return area.encloses(x.get_global_rect())),"all deposit rows fit without scrolling x%d"%count)
		check("ユノの所持数" in texts and "4 → %d"%(4-count) in texts and "共通倉庫の在庫" in texts and "0 → %d"%count in texts,"both inventory projections x%d"%count)
		check("15/14 → %d/14"%(15-count) in deposit.text and "SPD 6 → 12（変更前は超過で半減）" in deposit.text and "10 → 6時間後" in deposit.text,"updated weight, speed and arrival x%d"%count)
		check(ok.text=="%d個預ける"%count and [ok,cancel].all(func(b):return b.is_visible_in_tree() and client.encloses(b.get_global_rect()) and not area.intersects(b.get_global_rect())),"deposit and cancel remain below receipt x%d"%count)
	receipt.canceled.emit()
	await settle()
	await click("PackingBack")
	check(await saved()==baseline,"cancelling a deposit returns to unchanged packing estimates")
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
	check(game.page=="map" and game.destination=="west" and node("DepartureRouteTitle").text==route_caption and node("DepartureActiveQuest").text==quest_caption and node("DepartureTravelForecast").text==west,"return without transfer preserves selected destination, active quest and forecast")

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
	workspace.select_packing_item(entry,old_key)
	check(workspace.picked.is_empty() and "13 / 14 Wt" in node("PackingRow_potion").text,"stale packing row ignored after token changes")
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
	var roster_ids=["character_mirei","character_rio","character_merina","character_shion","character_yuno"]
	var row_rects_before: Dictionary={}
	for rid in roster_ids:
		row_rects_before[rid]=node("RosterMember_"+rid).get_global_rect()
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
	check(drag_box.modulate.a>0.9 and drag_load.text.contains("→") and drag_load.text.contains("15/16 → 16/16") and drag_load.text.contains("12/14 → 11/14"),"single-item drag previews both parties' effective Wt: " + drag_load.text.replace("\n"," | "))
	check(drag_warn.text.is_empty(),"safe single-item recipient shows no overload warning")
	var rows_stable_during := roster_ids.all(func(rid): return node("RosterMember_"+rid).get_global_rect().is_equal_approx(row_rects_before[rid]))
	check(rows_stable_during,"roster rows do not shift vertically while single-item preview is shown")
	check(await saved()==single_before,"single-item drag preview does not mutate save")
	# Switch target to character_rio -> preview updates; then clear -> preview clears immediately
	check(game.mock_shell.can_drop(single_payload,"character_rio"),"switching drag target to character_rio succeeds")
	for _i in range(20):
		await process_frame
		if node("InventoryDragLoadPreview")!=null and node("InventoryDragLoadPreview").text.contains("リオ"):break
	await settle()
	check(drag_load.text.contains("リオ：") and drag_load.text.contains("→"),"switching drag target updates preview to new recipient")
	single_ws.clear_single_drag_preview()
	await settle()
	check(drag_box.modulate.a<0.1 and drag_load.text.is_empty() and drag_warn.text.is_empty(),"leaving/cancelling single-item drag clears preview text immediately")
	# Real coordinate mouse drag-and-drop onto RECIPIENT (0px row shift, exact same target coordinate)
	var item_btn: Button
	for btn in game.find_children("*","Button",true,false):
		if btn.is_visible_in_tree() and btn.tooltip_text=="ポーション":
			item_btn=btn;break
	check(item_btn!=null,"single-item source button is visible for real-coordinate drag")
	if item_btn==null:quit(1);return
	var start_pt: Vector2=item_btn.get_global_rect().get_center()
	var target_rect: Rect2=node("RosterMember_"+RECIPIENT).get_global_rect()
	var drop_pt: Vector2=target_rect.get_center()
	var ev_press=InputEventMouseButton.new();ev_press.button_index=MOUSE_BUTTON_LEFT;ev_press.pressed=true;ev_press.position=start_pt;ev_press.global_position=start_pt
	root.push_input(ev_press,true);await process_frame
	for step_pt in [start_pt.lerp(drop_pt,0.4),drop_pt,drop_pt+Vector2(4,0)]:
		var ev_move=InputEventMouseMotion.new();ev_move.position=step_pt;ev_move.global_position=step_pt;ev_move.button_mask=MOUSE_BUTTON_MASK_LEFT
		root.push_input(ev_move,true);await process_frame
	for _i in range(20):
		await process_frame
		if node("InventoryDragLoadPreview")!=null and not node("InventoryDragLoadPreview").text.contains("確認中") and not node("InventoryDragLoadPreview").text.is_empty():break
	await settle()
	check(node("RosterMember_"+RECIPIENT).get_global_rect().is_equal_approx(target_rect) and node("RosterMember_"+RECIPIENT).get_global_rect().has_point(drop_pt),"target row remains at exact same coordinate during real drag")
	# Cancel by releasing over neutral area or press Escape -> let's release on neutral right side first to test cancel
	var neutral_pt: Vector2=Vector2(1700,500)
	var ev_neutral=InputEventMouseMotion.new();ev_neutral.position=neutral_pt;ev_neutral.global_position=neutral_pt;ev_neutral.button_mask=MOUSE_BUTTON_MASK_LEFT
	root.push_input(ev_neutral,true);await process_frame
	var ev_cancel=InputEventMouseButton.new();ev_cancel.button_index=MOUSE_BUTTON_LEFT;ev_cancel.pressed=false;ev_cancel.position=neutral_pt;ev_cancel.global_position=neutral_pt
	root.push_input(ev_cancel,true);await settle()
	check(await saved()==single_before and drag_box.modulate.a<0.1,"cancelling real drag leaves save unchanged and clears preview")

	# Boundary overload test: give RECIPIENT 1 more potion (Wt 16/16), then drag 1 potion from PORTER -> 17/16 at exact coordinate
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
	check(drag_box.modulate.a>0.9 and over_preview.contains("16/16 → 17/16") and drag_warn.text.contains("上限を超えます"),"boundary overloaded recipient shows warning during single-item drag: " + over_preview.replace("\n"," | "))
	check(roster_ids.all(func(rid): return node("RosterMember_"+rid).get_global_rect().is_equal_approx(row_rects_before[rid])),"roster rows do not shift during overload warning")
	check(await saved()==boundary_before,"boundary single-item preview does not mutate save")
	game.mock_shell.drop(single_payload,RECIPIENT)
	await settle()
	drag_box=node("InventoryDragLoadBox")
	drag_load=node("InventoryDragLoadPreview")
	check(game.dialog.window==null or not game.dialog.window.visible,"single-item drop commits directly with no extra dialog")
	check(int(cargo_entry(PORTER,"potion").get("count",0))==0 and int(cargo_entry(RECIPIENT,"potion").get("count",0))==3,"single-item drop moves exactly one potion")
	check(drag_box.modulate.a<0.1 and drag_load.text.is_empty(),"single-item drop clears drag preview after commit")
	check(roster_ids.all(func(rid): return node("RosterMember_"+rid).get_global_rect().is_equal_approx(row_rects_before[rid])),"roster rows remain at exact same position after drop")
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
