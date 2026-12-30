extends "res://tests/battle_immediate_input.gd"
## Real viewport input, production preview/commit and the owned Node bridge.
## The observer records accepted requests without supplying responses.
var requests: Array=[]
var order: Array=[]
var active=false

func observe_request(op: String,_context) -> Callable:
	if active:
		requests.append(op)
		if op=="presentation_next":order.append("ack")
	return Callable()

func burst(kind: String):
	await restore("chain")
	game.checks_fast=false
	var panel=game.hud.left_panel
	var defend=game.hud.buttons.action_defend.get_global_rect().get_center()
	var target=defend
	if kind=="action_attack":
		press_command(kind)
		await settle()
		target=point(34)
	requests.clear();order.clear();active=true
	send(target);send(target)
	var last=-1
	var stayed=true
	var deadline=Time.get_ticks_msec()+16000
	var seen=false
	var unique=true
	var effects={}
	var misses={}
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if not game.presenting:
			if seen and not game.locked:break
			continue
		seen=true
		stayed=stayed and panel==game.hud.left_panel and panel.is_visible_in_tree() and game.hud.buttons.action_move.disabled and game.hud.buttons.action_defend.disabled
		var p=game.data.presentation
		if p.index!=last:
			order.append(str(p.actor_id)+"/"+p.phase)
			last=p.index
			send(target);send(defend)
			var key=InputEventKey.new()
			key.keycode=KEY_ENTER;key.ctrl_pressed=true;key.pressed=true;key.echo=true
			root.push_input(key,true)
			key.pressed=false;key.echo=false;root.push_input(key,true)
		var fx=game.board.skill_effects
		for row in fx.results:
			if row.text!="MISS":continue
			# Each actor strikes once and has a distinct target cell in this fixture.
			unique=unique and (not misses.has(row.cell) or is_same(misses[row.cell],row))
			misses[row.cell]=row
		if p.phase=="hurt":
			var amount=str(int(p.to-p.from))
			var cell=game.hud.unit(p.unit_id).pos
			var matches=fx.results.filter(func(r):return r.cell==cell and r.text.ends_with(amount))
			if not matches.is_empty():
				unique=unique and matches.size()==1 and (not effects.has(last) or is_same(effects[last],matches[0]))
				effects[last]=matches[0]
	active=false
	print("TRACE ",kind," ",requests," ",order)
	check(kind,seen and stayed,"same disabled panel throughout both actions")
	check(kind,requests.filter(func(op):return op.begins_with("act.")).size()==1 and requests.has("act."+kind),"one native act despite double input and repeats")
	if kind=="action_attack":check(kind,requests.find("preview") in range(requests.find("act."+kind)),"attack validated before execution")
	var end=order.find("character_rio/settled")
	check(kind,end>=0 and order.find("ack")==end+1 and order.find("enemy-guard/action")==end+2 and order.count("ack")==2,"enemy starts after settled ACK, one ACK per action")
	check(kind,unique and effects.size()+misses.size()==(2 if kind=="action_attack" else 1) and effects.size()==order.filter(func(s):return s.ends_with("/hurt")).size(),"one floating amount or MISS per strike")
	check(kind,game.state().actor=="character_mirei" and panel==game.hud.left_panel and not game.hud.buttons.action_move.disabled,"next ally ready on first frame")
	press_command("action_move")
	check(kind,game.command=="action_move" and not game.hud.action_menu,"first eligible click accepted")
	game.checks_fast=true
	await settle()

func multi(c: Dictionary,one: bool):
	fixtures.multi=c.save
	await restore("multi")
	await game.select_skill(c.expected.skill_id)
	await settle()
	requests.clear();active=true
	var ids=c.request.target
	send(point(game.hud.unit(ids[0]).pos))
	await settle()
	check("multi",not requests.has("act.action_skill") and game.chosen.size()==1,"first target alone never auto-submits")
	if one:
		var buttons=game.battle_actions.find_children("*","Button",true,false).filter(func(b):return b.is_visible_in_tree() and b.text=="1人で実行" and not b.disabled)
		check("multi",buttons.size()==1 and game.can_commit(),"optional single recipient can be confirmed")
		if buttons.size()==1:send(buttons[0].get_global_rect().get_center())
	else:
		send(point(game.hud.unit(ids[1]).pos))
	await settle()
	active=false
	print("MULTI ",c.expected.skill_id," ",one," ",requests)
	check("multi",requests.count("act.action_skill")==1 and requests.has("preview"),"exactly one skill after valid selection")
	if c.expected.skill_id=="skill_defense_line":
		var covers=game.hud.unit(c.expected.actor_id).get("covers",[])
		check("multi",covers.size()==ids.size() and ids.all(func(id):return covers.has(id)),"exact selected allies protected")

func run():
	create_timer(150).timeout.connect(func():print("FAIL watchdog");quit(2))
	root.size=Vector2i(1920,1080)
	fixtures=fixture("battle_review_fixtures")
	fixtures.chain=fixtures.finish.duplicate(true)
	for u in fixtures.chain.state.battle.units:
		if u.id=="enemy-guard":u.hp=u.max;u.next=2
		if u.id=="character_mirei":u.next=5
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	await settle()
	var previous=game.engine.click_observer
	game.engine.click_observer=observe_request
	await burst("action_defend")
	await burst("action_attack")
	var cases=preload("res://tests/ui_current_fixture.gd").generate("res://tests/vfx_expansion_fixtures.cjs").cases
	await multi(cases.defenseLine_one,true)
	await multi(cases.defenseLine,false)
	await multi(cases.splitShot,false)
	game.engine.click_observer=previous
	game.closing=true
	await game.audio.finish_audio()
	game.engine.close_engine()
	game.queue_free()
	await process_frame
	print("BATCH INPUT ",checks.size()," FAILED ",failures.size())
	quit(0 if failures.is_empty() else 1)
