extends "res://tests/ui_feedback_20261016.gd"
## UI-only A regression: current production UI, fixed 1920x1080, isolated fixture saves.
func rects():
 var result={}
 for kind in ["action_attack","action_move","action_skill","items","action_defend","orders"]:
  if game.hud.buttons.has(kind):result[kind]=game.hud.buttons[kind].get_global_rect()
 return result
func assert_rects(before: Dictionary,after: Dictionary,label: String):
 for kind in before:
  if after.has(kind):check(before[kind]==after[kind],label+" "+kind+" "+str(before[kind])+" -> "+str(after[kind]))
func warehouse_check(seed):
 var next=seed.duplicate(true);next.state.warehouse={"armor-silver-1":2}
 await game.update({"op":"campaign_load","data":next});await settle()
 var ids=game.campaign().selected;var a=str(ids[0]);var b=str(ids[1]);var view=game.pages.warehouse_view
 game.navigate("party");await settle();await click("FacilityChoice_warehouse")
 game.mock_shell.activate(a);await settle()
 check(view.owner_id==a and node("RosterMember_"+a).get_meta("selected",false),"warehouse first owner and highlighted roster match")
 var gear=node("WarehouseItem_warehouse_armor-silver-1")
 if gear!=null:
  var native_gear=game.campaign().warehouseView.entries.filter(func(entry):return entry.id=="armor-silver-1")[0].get("definition",{})
  var brief=gear.brief()
  if native_gear.is_empty():check(not brief.contains("DEF 物0 / 火0"),"unknown gear definition must not fabricate zero defense: "+brief)
  else:check(int(native_gear.get("def",0))==6 and int(native_gear.get("defFire",0))==2 and brief.contains("DEF 物6 / 火2"),"silver armor displays native DEF 6/fire 2")
 else:check(false,"silver armor warehouse row")
 await click("WarehouseReturn");await click("FacilityChoice_guild")
 game.mock_shell.activate(b);await settle()
 check(game.pages.party_uid==b,"select different person via guild roster")
 game.pages.facility_entry.back();await settle();await click("FacilityChoice_warehouse")
 check(view.owner_id==b and game.pages.party_uid==b and node("RosterMember_"+b).get_meta("selected",false),"reenter warehouse respects newly selected person and highlight ("+a+" -> "+b+" actual "+view.owner_id+")")
 var stored=node("WarehouseStorage")
 check(stored!=null and stored.find_children("*","Label",true,false).any(func(l):return l.text.contains(game.member_name(b)+"所持")),"warehouse ledger target matches roster selected person")
 var held=int(game.campaign().characters[b].inventory.get("armor-silver-1",0))
 var unrelated=int(game.campaign().characters[a].inventory.get("armor-silver-1",0))
 var qty=node("WarehouseQuantity_armor-silver-1");qty.value=1;await settle()
 var withdraw=node("WarehouseTransfer")
 if withdraw!=null and not withdraw.disabled:
  await click("WarehouseTransfer")
  check(int(game.campaign().characters[b].inventory.get("armor-silver-1",0))==held+1 and int(game.campaign().characters[a].inventory.get("armor-silver-1",0))==unrelated,"withdraw applies exactly once to the highlighted recipient")
 else:check(false,"withdrawal enabled for seeded inventory")
func shop_check(seed):
 var next=seed.duplicate(true);next.state.location="east";next.state.gold=1000
 var first=str(next.state.selected[0]);next.state.characters[first].inventory={}
 await game.update({"op":"campaign_load","data":next});await enter_facility("shop")
 game.mock_shell.activate(first);await settle()
 var shop=game.pages.shop_view;shop.set_inventory_tab("inventory");await settle()
 await click("Product_javelin-wood")
 var before=node("ShopComparisonBuy").get_global_rect();var exit_before=node("ShopExit").get_global_rect();var product=node("Product_javelin-wood").get_global_rect()
 var money=int(game.campaign().gold)
 await click("ShopComparisonBuy")
 check(game.campaign().gold<money and game.campaign().characters[first].inventory.get("javelin-wood",0)==1,"actual purchase receives one item")
 check(node("ShopComparisonBuy").get_global_rect()==before,"purchase action stable "+str(before)+" -> "+str(node("ShopComparisonBuy").get_global_rect()))
 check(node("ShopExit").get_global_rect()==exit_before,"exit button stable after receipt "+str(exit_before)+" -> "+str(node("ShopExit").get_global_rect()))
 check(node("Product_javelin-wood").get_global_rect()==product,"catalog product stable after receipt")
 var link=node("ShopOpenRecipientInventory")
 check(link!=null and root.get_visible_rect().encloses(link.get_global_rect()) and not before.intersects(link.get_global_rect()),"recipient shortcut remains visible away from previous purchase hit target")
func board_check(seed):
 await game.update({"op":"campaign_load","data":seed});await settle()
 game.navigate("board");await settle()
 check(not game.pages.quest_board.selected_id.is_empty(),"non-empty current-location board selects offer")
 var live=game.data.duplicate(true)
 # Empty presentation projection only; no save/request changes. Godot currently has no departure filter.
 game.data.campaign.board=[];game.data.campaign.activeQuest=null;game.render();await settle()
 check(game.pages.quest_board.selected_id.is_empty() and not node("QuestDetail").visible and node("QuestDetailActions")==null,"empty board projection has no old details or actionable stale offer")
 game.data=live;game.render();await settle()
func battle_check():
 await game.update({"op":"campaign_start","returningPlayer":false})
 await game.act("createPlayer",[{"job":"job_porter","race":"human","skipTutorial":true,"difficulty":"hard"}])
 var id=game.campaign().playerProfile.memberId
 await game.act("select",[[id,"character_mirei","character_shion","character_merina","character_rio"]])
 await game.act("depart",["east"]);await game.act("travel",["safe"]);await settle()
 if node("RoadFormation")==null:check(false,"road battle fixture deployment");return
 await click("RoadFormation");await game.act("begin");await settle()
 var first=game.state().actor
 var before=rects()
 await game.choose_command("action_move");await game.on_cell(33);await settle()
 check(game.preview_ready and game.pending==33,"native move forecast available")
 assert_rects(before,rects(),"move forecast")
 game.hud.open_range_reference();await settle()
 check(game.hud.range_reference,"native move range reference opens")
 assert_rects(before,rects(),"range reference")
 game.hud.close_reference();await settle()
 assert_rects(before,rects(),"range reference return")
 await game.on_cell(33,true);await settle()
 check(node("UndoMove")!=null,"native real move exposes UndoMove")
 assert_rects(before,rects(),"after move / undo appearance")
 var repair_rect=Rect2()
 if node("UndoMove")!=null:
  var undo_rect=node("UndoMove").get_global_rect()
  var moved=game.data.duplicate(true);game.data=game.data.duplicate(true);game.data.choices.action_repair_cargo=[null];game.render();await settle()
  repair_rect=node("RepairCargoButton").get_global_rect()
  check(node("UndoMove").get_global_rect()==undo_rect and not undo_rect.intersects(repair_rect),"Undo and repair occupy separate stable targets")
  check(game.hud.left_panel.lower_scroll.get_global_rect().encloses(repair_rect),"both optional commands usable in FHD without clipping")
  assert_rects(before,rects(),"both optional choices")
  game.data=moved;game.render();await settle()
  await click("UndoMove")
  check(game.state().actor==first and game.state().actions==0 and node("UndoMove")==null,"undo preserves actor and original action count")
  assert_rects(before,rects(),"after undo disappearance")
 # This is a presentation-only synthetic choice to exercise conditional repair without modifying the native simulation.
 var live=game.data.duplicate(true);game.data=game.data.duplicate(true);game.data.choices.action_repair_cargo=[null];game.render();await settle()
 check(node("RepairCargoButton")!=null,"repair action can appear when bridge choice supplied")
 check(node("RepairCargoButton").get_global_rect()==repair_rect,"repair remains at its own slot without UndoMove")
 assert_rects(before,rects(),"on repair choice appearance")
 game.data=live;game.render();await settle()
 check(node("RepairCargoButton")==null,"repair hidden after choice removed")
 assert_rects(before,rects(),"on repair choice disappearance")
 for kind in rects():check(root.get_visible_rect().encloses(rects()[kind]),"FHD command fits viewport "+kind)
func run():
 create_timer(120).timeout.connect(func(): print("FAIL phase A watchdog");quit(2))
 root.size=Vector2i(1920,1080)
 game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true;await settle()
 var seed=await saved()
 await warehouse_check(seed)
 await shop_check(seed)
 await board_check(seed)
 await battle_check()
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)
