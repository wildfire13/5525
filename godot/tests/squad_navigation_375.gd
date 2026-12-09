extends SceneTree
## Run each of the HQ and East isolated trial fixtures at 1920x1080.
var scene
var failures := 0
var evidence := OS.get_environment("NATIVE5525_UI_EVIDENCE")

func _initialize():
	call_deferred("run")

func wait_until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec()+20000
	while not condition.call() and Time.get_ticks_msec()<deadline:
		await process_frame
	return condition.call()

func check(ok: bool, label: String):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok:failures+=1

func click(button: Button):
	check(button.is_visible_in_tree() and not button.disabled,"available "+str(button.name))
	if button.is_visible_in_tree() and not button.disabled:button.pressed.emit()
	await process_frame
	await wait_until(func():return not scene.busy)
	for i in range(3):await process_frame

func shot(name: String):
	if evidence.is_empty() or DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(evidence.path_join(name+".png"))

func check_active_two(label: String):
	check(scene.active_squad==2 and scene.overview.visible and scene.active_buttons[1].text.begins_with("【操作中】") and scene.active_buttons[1].has_focus(),label)

func run():
	scene=load("res://trials/squad_dispatch.tscn").instantiate()
	root.add_child(scene)
	if not await wait_until(func():return not scene.current.is_empty() and not scene.busy):
		check(false,"fixture read")
		quit(1)
		return
	if DisplayServer.get_name()!="headless":check(root.size==Vector2i(1920,1080),"FHD framebuffer")
	var east: bool=scene.current.squads[0].location=="east"
	check(scene.overview.visible and not is_instance_valid(scene.board_game),"boots into dispatch HQ")
	await click(scene.active_buttons[1])
	if east:
		check(scene.handoff_row.is_visible_in_tree(),"same-town transfer offered before settlement")
		await click(scene.orders[0].action)
		check(scene.active_squad==2 and scene.selected==1 and scene.title.text.begins_with("別隊の対応"),"detail names the other squad without switching")
		await shot("375_east_interrupt")
		await click(scene.back)
		check_active_two("cancel returns to original squad")
		var member_id: String=scene.handoff_from.get_item_metadata(scene.handoff_from.selected).member
		var count_before := 0
		for m in scene.current.squads[0].members:
			if m.id==member_id:count_before=int(m.inventory.get("potion",0))
		await click(scene.handoff_send)
		var count_after := -1
		for m in scene.current.squads[0].members:
			if m.id==member_id:count_after=int(m.inventory.get("potion",0))
		check(count_before>0 and count_after==count_before-1 and scene.active_squad==2,"same-town transfer actually moves one potion without switching")
		await click(scene.orders[0].action)
		await click(scene.choices[0])
		check_active_two("settling the other squad returns to original squad")
		var result1=scene.current.squads[0].result
		check(result1 is Dictionary and result1.outcome=="late" and int(result1.gold)==117,"squad 1 settled with expected late outcome and 117G")
		await click(scene.orders[1].action)
		await click(scene.choices[0])
		var result2=scene.current.squads[1].result
		check(result2 is Dictionary and result2.outcome=="success" and int(result2.gold)==150 and not scene.handoff_row.is_visible_in_tree(),"both settled and transfer row hidden")
		await shot("375_east_done")
	else:
		await shot("375_hq_start")
		await click(scene.town_entry)
		check(is_instance_valid(scene.board_game) and scene.active_squad==2,"town remains available via explicit HQ button")
		if is_instance_valid(scene.board_game):
			await wait_until(func():return not scene.board_game.data.is_empty() and not scene.board_game.locked)
			scene.board_game.dispatch_requested.call()
			await wait_until(func():return not is_instance_valid(scene.board_game))
		check_active_two("town return keeps selected squad")
		await click(scene.resume)
		await click(scene.orders[0].action)
		await click(scene.choices[0])
		check_active_two("dispatching other squad returns to original squad")
		await shot("375_hq_return")
		await click(scene.orders[1].action)
		await click(scene.choices[0])
		await click(scene.resume)
		check(scene.current.squads[0].status=="deployment","other squad reaches deployment")
		if scene.current.squads[0].status=="deployment":
			await click(scene.orders[0].action)
			check(is_instance_valid(scene.board_game) and scene.board_game.embedded_engine.squad==1 and scene.active_squad==2,"other squad board opens without changing HQ selection")
			if is_instance_valid(scene.board_game):
				await wait_until(func():return not scene.board_game.data.is_empty() and not scene.board_game.locked)
				scene.board_game.embedded_engine.request_leave()
				await wait_until(func():return not is_instance_valid(scene.board_game))
			check_active_two("leaving other squad board returns to original squad")
	scene.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
