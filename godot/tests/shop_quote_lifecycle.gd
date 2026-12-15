extends SceneTree
class HeldEngine extends Node:
	var actual
	var hold_action=""
	var held=false
	var release=false
	var busy:
		get:return actual.busy
	var disconnected:
		get:return actual.disconnected
	var connection_generation:
		get:return actual.connection_generation
	var handles:
		get:return actual.handles
	var last_error:
		get:return actual.last_error
	func request(payload: Dictionary) -> Dictionary:
		var reply=await actual.request(payload)
		if not hold_action.is_empty() and str(payload.get("action",""))==hold_action:
			hold_action="";held=true
			while not release:await get_tree().process_frame
			held=false
		return reply
var game
var actual
var gate
var checks=[]
func _initialize():call_deferred("run")
func frames(n:=12):
	for i in range(n):await process_frame
func check(ok,label):
	checks.append({"passed":bool(ok),"label":label});print(("PASS " if ok else "FAIL ")+label)
func settle():
	await frames()
	while game.locked or game.engine.busy or game.presenting:await process_frame
	await frames()
func hold(action: String,name_: String):
	game.find_child("Product_javelin-wood",true,false).pressed.emit();await settle()
	gate.hold_action=action;gate.release=false;game.find_child(name_,true,false).pressed.emit()
	var deadline=Time.get_ticks_msec()+4000
	while not gate.held and Time.get_ticks_msec()<deadline:await process_frame
	if not gate.held:push_error("Response not held "+action);quit(2)
func saved():return (await actual.request({"op":"campaign_save"})).data
func run():
	var qa=OS.get_environment("INVENTORY_QA_ROOT").replace("\\","/").to_lower()
	if qa.is_empty() or not OS.get_user_data_dir().replace("\\","/").to_lower().begins_with(qa+"/"):push_error("Isolated profile required");quit(2);return
	root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	await game.new_game();
	game.audio.fast_mode=true;game.checks_fast=true;actual=game.engine
	var data=await saved();data.state.location="east";data.state.gold=1000
	await game.update({"op":"campaign_load","data":data});game.navigate("shop");game.pages.facility_entry.choose("buy");await settle()
	var before=await saved();gate=HeldEngine.new();gate.actual=actual;game.add_child(gate);game.engine=gate
	var shop=game.pages.shop_view
	for action in ["purchaseQuote","previewGear"]:
		var name_="ShopComparisonBuy" if action=="purchaseQuote" else "ProductTrial_javelin-wood"
		await hold(action,name_);var ticket=shop.generation
		game.find_child("Header_hub",true,false).pressed.emit();await frames()
		check(game.page=="hub" and shop.stage=="S0" and shop.generation>ticket,action+" exit cancels waiting generation immediately")
		gate.release=true;await settle()
		check(not game.modal_open() and shop.stage=="S0",action+" delayed reply opens no dialog after exit")
		game.navigate("shop");game.pages.facility_entry.choose("buy");await settle()
		check(not shop.busy(),action+" reentry is usable, not stuck S1")
		check((await saved())==before,action+" exit preserves complete campaign save")
	await hold("purchaseQuote","ShopComparisonBuy")
	game.find_child("Header_hub",true,false).pressed.emit();game.navigate("shop");game.pages.facility_entry.choose("buy");await settle()
	game.find_child("Product_sword-wood",true,false).pressed.emit();await settle()
	game.find_child("ShopComparisonBuy",true,false).pressed.emit();await settle()
	check(not game.modal_open() and game.save_notice.visible and shop.receipt.get("gearId")=="sword-wood","new purchase after reentry has its own non-modal completion notice")
	var newer_purchase=await saved();var newer_notice=game.save_notice.caption.text
	gate.release=true;await settle()
	check(not game.modal_open() and shop.receipt.get("gearId")=="sword-wood" and game.save_notice.caption.text==newer_notice and await saved()==newer_purchase,"obsolete purchase does not replace newer notice or mutate completed purchase")
	await game.update({"op":"campaign_load","data":before});game.navigate("shop");game.pages.facility_entry.choose("buy");await settle()
	await hold("previewGear","ProductTrial_javelin-wood")
	game.show_help();await frames()
	check(game.modal_open() and game.dialog.window.title=="操作説明" and shop.stage=="S0","opening help cancels the pending trial selection")
	game.dialog.close();await frames();gate.release=true;await settle()
	check(not game.modal_open() and shop.stage=="S0","closing help does not revive the stale trial preview")
	await hold("purchaseQuote","ShopComparisonBuy")
	var dialog=game.confirm("別の操作",func():pass);await frames();dialog.hide();dialog.queue_free();await frames()
	gate.release=true;await settle()
	check(not game.modal_open() and shop.stage=="S0","closing a newer confirmation does not revive old purchase")
	await hold("purchaseQuote","ShopComparisonBuy")
	game.file_dialog(FileDialog.FILE_MODE_OPEN_FILE,PackedStringArray([preload("res://portraits.gd").FILE_FILTER]),func(_path):pass);await frames()
	for child in game.get_children():
		if child is FileDialog:child.hide();child.queue_free()
	await frames();gate.release=true;await settle()
	check(not game.modal_open() and shop.stage=="S0","closing a newer file picker does not revive old purchase")
	check((await saved())==before,"all abandoned quotes and modal changes preserve full save")
	var owner="character_merina"
	game.find_child("RosterMember_"+owner,true,false).pressed.emit();await settle()
	game.find_child("Product_javelin-wood",true,false).pressed.emit();await settle()
	game.find_child("ShopComparisonBuy",true,false).pressed.emit();await settle()
	check(not game.modal_open() and game.save_notice.visible and game.save_notice.caption.text=="%sへ 木製の投げ槍×1 / 支払 100 G" % game.member_name(owner) and shop.receipt.get("gearId")=="javelin-wood","fresh purchase shows recipient, item, count and payment without blocking")
	check(shop.stage=="S0" and not game.modal_open() and game.campaign().gold==900 and game.campaign().characters[owner].inventory.get("javelin-wood",0)==1,"normal atomic purchase delivers to the preselected recipient after cancellation")
	game.engine=actual;gate.queue_free();game.closing=true;await game.audio.finish_audio();actual.close_engine();game.queue_free();await frames()
	var file=FileAccess.open(OS.get_environment("INVENTORY_QA_ROOT").path_join("lifecycle-checks.json"),FileAccess.WRITE);file.store_string(JSON.stringify(checks,"\t"));file.close()
	quit(0 if checks.all(func(row):return row.passed) else 1)
