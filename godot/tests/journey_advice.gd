extends "res://tests/ui_feedback_20261016.gd"

const Advice=preload("res://journey_advice.gd")
const PORTER="character_yuno"

func capture(label):
	if DisplayServer.get_name()=="headless" or evidence.is_empty():return
	await RenderingServer.frame_post_draw
	var window=game.dialog.window
	if is_instance_valid(window):window.get_texture().get_image().save_png(evidence.path_join(label+"-dialog.png"))
	root.get_texture().get_image().save_png(evidence.path_join(label+".png"))

func run():
	create_timer(95).timeout.connect(func():quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true
	var seed=await saved()
	var solo=seed.duplicate(true)
	solo.state.selected=[PORTER]
	var reply=await game.update({"op":"campaign_load","data":solo})
	check(reply.ok,"solo load")
	game.navigate("board");await settle()
	var quest=game.pages.quest_board.selected_id
	var baseline=await saved()
	await click("QuestManageCargo")
	check(node("PackingTarget").text=="あと7 Wt 軽くする","pending cargo included once")
	var rows=node("PackingRows")
	check(rows!=null and rows.text.contains("依頼込み") and rows.text.contains("固定") and rows.text.contains("SPD") and rows.text.contains("最短"),"one-unit deposit batch includes cargo and distinguishes fixed gear")
	await capture("deposit-summary")
	await click("CharacterSlot_upperBody")
	if node("SkillDetailsBack")!=null:await click("SkillDetailsBack")
	check(node("PackingReduction")!=null,"removable weight")
	await capture("packing")
	await click("BoardItemDeposit")
	check(node("PackingDepositPreview")!=null,"pre-commit view")
	if game.campaign().has("battleMvp"):
		var preview=node("PackingDepositPreview").text
		check("18/14 → 15/14" in preview and "DEF 7 → 2" in preview and "最短到着" in preview,"connected equipment deposit")
	await capture("gear")
	game.dialog.close();await settle()
	check(await saved()==baseline,"cancel keeps gear and clock")
	await click("PackingHire")
	check(game.page=="party" and node("GuildReturn").text=="依頼に戻る","guild shortcut")
	await capture("hire")
	await click("GuildReturn")
	check(game.page=="board" and game.pages.quest_board.selected_id==quest and await saved()==baseline,"one click restores offer")
	var poisoned=seed.duplicate(true)
	poisoned.state.characters[PORTER].roadPoison=true
	poisoned.state.characters[PORTER].hp=10
	await game.update({"op":"campaign_load","data":poisoned})
	game.navigate("map");await settle()
	baseline=await saved()
	check("最短でも戦闘不能" in node("JourneyRisk").tooltip_text,"poison forecast")
	await click("JourneyRisk");await capture("risk")
	game.dialog.close();await settle()
	check(await saved()==baseline,"review did not consume supplies or advance time")
	var draft={"before":{"sender":{"spd":4,"def":8},"hours":28},"after":{"sender":{"spd":8,"def":6},"hours":14}}
	check("SPD 4 → 8" in Advice.comparison(draft) and "DEF 8 → 6" in Advice.comparison(draft),"quote comparison")
	var deceased=seed.duplicate(true)
	deceased.state.worldTime=13
	deceased.state.characters.character_shion.hp=0
	deceased.state.characters.character_shion.rescueUntil=12
	await game.update({"op":"campaign_load","data":deceased})
	game.navigate("hub");await settle()
	check(node("HeaderRescueStatus").text.contains("悲報"),"death notice")
	await capture("loss")
	await enter_facility("party")
	await click("GuildMemorial");await capture("memorial")
	game.dialog.close();await settle()
	var u={"id":"x","name":"テスト","side":"ally","hp":2,"max":10}
	check(Advice.spotlight({"roster":[u],"battleMvp":{"id":"x","reason":"回復"}},{"units":[]}).reason=="回復","native award has priority")
	check(Advice.spotlight({"battleMvp":null},{"units":[u]}).is_empty(),"native no award is authoritative")
	check(Advice.spotlight({},{"units":[u]}).member.id=="x","older battle")
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine()
	game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)
