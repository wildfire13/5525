extends "res://tests/ui_feedback_20261016.gd"
## Use the shop's real inventory buttons, not an icon gallery.
func run():
	if DisplayServer.get_name()=="headless" or evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/") or not OS.get_environment("NATIVE5525_USER_DATA_DIR").begins_with(evidence+"/"):
		quit(2)
		return
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	await settle()
	var targets=JSON.parse_string(FileAccess.get_file_as_string("res://tests/wave1_icons.json"))
	var seed=await saved()
	seed.state.location="east"
	var inventory=seed.state.characters.character_mirei.inventory
	for id in targets:inventory[id]=1
	var reply=await game.update({"op":"campaign_load","data":seed})
	check(reply.ok,"load inventory fixture through campaign bridge")
	if not reply.ok:
		print(reply.get("error"))
		quit(1)
		return
	var before=await saved()
	await enter_facility("shop")
	await click("ShopInventoryTab_inventory")
	var scroll=node("ShopInventoryScroll")
	var report={}
	for id in targets:
		var b=node("SaleItem_"+id)
		check(b is Button and b.is_visible_in_tree(),"inventory button "+id)
		if not b is Button:continue
		scroll.ensure_control_visible(b)
		await frames(3)
		await RenderingServer.frame_post_draw
		var label=b.get_node("Row/ItemName")
		var rect=b.get_global_rect()
		var viewport=root.get_texture().get_image()
		var expected=targets[id]
		check(viewport.get_size()==Vector2i(1920,1080) and scroll.get_global_rect().encloses(rect) and root.get_visible_rect().encloses(rect),"in FHD scroll clip "+id)
		check(label.text==expected.name and label.is_visible_in_tree(),"item name "+id)
		check(b.icon!=null and b.icon.resource_path==expected.path and b.icon.get_size()==Vector2(64,64),"actual button texture "+id)
		check(viewport.save_png(evidence.path_join(id+".png"))==OK,"FHD "+id)
		report[id]={"name":label.text,"path":b.icon.resource_path,"rect":[rect.position.x,rect.position.y,rect.size.x,rect.size.y],"width":b.get_theme_constant("icon_max_width")}
	check(report.size()==23 and await saved()==before,"23 items without purchases or save changes")
	var file=FileAccess.open(evidence.path_join("rows.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"  "))
	file.close()
	game.closing=true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	await frames()
	quit(0 if checks.all(func(c):return c.passed) else 1)
