extends "res://tests/feedback_261019_3.gd"
func run():
	create_timer(120).timeout.connect(func():print("FAIL feedback4 watchdog");quit(2))
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true;await settle()
	var seed=await saved();seed.state.hours=142;seed.state.history.append("feedback4履歴保持")
	for resolution in [Vector2i(1920,1080),Vector2i(1364,1024)]:
		root.size=resolution;await settle()
		for place in ["astaris","east","west","south","north"]:
			await load_at(seed,place);game.navigate("hub");await settle()
			var name_=game.town_name(place)
			check(node("HeaderLocation").text==name_ and node("HeaderLocation").is_visible_in_tree() and node("TownHub").is_visible_in_tree() and node("HubFacility_board").is_visible_in_tree(),"town and square board "+place+str(resolution))
			for page in (["board","map","inn","party"] if place=="astaris" else ["board","map","shop"]):
				game.navigate(page);await settle()
				check(node("HeaderLocation").text==name_ and node("HeaderGold").is_visible_in_tree() and node("HeaderGold").text=="%d G" % int(game.campaign().gold),"persistent town and money "+place+page+str(resolution))
				if page=="board":check(node("Header_board").text=="掲示板" and node("QuestList").is_visible_in_tree(),"board title and list")
				if page=="inn":check(node("Header_hub").text=="宿屋" and node("FacilityEntry").is_visible_in_tree(),"inn entry")
				if page=="party":check(node("Header_hub").text=="ギルド" and node("FacilityChoice_guild").is_visible_in_tree(),"guild entry")
				if page=="shop":check(node("Header_hub").text=={"east":"武器屋","west":"防具屋","south":"道具屋","north":"装飾品店"}[place] and node("FacilityChoice_buy").is_visible_in_tree(),"shop entry")
				if page=="map":
					var chart=node("TownMap");check(chart!=null and node("DepartButton")!=null,"map and depart remain")
					check(not labels().any(func(t):return t.begins_with("編成: ")),"map removes roster string")
					check(game.find_children("*","Button",true,false).filter(func(b):return not chart.is_ancestor_of(b) and b.text.trim_prefix("● ") in ["イース","ウエス","サウス","ノース"]).is_empty(),"map removes duplicate destination buttons")
					var destination=str(chart.available[-1]);chart.destination_selected.emit(destination);await settle()
					check(game.destination==destination and node("DepartButton").text=="出発する" and not node("DepartButton").disabled,"map selection still controls departure")
		await load_at(seed,"north");await enter_facility("shop")
		var offered=game.pages.shop_view.offered();var names=offered.map(func(g):return g.name)
		check(offered.size()==9 and names.count("帰り路の指輪")==1 and not names.any(func(n):return n.contains("［装飾")),"one product per accessory")
		check(node("ShopSlotFilter").item_count==2 and node("ShopSlotFilter").get_item_text(0)=="すべて" and node("ShopSlotFilter").get_item_text(1)=="装飾品","accessory filter choices")
		game.pages.shop_view.select_slot("accessory1");await settle();check(game.pages.shop_view.offered()==offered and game.pages.shop_view.filter_slot=="accessory1","canonical filter retains all accessories")
		var before=await saved();await game.pages.shop_view.confirm_purchase("return-ring-1",game.shop_uid);await settle();await click("PurchaseDecline");check(await saved()==before,"accessory purchase cancellation preserves state")
		game.show_action_log();await settle()
		check(game.dialog.window.title=="行動ログ" and node("ModalHeading").text=="行動ログ" and labels().count("行動ログ")==1,"one visible log heading in modal")
		check(node("ActionLogHours").text.ends_with("現在の旅の記録 142時間") and node("ActionLogHistory").text.contains("feedback4履歴保持"),"explicit in-game time and preserved history")
		check(node("ActionLogSeparator") is HSeparator and node("ActionLogSeparator").get_index()>node("ActionLogHours").get_index() and node("ActionLogSeparator").get_index()<node("ActionLogHistory").get_index(),"separator between hours and history")
		game.dialog.close();await settle();check(await saved()==before,"navigation and log are read only")
	var f=FileAccess.open(evidence.path_join("checks.json"),FileAccess.WRITE);f.store_string(JSON.stringify(checks,"\t"));f.close()
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)
