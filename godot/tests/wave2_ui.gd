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
