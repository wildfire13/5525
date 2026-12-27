extends "res://tests/ui_feedback_20261016.gd"

func inside(control):
 return control!=null and control.is_visible_in_tree() and Rect2(Vector2.ZERO,Vector2(root.size)).encloses(control.get_global_rect())

func footer(label):
 var party=node("FooterPartyButton")
 var panel=node("StatusFooter")
 var controls=node("MapControls")
 print("RECT ",label," footer=",panel.get_global_rect()," party=",party.get_global_rect()," map controls=",controls.get_global_rect())
 check(inside(panel) and panel.get_global_rect().end.y==1080,label+" full footer boundary")
 check(inside(party) and panel.get_global_rect().encloses(party.get_global_rect()),label+" party button fully visible")
 check(inside(controls) and not controls.get_global_rect().intersects(panel.get_global_rect()),label+" controls not overlapping global footer")
 for id in ["DepartButton","MapManageCargo","MapFit"]:
  check(inside(node(id)),label+" "+id+" fully visible")
 var details=node("MapDetailScroll")
 var row=node("MapActionRow")
 check(inside(details) and inside(row) and not details.get_global_rect().intersects(row.get_global_rect()),label+" scroll and actions are separate")
 for id in ["DepartureTravelForecast","EmptyReturnHint","MapRelayComparison","DepartureOverloadedMembers"]:
  var text=node(id)
  if text!=null:check(details.is_ancestor_of(text) and not row.is_ancestor_of(text),label+" "+id+" in bounded scroll")
 var enter=controls.find_children("*","Button",true,false).filter(func(b):return b.text.ends_with("に入る"))
 check(enter.size()==1 and inside(enter[0]),label+" town entry fully visible")

func run():
 create_timer(150).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true
 var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/map_footer_regression_fixtures.cjs")
 var expected_position=Rect2()
 for key in ["over","onlyTeo","light","astaris","many"]:
  await game.update({"op":"campaign_load","data":f[key]});await settle()
  game.navigate("hub");await settle()
  await click("HubMap")
  check(game.page=="map" and game.campaign().travelTiming.overloaded==(key in ["over","onlyTeo","many"]),key+" appropriate overload and real entry")
  var before=await saved()
  var towns=["north","astaris","relay_post","north"] if key!="astaris" else ["east","west","north"]
  var first=true
  for town in towns:
   await click("Town_"+town)
   footer(key+" "+town)
   var pos=node("FooterPartyButton").get_global_rect()
   if first:expected_position=pos;first=false
   else:check(pos==expected_position,key+" destination change leaves party button fixed")
   check(game.destination==town,key+" selected destination")
  if key!="astaris":
   check(node("EmptyReturnHint")!=null,key+" return information remains")
  if key in ["over","onlyTeo","many"]:
   var warning=node("DepartureOverloadedMembers")
   check(warning!=null and warning.text.contains("テオ"),key+" actual overload warning")
  else:check(node("DepartureOverloadedMembers")==null,key+" no false Wt warning")
  if key!="many":
   var detail_bounds=node("MapDetailScroll").get_global_rect()
   for id in ["DepartureTravelForecast","EmptyReturnHint","MapRelayComparison","DepartureOverloadedMembers"]:
    var text=node(id)
    if text!=null:check(detail_bounds.encloses(text.get_global_rect()),key+" "+id+" fully readable without scroll")
  if key=="many":
   var details=node("MapDetailScroll")
   var warning=node("DepartureOverloadedMembers")
   var row=node("MapActionRow").get_global_rect()
   var party=node("FooterPartyButton").get_global_rect()
   check(warning.text.count("\n")==11,"all 12 overload names remain available")
   details.scroll_vertical=10000;await settle()
   check(details.scroll_vertical>0 and node("MapActionRow").get_global_rect()==row and node("FooterPartyButton").get_global_rect()==party,"long overload notes actually scroll, actions and footer never move")
  await click("MapFit")
  var destination=game.destination
  await click("FooterPartyButton");check(game.page=="character",key+" footer party opens from map")
  await click("FooterPartyButton");check(game.page=="map" and game.destination==destination,key+" return preserves destination")
  var town_button=node("MapActionRow").find_children("*","Button",true,false).filter(func(b):return b.text.ends_with("に入る"))[0]
  town_button.pressed.emit();await settle()
  check(game.page=="hub",key+" town entry works from fixed row")
  await click("HubMap")
  check((await saved()).state==before.state,key+" map selection and party viewing read only")
 for key in ["pairOver","pairLight"]:
  await game.update({"op":"campaign_load","data":f[key]});await settle()
  game.navigate("map");await settle()
  check(game.page=="dispatch" and not node("FooterPartyButton").visible,key+" two teams retain dedicated desk")
  var before=await saved()
  for team in ["party-1","party-2"]:
   await click("Focus"+team);await click("Taborders")
   for id in ["Moveeast","Movewest","Focusparty-1","Focusparty-2"]:
    check(inside(node(id)),key+" "+team+" "+id+" visible")
   await click("Movewest");await click("CancelOrder")
   check(game.campaign().desk.parties.filter(func(p):return p.id==team)[0].order==null,key+" "+team+" movement can be cancelled")
  check(game.campaign().worldTime==before.state.worldTime,key+" no time advanced")
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)
