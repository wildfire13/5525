extends "res://tests/battle_review_regression.gd"

var clicks := 0
var initial_panel: Control

func send(at: Vector2, button:=MOUSE_BUTTON_LEFT):
	clicks+=1
	for down in [true,false]:
		var event=InputEventMouseButton.new()
		event.position=at
		event.global_position=at
		event.button_index=button
		event.pressed=down
		root.push_input(event,true)

func point(cell: int) -> Vector2:
	return game.board.global_position+game.board.project_cell(cell)

func press_command(kind: String):
	send(game.hud.buttons[kind].get_global_rect().get_center())

func fixture(script: String) -> Dictionary:
	var out=[]
	var rc=OS.execute(OS.get_environment("NATIVE5525_NODE"),PackedStringArray([ProjectSettings.globalize_path("res://tests/"+script+".cjs")]),out)
	if rc!=0:quit(2);return {}
	return JSON.parse_string("".join(out))

func measure(kind: String):
	await restore("timed")
	game.checks_fast=false
	initial_panel=game.hud.left_panel
	clicks=0
	var before=int(game.state().actions)
	var start=Time.get_ticks_usec()
	press_command(kind)
	if kind=="action_attack":
		await settle()
		var enemy=game.hud.unit(game.data.choices.action_attack[0])
		var motion=InputEventMouseMotion.new()
		motion.position=point(enemy.pos)
		root.push_input(motion,true)
		await settle()
		check(kind,game.board.hover_caption.contains("命中"),"hover forecasts before activation")
		start=Time.get_ticks_usec()
		send(point(enemy.pos))
	var saw_phase=false
	var stayed=true
	var deadline=start+15000000
	while Time.get_ticks_usec()<deadline:
		await process_frame
		if game.presenting:
			saw_phase=true
			stayed=stayed and game.hud.left_panel==initial_panel and initial_panel.visible and game.hud.buttons.action_attack.disabled
		elif saw_phase and not game.locked:break
	var ready=Time.get_ticks_usec()
	check(kind,saw_phase and stayed and game.state().actions>before,"panel persistent, action resolved")
	check(kind,clicks==(1 if kind=="action_defend" else 2),"click count "+str(clicks))
	var frame=Engine.get_process_frames()
	var control=game.hud.buttons.action_move
	check(kind,control.is_visible_in_tree() and not control.disabled,"move enabled on first available frame")
	var sent=Time.get_ticks_usec()
	press_command("action_move")
	check(kind,game.command=="action_move" and not game.hud.action_menu,"first-frame click accepted")
	print("TIMING ",kind," total_us=",ready-start," dispatch_us=",sent-ready," extra_frames=",Engine.get_process_frames()-frame)
	game.checks_fast=true
	await settle()
	game.cancel()
	await settle()

func run():
	create_timer(120).timeout.connect(func():print("FAIL watchdog");quit(2))
	root.size=Vector2i(1920,1080)
	fixtures=fixture("battle_review_fixtures")
	fixtures.guard=fixture("inventory_battle_fixtures").guard
	fixtures.timed=fixtures.finish.duplicate(true)
	for u in fixtures.timed.state.battle.units:
		if u.side=="enemy" and u.hp>0:
			u.hp=u.max
			u.next=1000
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.audio.fast_mode=true
	game.checks_fast=true
	await settle()
	var toggle=game.find_child("BattleConfirmationSwitch",true,false)
	check("settings",toggle!=null and not toggle.button_pressed,"instant by default in fresh profile")
	await measure("action_defend")
	await measure("action_attack")
	await restore()
	var initial=await snapshot()
	press_command("action_move")
	await settle()
	var yaw=game.board.camera_yaw
	var event=InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_RIGHT
	event.position=point(24)
	event.pressed=true
	root.push_input(event,true)
	var motion=InputEventMouseMotion.new()
	motion.relative=Vector2(28,0)
	motion.position=event.position+motion.relative
	motion.button_mask=MOUSE_BUTTON_MASK_RIGHT
	root.push_input(motion,true)
	event.position=motion.position
	event.pressed=false
	root.push_input(event,true)
	await settle()
	check("orbit",game.board.camera_yaw!=yaw and not game.hud.action_menu and await snapshot()==initial,"right drag rotates without cancelling")
	game.board.camera_yaw=yaw
	game.board.update_camera()
	send(point(game.hud.acting().pos))
	await settle()
	check("move",not game.hud.action_menu and await snapshot()==initial,"invalid destination does not commit")
	send(point(24),MOUSE_BUTTON_RIGHT)
	await settle()
	check("cancel",game.hud.action_menu and await snapshot()==initial,"right-click cancels without acting")
	press_command("action_attack")
	await settle()
	await escape()
	check("cancel",game.hud.action_menu and await snapshot()==initial,"Escape cancels without acting")
	press_command("action_move")
	await settle()
	var dest=int(game.data.choices.action_move[0])
	send(point(dest))
	await settle()
	check("move",game.hud.unit("character_merina").pos==dest,"one destination click moves")
	await restore()
	game.choose_command("action_skill")
	await settle()
	var ally=game.hud.unit("character_mirei")
	var hp=ally.hp
	send(point(ally.pos))
	await settle()
	check("skill",game.hud.unit(ally.id).hp>hp,"healing skill applied")
	await restore("guard")
	press_command("items")
	await settle()
	var potion=game.find_child("BattleItem_potion",true,false)
	if potion!=null:
		potion.pressed.emit()
		await settle()
		var target=game.hud.acting()
		send(point(target.pos))
		await settle()
		check("item",game.hud.unit(target.id).hp>target.hp,"potion applied once")
	else:check("item",false,"missing potion")
	toggle.button_pressed=true
	await settle()
	check("settings",preload("res://ui_preferences.gd").new().confirm_battle_action,"confirmation persists to disk")
	await restore("timed")
	initial=await snapshot()
	press_command("action_defend")
	await settle()
	check("consent",game.can_commit() and await snapshot()==initial,"defend waits for confirmation")
	game.cancel()
	await settle()
	press_command("action_attack")
	await settle()
	send(point(game.hud.unit(game.data.choices.action_attack[0]).pos))
	await settle()
	check("consent",game.can_commit() and await snapshot()==initial,"attack waits for confirmation")
	toggle.button_pressed=false
	await settle()
	check("settings",not game.can_commit() and await snapshot()==initial,"switch does not submit a pending action")
	game.closing=true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
