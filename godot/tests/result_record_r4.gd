extends "res://tests/ui_feedback_20261016.gd"
# Hold the first two real slot writes until the viewport has attempted input.
# No replacement reply or timer delay: the same Python helper must save to disk.
class WriteGate extends "res://pipe_transport.gd":
	signal release_write
	var waiting:=false
	var attempts:=0
	func exchange(payload: Dictionary,host: Node,budget_ms: int) -> Dictionary:
		if payload.get("action")=="slot_write":
			attempts+=1
			if attempts<=2:
				waiting=true
				await release_write
				waiting=false
		return await super.exchange(payload,host,budget_ms)

var presses=0
var writes=0

func click_at(b):
	var p=b.get_global_rect().get_center()
	print("INPUT ",p," disabled=",b.disabled," text=",b.text," locked=",game.locked," saving=",game.saving_slot," busy=",game.engine.busy," alpha=",game.results_view.body.modulate.a)
	var m=InputEventMouseMotion.new()
	m.position=p
	root.push_input(m,true)
	for down in [true,false]:
		var e=InputEventMouseButton.new()
		e.position=p;e.button_index=MOUSE_BUTTON_LEFT;e.pressed=down
		root.push_input(e,true)

func watch_button(b):
	b.pressed.connect(func():
		presses+=1
		print("PRESS ",presses," saving=",game.saving_slot," locked=",game.locked," busy=",game.engine.busy))

func capture(tag):
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(evidence.path_join(tag+".png"))

func idle():
	while game.locked or game.engine.busy or game.saving_slot:await process_frame
	await frames(2)

func run():
	create_timer(140).timeout.connect(func():print("FAIL R4 timeout");quit(2))
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/") or not OS.get_environment("NATIVE5525_USER_DATA_DIR").begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true
	await game.new_game()
	var slot=await game.engine.request({"op":"godot_io","action":"slot_read"})
	game.slot_revision=slot.data.sha256
	if "--resume" in OS.get_cmdline_user_args():
		game.slot_enabled=true
		await verify_resume(slot.data.save)
	else:
		if slot.data.save!=null:quit(2);return
		await receipt()
		game.slot_enabled=false
		await click("ResultContinue")
		await idle()
		await board_and_workshop()
		await porter()
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	print("R4 checks ",checks.size())
	if checks.all(func(c):return c.passed):print("PASS R4 resume" if "--resume" in OS.get_cmdline_user_args() else "PASS R4 initial")
	quit(0 if checks.all(func(c):return c.passed) else 1)

func check_pending(gate: WriteGate,b: Button,attempt: int):
	while game.saving_slot and not gate.waiting:await process_frame
	await process_frame
	check(gate.waiting and gate.attempts==attempt and game.saving_slot and game.engine.busy,"slot write %d held during input" % attempt)
	check(b.disabled and b.text=="精算保存中…" and node("ResultContinue").disabled,"pending autosave explains disabled state and blocks OK")
	click_at(b)
	check(presses==0,"early coordinate press cannot submit")
	if attempt==1:await capture("01-saving")
	gate.release_write.emit()
	await idle()
	check(writes==attempt,"slot write %d acknowledged" % attempt)

func receipt():
	# Fixture only for chapter flags, arrival, elapsed hours and cargo impact.
	await game.update({"op":"campaign_start"})
	var seed=(await game.engine.request({"op":"campaign_save"})).data
	for flag in ["bridgeDefenseCompleted","northRescueCompleted","outpostReconCompleted","signalCompleted","finalBattleWon"]:
		seed.state[flag]=true
	seed.state.completed=4
	await game.update({"op":"campaign_load","data":seed})
	await game.act("accept",["astaris-north-silver-0","character_yuno"])
	var arrival=(await game.engine.request({"op":"campaign_save"})).data
	arrival.state.location="north"
	arrival.state.activeQuest.elapsedHours=8
	arrival.state.activeQuest.impacted=true
	await game.update({"op":"campaign_load","data":arrival})
	game.slot_enabled=true
	var gate=WriteGate.new()
	game.engine.file_transport=gate
	game.engine.diagnostic_completed.connect(func(io,ok,ms):
		print("REPLY file=",io," ok=",ok," ms=",ms)
		if io and ok:writes+=1)
	game.act("completeQuest")
	while not game.results_view.active:await process_frame
	var b=node("ResultRecordClear")
	watch_button(b)
	await process_frame
	var before=game.campaign()
	check(before.result.quality=="A" and before.clearRecords.is_empty(),"impacted silver receipt starts at zero")
	await check_pending(gate,b,1)
	game.autosave()
	await check_pending(gate,b,2)
	check(not b.disabled and presses==0 and game.campaign().clearRecords.is_empty(),"ready without automatic recording")
	await capture("02-ready")
	var previous=writes
	click_at(b)
	check(b.disabled and node("ResultContinue").disabled and b.text=="記録保存中…","record write has visible feedback")
	click_at(b)
	await idle()
	check(presses==1 and gate.attempts==3 and writes==previous+1 and b.disabled and b.text=="クリア記録済み","one accepted press and one successful slot write")
	await capture("03-recorded")
	var slot=await game.engine.request({"op":"godot_io","action":"slot_read"})
	var state=slot.data.save.state
	check(state.clearRecords.size()==1 and state.clearRecords[0].recordId=="clear:"+before.finalDeliveryId,"one fixed record on disk")
	check(state.gold==before.gold and state.completed==before.completed and state.partyRP==before.partyRP,"no second reward")
	await verify_resume(slot.data.save)

func verify_resume(envelope):
	check(await game.load_envelope(envelope,""),"recorded receipt restores")
	await idle()
	var b=node("ResultRecordClear")
	check(b.disabled and b.text=="クリア記録済み","reopened receipt already recorded")
	click_at(b)
	await idle()
	check(game.campaign().clearRecords.size()==1,"repeat after load remains one")
	await settle()
	await capture("04-resume")

func board_and_workshop():
	await game.update({"op":"campaign_start"})
	var seed=await saved()
	seed.state.completed=1;seed.state.sequence=1;seed.state.boardRound=1;seed.state.firstBandageDelivered=true
	seed.state.selected=["character_mirei","character_yuno","character_teo"]
	seed.state.characters.character_mirei.armor="armor-silver-1"
	seed.state.history.append("イースへ、急ぎの鍛冶場の包帯（仮）")
	var note="メモ（仮） イースへ、急ぎの鍛冶場の包帯（仮）を受注。繰り返し遊べる試作を開始。"
	var recipient="テオ（仮）が「荷物」を受け取りました。"
	seed.state.history.append_array([note,"ノースへ、修理用の部品箱（仮）を受注。"+recipient])
	check((await game.update({"op":"campaign_load","data":seed})).ok,"returning two-porter fixture loads")
	game.navigate("board");await settle()
	var desk=game.pages.quest_board
	var offer=game.campaign().dispatchAccess.offer
	var job=game.campaign().board.filter(func(q):return q.id==offer)[0]
	check(desk.selected_id==offer and node("QuestAccept").text.contains(job.name),"intro highlighted with exact job name")
	await capture("05-intro")
	await click("QuestChoice_north-rescue")
	game.render();await settle()
	check(desk.selected_id=="north-rescue","deliberate rescue choice survives refresh")
	var before=await saved()
	game.show_action_log();await settle()
	var history=node("ActionLogHistory").text
	check(history.contains("運び屋の旅を開始") and history.split("\n").has("イースへ、急ぎの鍛冶場の包帯"),"formal log wording")
	check(history.contains(note) and history.contains("ノースへ、修理用の部品箱を受注。"+recipient),"old log preserves notes and recipient")
	for line in ["未知（仮）を受注。"+recipient,"ウエスへ、急ぎの染料の小瓶（仮）を受注。自由文（仮）"]:
		check(game.action_log_line(line)==line,"unrecognized receipt unchanged: "+line)
	check(game.action_log_line("古橋の復旧防衛（仮）を受注。サウス街道の支柱を守ろう。")=="古橋の復旧防衛を受注。サウス街道の支柱を守ろう。","bridge receipt")
	await capture("06-history")
	game.dialog.close();await settle()
	check(before==await saved(),"history and IDs unchanged")
	game.navigate("hub");await settle()
	await click("HubFacility_guild");await click("FacilityChoice_guild")
	var guild=game.pages.guild_view
	guild.select_current("character_mirei");await settle()
	await guild.open_workshop_dialog();await settle()
	check(node("LogisticsEstimate")!=null,"default estimate identifies assumed assistant")
	check(node("LogisticsWearer").text.contains("変更なし") and node("LogisticsOpt_handDown").text.contains("引渡不要"),"equipped target gains no duplicate weight")
	await capture("07-owned")
	game.dialog.close();await settle()

	game.navigate("board");await settle()
	await click("QuestChoice_"+offer)
	await click("QuestAccept")
	await click("QuestCargoOwner_character_teo")
	await click("QuestCargoConfirm")
	var accepted=await saved()
	var raw="ウエスへ、急ぎの染料の小瓶（仮）を受注。テオが「荷物」を受け取りました。"
	check(accepted.state.activeQuest.id==offer and accepted.state.history.has(raw),"intro ID and raw receipt")
	for reload_log in [false,true]:
		if reload_log:
			check((await game.update({"op":"campaign_load","data":accepted.duplicate(true)})).ok,"reload intro")
		game.show_action_log();await settle()
		var text=node("ActionLogHistory").text
		check(text.contains("ウエスへ、急ぎの染料の小瓶を受注。テオが「荷物」を受け取りました。") and not text.contains(raw) and text.contains(note),"intro log before/after reload")
		game.dialog.close();await settle()
		check(accepted==await saved(),"intro save unchanged")

func porter():
	var fixture=preload("res://tests/ui_current_fixture.gd").generate("res://tests/result_record_r4_fixture.cjs")
	check((await game.update({"op":"campaign_load","data":fixture.adjacent})).ok,"adjacent battle loads")
	await settle()
	var actor=game.hud.acting()
	var target=game.board.unit_at(int(actor.pos)+1)
	check(actor.job=="job_porter" and target.get("side")=="enemy","adjacent enemy fixture")
	var attack=game.hud.buttons.action_attack
	check(attack.disabled and attack.visible and attack.text.contains("ポーター") and attack.text.contains("不可"),"job restriction visible before hover")
	var before=await saved()
	await game.choose_command("action_attack")
	await game.on_cell(int(actor.pos)+1,true);await settle()
	check(game.hud.action_menu and game.hud.inspection_pinned and not game.can_commit(),"adjacent enemy inspection without attack targeting")
	await capture("08-porter")
	await game.on_cell(int(actor.pos)-1,true);await settle()
	check(game.hud.action_menu and not game.board.targeting and before==await saved(),"porter inspection and empty tile spend no turn")
