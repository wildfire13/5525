extends "res://tests/ui_feedback_20261016.gd"
const M="character_mirei"
const T="character_teo"
const A="party-1"
const B="party-2"
const ARMOR="armor-silver-1"
var links=0
func desk():return game.campaign().desk
func hold():return await saved()
func press(name_: String):
 var item=node(name_)
 if item==null or not item is Button or item.disabled or not item.is_visible_in_tree():
  print("FAIL unavailable UI ",name_," tab=",game.dispatch_desk.tab," notice=",game.notice," desk=",desk().focus if game.campaign().has("desk") else "")
  quit(1);return
 var parent=item.get_parent()
 while parent!=null and not parent is Window:
  if parent is ScrollContainer:
   parent.ensure_control_visible(item);await frames();break
  parent=parent.get_parent()
 var viewport=item.get_viewport()
 var rect=item.get_global_rect()
 var frame=viewport.get_visible_rect()
 print("RECT ",name_," ",rect," FRAME ",frame)
 check(frame.encloses(rect),name_+" FHD")
 item.pressed.emit();await settle()
func reload_now():
 var data=await hold()
 var r=await game.update({"op":"campaign_load","data":data});await settle()
 check(r.get("ok",false),"reload canonical snapshot")
func focus(id: String):
 if desk().focus!=id:await press("Focus"+id)
func orders():
 if game.dispatch_desk.tab!="orders":await press("Taborders")
func accept(id: String):
 if game.dispatch_desk.tab!="board":await press("Tabboard")
 await press("Offer"+id);await press("Accept")
 check(desk().parties.filter(func(p):return p.id==desk().focus)[0].quest.id==id,"selected offer ID became active")
func drain():
 for i in range(40):
  var v=desk()
  if v.inbox.is_empty() and not v.parties.any(func(p):return p.order!=null):return
  var e
  if v.next!=null:
   var choices=v.inbox.filter(func(row):return row.id==v.next)
   if not choices.is_empty():e=choices[0]
  if e==null and not v.inbox.is_empty():
   var choices=v.inbox.filter(func(row):return node("Event"+str(int(row.id)))!=null and not node("Event"+str(int(row.id))).disabled)
   if not choices.is_empty():e=choices[0]
  if e!=null:
   var at=game.campaign().worldTime
   if e.kind=="delivery" and v.parties.any(func(p):return p.id==e.partyId and p.quest is Dictionary and p.quest.id=="astaris-west-emma"):
    check(game.campaign().emmaWorkshop.stage=="accepted","arrival alone cannot restore loom")
   await press("Event"+str(int(e.id)))
   if e.kind=="linkup":
    links+=1;await press("ResolveLink")
    check(game.campaign().worldTime==at,"linkup response does not advance time")
   elif e.kind in ["road","delivery"]:await press("Resolve")
  else:await press("Advance")
 check(false,"drain bound");quit(1)
func move(to):
 await orders();await press("Move"+to);await drain()
func workshop_action(id,who):
 await orders()
 await press("DispatchWorkshop")
 var at=game.campaign().worldTime;var gold=game.campaign().gold
 var control=node("WorkshopAction_"+id+"_"+who)
 check(control!=null,"native authorized row presented "+id)
 await press("WorkshopAction_"+id+"_"+who)
 check(game.campaign().worldTime==at,"workshop action no elapsed time "+id)
 if id=="buyArmor":check(game.campaign().gold<gold,"actual direct buy charged")
func option_id(control,id):
 for i in range(control.item_count):
  if control.get_item_metadata(i)==id:control.select(i);return true
 return false
func compare(assistant=""):
 await orders();await press("DispatchWorkshop");await press("DispatchWorkshopPicker")
 var target=node("DispatchWorkshopTarget");var reserve=node("DispatchWorkshopAssistant")
 check(option_id(target,M),"first party wearer selectable")
 check(not option_id(reserve,T),"second party cannot be chosen as assistant")
 check(option_id(reserve,assistant),"eligible reserve or blank selectable")
 await press("DispatchWorkshopCompare")
 while game.engine.busy:await process_frame
 await settle()
 check(node("LogisticsWearer")!=null and node("LogisticsWearer").text.contains(game.member_name(M)),"real quote target after picker")
 check(node("LogisticsOpt_handDown")!=null and node("LogisticsOpt_directBuy")!=null and node("LogisticsOpt_contractDelivery")!=null,"all three valid comparison routes")
func loom_art(restored):
 var before=await hold()
 await press("EmmaLoomImage")
 var picture=game.dialog.body.find_child("EmmaLoomIllustration",true,false)
 var path="res://assets/story_events/emma_loom_after.png" if restored else "res://assets/story_events/emma_loom_before.png"
 check(picture!=null and picture.texture!=null and picture.texture.resource_path==path,"correct approved loom image by native stage")
 if picture!=null:
  check(picture.get_viewport().get_visible_rect().encloses(picture.get_global_rect()) and picture.size.x>=620 and picture.size.y>=349,"whole loom picture inside FHD detail")
  print("LOOM IMAGE ",picture.texture.resource_path if picture.texture!=null else "missing"," ",picture.get_global_rect())
 await press("EmmaLoomClose")
 check((await hold()).state==before.state,"loom photo viewing advances neither time nor state")
func route(mode,seed):
 await game.update({"op":"campaign_load","data":seed});await settle()
 game.navigate("dispatch");await settle();await press("Splitcharacter_teo")
 check(game.campaign().get("emmaWorkshop")==null,"no story before source")
 check(node("EmmaLoomImage")==null,"no illustration before event")
 await focus(B);await orders()
 check(node("DispatchWorkshop")==null and desk().workshopActions.is_empty(),"no workshop action or wrong owner from second team")
 await focus(A)
 var P=game.campaign().selected[0]
 var before=await hold()
 await compare("character_rio")
 check(node("LogisticsOpt_handDown").text.contains("引渡可")== (mode=="stock"),"existing gear varies by initial stock")
 await press("WorkshopClose")
 var after=await hold()
 check(after.state.gold==before.state.gold and after.state.worldTime==before.state.worldTime and after.state.selected==before.state.selected,"comparison/selection/close is read only")
 var quote=(await game.engine.request({"op":"campaign","action":"logisticsComparison","args":[{"targetItemId":ARMOR,"targetId":M,"assistantId":"character_rio"}]})).logisticsComparison
 var source=quote.contractDelivery.offerId if mode=="craft" else "astaris-west-0-1"
 await accept(source);await move("north" if mode=="craft" else "west")
 check(game.campaign().emmaWorkshop.stage=="available" and game.campaign().emmaWorkshop.source.offerId==source,"real source settlement unlocks named followup")
 await reload_now();await orders()
 check(node("DeskStoryObjective")!=null and node("DeskEmmaPin")!=null and node("DeskEmmaObjective")!=null,"main and Emma goal coexist after reload")
 if mode=="stock":await loom_art(false)
 var fixed_pin=node("DeskEmmaPin").get_global_rect()
 print("RECT DeskEmmaPin ",fixed_pin," STORY ",node("DeskStoryObjective").get_global_rect())
 await press("Tabboard")
 check(node("DeskEmmaPin")!=null and node("DeskEmmaPin").get_global_rect()==fixed_pin,"fixed Emma pin remains on board tab")
 await orders()
 check(node("DispatchEmmaReceipt")!=null and node("DispatchEmmaReceipt").text.contains(desk().parties[0].settlement.emmaWorkshop.text),"first receipt contains exact event snapshot")
 if mode=="buy":
  var balance=game.campaign().gold
  await workshop_action("buyArmor",M)
  check(balance-game.campaign().gold==quote.options.filter(func(o):return o.id=="directBuy")[0].price,"actual direct buy matches displayed price")
 await move("astaris")
 if mode=="craft":
  await workshop_action("depositSilver",P)
  await compare("character_rio");check(node("WorkshopStartCraft")!=null and not node("WorkshopStartCraft").disabled,"real silver + reserve craft ready")
  var balance=game.campaign().gold
  await press("WorkshopStartCraft")
  var job=game.campaign().workshop.active
  check(job is Dictionary and job.sourceOfferId==source,"same delivered material used for craft")
  check(balance-game.campaign().gold==quote.contractDelivery.craftCost,"actual craft cost matches quote")
  check(job.finishAt-game.campaign().worldTime==quote.contractDelivery.craftHours,"actual craft time matches quote")
  await focus(B);await move("west")
  await focus(A)
  while game.campaign().worldTime<job.finishAt:
   await orders();await press("Rest");await drain()
  await compare()
  await press("WorkshopClaim_"+job.id)
 if mode!="buy":
  await workshop_action("withdrawArmor",M);await workshop_action("equipArmor",M)
 check(game.campaign().characters[M].armor==ARMOR,"same wearer actual armor")
 await reload_now();await orders()
 check(desk().parties[0].loads[M].total==quote.targetWeight.after,"actual target load matches native quote")
 check(desk().parties.size()==2,"never merge squads")
 var at=game.campaign().worldTime
 await press("DeskEmmaOffer")
 check(node("DeskEmmaOfferText")!=null and node("DeskEmmaOfferText").text.contains("織機"),"actual named followup text before accept")
 check(game.campaign().worldTime==at and game.campaign().emmaWorkshop.stage=="available","offer inspection does not accept or advance")
 await press("Accept");await reload_now();await orders()
 check(game.campaign().emmaWorkshop.stage=="accepted" and game.campaign().emmaWorkshop.partyId==A,"actual accepted party and persistent pin")
 if mode=="stock":await loom_art(false)
 if mode=="craft":
  await press("Movewest");await focus(B);await orders();await press("Moveastaris");await focus(A);await drain()
 else:await move("west")
 await reload_now();await orders()
 check(game.campaign().emmaWorkshop.stage=="restored" and game.campaign().emmaWorkshop.completion.offerId=="astaris-west-emma","actual settlement restores loom once")
 check(node("DispatchEmmaReceipt")!=null and node("DispatchEmmaReceipt").text.contains(desk().parties[0].settlement.emmaWorkshop.text),"restored per-party receipt visible")
 if mode=="stock":await loom_art(true)
 await press("Tabboard")
 var jobs=desk().parties[0].offers.filter(func(q):return q.to=="astaris" and q.name.begins_with("エマの布に包んで"))
 check(not jobs.is_empty(),"actual return cargo renamed only after restoration")
 if not jobs.is_empty():
  await press("Offer"+jobs[0].id);check(node("DeskEmmaOfferText")!=null,"return cargo story seen before acceptance")
  await press("Accept");await move("astaris")
 check(game.campaign().emmaWorkshop.stage=="restored","return settlement retains restored state")
 check(not desk().parties[0].offers.any(func(q):return q.id=="astaris-west-emma"),"repair offer cannot repeat")
 print("ROUTE ",mode," at=",game.campaign().worldTime," gold=",game.campaign().gold," RP=",game.campaign().partyRP)
# Same scenario through the other actual squad: complete a real silver job,
# bring the material home, cancel a handoff once then commit exactly one.
func secondary_source(seed):
 await game.update({"op":"campaign_load","data":seed});await settle()
 game.navigate("dispatch");await settle();await press("Splitcharacter_teo")
 var P=game.campaign().selected[0]
 await focus(B);await orders()
 var offers=desk().parties[1].offers.filter(func(q):return q.get("materialReward") is Dictionary)
 check(not offers.is_empty(),"second squad receives an actual material offer")
 if offers.is_empty():return
 var source_offer=offers[0]
 var source_start=game.campaign().worldTime;var source_gold=game.campaign().gold
 var source_roles=desk().parties[1].roleSummary
 await accept(source_offer.id)
 var quoted=(await game.engine.request({"op":"campaign","action":"logisticsComparison","args":[{"targetItemId":ARMOR,"targetId":M,"assistantId":"character_rio"}]})).logisticsComparison.contractDelivery
 check(quoted.partyId==B and quoted.escortMissing==(source_roles.escorts==0),"material quote uses actual second squad escort availability")
 await move("north")
 print("SECOND_SOURCE ",JSON.stringify({"offer":source_offer.id,"party":B,"roles":source_roles,"deadline":source_offer.deadline,"estimatedHours":source_offer.hours,"actualHours":game.campaign().worldTime-source_start,"quoteMargin":quoted.deadlineMargin,"settlement":desk().parties[1].settlement,"goldDelta":game.campaign().gold-source_gold}))
 check(game.campaign().emmaWorkshop.source.offerId==offers[0].id and game.campaign().characters[T].inventory.get("north-silver",0)==1,"second squad actual silver receipt and Emma source")
 await move("astaris")
 await press("Tabgoods")
 var id="Give_"+T+"_"+str(P)+"_north-silver"
 var before=await hold()
 await press(id);await press("Cancel")
 var cancelled=await hold()
 check(before.state.worldTime==cancelled.state.worldTime and before.state.characters[T].inventory==cancelled.state.characters[T].inventory,"handoff preview/cancel no time or loss")
 await press(id);await press("GiveConfirm")
 check(game.campaign().characters[T].inventory.get("north-silver",0)==0 and game.campaign().characters[P].inventory.get("north-silver",0)==1,"actual second to first material handoff")
 await focus(A);await workshop_action("depositSilver",P)
 check(game.campaign().warehouse.get("north-silver",0)==1 and game.campaign().characters[P].inventory.get("north-silver",0)==0,"real warehouse deposit traces same silver")
 await orders();await press("DeskEmmaOffer");await press("Accept")
 var repair=desk().parties[0].quest;var repair_start=game.campaign().worldTime;var repair_gold=game.campaign().gold
 var repair_roles=desk().parties[0].roleSummary
 await move("west")
 print("FIRST_REPAIR ",JSON.stringify({"offer":repair.id,"party":A,"roles":repair_roles,"deadline":repair.deadline,"actualHours":game.campaign().worldTime-repair_start,"settlement":desk().parties[0].settlement,"goldDelta":game.campaign().gold-repair_gold}))
 check(game.campaign().emmaWorkshop.stage=="restored","first squad completes genuine followup after second's source job without requiring armor")
 await reload_now();await orders();await press("Tabboard")
 var back=desk().parties[0].offers.filter(func(q):return q.to=="astaris" and q.name.begins_with("エマの布に包んで"))
 check(not back.is_empty(),"restored return job from two distinct delivery squads")
 if not back.is_empty():
  await press("Offer"+back[0].id);await press("Accept");await move("astaris")
 check(desk().parties.size()==2,"two independent delivery squads preserved")
 print("ROUTE secondary at=",game.campaign().worldTime," gold=",game.campaign().gold," RP=",game.campaign().partyRP)

func run():
 create_timer(175).timeout.connect(func():print("FAIL B story watchdog");quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true
 var fixtures=preload("res://tests/ui_current_fixture.gd").generate("res://tests/phase_b_emma_ui_fixtures.cjs")
 # Standalone boundary: receipt created by native settlement; main pin retained with optional objective.
 await game.update({"op":"campaign_load","data":fixtures.result});await settle()
 check(node("ResultEmmaGoal")!=null,"restored ordinary receipt shows actual Emma narrative")
 await game.update({"op":"campaign_load","data":fixtures.single});await settle()
 game.navigate("map");await settle()
 check(node("StoryObjective")!=null and node("EmmaObjective")!=null,"single map main/optional goal visible")
 await press("EmmaMapBoard")
 check(game.pages.quest_board.selected_id=="astaris-west-emma" and node("QuestEmmaGoal")!=null,"map opens exact live followup without accepting")
 await loom_art(false)
 await game.update({"op":"campaign_load","data":fixtures.restored});await settle()
 game.navigate("map");await settle()
 check(node("EmmaObjective")!=null and node("EmmaLoomImage")!=null,"restored single map retains goal and art access")
 await loom_art(true)
 for mode in ["stock","buy","craft"]:await route(mode,fixtures[mode])
 check(links==1,"actual crossing once")
 await secondary_source(fixtures.craft)
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)
