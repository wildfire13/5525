extends "res://tests/wave2_ui.gd"

func settle():
 await frames(2)
 while game.locked or game.engine.busy or game.presenting or game.preview_pending:await process_frame
 await frames(2)

func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true;await settle()
 await header_regression(preload("res://tests/ui_current_fixture.gd").generate("res://tests/wave2_ui_fixtures.cjs"))
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)

func clear_header(overlay,label):
 var rect=overlay.get_global_rect()
 var panel=node("CampaignHeader")
 check(in_frame(overlay) and panel.get_global_rect().encloses(rect),label+" inside header "+str(rect))
 for id in ["JourneyRisk","HeaderRescueStatus","HeaderGold","PracticeShortcut","OpeningGuidance","HeaderLocation"]:
  var part=node(id)
  if in_frame(part):
   check(not rect.intersects(part.get_global_rect()),label+" clear of "+id+" "+str(part.get_global_rect()))

func check_risk(label):
 var risk=node("JourneyRisk")
 check(in_frame(risk) and not risk.disabled,label+" active warning")
 clear_header(node("TutorialBanner"),label)
 await capture_step(label)
 var edge=risk.get_global_rect().end-Vector2(5,risk.size.y/2)
 for down in [true,false]:
  var ev=InputEventMouseButton.new()
  ev.button_index=MOUSE_BUTTON_LEFT;ev.pressed=down;ev.position=edge
  root.push_input(ev,true);await process_frame
 await settle()
 check(game.modal_open(),label+" right edge opens care "+str(edge))
 game.dialog.close();await settle()

func header_regression(f):
 await load_hub(f.riskMap)
 game.navigate("map");await settle()
 await check_risk("riskMap")
 for label in ["camp","rescue"]:
  await game.update({"op":"campaign_load","data":f[label]});await settle()
  check(in_frame(node("HeaderRescueStatus"))==(label=="rescue"),label+" rescue presence")
  await check_risk(label)
  await game.act("onward");await settle()
  await check_risk(label+"Road")
 await game.update({"op":"campaign_load","data":f.homeRoad});await settle()
 await game.act("travel",["safe"]);await settle()
 checked_guide("select_porters")
 var notice=game.save_notice
 check("アスタリスに到着しました"==notice.caption.text,"arrival retained")
 clear_header(notice,"arrival")
 await capture_step("return")
 var start=Time.get_ticks_msec()
 var before=await saved()
 await click("PracticeShortcut")
 check(game.page=="character" and game.pages.party_view.workspace.tab=="ability","ability tab opens")
 check(notice.visible,"arrival persists through immediate shortcut")
 if notice.visible:
  clear_header(notice,"ability")
  for tab in ["equipment","inventory","ability","skills"]:
   var button=node("CharacterTab_"+tab)
   check(in_frame(button) and not button.get_global_rect().intersects(notice.get_global_rect()),"visible tab "+tab)
 await capture_step("ability")
 game.mock_shell.toggle_character();await settle()
 check((await saved()).state==before.state,"close without allocation")
 while Time.get_ticks_msec()-start<5250:await process_frame
 if notice.visible:clear_header(notice,"after 5s")
 checked_guide("select_porters")
 print("return elapsed_ms ",Time.get_ticks_msec()-start)
 await capture_step("return5s")
 await load_hub(before)
 checked_guide("select_porters")
 game.show_action_log();await settle()
 var log_data=await game.update({"op":"export"})
 var path=evidence.path_join("tutorial-log-%d.json"%Time.get_ticks_usec())
 await game.write_snapshot(path,log_data.data,"プレイログ")
 game.dialog.close();await settle()
 check(FileAccess.file_exists(path) and notice.visible and notice.caption.text=="プレイログを保存しました","real log write and immediate close")
 clear_header(notice,"after log")
 var next=node("OpeningGuidanceNext")
 check(in_frame(next) and not next.get_global_rect().intersects(notice.get_global_rect()),"guild target clear")
 await capture_step("afterlog")
 var point=next.get_global_rect().get_center()
 for down in [true,false]:
  var ev=InputEventMouseButton.new()
  ev.button_index=MOUSE_BUTTON_LEFT;ev.pressed=down;ev.position=point
  root.push_input(ev,true);await process_frame
 await settle()
 check(game.page=="party" and notice.visible,"guild reachable while log confirmation remains")
 clear_header(notice,"guild")
 for seed in f.headerBattles:
  await check_resume_header(seed)

func check_resume_header(seed):
 check(await game.load_envelope(seed, ""), "battle save resumed")
 await settle()
 var label: Label = game.header
 var notice = game.save_notice
 var guide = game.tutorial_guide.banner
 var text: Label = notice.caption
 var bounds := Rect2(0, 0, 1920, 108)
 check(notice.visible and guide.visible and "遅配" in text.text, "late tutorial resume")
 check(bounds.encloses(notice.get_global_rect()), "notice inside header")
 check(bounds.encloses(guide.get_global_rect()), "guide inside header")
 check(not notice.get_global_rect().intersects(guide.get_global_rect()), "separate notices")
 check(not label.get_global_rect().intersects(notice.get_global_rect()), "actor clear")
 check(text.get_line_count() == text.text.split("\n").size(), "no broken fields")
 var font := label.get_theme_font("font")
 var pixels := label.get_theme_font_size("font_size")
 var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
 check(label.text.begins_with("操作中：") and width <= label.size.x, "full actor name")
 notice.dismiss()
 await settle()
 check(not label.get_global_rect().intersects(guide.get_global_rect()), "clear after fade")
