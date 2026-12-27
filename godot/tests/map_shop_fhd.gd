extends "res://tests/ui_feedback_20261016.gd"
## Run in an isolated graphical viewport. Hover is routed through Godot only.
const NOTICE="購入結果を確認できません。再送せず保存済みの進行を読み込んで確認してください。"
var exit_box: Rect2

func ready_frame():
	await frames(4)
	while game.locked or game.engine.busy or game.presenting or game.pages.shop_view.sale.previewing:
		await process_frame
	await frames(4)
	await RenderingServer.frame_post_draw

func snapshot(label):
	check(root.get_texture().get_image().save_png(evidence.path_join(label+".png"))==OK,label+" capture")

func hit(button,label):
	var box=button.get_global_rect()
	var motion=InputEventMouseMotion.new()
	motion.position=box.get_center()
	motion.global_position=motion.position
	root.push_input(motion,true)
	await process_frame
	var target=root.gui_get_hovered_control()
	check(button.is_visible_in_tree() and root.get_visible_rect().encloses(box) and (target==button or (target!=null and button.is_ancestor_of(target))),label+" hit "+str(button.name)+" "+str(box))

func footer(label,with_notice=false):
	await ready_frame()
	var panel=node("ShopTransactionFooter")
	var box=panel.get_global_rect()
	var current=node("ShopExit").get_global_rect()
	check(box.end.y==972 and current==exit_box,label+" bottom and exit position "+str(box))
	if with_notice:
		var notice=node("ShopNotice")
		var rect=notice.get_global_rect()
		check(notice.is_visible_in_tree() and notice.text==NOTICE and notice.get_line_count()>1 and notice.get_visible_line_count()==notice.get_line_count() and box.encloses(rect) and rect.end.y<=current.position.y,label+" complete notice above buttons "+str(rect))
	snapshot(label)
	for button in panel.find_children("*","Button",true,false):
		if button.is_visible_in_tree():
			check(button.get_global_rect().position.y==exit_box.position.y,label+" stable action row "+str(button.name))
			await hit(button,label)

func run():
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/") or DisplayServer.get_name()=="headless":
		quit(2);return
	create_timer(150).timeout.connect(func():quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true;await ready_frame()
	check(game.audio.muted.values().all(func(v):return v),"audio off")
	var initial=await saved()
	game.navigate("map");await ready_frame()
	var forecast=node("DepartureTravelForecast")
	check(forecast.get_visible_line_count()==forecast.get_line_count() and node("MapDetailScroll").get_global_rect().encloses(forecast.get_global_rect()),"wrapped forecast fully visible")
	check(node("TownMap").get_global_rect().end.y==node("MapControls").get_global_rect().position.y and node("MapControls").get_global_rect().end.y==972 and game.footer_panel.get_global_rect().end.y==1080,"map and bounded controls share boundary; footer fully visible")
	snapshot("map")
	for id in ["DepartButton","MapManageCargo","MapFit","FooterPartyButton"]:await hit(node(id),"map")
	check(await saved()==initial,"map inspection preserves save")
	var east=initial.duplicate(true)
	east.state.location="east"
	east.state.characters.character_mirei.inventory={"potion":1}
	await game.update({"op":"campaign_load","data":east});await enter_facility("shop")
	var shop=game.pages.shop_view
	shop.set_inventory_tab("equipment");await ready_frame()
	exit_box=node("ShopExit").get_global_rect()
	await footer("idle")
	var before=await saved()
	await click("Product_spear-wood");await footer("buy")
	var buy=node("ShopComparisonBuy").get_global_rect()
	check(not node("ShopComparisonBuy").disabled,"purchase available")
	shop.message=NOTICE;game.render();await footer("notice",true)
	var scroll=node("ShopTransactionScroll")
	scroll.scroll_vertical=10000;await footer("scrolled",true)
	check(scroll.scroll_vertical>0 and node("ShopComparisonBuy").get_global_rect()==buy,"actual detail scroll and notice preserve purchase position "+str(scroll.scroll_vertical))
	check(await saved()==before,"quote and notice preserve save")
	shop.message="";game.render();await ready_frame()
	await shop.drop_equipment({"kind":"shop_product","item":"spear-wood","connection":game.engine.connection_generation,"epoch":game.pages.epoch,"token":game.campaign().inventoryToken},"rightHand")
	await ready_frame();await click("PurchaseAgree");await footer("equipped")
	check(game.campaign().gold==90 and node("ShopComparisonBuy").disabled and node("ShopComparisonPayment").text.contains("空き"),"full inventory explains disabled next purchase")
	var purchased=await saved()
	game.save_notice.dismiss();shop.set_inventory_tab("inventory");await footer("inventory")
	await click("SaleItem_sword-wood");await footer("sale")
	var sale=node("FacilitySalePrepare").get_global_rect()
	shop.message=NOTICE;game.render();await footer("sale-notice",true)
	check(not node("FacilitySalePrepare").disabled and node("FacilitySalePrepare").get_global_rect()==sale,"sale remains available and stationary")
	check(await saved()==purchased,"inventory and sale preview preserve save")
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	quit(0 if checks.all(func(c):return c.passed) else 1)
