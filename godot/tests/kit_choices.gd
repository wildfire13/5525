extends "res://tests/ui_feedback_20261016.gd"
func run():
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true;await settle()
	var east=await saved();east.state.location="east"
	await game.update({"op":"campaign_load","data":east});await enter_facility("shop")
	await click("Product_rune-edge")
	var panel=game.pages.shop_view.comparison_view
	panel.switch_target("character_merina","rightHand");await settle()
	check(node("ShopComparisonConditions").text.contains("装備可"),"wearer qualifies")
	var choice=node("PurchaseReceiver")
	for i in range(choice.item_count):
		if choice.get_item_metadata(i)=="character_yuno":
			choice.select(i);choice.item_selected.emit(i);break
	await settle()
	check(panel.owner_id=="character_merina" and panel.recipient_id()=="character_yuno","wearer and recipient separated")
	check(node("ShopComparisonPayment").text.contains("ユノ"),"receiver load")
	await click("ShopComparisonBuy")
	var c=game.campaign()
	check(c.characters.character_yuno.inventory.get("rune-edge",0)==1 and c.gold==55,"one purchase to recipient")
	check(c.characters.character_merina.weapon==east.state.characters.character_merina.weapon,"no auto equip")
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	quit(0 if checks.all(func(c_):return c_.passed) else 1)
