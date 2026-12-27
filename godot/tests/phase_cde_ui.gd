extends "res://tests/ui_feedback_20261016.gd"
func load_seed(seed):
 var reply=await game.update({"op":"campaign_load","data":seed});await settle()
 check(reply.get("ok",false),"canonical fixture loaded")
func snapshot():return await saved()
func in_frame(control):
 return control!=null and control.is_visible_in_tree() and control.get_viewport().get_visible_rect().encloses(control.get_global_rect())
func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true
 var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/phase_cde_ui_fixtures.cjs")
 await load_seed(f.deploy)
 var before=await snapshot()
 var reach=game.board.deployment_hover_summary(game.data,"character_shion",3)
 var native=f.expected
 check(reach.reachableEnemies==native.reachableEnemies and reach.attackers==native.attackers,"placement Swift Boots actual move+reach agrees with native")
 var fer=game.board.deployment_hover_summary(game.data,"character_feri",4)
 check(int(fer.turnRank)==int(f.feriExpected.turnRank) and fer.turnRank>10,"placement forecast includes SPD 1 beyond 10")
 check((await snapshot()).state==before.state,"placement preview read only")
 await load_seed(f.battle)
 var first=game.data.allyFirstTurns.entries.filter(func(x):return x.id=="character_feri")[0]
 check(game.data.queue.size()==10 and first.rank>10 and first.status=="predicted","default 10 unchanged and first-turn projection includes SPD 1")
 var button=node("BattleOrderDetails");check(in_frame(button),"order details access inside FHD")
 before=await snapshot();await click("BattleOrderDetails");await settle()
 var rank=node("FirstTurn_character_feri")
 if rank==null:rank=game.dialog.body.find_child("FirstTurn_character_feri",true,false)
 check(rank!=null and rank.text.contains(str(int(first.rank))),"Feri rank shown in order detail")
 check(in_frame(rank),"Feri first turn visible in FHD detail without scrolling")
 check(game.dialog.body.find_children("OrderDetail_*","Label",true,false).size()==10,"all legacy 10 detail slots retained")
 check(game.dialog.body.find_child("FirstTurnHeading",true,false).text.contains("予測"),"projection qualified rather than guaranteed")
 game.dialog.close();await settle();check((await snapshot()).state==before.state,"order detail read only")
 await load_seed(f.tactical)
 var native_threat=game.data.threatRank
 var escape=game.data.escapePreview
 check(game.data.threatRankStatus=="outside" or native_threat>1,"actual non-field threat not false #1")
 var card=node("HardThreatCard");check(card!=null,"campaign threat card exists")
 var labels=card.find_children("*","Label",true,false)
 var expected_title=preload("res://battle_text.gd").threat_rank_label(game.data)
 check(labels.any(func(l):return l.text.contains(expected_title)),"threat card label from native rank/status")
 check(not node("CampaignThreatReadout").visible,"threat detail hidden at command menu")
 var positions={}
 for id in ["action_attack","action_move","action_skill","action_item","action_defend","orders"]:
  if game.hud.buttons.has(id):positions[id]=game.hud.buttons[id].get_global_rect().get_center()
 before=await snapshot();await game.choose_command("action_move");await settle()
 var readout=node("CampaignThreatReadout")
 check(readout!=null and readout.visible and readout.text.contains("安全マス%d箇所"%escape.safeCells.size()),"same-panel command reveals native safe cells")
 check(readout.text.contains("中断候補あり")==escape.canCancel,"interrupt candidate only from native")
 for id in positions:
  check(game.hud.buttons[id].get_global_rect().get_center().is_equal_approx(positions[id]),"command position stable "+id)
 check((await snapshot()).state==before.state,"threat decision preview read only")
 for option in ["short","safe"]:
  await load_seed(f.road);game.navigate("dispatch");await settle()
  var desk=game.campaign().desk
  var evt=desk.inbox.filter(func(x):return x.kind=="road")[0]
  var party=desk.parties.filter(func(p):return p.id==evt.partyId)[0]
  before=await snapshot();await click("Event"+str(int(evt.id)));await settle()
  for item in [["Resolve","short"],["Detour","safe"]]:
   var control=node(item[0]);var detail=node("RoadChoice_"+item[1]);var quote=party.roadChoices[item[1]]
   check(in_frame(control) and control.text==quote.label,"native road label displayed "+item[1])
   check(in_frame(detail) and detail.text.contains(str(int(quote.arrivalAt))+"時間目") and detail.text.contains("追加 %d時間"%quote.extraHours),"native arrival and time displayed "+item[1])
   var expected_slack="期限%d時間超過"%-int(quote.slack) if quote.slack<0 else "期限ちょうど" if quote.slack==0 else "期限余裕%d時間"%int(quote.slack)
   check(detail.text.contains(expected_slack),"native deadline margin displayed "+item[1])
  check((await snapshot()).state==before.state,"road choice browsing read only")
  await click("Cancel");await settle();check((await snapshot()).state==before.state,"road choice cancel read only")
  await click("Event"+str(int(evt.id)));await settle();await click("Resolve" if option=="short" else "Detour");await settle()
  var current=game.campaign().desk.parties.filter(func(p):return p.id==evt.partyId)[0]
  check(current.arrivalAt==party.roadChoices[option].arrivalAt and game.campaign().worldTime==desk.now,"committed route agrees with preview "+option)
 for item in [["buried",false],["hired",true]]:
  await load_seed(f[item[0]]);game.navigate("dispatch");await settle()
  before=await snapshot()
  await click("DispatchWorkshop");await settle();await click("DispatchWorkshopPicker");await settle()
  var assistant=game.dialog.body.find_child("DispatchWorkshopAssistant",true,false)
  var eligible=false
  for i in range(assistant.item_count):
   if assistant.get_item_metadata(i)=="character_rio":eligible=true
  check(eligible==item[1],"prior burial excludes assistant/training until predecessor officially hired "+item[0])
  game.dialog.close();await settle();check((await snapshot()).state==before.state,"assistant selection read only")
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)
