extends "res://tests/ui_feedback_20261016.gd"
## Existing native logisticsComparison, real workshop dialog, fixed FHD; no new goal or transaction.
func fixture(seed: Dictionary,stock: bool,gold: int,credit: int)->Dictionary:
 var env=seed.duplicate(true)
 env.state.completed=2;env.state.gold=gold;env.state.warehouse={"armor-silver-1":1} if stock else {}
 env.state.townCredit={"astaris":0,"east":0,"north":credit}
 return env
func scenario(seed,stock,gold,credit):
 await game.update({"op":"campaign_load","data":fixture(seed,stock,gold,credit)});await settle()
 game.navigate("party");await settle();await click("FacilityChoice_guild")
 var guild=game.pages.guild_view
 var target=guild.current_id
 var reply=await game.engine.request({"op":"campaign","action":"logisticsComparison","args":[{"targetItemId":"armor-silver-1","targetId":target}]})
 var cmp=reply.logisticsComparison
 var before=await saved()
 await guild.open_workshop_dialog();await settle()
 var hd=cmp.options.filter(func(o):return o.id=="handDown")[0]
 var direct=cmp.options.filter(func(o):return o.id=="directBuy")[0]
 var owner=node("LogisticsWearer");var h=node("LogisticsOpt_handDown");var d=node("LogisticsOpt_directBuy");var m=node("LogisticsOpt_contractDelivery");var cash=node("LogisticsOpt_selfPurchase")
 check(owner!=null and owner.text.contains(game.member_name(target)),"same target for all options")
 check(h!=null and h.text.contains(guild.logistics_cost(hd)) and h.text.contains(guild.logistics_risk(hd)),"handDown real amount/time/weight/credit/risk")
 check(h.text.contains("倉庫から出庫")==stock,"real stock route guidance only when stock present")
 check(d!=null and d.text.contains(guild.logistics_cost(direct)) and d.text.contains(guild.logistics_risk(direct)),"direct real amount/time/weight/credit/risk")
 check(d.text.contains("[不可]")==not direct.available,"direct availability follows current quote")
 check(m!=null and m.text.contains(cmp.contractDelivery.risk) and m.text.contains("信用 +"+str(int(cmp.contractDelivery.creditDelta))),"material route risk and actual credit")
 check(cash!=null and cash.text.contains(cmp.selfPurchase.risk) and cash.text.contains("自費購入"),"separate self purchase risk")
 var close=node("WorkshopClose");var s=game.dialog.body.get_parent()
 var action_rect=close.get_global_rect()
 check(Rect2(Vector2.ZERO,Vector2(game.dialog.window.size)).encloses(action_rect),"close visible in modal FHD")
 for row in [h,d,m,cash]:
  s.ensure_control_visible(row);await frames()
  check(s.get_global_rect().encloses(row.get_global_rect()),str(row.name)+" viewable by scroll in FHD")
  check(close.get_global_rect()==action_rect,"action footer unaffected by scrolling")
 game.dialog.close();await settle()
 var after=await saved()
 check(after.state.gold==before.state.gold and after.state.worldTime==before.state.worldTime and after.state.warehouse==before.state.warehouse,"inspection/scroll/close never mutates time, price, stock")
func run():
 create_timer(120).timeout.connect(func():print("FAIL B UI watchdog");quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true
 await game.new_game();await settle()
 var seed=await saved()
 await scenario(seed,true,1000,0)
 await scenario(seed,false,100,2)
 game.navigate("map");await settle()
 check(node("StoryObjective")!=null and node("StoryObjective").text.begins_with("本編"),"existing main story objective retained")
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)
