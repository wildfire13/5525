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
	await click("DeploymentBegin")
	check(game.campaign().phase=="battle" and (node("DeploymentRecovery")==null or not node("DeploymentRecovery").is_visible_in_tree()),"recover button is not available during battle")
	game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)
