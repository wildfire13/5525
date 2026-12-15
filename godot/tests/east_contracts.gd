extends "res://tests/ui_feedback_20261016.gd"
func run():
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true
	await settle()
	check(game.campaign().board.filter(func(q):return q.to=="east" and q.id.begins_with("astaris-east-")).size()==2,"same town pair")
	await game.act("accept",["astaris-east-0-2","character_yuno"]);await settle()
	game.navigate("map");await settle()
	check(node("StoryObjective").is_visible_in_tree(),"objective pinned")
	await game.act("depart",["east"]);await settle()
	check(node("RouteChoice_short").text.contains("HP") and not node("RouteChoice_safe").disabled,"time and HP")
	check(node("RouteChoice_passage").text.contains("STR15") and not node("RouteChoice_passage").disabled,"guide")
	await click("RouteChoice_passage")
	check(game.campaign().phase=="deployment","guide opens deployment")
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	quit(0 if checks.all(func(c):return c.passed) else 1)
