extends "res://tests/ap_ui.gd"

func tap(pos, double:=false, drag:=false):
	var at=game.board.global_position+game.board.project_cell(pos)
	for down in [true,false]:
		var event=InputEventMouseButton.new()
		event.position=at+Vector2(28,0) if drag and not down else at
		event.global_position=event.position
		event.button_index=MOUSE_BUTTON_LEFT
		event.pressed=down
		event.double_click=double
		root.push_input(event,true)

func run():
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	game.preferences.confirm_battle_action=true
	var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/ap_ui_fixtures.cjs")
	check(not game.reclick_trial,"standard startup does not arm pointer confirmation")
	for attack in [true,false]:
		await load_case(f.repeatAttack if attack else f.repeat)
		var kind="action_attack" if attack else "action_move"
		game.hud.buttons[kind].pressed.emit();await settle()
		var target=game.data.choices[kind][0]
		var pos=int(game.hud.unit(target).pos) if attack else int(target)
		tap(pos);await settle();tap(pos);await settle()
		check(game.preview_ready and game.data.ap.current==2,"default retains explicit confirmation "+kind)
		game.reclick_trial=true
		tap(pos);tap(pos,true);await settle()
		check(game.data.ap.current==2 and game.reclick_stamp.is_empty(),"rapid repeat does not commit "+kind)
		tap(pos);await settle()
		await create_timer(.4).timeout
		check(game.data.ap.current==2 and not game.reclick_stamp.is_empty(),"drag starts with an armed forecast "+kind)
		tap(pos,false,true);await settle()
		check(game.data.ap.current==2,"drag does not spend "+kind)
		game.cancel();await settle()
		check(game.reclick_stamp.is_empty(),"cancel clears gesture")
		game.hud.buttons[kind].pressed.emit();await settle()
		tap(pos);await settle()
		check(game.preview_ready and not game.reclick_stamp.is_empty(),"armed fresh preview "+kind)
		await create_timer(.4).timeout
		tap(pos);tap(pos,true);await settle()
		check(game.data.ap.current==1 and game.hud.action_menu,"one cost and AP2 new choice "+kind)
		game.reclick_trial=false
	game.closing=true;game.invalidate_preview();await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	quit(0 if checks.all(func(c):return c.passed) else 1)
