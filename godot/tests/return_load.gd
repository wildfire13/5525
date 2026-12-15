extends "res://tests/ui_feedback_20261016.gd"
const LoadView=preload("res://party_load.gd")
const Panels=preload("res://campaign_panels.gd")

func capture(label):
	if DisplayServer.get_name()=="headless" or evidence.is_empty():return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(evidence.path_join(label+".png"))

func run():
	create_timer(90).timeout.connect(func():quit(2))
	root.size=Vector2i(1920,1080)
	var output=[]
	var code=OS.execute(OS.get_environment("NATIVE5525_NODE"),[ProjectSettings.globalize_path("res://tests/return_load.cjs")],output)
	if code!=0:quit(2);return
	var cases=JSON.parse_string("".join(output))
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true
	for key in ["one","two","restored"]:
		var fixture=cases[key]
		var reply=await game.update({"op":"campaign_load","data":fixture.save})
		check(reply.ok,key+" validated")
		game.destination="east";game.navigate("map");await settle()
		for id in fixture.loads:
			var expected=fixture.loads[id]
			var actual=LoadView.for_member(game.campaign(),id)
			check(is_equal_approx(actual.total,expected.total) and is_equal_approx(actual.share,expected.fallenShare),key+" "+id+" matches native")
		await capture(key)
		if key=="one":check("12.5 / 10" in node("DepartureOverloadedMembers").text,"fractional map total")
		game.navigate("character");await settle()
		await capture(key+"-roster")
		var rio=LoadView.for_member(game.campaign(),"character_rio")
		var caption=LoadView.caption(rio.total,10,rio.share,"\n")
		var card=node("RosterMember_character_rio")
		check(card.find_children("*","Label",true,false).any(func(label):return label.text==caption and card.get_global_rect().encloses(label.get_global_rect())),key+" visible roster")
		check(("搬送" in caption)==(key!="restored"),key+" share visibility")
		check(game.campaign().board.all(func(q):return "（仮）" not in q.name and "（仮）" not in q.get("client","")),"clean quest labels")
		game.mock_shell.toggle_character();await settle()
		if key=="one":
			await game.act("depart",["east","convoy"]);await game.act("travel",["safe"]);await settle()
			await capture("deployment")
			node("PartyFace_character_rio").pressed.emit();await settle()
			check(game.footer_party_button.text=="配置に戻る","board return")
			await capture("inspection")
			game.footer_party_button.pressed.emit();await settle()
			await game.act("begin");await settle()
			await capture("battle")
			var guide=game.tutorial_guide
			var original=game.preferences.confirm_battle_action
			game.preferences.confirm_battle_action=false
			check("防御は即発動" in guide._current_step({"phase":"battle"}).text,"default guide")
			game.preferences.confirm_battle_action=true
			check("『実行』" in guide._current_step({"phase":"battle"}).text,"confirmation guide")
			game.preferences.confirm_battle_action=original
	var targets=[{"until":22},{"until":18}]
	check(Panels.rescue_margin([],22)=="","healthy")
	check("余裕2時間" in Panels.rescue_margin(targets,16),"positive")
	check("期限ちょうど" in Panels.rescue_margin(targets,18),"inclusive")
	check("4時間超過" in Panels.rescue_margin(targets,22),"overdue")
	await game.update({"op":"campaign_load","data":cases.victory.save})
	await game.act("finishBattle");await settle()
	check(node("ResultRescueDeadline")!=null,"rescue deadline first")
	await capture("victory")
	node("ResultRescueRoute").pressed.emit();await settle()
	check(game.modal_open(),"return option opens care comparison in camp")
	await capture("care")
	game.dialog.close();await settle()
	await game.update({"op":"campaign_load","data":cases.delivery.save});await settle()
	check(node("ResultRescueDeadline")!=null and node("ResultRescueRoute").get_index()==0,"delivery prioritizes rescue")
	check(game.results_view.body.find_children("ResultGain_*","Label",true,false).is_empty(),"zero EXP omitted")
	await capture("delivery")
	node("ResultRescueRoute").pressed.emit();await settle()
	check(game.page=="map" and game.destination=="astaris","delivery opens home route")
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine()
	game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)
