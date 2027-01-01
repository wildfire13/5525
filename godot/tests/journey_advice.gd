extends "res://tests/ui_feedback_20261016.gd"

const Advice=preload("res://journey_advice.gd")
const PORTER="character_yuno"

func capture(label):
	if DisplayServer.get_name()=="headless" or evidence.is_empty():return
	await RenderingServer.frame_post_draw
	var window=game.dialog.window
	if is_instance_valid(window):window.get_texture().get_image().save_png(evidence.path_join(label+"-dialog.png"))
	root.get_texture().get_image().save_png(evidence.path_join(label+".png"))

func check_guild_transfer(seed):
	var fixture=seed.duplicate(true)
	var recipient="character_mirei"
	fixture.state.selected=[PORTER,recipient]
	fixture.state.characters[PORTER].inventory={"potion":4}
	fixture.state.characters[recipient].inventory={}
	await game.update({"op":"campaign_load","data":fixture})
	await enter_facility("party")
	var guild=game.pages.guild_view
	guild.select_current(PORTER)
	guild.select_party_tab("inventory")
	guild.choose(guild.groups()[0][0].id)
	guild.select_reserve_tab("inventory")
	await settle()
	var give="GuildInv_"+PORTER+"_Give_potion"
	var to="BoardRecipient_"+recipient
	var baseline=await saved()
	check(node(give)!=null and node("GuildInventory_reserve").find_children("*Give_*","Button",true,false).is_empty(),"only active members can hand over items")
	var title=node("GuildInv_"+PORTER+"_potion").get_node("Row/ItemName")
	var font=title.get_theme_font("font")
	check(title.get_line_count()==2 and title.size.x>=font.get_string_size("ポーション",HORIZONTAL_ALIGNMENT_LEFT,-1,title.get_theme_font_size("font_size")).x and title.size.y>=title.get_minimum_size().y,"guild item name fits above count and weight")
	var old=node(give)
	guild.select_current(recipient)
	old.pressed.emit()
	await settle()
	check(not game.modal_open(),"detached guild row cannot initiate transfer")
	guild.select_current(PORTER)
	await settle()
	await click(give)
	await click(to)
	var load_text=node("InventoryTransferLoad").text
	check("最短" not in load_text and game.member_name(recipient) in load_text and "→" in load_text,"guild without quest shows recipient loads without an ETA")
	check("変更後は超過で半減" in load_text,"recipient crosses limit on transfer")
	await capture("guild-amount")
	game.dialog.close()
	await settle()
	check(await saved()==baseline,"cancelling guild transfer keeps both inventories")
	await click(give)
	await click(to)
	var amount=game.dialog.window.find_children("*","SpinBox",true,false)[0]
	amount.value=2
	amount.value=1
	await settle()
	var ok=game.dialog.actions.get_child(0)
	check(not ok.disabled,"final amount quoted")
	ok.pressed.emit()
	ok.pressed.emit()
	await settle()
	var after=await saved()
	check(after.state.characters[PORTER].inventory.potion==3 and after.state.characters[recipient].inventory.potion==1,"guild transfers the quoted quantity only once")
	check(game.page=="party" and guild.current_id==PORTER and guild.current_tab=="inventory" and node(give)!=null,"transfer preserves guild member and inventory tab")
	await capture("guild-transferred")
	fixture.state.characters[PORTER].inventory={"bandage":1}
	await game.update({"op":"campaign_load","data":fixture})
	await enter_facility("party")
	guild.select_current(PORTER)
	guild.select_party_tab("inventory")
	await settle()
	await click("GuildInv_"+PORTER+"_Give_bandage")
	await click(to)
	var note = node("BandageTransferNote")
	check(note.is_visible_in_tree() and "戦闘中は使用不可" in note.text, "bandage before transfer")
	check(not game.dialog.actions.get_child(0).disabled, "bandage can still be transported")
	game.dialog.actions.get_child(0).pressed.emit()
	await settle()
	var members = (await saved()).state.characters
	check(members[recipient].inventory.bandage == 1, "recipient has bandage")
	check(not members[PORTER].inventory.has("bandage"), "sender no longer holds bandage")
	fixture.state.characters[PORTER].inventory={"hammer-iron-1":1,"pouch-belt-1":1}
	await game.update({"op":"campaign_load","data":fixture})
	await enter_facility("party")
	guild.select_current(PORTER)
	guild.select_party_tab("inventory")
	await settle()
	for id in ["hammer-iron-1","pouch-belt-1"]:
		var item=node("GuildInv_"+PORTER+"_"+id)
		var name_label=item.get_node("Row/ItemName")
		check(name_label.get_visible_line_count()==name_label.get_line_count() and name_label.text_overrun_behavior==TextServer.OVERRUN_NO_TRIMMING and item.get_global_rect().encloses(name_label.get_global_rect()),"full guild equipment name and quantity "+id)

func run():
	create_timer(95).timeout.connect(func():quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true
	var seed=await saved()
	var solo=seed.duplicate(true)
	solo.state.selected=[PORTER]
	var opening=solo.duplicate(true)
	opening.state.characters[PORTER].inventory={"bandage":1}
	await game.update({"op":"campaign_load","data":opening})
	game.navigate("board");await settle()
	await click("QuestManageCargo")
	var last=node("PackingRow_bandage")
	var area=node("PackingRows").get_parent().get_parent()
	check(last is Button and area.get_global_rect().encloses(last.get_global_rect()),"solo packing shows the entire bandage before scrolling")
	check(node("PackingHire").get_global_rect().get_center().y==node("PackingTarget").get_global_rect().get_center().y,"hire shares the target heading")
	await capture("solo-bandage")
	await click("CharacterTab_inventory")
	var item_names=game.find_children("ItemName","Label",true,false).filter(func(x):return x.is_visible_in_tree() and "包帯" in x.text)
	check(not item_names.is_empty() and "用途を確認" in item_names[0].get_parent().get_parent().brief(),"bandage hover explains the choice before use")
	await capture("left-inventory")
	var opening_offer=game.pages.quest_board.selected_id
	var before_hire=await saved()
	await click("PackingHire")
	game.pages.guild_view.select_party_tab("inventory")
	await settle()
	check(game.find_children("GuildResumePacking","Button",true,false).size()==1,"only the active sheet resumes packing")
	await capture("resume")
	await click("GuildResumePacking")
	check(game.page=="character" and game.pages.party_uid==PORTER and node("PackingRow_bandage")!=null,"return from hiring to the same member and item")
	await click("PackingRow_bandage")
	check(node("PackingUse").disabled and node("BoardItemGive").disabled and await saved()==before_hire,"solo bandage cannot be used or given without a companion")
	await click("FooterPartyButton")
	check(game.page=="board" and game.pages.quest_board.selected_id==opening_offer,"same contract after packing shortcut")
	var reply=await game.update({"op":"campaign_load","data":solo})
	check(reply.ok,"solo load")
	game.navigate("board");await settle()
	var quest=game.pages.quest_board.selected_id
	var baseline=await saved()
	await click("QuestManageCargo")
	check(node("PackingTarget").text=="あと7 Wt 軽くする","pending cargo included once")
	var rows=node("PackingRows")
	var forecasts=rows.get_parent().find_children("PackingRow_*","Button",false,false)
	var jacket=node("PackingRow_upperBody")
	check(rows.text.contains("依頼込み") and forecasts.any(func(b):return b.disabled and "固定" in b.text),"cargo includes fixed gear")
	check(jacket is Button and jacket.icon!=null and "−3 Wt" in jacket.text and "あと4 Wt" in jacket.text and "SPD" in jacket.text and "最短" in jacket.text,"one-item forecast beside gear")
	await capture("deposit-summary")
	await click("CharacterSlot_upperBody")
	if node("SkillDetailsBack")!=null:await click("SkillDetailsBack")
	check(node("PackingReduction")!=null,"removable weight")
	check(node("BoardItemDeposit").get_global_rect().end.x<=node("UnequipItem").global_position.x and node("UnequipItem").text=="外すだけ","storage before unequip-only on packing row")
	await capture("packing")
	await click("BoardItemDeposit")
	check(node("PackingDepositPreview")!=null,"pre-commit view")
	if game.campaign().has("battleMvp"):
		var preview=node("PackingDepositPreview").text
		check("18/14 → 15/14" in preview and "DEF 7 → 2" in preview and "最短到着" in preview,"connected equipment deposit")
	await capture("gear")
	game.dialog.close();await settle()
	check(await saved()==baseline,"cancel keeps gear and clock")
	await click("PackingHire")
	check(game.page=="party" and node("GuildReturn").text=="依頼に戻る","guild shortcut")
	await capture("hire")
	await click("GuildReturn")
	check(game.page=="board" and game.pages.quest_board.selected_id==quest and await saved()==baseline,"one click restores offer")
	await click("QuestManageCargo")
	for pair in [["upperBody",4],["lowerBody",2]]:
		var slot="PackingRow_"+str(pair[0])
		var choice=node(slot)
		check(choice is Button and ("あと%d Wt"%pair[1]) in choice.text,"quote before "+slot)
		if not choice is Button:break
		var scroll=node("PackingRows").get_parent().get_parent()
		# Force overflow on this short fixture, then check clamping as the list shrinks.
		scroll.get_child(0).custom_minimum_size.y=scroll.size.y+50
		await frames(4)
		scroll.scroll_vertical=12
		var offset=scroll.scroll_vertical
		check(offset==12,"packing list really scrolled")
		await click(slot)
		await click("BoardItemDeposit")
		var confirm=game.dialog.actions.get_child(0)
		confirm.pressed.emit()
		await settle()
		check(node("PackingRows")!=null and node("BoardItemDeposit")==null and node(slot)==null,"successful deposit clears details "+slot)
		check(node("PackingTarget").text=="あと%d Wt 軽くする"%pair[1] and node("CargoProjectedLoad").text.contains("%d Wt"%(14+pair[1])),"actual cargo weight "+slot)
		check(game.pages.quest_board.selected_id==quest and game.pages.party_uid==PORTER,"same offer and member "+slot)
		var restored=node("PackingRows").get_parent().get_parent()
		var bar=restored.get_v_scroll_bar()
		check(restored.scroll_vertical==mini(offset,maxi(0,int(bar.max_value-bar.page))),"packing scroll %d → %d"%[offset,restored.scroll_vertical])
		var toast=game.get_node_or_null("InventoryToast")
		check(toast==null or not toast.get_global_rect().intersects(node("PackingTarget").get_global_rect()),"notice clear of balance")
		await capture("after-"+slot)
	check(Advice.packing_title({"inventoryByCharacter":{"test":{"weight":{"total":14},"weightLimit":14}}},{"id":"test","job":"job_porter"},"")=="上限内　空き 0 Wt","no signed zero")
	var row={"name":"test","slot":null,"fixed":false,"loadPreview":{"before":{"sender":{"total":14}},"after":{"sender":{"total":14,"limit":14,"spd":6}}}}
	check(not game.pages.party_view.workspace.packing_caption(row).contains("−0 Wt"),"zero weight row without minus sign")
	var poisoned=seed.duplicate(true)
	poisoned.state.characters[PORTER].roadPoison=true
	poisoned.state.characters[PORTER].hp=10
	await game.update({"op":"campaign_load","data":poisoned})
	game.navigate("map");await settle()
	baseline=await saved()
	check("最短でも戦闘不能" in node("JourneyRisk").tooltip_text,"poison forecast")
	await click("JourneyRisk");await capture("risk")
	game.dialog.close();await settle()
	check(await saved()==baseline,"review did not consume supplies or advance time")
	var draft={"before":{"sender":{"spd":4,"def":8},"hours":28},"after":{"sender":{"spd":8,"def":6},"hours":14}}
	check("SPD 4 → 8" in Advice.comparison(draft) and "DEF 8 → 6" in Advice.comparison(draft),"quote comparison")
	check("半減" not in Advice.comparison(draft),"no inferred penalty from stat changes alone")
	for flags in [[false,false,""],[true,false,"変更前は"],[false,true,"変更後は"],[true,true,"前後とも"]]:
		draft.before.sender.overloaded=flags[0]
		draft.after.sender.overloaded=flags[1]
		var note=Advice.comparison(draft)
		check(("半減" not in note) if flags[2]=="" else (flags[2]+"超過で半減" in note),"speed penalty timing "+flags[2])
	await check_guild_transfer(seed)
	var deceased=seed.duplicate(true)
	deceased.state.worldTime=13
	deceased.state.characters.character_shion.hp=0
	deceased.state.characters.character_shion.rescueUntil=12
	await game.update({"op":"campaign_load","data":deceased})
	game.navigate("hub");await settle()
	check(node("HeaderRescueStatus").text.contains("悲報"),"death notice")
	await capture("loss")
	await enter_facility("party")
	await click("GuildMemorial");await capture("memorial")
	game.dialog.close();await settle()
	var u={"id":"x","name":"テスト","side":"ally","hp":2,"max":10}
	check(Advice.spotlight({"roster":[u],"battleMvp":{"id":"x","reason":"回復"}},{"units":[]}).reason=="回復","native award has priority")
	check(Advice.spotlight({"battleMvp":null},{"units":[u]}).is_empty(),"native no award is authoritative")
	check(Advice.spotlight({},{"units":[u]}).member.id=="x","older battle")
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine()
	game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)
