extends SceneTree
## Canonical Presentation frames replayed through the real board. No game rules
## or production RNG are replaced; see skill_effect_fixtures.cjs for boundaries.
var game
var board
var checks: Array=[]
var observations: Array=[]
var evidence=OS.get_environment("SKILL_EFFECT_QA_ROOT")
func _initialize():call_deferred("run")
func check(ok: bool,label: String):
	checks.append({"passed":ok,"label":label});print(("PASS " if ok else "FAIL ")+label)
func unit(state: Dictionary,id) -> Dictionary:
	for row in state.get("units",[]):
		if row.id==id:return row
	return {}
func load_frame(fixture: Dictionary,frame: Dictionary,index: int):
	var d=game.data.duplicate(true)
	d.state=frame.state.duplicate(true);d.presentation=frame.presentation.duplicate(true)
	d.ranges=fixture.geometry.ranges.duplicate(true) if index==0 else {"action_skill":[]}
	d.choices=fixture.geometry.choices.duplicate(true) if index==0 else {"action_skill":[]}
	d.stampAreas=fixture.geometry.stampAreas.duplicate(true) if index==0 else {}
	board.update_state(d,{},"action_attack","",[])
func expect_event(fixture: Dictionary,frame: Dictionary,context: Dictionary) -> Dictionary:
	var p=frame.presentation;var actor=unit(frame.state,p.actor_id)
	if p.phase=="action":
		var skill=p.get("skill_id","") if p.kind=="action_skill" else p.kind
		if skill not in ["skill_leg_sweep","skill_heal","skill_stamp","action_attack","action_defend","skill_snipe"]:return {}
		var cells=fixture.expected.cells.map(func(value):return int(value)) if skill in ["skill_leg_sweep","skill_stamp"] else []
		return {"skill_id":skill,"phase":"action","origin":actor.pos,"cells":cells}
	if p.phase in ["hurt","heal"]:
		var hit={}
		for item in fixture.expected.impacts:
			if item.action_id==p.action_id and item.unit_id==p.unit_id and item.phase==p.phase:hit=item;break
		if hit.is_empty():return {}
		return {"skill_id":"skill_heal" if p.phase=="heal" else str(context.get("skill_id")) if context.get("skill_id") in ["skill_stamp","skill_snipe"] and context.get("action_id")==p.action_id else "impact","phase":p.phase,"recipient":unit(frame.state,p.unit_id).pos,"guarding":hit.guarding,"redirected":hit.redirected}
	return {}
func expected_vfx_duration(event: Dictionary) -> float:
	if event.get("skill_id")=="skill_snipe":return .24 if event.get("phase")=="hurt" else .32
	if event.get("skill_id")=="skill_leg_sweep" and event.get("phase")=="action":return .76
	if event.get("skill_id")=="skill_heal":return .36 if event.get("phase")=="action" else .58
	if event.get("skill_id")=="action_defend" and event.get("kind")=="action_defend" and event.get("phase")=="action":return .58
	if event.get("skill_id")=="skill_stamp":return .34 if event.get("phase")=="action" else .24
	if event.get("skill_id")=="action_attack" and event.get("phase")=="action":return .30
	if event.get("phase")=="hurt" and (event.get("guarding",false) or event.get("redirected",false)):return .3
	if event.get("phase")=="hurt" and event.get("skill_id")=="impact":return .20
	return .3 if event.get("phase")=="heal" else .42
func replay(name: String,fixture: Dictionary):
	board.reset_animation();board.effect_action.clear();board.last_animated_phase=""
	var context={};var active_count=0;var casts=0;var hurts=0;var heals=0
	var initial=fixture.duplicate(true)
	for index in range(fixture.frames.size()):
		var frame=fixture.frames[index];var p=frame.presentation
		load_frame(fixture,frame,index)
		var before=board.data.duplicate(true)
		var expected=expect_event(fixture,frame,context)
		var duration=board.animate(p);var snap=board.skill_effects.snapshot()
		var tag=name+"/"+str(index)+"/"+p.phase
		var wants=not expected.is_empty()
		if name=="stamp" and p.phase=="hurt":
			var victim=board.actors[p.unit_id].get("sheet")
			check(victim!=null and victim.hold_left>0,tag+" each area hit stops its own recipient")
			victim._process(.04)
			victim._process(.15)
		if name in ["guard","stampMiss","porterBreakthrough"]:
			check(board.actors.values().all(func(nodes):return not nodes.has("sheet") or nodes.sheet.hold_left==0),tag+" no contact on guard, empty cast or movement")
		check(snap.active==wants,tag+" canonical phase alone determines effect activation")
		if p.phase=="action":context=board.effect_action.duplicate(true)
		if wants:
			active_count+=1
			if p.phase=="action":casts+=1
			if p.phase=="hurt":hurts+=1
			if p.phase=="heal":heals+=1
			for key in expected:
				check(snap.event.get(key)==expected[key],tag+" exact "+key+" "+str(expected[key]))
			check(is_equal_approx(snap.duration,expected_vfx_duration(snap.event)) and snap.elapsed==0,tag+" single fresh event uses documented production profile timing")
			if p.phase=="action" and p.kind=="action_attack":
				var cell=unit(frame.state,p.target).get("pos",-1)
				check(snap.event.recipient==cell and not snap.event.get("guarding",false) and not snap.event.get("redirected",false),tag+" neutral attack follows its current target, no success claim")
			board.skill_effects._process(.1)
			var advanced=board.skill_effects.snapshot()
			check(board.animate(p)==0 and board.skill_effects.snapshot()==advanced,tag+" duplicate packet neither replays nor resets elapsed time")
			board.skill_effects._process(1)
			check(not board.skill_effects.snapshot().active,tag+" automatically clears at duration")
		if p.phase in ["action","hurt","heal","move"]:
			var expected_duration=expected_vfx_duration(snap.event) if wants else (.32 if p.get("jump",false) else .24) if p.phase=="move" else .42
			if p.phase=="action" and p.kind=="action_move":expected_duration=.22
			check(is_equal_approx(duration,expected_duration),tag+" acknowledgement uses documented visual profile; move/jump timing unchanged")
		check(board.data==before,tag+" replay leaves canonical packet and state untouched")
		observations.append({"case":name,"phase":p.duplicate(true),"snapshot":snap,"duration":duration})
	check(fixture==initial,name+" source state, save boundary, geometry and expected RNG observations unchanged")
	if name.begins_with("sweep"):
		check(casts==1 and hurts==0 and heals==0,name+" sweep never fabricates HP damage or healing; resolved status is separate")
	if name=="stampMiss":check(casts==1 and hurts==0,name+" empty stamp has ground cast only")
	if name=="healFull":check(active_count==0,name+" invalid full-HP heal produces no presentation or effect")
	if name=="stampNextActor":check(board.data.stampAreas.is_empty() and hurts==fixture.expected.impacts.size(),name+" remembered stamp survives canonical geometry disappearing after first packet")
	if name=="guard":check(casts==1 and hurts==0,name+" guard shows posture only")
	board.reset_animation()
	check(not board.skill_effects.snapshot().active,name+" explicit reset has no residual effect")
func contact_boundaries(fixture: Dictionary):
	var attack=fixture.frames[0]
	var hurt=fixture.frames[1]
	var end=fixture.frames.back()
	load_frame(fixture,attack,0)
	board.animate(attack.presentation)
	var source=board.actors[attack.presentation.actor_id].sheet
	source._process(.6)
	check(source.awaiting_result and source.sprite.texture==source.frames.get_frame_texture("attack",5),"normal strike stays extended through delayed acknowledgement")
	load_frame(fixture,hurt,1)
	board.animate(hurt.presentation)
	var recipient=board.actors[hurt.presentation.unit_id].sheet
	check(not source.awaiting_result and source.hold_left>0 and recipient.hold_left>0 and recipient.sprite.offset.x!=0,"accepted damage holds both sheets and moves only the actual hurt sprite")
	var age=recipient.age
	recipient._process(.02)
	var remaining=recipient.hold_left
	check(recipient.age==age and remaining>0 and board.animate(hurt.presentation)==0 and recipient.hold_left==remaining,"duplicate packet cannot extend the local stop")
	source._process(.13)
	check(source.sprite.texture==source.frames.get_frame_texture("attack",5),"slow first hurt frame still displays the contact pose")
	recipient._process(.02)
	recipient._process(.10)
	check(recipient.age>age and recipient.sprite.offset.x==0,"recoil settles inside the existing hurt interval")
	load_frame(fixture,end,2)
	board.animate(end.presentation)
	load_frame(fixture,attack,0)
	board.animate(attack.presentation)
	load_frame(fixture,end,2)
	board.animate(end.presentation)
	check(not source.awaiting_result and source.hold_left==0 and recipient.hold_left==0,"no damage packet releases strike without a stop")
	load_frame(fixture,attack,0)
	board.animate(attack.presentation)
	board.cancel_contacts()
	check(not source.awaiting_result and source.sprite.offset==Vector2.ZERO,"interrupted presentation releases the strike")
	load_frame(fixture,hurt,1)
	board.animate(hurt.presentation)
	board.hide()
	check(recipient.sprite.offset==Vector2.ZERO and recipient.hold_left==0,"hiding board clears active recoil")
	board.show()
	board.deployment_ui=game
	load_frame(fixture,attack,0)
	board.animate(attack.presentation)
	load_frame(fixture,hurt,1)
	board.animate(hurt.presentation)
	var reduced=board.actors[hurt.presentation.unit_id]
	check(not reduced.has("sheet") and reduced.sprite.offset==Vector2.ZERO,"reduced motion has no sheet stop or displacement")
	board.deployment_ui=null
	load_frame(fixture,attack,0)
	board.animate(attack.presentation)
	var missing=hurt.duplicate(true)
	missing.state.units=missing.state.units.filter(func(u):return u.id!=hurt.presentation.unit_id)
	load_frame(fixture,missing,1)
	check(board.animate(missing.presentation)==0 and not board.actors.has(hurt.presentation.unit_id),"removed recipient produces no contact or extra wait")
	board.reset_animation()

func boundaries(fixture: Dictionary):
	var action=fixture.frames[0]
	for key in ["id","index"]:
		load_frame(fixture,action,0);var wrong=action.presentation.duplicate(true);wrong[key]=int(wrong[key])+100
		check(board.effect_event(wrong).is_empty(),"stale native "+key+" rejected")
	load_frame(fixture,action,0);board.animate(action.presentation)
	var next=fixture.frames.filter(func(f):return f.presentation.phase=="hurt")[0].duplicate(true)
	next.presentation.action_id="unrelated-action"
	load_frame(fixture,next,1);board.animate(next.presentation)
	check(board.skill_effects.snapshot().event.get("skill_id")=="impact" and not board.skill_effects.snapshot().event.get("redirected",false),"new action id cannot inherit old stamp or attack context")
	load_frame(fixture,action,0);board.animate(action.presentation)
	board.hide()
	check(not board.skill_effects.snapshot().active and board.effect_action.is_empty(),"hidden board clears effect and action context")
	board.show()
	for transition in ["reload","finish","end"]:
		load_frame(fixture,action,0);board.animate(action.presentation)
		var d=game.data.duplicate(true);d.state=action.state.duplicate(true);d.erase("presentation")
		if transition=="finish":d.state.result="win"
		if transition=="end":d.state={}
		board.update_state(d,{},"action_attack","",[])
		check(not board.skill_effects.snapshot().active and board.effect_action.is_empty(),transition+" without pending presentation clears all residual effects")
	var preview=game.data.duplicate(true);preview.state=action.state.duplicate(true);preview.erase("presentation")
	board.update_state(preview,{"cells":[25],"damage":999},"action_skill","skill_cover",[25])
	check(board.effect_event(action.presentation).is_empty() and not board.skill_effects.snapshot().active,"preview and cancelled/unaccepted packet cannot trigger effect")
	for jump in [false,true]:
		var f=action.duplicate(true);f.presentation.phase="move";f.presentation.from=24;f.presentation.to=23;f.presentation.jump=jump;f.presentation.index=500+(1 if jump else 0)
		load_frame(fixture,f,1)
		check(is_equal_approx(board.animate(f.presentation),.32 if jump else .24) and not board.skill_effects.snapshot().active,"existing "+("jump" if jump else "move")+" timing and no fabricated skill effect")
func fall_boundary(fixture: Dictionary):
	var frame=fixture.frames.filter(func(f):return f.presentation.phase=="hurt")[0].duplicate(true)
	var p=frame.presentation
	var victim=unit(frame.state,p.unit_id)
	p.to=0
	victim.hp=0
	load_frame(fixture,frame,1)
	var actor=board.actors[p.unit_id]
	var sprite=actor.sprite
	var sheet=actor.get("sheet")
	var duration=board.animate(p)
	check(victim.side=="enemy" and duration>1 and sheet!=null and sheet.clip=="down" and sprite.material_override==null,"enemy plays the down clip before dissolving")
	if not sheet:return
	check(board.animate(p)==0,"lethal packet cannot restart fall")
	sheet._process(sheet.length)
	check(sprite.texture==sheet.frames.get_frame_texture("down",7),"last pose lands")
	board.hit_tween.custom_step(sheet.length+.35)
	check(sprite.material_override!=null,"dissolve starts on the landed pose")
	if not sprite.material_override:return
	var amount=sprite.material_override.get_shader_parameter("dissolve_amount")
	check(amount>0 and amount<1,"dissolve follows landing")
	load_frame(fixture,fixture.frames[0],0)
	check(sprite.material_override==null and sprite.basis.orthonormalized().is_equal_approx(Basis.IDENTITY) and sprite.billboard==BaseMaterial3D.BILLBOARD_ENABLED and sheet.clip=="idle","interrupted dissolve restores the upright idle sheet")
	check(not sprite.flip_h and sheet.drawn_left,"enemy defaults to the left-facing artwork")
	var other=fixture.frames[0].duplicate(true)
	var alternate=unit(other.state,p.unit_id)
	var alternatives=other.state.units.filter(func(u):return u.side=="enemy" and u.portraitKey!=alternate.portraitKey)
	check(not alternatives.is_empty(),"appearance swap fixture includes a different enemy")
	if alternatives.is_empty():return
	var next_enemy=alternatives[0]
	alternate.portraitKey=next_enemy.portraitKey
	alternate.image=next_enemy.image
	load_frame(fixture,other,0)
	check(actor.sheet!=sheet and actor.sheet.frames==board.actors[next_enemy.id].sheet.frames,"reused enemy ID switches to the new portrait's animation bank")
	board.deployment_ui=game
	load_frame(fixture,frame,1)
	check(not actor.has("sheet") and board.animate(p)<1 and sprite.material_override==null,"reduced motion uses a static portrait and skips the fall and dissolve")
	board.deployment_ui=null
	var ally=frame.state.units.filter(func(u):return u.side=="ally" and u.job!="job_porter")[0]
	p.unit_id=ally.id
	ally.hp=0
	load_frame(fixture,frame,1)
	board.animate(p)
	check(board.actors[ally.id].sprite.material_override==null,"recoverable ally does not dissolve")

func geometry_boundaries(stamp: Dictionary,sweep: Dictionary):
	# Resolved cells from the accepted action are the effect renderer's geometry.
	var frame=stamp.frames.filter(func(f):return f.presentation.phase=="action" and f.presentation.kind=="action_skill")[0].duplicate(true)
	var enemy=frame.state.units.filter(func(u):return u.side=="enemy")[0]
	frame.presentation.resolved={"cells":[15,25,35]}
	frame.presentation.actor_id=enemy.id;frame.presentation.unit_id=enemy.id
	load_frame(stamp,frame,0)
	var event=board.effect_event(frame.presentation)
	check(event.get("cells")==[15,25,35] and event.get("origin")==enemy.pos,"stamp renderer follows resolved current-turn cells")
	var action=sweep.frames[0]
	load_frame(sweep,action,0);board.animate(action.presentation)
	var skipped=action.duplicate(true)
	skipped.presentation.phase="action";skipped.presentation.kind="action_skip";skipped.presentation.erase("skill_id")
	skipped.presentation.action_id="different-skipped-action";skipped.presentation.index=1000
	load_frame(sweep,skipped,1)
	check(board.animate(skipped.presentation)==0 and not board.skill_effects.snapshot().active and board.effect_action.is_empty(),"separate skipped action cannot retain sweep range or casting")
	for delta in [0,-1]:
		var heal=action.duplicate(true);heal.presentation.phase="heal";heal.presentation.from=10;heal.presentation.to=10+delta
		heal.presentation.index=1001+abs(delta)
		load_frame(sweep,heal,1)
		check(board.effect_event(heal.presentation).is_empty(),"non-positive or unrelated heal cannot fabricate recovery "+str(delta))
func run():
	create_timer(180).timeout.connect(func():print("FAIL skill effect watchdog");quit(2))
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):
		push_error("SKILL_EFFECT_QA_ROOT isolated XDG profile required");quit(2);return
	var output=[]
	var exit_code=OS.execute(OS.get_environment("NATIVE5525_NODE"),PackedStringArray([ProjectSettings.globalize_path("res://tests/skill_effect_fixtures.cjs")]),output,true,false)
	check(exit_code==0,"canonical fixture generator validates existing campaign rules and RNG call parity")
	var generated=JSON.parse_string("".join(output))
	if not generated is Dictionary:quit(2);return
	check(generated.meta.count==22 and generated.cases.size()==22,"all 22 canonical fixture cases present")
	root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	await game.new_game();
	game.checks_fast=true;game.audio.fast_mode=true
	check(game.audio.muted.bgm and game.audio.muted.voice and game.audio.muted.se,"BGM voice and SE all OFF")
	var saved=(await game.engine.request({"op":"campaign_save"})).data
	board=load("res://battle_board.gd").new();board.portraits=game.portraits;board.size=Vector2(900,650);root.add_child(board)
	await process_frame
	check(board.skill_effects.get_parent()==board and board.skill_effects.get_index()<board.overlay.get_index(),"effect layer stays beneath HP and selection overlay")
	check(board.skill_effects.mouse_filter==Control.MOUSE_FILTER_IGNORE and board.skill_effects.focus_mode==Control.FOCUS_NONE,"effect layer does not consume mouse or keyboard input")
	seed(552523);var random_before=randi();var random_expected=randi();seed(552523)
	check(randi()==random_before,"global presentation RNG comparison starts at known test-only boundary")
	for name in generated.cases:replay(name,generated.cases[name])
	contact_boundaries(generated.cases.attackMelee)
	boundaries(generated.cases.stamp)
	fall_boundary(generated.cases.stamp)
	geometry_boundaries(generated.cases.stamp,generated.cases.sweep50)
	check(randi()==random_expected,"all board effect replays consume no Godot RNG calls")
	check((await game.engine.request({"op":"campaign_save"})).data==saved,"all presentation replays leave exact native save unchanged")
	check(game.audio.muted.bgm and game.audio.muted.voice and game.audio.muted.se,"all testing kept BGM voice and SE OFF")
	var file=FileAccess.open(evidence.path_join("skill-effect-integration-checks.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks":checks,"observations":observations,"meta":generated.meta},"\t"));file.close()
	board.queue_free();game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free()
	for index in range(4):await process_frame
	print("Skill effect integration "+str(checks.filter(func(c):return c.passed).size())+"/"+str(checks.size()))
	quit(0 if checks.all(func(c):return c.passed) else 1)
