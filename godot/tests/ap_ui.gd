extends "res://tests/ui_feedback_20261016.gd"

func in_frame(control):
	return is_instance_valid(control) and control.is_visible_in_tree() and root.get_visible_rect().encloses(control.get_global_rect())

func load_case(seed):
	var response=await game.update({"op":"campaign_load","data":seed})
	await settle()
	check(response.get("ok",false),"Native AP fixture load "+str(response.get("error","")))
	if not response.get("ok",false):quit(3)

func pick_move(before:=2):
	var target=-1
	for cell in game.data.choices.action_move:
		var opt=game.data.get("moveOptions",{}).get(str(int(cell)),{})
		if not opt.has("hazard") and not opt.get("breakthrough",false) and not opt.get("swap",false):
			target=int(cell)
			if not opt.get("targets",[]).is_empty():break
	assert(target>=0)
	game.hud.buttons.action_move.pressed.emit()
	await settle()
	await game.on_cell(target)
	await settle()
	check(game.preview_ready and int(game.preview.actionCost)==1 and int(game.preview.apAfter)==before-1,"move preview quotes native cost and remaining AP")
	check(node("BattleAPCaption").text.contains("%d → %d/4"%[before,before-1]),"AP gauge previews remaining native value")
	check(in_frame(node("BattleAPCommitEndTurn")) if before>1 else node("BattleAPCommitEndTurn")==null,"FHD combined action and end only when AP remains")
	return target

func check_move_guidance():
	var hint="「移動」を選び、このマスを指定"
	for cell in [3,4,5,15,0]:
		var legal=cell!=0
		game.board.follow_aim(cell,{})
		check(game.board.aim_cell==cell and game.board.move_hint_text(cell)==(hint if legal else ""),"preselection hover "+str(cell))
		if cell==3:check(node("BattleTargetAwaitingCommand").text==hint,"right guidance matches move hover")
		await game.on_cell(cell,true);await settle()
		var label=game.hud.person_box.get_child(0)
		check(in_frame(label) and label.text==(hint if legal else "このマスに人物はいません。") and game.data.ap.current==2,"inspect without spending AP "+str(cell))

func check_formation_resources(f):
	for code in ["formed","position","shortage","ap","used","restored"]:
		var seed=f[code if code in ["position","shortage"] else "formed"].duplicate(true)
		var battle=seed.state.battle
		var actor=battle.units.filter(func(u):return u.id==battle.actor)[0]
		if code=="ap":actor.ap=1
		elif code=="used":battle.apTurn.used=["skill"]
		elif code!="restored":actor.mp=0
		await load_case(seed)
		game.hud.buttons.action_skill.pressed.emit();await settle()
		var control=node("BattleSkill_skill_formation_boost")
		check(in_frame(control) and control.text.contains(game.data.formationStatus.reason),"formation status "+code)
		if code in ["ap","used"]:
			var reason="AP不足（必要2／残り1）" if code=="ap" else "この手番で使用済み"
			check(control.disabled and control.text.contains(reason),"formation disabled reason "+code)
			continue
		await click("BattleSkill_skill_formation_boost")
		var av=node("ActionAvailability")
		check(in_frame(av) and in_frame(node("BattleConfirm")),"visible reason and footer "+code)
		if code=="restored":
			check(game.can_commit() and not av.text.contains("MP不足"),"funded formation replaces MP warning")
		else:
			check(not game.can_commit() and av.text=="MP不足（現在0／必要1）","formation MP reason "+code)

func check_status(expected: String):
	var left=game.hud.left_panel.find_child("DragHandle",true,false).text
	var right=node("ActionAvailability")
	check(in_frame(right) and left.begins_with(expected) and right.text.begins_with(expected),"same frame: "+expected)

func check_tutorial_busy(expected: String):
	check_status(expected)
	var guide=node("TutorialGuideText")
	check(in_frame(guide) and guide.text==expected and game.board.hover_caption.is_empty(),"synchronous tutorial receipt "+expected)

func instant_action(kind,cell,title):
	await game.choose_command(kind);await settle()
	game.on_cell(cell,true)
	check_status(title+"の予測を取得中")
	for i in range(120):
		if game.hud.submission_text!="":break
		await process_frame
	check_status(title+"を処理中")
	check(game.locked and game.board.hover_caption.is_empty() and game.board.submitted_cell==(cell if kind=="action_move" else -1),"only submitted destination during lock")
	await game.on_cell(cell,true)
	await settle()
	check(game.hud.submission_text.is_empty() and game.board.submitted_cell==-1,"submission cleared")

func run():
	create_timer(120).timeout.connect(func():quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	game.preferences.confirm_battle_action=true
	var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/ap_ui_fixtures.cjs")
	await load_case(f.defaultAp)
	check(int(game.state().apVersion)==2 and node("BattleAPCaption").text.contains("AP 2/4") and not game.state().get("apLineCharge",false),"new default campaign AP2 without line bonus")
	await load_case(f.old)
	check(node("BattleAPMeter")==null and node("BattleAPEndTurn")==null and game.hud.buttons.action_attack.text=="攻撃","legacy battle has no AP controls")
	await load_case(f.ap)
	var actor=game.state().actor
	var count=int(game.state().actions)
	var start=await saved()
	check(in_frame(node("BattleAPMeter")) and node("BattleAPCaption").text.contains("AP 2/4"),"FHD AP initial gauge")
	check(in_frame(node("BattleAPEndTurn")) and not node("BattleAPEndTurn").disabled,"FHD end turn button available")
	check(game.hud.buttons.action_move.text.contains("AP1") and game.hud.buttons.action_attack.text.contains("AP1"),"move and attack actual costs visible")
	var enemy=game.state().units.filter(func(u):return u.side=="enemy")[0]
	game.hud.pin_inspection(int(enemy.pos));await settle()
	check(node("BattleInspectedAP")!=null and node("BattleInspectedAP").text.contains("持越し"),"inspected enemy displays carried AP, not projected AP")
	await pick_move()
	game.cancel();await settle()
	check((await saved()).state==start.state,"cancel does not spend or advance")
	await pick_move()
	var handle=game.hud.left_panel.find_child("DragHandle",true,false)
	game.commit()
	check(game.locked and handle.text.contains("処理中"),"move acknowledged immediately in command panel")
	await game.commit()
	await settle()
	check(not handle.text.contains("処理中"),"command panel ready after movement")
	check(game.state().actor==actor and int(game.state().actions)==count and int(game.data.ap.current)==1,"movement keeps current actor and CT opportunity")
	check(game.hud.action_menu and node("BattleAPCaption").text.contains("AP 1/4"),"new command menu after action within same turn")
	game.hud.buttons.action_skill.pressed.emit();await settle()
	check(node("BattleSkill_skill_ambush")!=null and node("BattleSkill_skill_ambush").text.contains("AP2") and node("BattleSkill_skill_ambush").disabled,"insufficient AP skill has cost and disabled choice")
	var shortage=node("BattleSkill_skill_ambush")
	shortage.show_hover();await frames()
	check(shortage.hover_window.visible and shortage.hover_window.body.text.contains("AP不足（必要2／残り1）") and in_frame(shortage.hover_window),"actual compact skill popup shows AP shortage, not only native tooltip property")
	shortage.close_hover()
	var details=node("BattleSkillDetails_skill_ambush")
	details.show_hover();await frames()
	check(details.hover_window.visible and details.hover_window.body.text.contains("AP不足（必要2／残り1）"),"skill icon popup shares shortage reason")
	details.close_hover()
	game.hud.back_to_commands();await settle()
	var mid=await saved()
	await load_case(mid)
	check(int(game.data.ap.current)==1 and node("BattleAPCaption").text.contains("AP 1/4"),"save/reload no duplicate recovery")
	await click("BattleAPEndTurn")
	check(int(game.state().actions)>count and game.state().units.filter(func(u):return u.id==actor)[0].ap==1,"end turn carries unused AP exactly once")
	await click("BattleAPEndTurn")
	check(game.state().actor==actor and int(game.data.ap.current)==3,"next opportunity receives two AP once")
	await load_case(f.ap)
	await pick_move()
	await click("BattleAPCommitEndTurn")
	check(int(game.state().actions)>count and game.state().units.filter(func(u):return u.id==actor)[0].ap==1,"combined execution and end carries AP in one action")
	await load_case(f.repeat)
	check(int(game.state().apVersion)==2 and in_frame(node("BattleAPMeter")),"AP2 variant uses same native-driven HUD")
	check(game.hud.buttons.action_defend.text.contains("終了") and game.hud.buttons.action_defend.tooltip_text.contains("AP1消費") and in_frame(game.hud.buttons.action_defend),"defend ends turn is explicit before both confirm and direct operation")
	await check_move_guidance()
	var guide=game.tutorial_guide._current_step(game.campaign())
	check(guide.text.contains("敵も連続行動") and guide.text.contains("持越し"),"first battle guide explains enemy AP and unused AP carry")
	await pick_move()
	await game.commit();await settle()
	check(game.state().actor==actor and int(game.data.ap.current)==1 and not game.hud.buttons.action_move.disabled,"AP2 allows second move when AP remains")
	var repeated=await saved()
	await load_case(repeated)
	check(int(game.state().apVersion)==2 and int(game.data.ap.current)==1,"AP2 save persists even when process has legacy default")
	await pick_move(1)
	await game.commit();await settle()
	check(int(game.state().actions)==count+1 and game.state().actor!=actor and game.state().units.filter(func(u):return u.id==actor)[0].ap==0,"second move spends last AP and advances one CT opportunity")
	var tutorial=f.repeatAttack.duplicate(true)
	tutorial.state.tutorial={"active":true,"introShown":true,"completed":false,"skipped":false,"campShown":true}
	await load_case(tutorial)
	node("TutorialHelpBadge").pressed.emit()
	await settle()
	var guide_rect=root.find_child("HelpBadgePopover",true,false).get_global_rect()
	check(not guide_rect.intersects(node("CameraGuideChip").get_global_rect()) and guide_rect.end.x<1536 and guide_rect.end.y<972,"pinned battle guide clears camera instructions, sidebar and actions")
	preload("res://help_badge.gd").dismiss()
	var foe=game.data.choices.action_attack[0]
	var pos=int(game.hud.unit(foe).pos)
	game.board.set_hover(foe);await settle()
	check("クリックで調べる" in node("TutorialGuideText").text and "クリックで調べる" in game.board.hover_caption,"unarmed inspection agrees")
	await game.on_cell(pos,true);await settle()
	check(game.hud.inspection_pinned and game.data.ap.current==2,"inspection preserves AP")
	await game.choose_command("action_attack");await settle()
	game.board.set_hover(foe);await settle()
	check("クリックで確認" in node("TutorialGuideText").text and "クリックで確認" in game.board.hover_caption,"armed confirmation agrees")
	game.on_cell(pos,true)
	check_tutorial_busy("攻撃の予測を取得中")
	await settle()
	check(game.preview_ready and game.data.ap.current==2 and "クリックで確認" in node("TutorialGuideText").text,"confirmation awaits execution")
	game.cancel();await settle();game.cancel();await settle()
	check("クリックで調べる" in node("TutorialGuideText").text and game.data.ap.current==2,"cancel restores inspection")
	await load_case(f.repeatAttack)
	var enemy_id=game.data.choices.action_attack[0]
	game.board.set_hover(enemy_id);await settle()
	check(game.board.hover_caption.begins_with("通常攻撃の予測　") and game.data.ap.current==2,"legal hover before command uses attack preview without spending")
	var caption=game.board.hover_caption
	game.board.set_hover(enemy_id,true)
	check("クリックで調べる" in caption and game.board.hover_caption==caption,"focus on same target preserves forecast")
	game.board.set_hover("");await settle()
	check(game.board.hover_caption.is_empty(),"leaving removes basic forecast")
	for n in [2,1]:
		check(not game.hud.buttons.action_attack.disabled,"AP2 attack remains available")
		game.hud.buttons.action_attack.pressed.emit();await settle()
		var target=game.state().units.filter(func(u):return u.id==enemy_id)[0]
		await game.on_cell(int(target.pos));await settle()
		check(game.preview_ready and int(game.preview.apAfter)==n-1,"repeat attack preview exact cost")
		await game.commit();await settle()
		if n==2:check(game.state().actor==actor and int(game.data.ap.current)==1 and int(game.state().actions)==count,"first strike retains CT opportunity")
	check(int(game.state().actions)==count+1 and game.state().actor!=actor,"second strike finishes one CT turn")
	game.preferences.confirm_battle_action=false
	await load_case(tutorial)
	await game.on_cell(pos,true);await settle()
	check(game.hud.inspection_pinned and game.data.ap.current==2,"direct mode inspection preserves AP")
	await game.choose_command("action_attack");await settle()
	game.board.set_hover(foe);await settle()
	check("クリックで即攻撃" in node("TutorialGuideText").text and "クリックで即攻撃" in game.board.hover_caption,"armed direct guide agrees")
	game.on_cell(pos,true)
	check_tutorial_busy("攻撃の予測を取得中")
	for i in 120:
		if not game.hud.submission_text.is_empty():break
		await process_frame
	check_tutorial_busy("攻撃を処理中")
	await game.on_cell(pos,true);await settle()
	check(game.data.ap.current==1 and "クリックで調べる" in node("TutorialGuideText").text,"direct attack spends once then resets")
	await load_case(tutorial)
	await game.choose_command("action_attack");await settle()
	var denied=await game.update({"op":"act","kind":"action_attack","target":"bogus","presentation":true})
	await settle()
	check(not denied.ok and game.hud.submission_text.is_empty() and game.data.ap.current==2 and "クリックで即攻撃" in node("TutorialGuideText").text,"rejection releases status without cost")
	for n in [2,1]:
		await instant_action("action_attack",int(game.hud.unit(enemy_id).pos),"攻撃")
		check(game.data.ap.current==1 if n==2 else game.state().actions==count+1,"duplicate during strike does not queue")
	await load_case(f.ap)
	await instant_action("action_move",int(game.data.choices.action_move[0]),"移動")
	check(game.data.ap.current==1,"duplicate during move does not queue")
	game.preferences.confirm_battle_action=true
	await load_case(f.item)
	await game.choose_command("items");await settle()
	await click("BattleItem_potion")
	await game.on_cell(int(game.hud.acting().pos));await settle()
	check(game.preview_ready and node("ActionCost").text.contains("所持2個 → 残り1個") and node("BattleAPActionCost").text.contains("残1"),"item and AP forecasts name the same after-action state")
	await game.commit();await settle()
	check(game.hud.item_count("potion")==1 and int(game.data.ap.current)==1,"actual potion and AP stock each decrease once")
	for code in ["shortage","position","formed"]:
		await load_case(f[code])
		check(game.data.formationStatus.code==code,"native formation status "+code)
		game.hud.buttons.action_skill.pressed.emit();await settle()
		var formation_skill=node("BattleSkill_skill_formation_boost")
		var reason=str(game.data.formationStatus.reason)
		if code!="formed":
			formation_skill.show_hover();await frames()
			check(formation_skill.hover_window.body.text.contains(reason) and in_frame(formation_skill.hover_window),"formation popup uses native reason: "+code)
			formation_skill.close_hover()
		await click("BattleSkill_skill_formation_boost")
		if code!="formed":
			check(not game.can_commit() and node("ActionAvailability").text.contains(reason),"formation action unavailable with specific native reason: "+code)
		else:
			check(node("ActionAvailability").text.contains("護送陣成立") and node("BattleSkill_skill_formation_boost").text.contains("護送陣成立"),"formed team shown in both panels")
	var status={"code":"shortage","missingGuards":2}
	check(game.hud.deployment_formation_note(status,true).contains("護衛あと2人）／このまま開戦可"),"optional formation is not a start requirement")
	check(not game.hud.deployment_formation_note(status,false).contains("開戦可"),"blocked roster cannot promise a start")
	await check_formation_resources(f)
	for pair in [[f.lineOff,false],[f.lineOn,true]]:
		var setup=pair[0];var on=pair[1]
		await load_case(setup.before)
		game.hud.buttons.action_skill.pressed.emit();await settle()
		await click("BattleSkill_skill_defense_line")
		var bonus=node("BattleAPNextRecovery")
		check((bonus!=null)==on,"shield recovery bonus displayed only in opted-in battle")
		for id in setup.targets:
			var target=game.state().units.filter(func(u):return u.id==id)[0]
			await game.on_cell(int(target.pos));await settle()
		check(game.preview_ready and int(game.preview.actionCost)==2 and int(game.preview.get("nextRecoveryBonus",0))==int(on),"shield pair preview actual AP2 and optional next recovery")
		check((node("BattleAPNextRecovery")!=null)==on,"shield confirmed preview bonus matches Native")
		if on:check(in_frame(node("BattleAPNextRecovery")),"FHD next recovery bonus readable")
		await game.commit();await settle()
		var spent=await saved()
		check((spent.state.battle.units.filter(func(u):return u.id=="character_mirei")[0].get("lineCharge",false))==on,"shield action saves optional next recovery once")
		await load_case(setup.after)
		check(int(game.data.ap.current)==(3 if on else 2) and node("BattleAPCaption").text.contains("回復+%d"%(3 if on else 2)),"shield next recovery matches saved state")
		check(node("BattleAPMeter").tooltip_text.contains("防衛線")==on,"meter identifies skill-derived recovery only when applied")
	await check_ordinary_defeat()
	game.closing=true;game.invalidate_preview();await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
	quit(0 if checks.all(func(c):return c.passed) else 1)

func check_rescue_screen(label):
	var notice=node("HeaderRescueStatus")
	var back=node("TownReturn")
	check(game.campaign().phase=="result" and in_frame(back) and back.text=="広場に移動" and not back.disabled,label+" actual next action")
	check(not node("TutorialBanner").is_visible_in_tree() and not in_frame(node("BattleConfirm")),label+" battle hints cleared")
	check(in_frame(notice) and "テオ" in notice.text and "死亡までの猶予 24時間" in notice.text and "救命はアスタリスの宿屋で" in notice.text,label+" rescue information")
	if in_frame(notice):
		var font=notice.get_theme_font("font")
		var size=notice.get_theme_font_size("font_size")
		for line in notice.text.split("\n"):
			check(font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x<=notice.size.x,label+" full rescue line fits")

func check_ordinary_defeat():
	var opening=preload("res://tests/ui_current_fixture.gd").generate("res://tests/wave2_ui_fixtures.cjs")
	await load_case(opening.initial)
	game.navigate("hub");await settle()
	await game.act("select",[["character_teo"]])
	await game.act("accept",["astaris-east-0-0","character_teo"])
	await game.act("depart",["east"])
	await game.act("travel",["safe"])
	await game.act("begin");await settle()
	for i in 10:
		if game.state().get("result")!=null:break
		await game.end_ap_turn();await settle()
	var finish=node("BattleConfirm")
	check(in_frame(finish) and "戦闘を終えて街道へ" in node("TutorialGuideText").text,"battle decision before ordinary defeat receipt")
	if not in_frame(finish):return
	finish.get_child(0).pressed.emit();await settle()
	check_rescue_screen("immediate")
	var started=Time.get_ticks_msec()
	while Time.get_ticks_msec()-started<3000:await process_frame
	check_rescue_screen("after 3s")
	var receipt=await saved()
	check(await game.load_envelope(receipt.duplicate(true),""),"resume ordinary defeat via save UI")
	await settle()
	check_rescue_screen("restored")
	var resume=game.save_notice
	check(in_frame(resume) and resume.caption.text=="再開　"+game.resume_summary() and "救命まで24時間" in resume.caption.text,"resume retains rescue deadline")
	check(node("CampaignHeader").get_global_rect().encloses(resume.get_global_rect()) and not resume.get_global_rect().intersects(node("HeaderRescueStatus").get_global_rect()),"resume clears recovery explanation and rescue")
	check((await saved()).state==receipt.state,"no change on receipt reload")
	await click("TownReturn")
	check(game.campaign().phase=="town" and in_frame(node("TutorialGuideText")) and not "戦闘を終えて" in node("TutorialGuideText").text,"town tutorial resumes")
