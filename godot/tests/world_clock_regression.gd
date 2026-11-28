extends "res://tests/mock_journey_integration.gd"

func run():
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty() or game.loading_screen.active:await process_frame
	var clock=game.mock_shell.clock
	game.preferences.reduced_motion=false
	check(clock.target_hour==0 and clock.shown_hour==0,"new game at midnight")
	await game.act("depart",["east","convoy"])
	await game.update({"op":"campaign","action":"forecast","args":["short"]})
	check(clock.motion==null,"route estimate does not wind clock")
	await game.act("travel",["short"])
	check(clock.target_hour==game.campaign().worldTime and clock.target_hour>0 and clock.motion!=null,"travel starts clock after deployment transition")
	check(clock.is_visible_in_tree() and game.top.is_ancestor_of(clock),"same dial in battle header")
	game.checks_fast=true
	await game.act("begin",[])
	await synthetic_victory()
	var save=(await game.engine.request({"op":"campaign_save"})).data
	save.state.worldTime=23
	game.checks_fast=false
	await game.update({"op":"campaign_load","data":save})
	check(clock.shown_hour==23 and clock.text=="夜 23:00","load sets evening immediately")
	await game.act("rest",[])
	game.render()
	await create_timer(0.15).timeout
	check(clock.shown_hour>23 and clock.shown_hour<25 and clock.is_visible_in_tree(),"rest winds forward through header rebuild")
	await capture("clock-rest")
	await create_timer(1.1).timeout
	check(is_equal_approx(clock.shown_hour,25) and clock.text=="夜 01:00","rest crosses midnight clockwise")
	var elapsed=game.find_child("CampaignElapsedTime",true,false)
	check(elapsed.get_global_rect().end.x<=clock.global_position.x and clock.get_global_rect().end.x<=game.find_child("HeaderLocation",true,false).global_position.x,"FHD header fits between elapsed and location")
	await game.update({"op":"campaign_load","data":save})
	game.preferences.reduced_motion=true
	await game.act("rest",[])
	check(clock.shown_hour==25 and not clock.motion.is_running(),"reduced motion applies two hours immediately")
	game.closing=true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
