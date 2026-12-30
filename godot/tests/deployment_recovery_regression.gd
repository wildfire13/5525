extends "res://tests/ui_feedback_20261016.gd"
const OWNER="character_mirei"
const TARGET="character_yuno"
func run():
	create_timer(100).timeout.connect(func():print("FAIL deployment recovery watchdog");quit(2))
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true
	var fixtures=preload("res://tests/ui_current_fixture.gd").generate("res://tests/deployment_recovery_fixture.cjs")
	check(not fixtures.is_empty(),"isolated deployment fixture from current campaign")
	if fixtures.is_empty():quit(2);return
	check((await game.update({"op":"campaign_load","data":fixtures.deployment})).get("ok",false),"deployment save loads")
	await settle()
	var open_button=node("DeploymentRecovery")
	check(open_button!=null and not open_button.disabled and node("DeploymentFooter").get_global_rect().encloses(open_button.get_global_rect()) and node("DeploymentFooter").get_global_rect().encloses(node("DeploymentBegin").get_global_rect()),"recovery and begin controls stay in FHD footer")
	if open_button==null:quit(2);return
	var before=await saved()
	# Non-lethal poisoned unit (HP 21, max 110 -> tick 11) must show board badge without screaming lethal warning.
	check(node("DeploymentInstructions").text.find("警告：最初の手番で毒死")==-1,"non-lethal roadPoison stays non-intrusive")
	var yuno_u: Dictionary=game.state().units.filter(func(u):return u.id==TARGET)[0]
	check(game.board.poison_badge_text(yuno_u)=="毒−11","board displays non-lethal roadPoison damage badge")
	check(game.board.poison_badge_text({"hp":11,"max":110,"roadPoison":true})=="毒!−11","board flags turn-1 lethal roadPoison badge")
	check(game.board.poison_badge_text({"hp":12,"max":110,"roadPoison":true})=="毒−11","board clears lethal flag at tick+1")
	check(game.board.poison_badge_text({"hp":50,"max":110,"fogPoison":2})=="毒2","board preserves fogPoison badge")
	# Pure history collapse check (X19).
	var hud_script=preload("res://battle_hud.gd")
	var collapsed=hud_script.collapse_history_log(["ガロは防御。","ガロは防御。","ガロは防御。","攻撃","ガロは防御。"])
	check(collapsed.size()==3 and collapsed[0]=="ガロは防御。（連続3回）" and collapsed[1]=="攻撃" and collapsed[2]=="ガロは防御。","history collapses consecutive identical defend lines only")
	await click("DeploymentRecovery")
	var use_name="DeploymentRecovery_%s_potion_%s" % [OWNER,TARGET]
	var use=node(use_name)
	check(use!=null and use.get_parent().get_child(0).text.contains("HP 21 → 76") and use.get_parent().get_child(0).text.contains("解毒"),"same target and exact recovery forecast")
	if use==null:quit(2);return
	game.dialog.close();await settle()
	check(await saved()==before,"cancel leaves save unchanged")
	await click("DeploymentRecovery")
	await click(use_name)
	var after=await saved()
	check(after.state.characters[OWNER].inventory.potion==1 and after.state.characters[TARGET].hp==76 and not after.state.characters[TARGET].has("roadPoison"),"one potion, actual HP and poison cure match preview")
	check(after.state.worldTime==before.state.worldTime and after.state.battle.actions==before.state.battle.actions and after.state.battle.itemInventories[OWNER].potion==1,"no time or battle turn; battle bag matches")
	check((await game.update({"op":"campaign_load","data":after})).get("ok",false),"updated deployment save reloads")
	await settle()
	check(await saved()==after,"reload does not consume again")
	# Lethal roadPoison deployment fixture check (warning + modal prioritization + zero side effect on cancel).
	var lethal_save=after.duplicate(true)
	lethal_save.state.characters[TARGET].hp=11
	lethal_save.state.characters[TARGET].roadPoison=true
	lethal_save.state.battle.units=lethal_save.state.battle.units.map(func(u):
		if u.id==TARGET:
			var copy=u.duplicate(true);copy.hp=11;copy.roadPoison=true;return copy
		return u)
	check((await game.update({"op":"campaign_load","data":lethal_save})).get("ok",false),"lethal roadPoison deployment loads")
	await settle()
	var lethal_before=await saved()
	check(node("DeploymentInstructions").text.contains("警告：最初の手番で毒死の見込み"),"deployment shows turn-1 lethal poison warning")
	check(node("DeploymentFooter").get_global_rect().end.y<=1080.0 and node("DeploymentFooter").get_global_rect().encloses(node("DeploymentRecovery").get_global_rect()) and node("DeploymentFooter").get_global_rect().encloses(node("DeploymentBegin").get_global_rect()),"lethal warning keeps footer controls inside FHD bounds")
	await click("DeploymentRecovery")
	var lethal_use=node(use_name)
	check(lethal_use!=null and lethal_use.get_parent().get_parent().get_child(0).text.contains("最初の手番で毒死の見込み"),"modal prioritizes and flags threatened member")
	game.dialog.close();await settle()
	check(await saved()==lethal_before,"opening and canceling lethal recovery modal has zero side effects")
	# Cure and begin.
	check((await game.update({"op":"campaign_load","data":after})).get("ok",false),"reload cured deployment before begin")
	await settle()
	await click("DeploymentBegin")
	check(game.campaign().phase=="battle" and (node("DeploymentRecovery")==null or not node("DeploymentRecovery").is_visible_in_tree()),"recover button is not available during battle")
	check((await game.update({"op":"campaign_load","data":fixtures.stone})).ok,"stone deployment loads")
	await settle()
	await verify_footer("formed",true)
	node("HelpDeploymentFormation").pressed.emit()
	await settle()
	var panel=root.find_child("HelpBadgePopover",true,false)
	check(is_instance_valid(panel) and panel.get_global_rect().end.y<node("DeploymentFooter").get_global_rect().position.y,"pinned guide above deployment buttons")
	preload("res://help_badge.gd").dismiss()
	game.deployment_assigned(TARGET,2)
	check(game.locked and game.board.deploying_cell==2,"placement accepted on destination")
	check(game.board.selected==TARGET and game.member_name(TARGET) in game.board.deployment_receipt and game.hud.coord(2) in game.board.deployment_receipt,"pending actor and destination before first await")
	await game.on_cell(4,true)
	await settle()
	check(game.board.deploying_cell==-1 and game.board.deployment_receipt.is_empty() and game.board.selected==TARGET and game.hud.unit(TARGET).pos==2,"placement cleared, second click not queued")
	check(not game.board.placement_keyboard and game.board.keyboard_cell==2,"no stale pointer frame")
	game.board.grab_focus()
	var arrow=InputEventKey.new();arrow.keycode=KEY_DOWN;arrow.pressed=true;root.push_input(arrow,true);await frames()
	check(game.board.placement_keyboard and game.board.keyboard_cell==12,"keyboard resumes from current member")
	var mouse=InputEventMouseMotion.new();mouse.position=game.board.project_cell(2);mouse.relative=Vector2.ONE;root.push_input(mouse,true);await frames()
	check(not game.board.placement_keyboard,"pointer clears keyboard outline")
	await game.deployment_assigned(OWNER,21)
	await settle()
	await verify_footer("position",true)
	check(node("DeploymentFormationStatus").text.contains("盤端") and game.data.formationStatus.candidates.all(func(c):return int(c.pos)==4),"partial edge slots cannot complete a formation")
	await game.deployment_assigned(TARGET,34)
	await settle()
	var slots=game.data.formationStatus.candidates.map(func(c):return int(c.pos))
	check(slots==[36],"rocks at 25 and 45 excluded "+str(slots))
	await verify_footer("position",true,false,"rock")
	check(node("DeploymentFormationStatus").text.contains("岩"),"anchor blocked by rock")
	await game.deployment_assigned(TARGET,24)
	await settle()
	var invasion=game.data.formationStatus.candidates.filter(func(c):return int(c.pos)==26)
	check(invasion.size()==1 and invasion[0].ids.size()==2 and "character_shion" in invasion[0].ids and "character_rio" in invasion[0].ids,"only invasion wearers at 26")
	var occupied=await saved()
	for unit in occupied.state.battle.units:
		if unit.pos==27:unit.pos=26
	check((await game.update({"op":"campaign_load","data":occupied})).ok,"occupied deployment loads")
	await settle()
	check(not game.data.formationStatus.candidates.any(func(c):return int(c.pos)==26),"occupied cell 26 excluded")
	await verify_footer("position",true,false,"occupied")
	check(node("DeploymentFormationStatus").text.contains("敵が占有"),"anchor blocked by enemy")
	for uid in [OWNER,"character_shion","character_rio",TARGET]:
		await game.deployment_assigned(uid,null)
	await settle()
	await verify_footer("no_porter",false)
	var poisoned=fixtures.stone.duplicate(true)
	poisoned.state.characters[TARGET].hp=1
	poisoned.state.characters[TARGET].roadPoison=true
	for unit in poisoned.state.battle.units:
		if unit.id==TARGET:
			unit.hp=1
			unit.roadPoison=true
	check((await game.update({"op":"campaign_load","data":poisoned})).ok,"poisoned stone deployment loads")
	await settle()
	await verify_footer("formed",true,true)
	# Muted deployment and battle BGM still own playback until the audio server drains.
	game.closing=true
	check(await game.audio.finish_audio(),"deployment and battle audio released before shutdown")
	game.engine.close_engine()
	game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)

func verify_footer(code:String,can_begin:bool,poison:=false,tag:=""):
	var hint=node("DeploymentInstructions")
	var note=node("DeploymentFormationStatus")
	var start=node("DeploymentBegin")
	var footer=node("DeploymentFooter").get_global_rect()
	print(code," footer ",footer," hint ",hint.get_global_rect()," status ",note.get_global_rect())
	check(game.data.formationStatus.code==code and game.campaign().deploymentRoster.canBegin==can_begin,"native formation and roster "+code)
	check(hint.text.contains(game.state().deploymentHint) and hint.text.contains("毒死")==poison,"stone terrain, victory and poison "+code)
	check(note.is_visible_in_tree() and note.text.contains("護送陣成立" if code=="formed" else "未成立"),"independent formation "+code)
	check(note.text.contains("開戦可")==can_begin and start.disabled!=can_begin,"start permission matches button "+code)
	check(hint.get_line_count()<=hint.max_lines_visible and not hint.get_global_rect().intersects(note.get_global_rect()),"hint lines fit "+code)
	check(note.get_theme_font("font").get_string_size(note.text,HORIZONTAL_ALIGNMENT_LEFT,-1,note.get_theme_font_size("font_size")).x<=note.size.x,"formation line fits "+code)
	for control in [hint,note,start,node("DeploymentActions")]:
		check(footer.end.y<=1080 and footer.encloses(control.get_global_rect()),"footer encloses "+control.name)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var name="poison" if poison else (code if tag.is_empty() else tag)
		root.get_texture().get_image().save_png(evidence.path_join("261230_Codex_Cloud_R4_"+name+"_01.png"))
