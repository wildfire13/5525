extends "res://tests/ui_feedback_20261016.gd"
func load_case(seed):
 var response=await game.update({"op":"campaign_load","data":seed});await settle()
 check(response.get("ok",false),"fixture load")
 if not response.get("ok",false):quit(3)
 game.navigate("map");await settle()
func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true;await settle()
 var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/wave4_ui_fixtures.cjs")
 await load_case(f.legacy)
 check(node("RoadChoiceClue")==null and not node("RouteChoice_safe").text.contains("比較"),"legacy normal route")
 for choice in ["speed","growth"]:
  await load_case(f.fork)
  var before=await saved()
  var event=game.campaign().roadChoiceEvent
  var q=event.choices.filter(func(o):return o.id==choice)[0].routes.safe
  check(node("RoadChoiceClue")!=null and node("RouteChoice_safe").text.contains("比較"),"eligible second leg")
  await click("RouteChoice_safe")
  var modal=game.dialog.window
  check(modal!=null and node("RoadChoiceConfirm_speed")!=null and node("RoadChoiceConfirm_growth")!=null,"actual modal both choices")
  var labels=modal.find_children("*","Label",true,false).map(func(n):return n.text)
  check(labels.any(func(t):return t.contains("＋15 EXP")) and labels.any(func(t):return t.contains("遭遇率20%")) and labels.any(func(t):return t.contains("交戦なし")),"native reward and risk visible")
  for id in ["RoadChoiceConfirm_speed","RoadChoiceConfirm_growth","RoadChoiceCancel"]:
   var btn=node(id)
   check(Rect2(Vector2.ZERO,Vector2(modal.size)).encloses(btn.get_global_rect()),"modal action bounds "+id)
  check((await saved()).state==before.state,"opening read-only")
  await click("RoadChoiceCancel")
  check((await saved()).state==before.state,"cancel read-only")
  await click("RouteChoice_safe")
  await click("RoadChoiceConfirm_"+choice)
  var after=await saved()
  print("MOVE ",before.state.worldTime," + ",q.moveHours," => ",after.state.worldTime," phase ",game.campaign().phase);check(after.state.worldTime==before.state.worldTime+q.moveHours and game.campaign().phase in ["arrival","town"],"actual one-time move including auto-arrival")
  check(not game.campaign().has("roadChoiceEvent"),"decision no longer offered")
  await game.act("travelWithChoice",[event.key,choice,"safe"]);await settle()
  check((await saved()).state==after.state,"repeat key does not move")
  if game.campaign().phase=="arrival":await game.act("arrive",[]);await settle()
  await game.act("completeQuest",[]);await settle()
  var receipt=game.campaign().result.roadDecision
  check(receipt.choice==choice and receipt.xpEach==(15 if choice=="growth" else 0),"receipt actual native choice")
  check(node("RoadDecisionResult")!=null,"result summary visible")
  if game.results_view.active:
   var result=game.results_view.current
   check(result.road_decision==receipt,"result bound to settled receipt")
   game.results_view.pending.clear()
   game.results_view.restore_quest(game.campaign())
   check(game.results_view.pending[0].road_decision==receipt,"restored summary retains decision")
   game.results_view.pending.clear()
   await game.results_view.advance_to("hub");await settle()
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)
