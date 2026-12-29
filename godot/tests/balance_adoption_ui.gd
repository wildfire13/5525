extends "res://tests/ui_feedback_20261016.gd"
func load_case(seed):
 var reply=await game.update({"op":"campaign_load","data":seed});await settle()
 check(reply.get("ok",false),"native fixture load")
 if not reply.get("ok",false):quit(3)
func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true;await settle()
 var initial=await saved()
 check(initial.state.balanceRevision==1 and initial.state.growthTrial==40 and initial.state.roadTrial.profile=="60/20" and not initial.state.has("roadChoiceTrial"),"actual default game creation; road/XP on, choice trial off")
 var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/balance_adoption_ui_fixtures.cjs")
 await load_case(f.old)
 check(not game.campaign().activeQuest.rewards.has("characterXp"),"old active contract unchanged")
 check((await saved()).state.activeQuest.legacyBalance,"old contract marked on actual bridge load")
 await load_case(f.accepted)
 var q=game.campaign().activeQuest
 check(q.rewards.characterXp.onTime==40,"new active contract reward preview")
 await game.act("depart",[q.to]);await settle()
 game.navigate("map");await settle()
 check(node("RouteChoice_short")!=null and node("RouteChoice_short").text.contains("遭遇60%") and node("RouteChoice_safe").text.contains("遭遇20%"),"new game route UI uses production rates")
 check(node("RoadChoiceClue")==null,"experimental choice remains disabled")
 await load_case(f.result)
 var r=game.campaign().result
 check(r.xpRecipients.has("character_yuno") and not r.xpRecipients.has("character_mirei"),"actual receipt excludes KO")
 game.results_view.pending.clear()
 game.results_view.restore_quest(game.campaign())
 var receipt=game.results_view.pending[-1]
 var ko=receipt.members.filter(func(m):return m.id=="character_mirei")[0]
 var alive=receipt.members.filter(func(m):return m.id=="character_yuno")[0]
 check(ko.xp_gain==0 and alive.xp_gain==40,"restored receipt matches actual recipient values")
 game.results_view.pending.clear()
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)

