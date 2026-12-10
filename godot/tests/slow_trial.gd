extends SceneTree

func _initialize():
	call_deferred("run")

func run():
	if OS.get_environment("NATIVE5525_USER_DATA_DIR").is_empty():
		quit(1)
		return
	var scene=load("res://trials/slow_trial.tscn")
	var app=scene.instantiate()
	root.add_child(app)
	var panel=app.get_node("Comparison")
	for d in [0,1,2]:
		click(panel,"Duration%d"%d)
		for i in 4:
			click(panel,"Advance")
		var expected=[["敵","斥候","敵","斥候"],["斥候","敵","斥候","敵"],["斥候","敵","斥候","斥候"]][d]
		if Array(panel.timeline(4).turns)!=expected:
			return fail("turn order %d"%d)
		if d==2 and panel.timeline(4).remaining!=1:
			return fail("duration before reload")
	root.remove_child(app)
	app.free()
	app=scene.instantiate()
	root.add_child(app)
	panel=app.get_node("Comparison")
	if panel.steps!=4 or panel.duration!=2 or panel.ended:
		return fail("reload")
	await process_frame
	await RenderingServer.frame_post_draw
	var image=root.get_texture().get_image()
	if image.get_size()!=Vector2i(1920,1080) or image.save_png(OS.get_environment("UIUX_REVIEW_EVIDENCE").path_join("slow-comparison.png"))!=OK:
		return fail("FHD capture")
	click(panel,"Advance")
	if panel.timeline(5).remaining!=0 or panel.timeline(5).turns[-1]!="敵":
		return fail("enemy acted and slow expired")
	click(panel,"Duration2")
	click(panel,"EndBattle")
	click(panel,"NextBattle")
	if panel.timeline(0).remaining!=0 or panel.timeline(1).turns[0]!="敵":
		return fail("clear at battle end")
	print("PASS_SLOW_DURATION_0_1_2_RELOAD_EXPIRY_NEXT_BATTLE")
	quit()

func click(panel,id):
	panel.find_child(id,true,false).pressed.emit()

func fail(stage):
	push_error(stage)
	quit(1)
