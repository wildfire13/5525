extends "res://tests/ui_feedback_20261016.gd"
func load_hub(seed):
 var response=await game.update({"op":"campaign_load","data":seed});await settle()
 check(response.get("ok",false),"opening fixture loaded")
 if not response.get("ok",false):quit(3);return
 game.navigate("hub");await settle()
func in_frame(control):
 return control!=null and control.is_visible_in_tree() and root.get_visible_rect().encloses(control.get_global_rect())
func checked_guide(expected):
 var g=game.campaign().guidance
 var card=node("OpeningGuidance")
 check(g.nextAction==expected and in_frame(card),"actual native stage visible in FHD: "+expected)
 if card!=null:
  check(node("OpeningGuidanceTitle").text.contains(g.title) and node("OpeningGuidanceText").text==g.text,"native title/text displayed "+expected)
  var hub=node("TownHub")
  for button in hub.get_children():
   if button is Button:check(not card.get_global_rect().intersects(button.get_global_rect()),"guide avoids "+str(button.name))
func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true;await settle()
 var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/wave2_ui_fixtures.cjs")
 await load_hub(f.initial)
 check(node("OpeningGuidance")==null and game.tutorial_guide.banner.is_visible_in_tree(),"existing six-step tutorial owns first delivery")
 await first_trip(f)
 await load_hub(f.returnLoad)
 checked_guide("return_load")
 var before=await saved()
 var id=game.campaign().guidance.offerId
 await click("OpeningGuidanceNext")
 check(game.page=="board" and game.pages.quest_board.selected_id==id,"actual return offer opens in board")
 check((await saved()).state==before.state,"guide navigation does not accept job or advance time")
 game.navigate("hub");await settle()
 check(in_frame(node("OpeningGuidance")),"guide remains after leaving board")
 await load_hub(f.home)
 checked_guide("select_porters")
 before=await saved();await click("OpeningGuidanceFeatures")
 check(game.dialog.body.find_child("OpeningFeature_practice",true,false).text.contains("利用可"),"NORMAL practice status is native")
 check(game.dialog.body.find_child("OpeningFeature_dispatch",true,false).text.contains("利用条件あり"),"second team not unlocked early")
 game.dialog.close();await settle()
 check((await saved()).state==before.state,"feature dialog does not mutate save")
 await click("OpeningGuidanceNext")
 check(game.page=="party" and game.pages.guild_view.available(),"second porter shortcut enters existing guild")
 check((await saved()).state==before.state,"guild shortcut does not auto-select or hire")
 await load_hub(f.hard)
 checked_guide("select_porters")
 await click("OpeningGuidanceFeatures")
 check(game.dialog.body.find_children("*","Label",true,false).any(func(l):return l.text.contains("HARDでは前倒しなし")),"HARD reason shown")
 game.dialog.close();await settle()
 await load_hub(f.ready)
 checked_guide("accept_intro")
 before=await saved()
 id=game.campaign().guidance.offerId
 await click("OpeningGuidanceNext")
 check(game.pages.quest_board.selected_id==id and game.campaign().activeQuest==null,"guide points to correct intro but does not accept")
 check((await saved()).state==before.state,"intro browsing read-only")
 await load_hub(f.full)
 checked_guide("prepare_cargo")
 await load_hub(f.depart)
 checked_guide("depart")
 await click("OpeningGuidanceNext")
 check(game.page=="map","depart shortcut opens map, not road")
 for seed in [f.done,f.skip,f.legacy]:
  await load_hub(seed)
  check(game.campaign().guidance.nextAction=="none" and node("OpeningGuidance")==null,"completed/skipped/legacy guide absent")
  check(in_frame(node("HubMap")),"normal game controls available")
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)

func capture_step(label):
 if DisplayServer.get_name()=="headless":return
 await RenderingServer.frame_post_draw
 check(root.get_texture().get_image().save_png(evidence.path_join(label+".png"))==OK,label)

func first_trip(f):
 game.navigate("character");await settle()
 check("パーティ情報" in node("TutorialGuideText").text and "掲示板" not in node("TutorialGuideText").text,"party info describes visible exit")
 await capture_step("party")
 game.mock_shell.toggle_character();await settle()
 await game.act("select",[["character_yuno","character_gareth"]]);await settle()
 await game.act("accept",["astaris-east-0-0","character_yuno"]);await settle()
 game.navigate("map");await settle()
 check(game.destination=="east" and "出発する" in node("TutorialGuideText").text and not node("DepartButton").disabled,"preselected destination leads to departure")
 await capture_step("map")
 await click("DepartButton")
 await game.act("travel",["safe"]);await settle()
 var original=await saved()
 for drag in [false,true]:
  if drag:
   await game.update({"op":"campaign_load","data":original});await settle()
  var tip=game.board.tutorial_placement
  check(tip.get("id")=="character_gareth","real first escort in tutorial")
  if tip.is_empty():return
  await game.on_cell(tip.origin,true);await settle()
  check(game.selected==tip.id and "点線" in node("TutorialGuideText").text,"selection and destination linked")
  var cell=tip.cells[0]
  await capture_step("placement")
  if drag:await game.deploy_dragged(tip.id,cell)
  else:await game.on_cell(cell,true)
  await settle()
  check(game.board.unit_at(cell).get("id")==tip.id and game.board.tutorial_placement.is_empty(),"successful placement clears marks drag="+str(drag))
  check("隣接配置済み" in node("TutorialGuideText").text and "護送陣" in node("TutorialGuideText").text,"adjacency distinct from formation")
  if drag:await capture_step("adjacent")
  var moved=await saved()
  await game.update({"op":"campaign_load","data":moved});await settle()
  check(game.board.tutorial_placement.is_empty() and (await saved()).state==moved.state,"deployment reload does not repeat lesson or charge")
 await load_hub(f.initial)
 await game.act("accept",["astaris-east-0-0","character_yuno"]);await settle()
 await game.act("depart",["east"]);await game.act("travel",["safe"]);await settle()
 check(game.board.tutorial_placement.is_empty(),"solo has no escort marker")
 await game.act("begin");await settle()
 check(game.hud.buttons.action_attack.disabled and "通常攻撃不可" in node("TutorialGuideText").text and not game.hud.buttons.action_move.disabled,"porter reason without hover, move remains")
 await capture_step("porter")
 for cell in [24,26,28,29]:
  await game.choose_command("action_move");await game.on_cell(cell,true);await settle()
  if game.can_commit():await game.commit();await settle()
 check(game.state().get("result")!=null and "戦闘を終えて街道へ" in node("TutorialGuideText").text and not game.board.targeting,"breakthrough replaces target hints")
 await capture_step("finish")
 await load_hub(f.shopArrival)
 check("納品先" in node("HubFacility_weapon").text and "武器店" in node("TutorialGuideText").text,"arrival names actual shop")
 await capture_step("arrival")
 await click("HubFacility_weapon")
 check("◆" in node("FacilityChoice_delivery").text and "納品する" in node("TutorialGuideText").text,"inside store points at delivery")
 await capture_step("shop")
 await game.act("tutorialAction",["skip"]);await settle()
 game.navigate("hub");await settle()
 check("◆" not in node("HubFacility_weapon").text and not game.tutorial_guide.banner.visible,"skip removes delivery mark")
