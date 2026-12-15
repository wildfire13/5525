extends "res://tests/campaign_dispatch.gd"

func click(id):
	var b=game.find_child(id,true,false)
	check(b is Button and b.is_visible_in_tree() and not b.disabled,"enabled "+id)
	if failed:return
	var pos=b.get_global_rect().get_center()
	var motion=InputEventMouseMotion.new()
	motion.position=pos
	motion.global_position=pos
	get_viewport().push_input(motion,true)
	await get_tree().process_frame
	var hit=get_viewport().gui_get_hovered_control()
	check(hit==b or (hit!=null and b.is_ancestor_of(hit)),"hit "+id+" "+str(pos))
	for down in [true,false]:
		var e=InputEventMouseButton.new()
		e.button_index=MOUSE_BUTTON_LEFT
		e.position=pos
		e.global_position=pos
		e.pressed=down
		get_viewport().push_input(e,true)
		await get_tree().process_frame
	await settle()

func run():
	game=preload("res://main.tscn").instantiate()
	add_child(game)
	# Observe the first draw with the notice, before the entrance tween finishes.
	while not game.slot_failed:
		await RenderingServer.frame_post_draw
		if is_instance_valid(game.save_notice) and game.save_notice.visible:break
	var first_text=game.save_notice.caption.text
	var first_rect=game.save_notice.get_global_rect()
	print("FIRST ",first_rect," ",first_text)
	await settle()
	check(game.slot_enabled and not game.slot_failed and get_viewport().size==Vector2i(1920,1080),"normal FHD slot")
	if failed:return
	var banner=game.save_notice
	if desk().parties.size()==1:
		check("アスタリス ／ ミレイの隊（6人）" in banner.caption.text,"single party summary")
		for id in ["Header_dispatch","Splitcharacter_teo","Tabboard","Offerastaris-east-4-0","Accept","Taborders","Moveeast","Focusparty-2","Tabboard","Offerastaris-west-4-1","Accept","Taborders","Movewest","Advance","Event1","Resolve","Event2","Resolve","Advance"]:
			await press(id)
			if failed:return
		check(desk().pending.size()==4 and desk().inbox.size()==2,"two simultaneous arrivals")
		await press("Event4")
		await press("Cancel")
		for id in ["Event4","Resolve","Event6","Resolve"]:await press(id)
		check(desk().inbox.is_empty() and desk().focus=="party-2" and desk().now==58,"both delivered with second party active")
		await game.close_game()
		return
	var second=desk().focus=="party-2"
	var expected="第2隊　ウエス ／ テオの隊（1人）" if second else "第1隊　イース ／ ミレイの隊（5人）"
	check(game.page=="dispatch" and desk().parties[0].location=="east" and desk().parties[1].location=="west","separate towns")
	var slot=OS.get_environment("NATIVE5525_USER_DATA_DIR").path_join("autosave.json")
	var original=JSON.parse_string(FileAccess.get_file_as_string(slot)).state
	check(original.dispatch.focus==desk().focus and original.worldTime==58 and original.completed==5,"restored saved focus and both deliveries")
	await get_tree().create_timer(0.25).timeout
	await capture("resume-"+desk().focus)
	var rect=banner.get_global_rect()
	print("BANNER ",rect," ",banner.caption.text)
	var clear=true
	for id in ["Taborders","Tabboard","Tabgoods","Focusparty-1","Focusparty-2"]:
		var button=game.find_child(id,true,false)
		print(id," ",button.get_global_rect())
		clear=clear and not rect.intersects(button.get_global_rect()) and not first_rect.intersects(button.get_global_rect())
	check(first_text==banner.caption.text and banner.visible and expected in banner.caption.text and "依頼　なし" in banner.caption.text and (not second or "救命" not in banner.caption.text),"only focused summary")
	check(clear and get_viewport().get_visible_rect().encloses(rect),"banner clear of controls")
	if failed:return
	if second:
		await click("Tabboard")
		check(game.dispatch_desk.tab=="board" and desk().focus==original.dispatch.focus,"tab opens immediately")
	await click("Focusparty-1" if second else "Focusparty-2")
	check(desk().focus!=original.dispatch.focus and desk().now==58 and game.campaign().gold==original.gold and game.campaign().completed==5,"switch without repeat settlement")
	await game.close_game()
