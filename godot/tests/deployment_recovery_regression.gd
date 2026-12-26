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
	# Muted deployment and battle BGM still own playback until the audio server drains.
	game.closing=true
	check(await game.audio.finish_audio(),"deployment and battle audio released before shutdown")
	game.engine.close_engine()
	game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)
