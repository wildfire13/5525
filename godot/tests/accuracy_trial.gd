extends SceneTree
func _initialize(): call_deferred("run")

func settled(game) -> bool:
	var deadline=Time.get_ticks_msec()+15000
	while (game.locked or game.presenting or not game.state().has("accuracyTrial")) and Time.get_ticks_msec()<deadline:
		await process_frame
	await process_frame
	return not game.locked and not game.presenting and game.state().has("accuracyTrial")

func run():
	if OS.get_environment("NATIVE5525_USER_DATA_DIR").is_empty():
		quit(2)
		return
	OS.set_environment("NATIVE5525_ACCURACY_TRIAL","1")
	OS.set_environment("NATIVE5525_AUDIO_OFF","1")
	root.size=Vector2i(1920,1080)
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	if not await settled(game): fail(game,"initial load");return
	if game.slot_enabled or not game.campaign().is_empty():fail(game,"save isolation");return
	if game.state().accuracyTrial.policy!="flat":fail(game,"80 flat start");return
	var toggle=game.find_child("AccuracyPolicy",true,false)
	var next=game.find_child("AccuracyNext",true,false)
	if toggle==null or next==null or toggle.size.x<100 or next.size.x<100 or toggle.get_global_rect().intersects(next.get_global_rect()):fail(game,"A/B UI layout");return
	toggle.pressed.emit()
	if not await settled(game) or game.state().accuracyTrial.policy!="situational" or game.state().accuracyTrial.index!=0:fail(game,"B toggle");return
	next=game.find_child("AccuracyNext",true,false)
	next.pressed.emit()
	if not await settled(game) or game.state().accuracyTrial.weather!="fog" or game.state().accuracyTrial.index!=1:fail(game,"case toggle");return
	await game.update({"op":"act","kind":"action_attack","target":"enemy-mage"})
	if not await settled(game) or game.state().accuracyTrial.last[0].percent!=80:fail(game,"fog attack");return
	next=game.find_child("AccuracyNext",true,false)
	next.pressed.emit()
	if not await settled(game) or game.state().accuracyTrial.index!=2:fail(game,"sweep case");return
	await game.select_skill("skill_leg_sweep")
	await process_frame
	await process_frame
	var cost=game.find_child("MissCost",true,false)
	if cost==null or not cost.is_visible_in_tree() or not cost.text.contains("外れてもMP1・1行動"):fail(game,"sweep cost before commit");return
	if not game.hud.right_panel.body_scroll.get_global_rect().encloses(cost.get_global_rect()):fail(game,"cost visible without scrolling");return
	var evidence:=OS.get_environment("ACCURACY_CLARITY_EVIDENCE")
	if not evidence.is_empty():
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(evidence.path_join("03_sweep_before.png"))!=OK:fail(game,"pre-action FHD screenshot");return
	var reply:Dictionary=await game.engine.request({"op":"act","kind":"action_skill","target":"scout","presentation":true})
	if not reply.get("ok",false) or not reply.get("presentation") is Dictionary:fail(game,"native sweep presentation");return
	var frame:Dictionary=reply.presentation
	if frame.get("skill_id")!="skill_leg_sweep" or not frame.get("resolved_status",[]).any(func(row):return row.unit_id=="enemy-mage"):fail(game,"native target resolves enemy");return
	game.invalidate_preview()
	game.data=reply
	game.render()
	await process_frame
	await process_frame
	var label=game.find_child("SweepEffectTargets",true,false)
	if label==null or not label.is_visible_in_tree() or not label.text.contains("敵魔法使い") or label.text.contains("ニカ"):fail(game,"sweep shows enemy rather than actor");return
	if not game.hud.right_panel.body_scroll.get_global_rect().encloses(label.get_global_rect()):fail(game,"sweep target fits FHD");return
	if not evidence.is_empty():
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(evidence.path_join("04_sweep_target.png"))!=OK:fail(game,"sweep FHD screenshot");return
	await game.engine.request({"op":"presentation_finish","id":frame.id})
	print("PASS_ACCURACY_TRIAL_GODOT_MAIN_SCENE")
	await game.close_game()

func fail(game,stage):
	push_error("Accuracy trial UI: "+stage)
	if is_instance_valid(game.engine):game.engine.close_engine()
	quit(1)
