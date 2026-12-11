extends SceneTree
var failures=[]
func _initialize():call_deferred("run")
func check(value,label):
	print(("PASS " if value else "FAIL ")+label)
	if not value:failures.append(label)
func check_grid(game, names):
	for node_name in names:
		var control=game.find_child(node_name,true,false)
		var rect=control.get_global_rect()
		var aligned=root.get_visible_rect().encloses(rect)
		for point in [rect.position,rect.end]:
			aligned=aligned and (point/Vector2(192,108)).is_equal_approx((point/Vector2(192,108)).round())
		check(aligned,node_name+" on FHD screen grid")
func run():
	root.size=Vector2i(1920,1080)
	var game=load("res://main.tscn").instantiate();root.add_child(game)
	var deadline=Time.get_ticks_msec()+20000
	while game.data.is_empty() and Time.get_ticks_msec()<deadline:await process_frame
	if game.data.is_empty():quit(1);return
	game.checks_fast=true;game.audio.fast_mode=true
	game.navigate("map")
	for i in range(5):await process_frame
	check(game.find_child("TownMap",true,false)!=null,"world map mounted")
	check(game.find_child("TownMap",true,false).event_markers.is_empty(),"undisclosed route encounters are not drawn")
	check(game.find_child("DepartButton",true,false)!=null,"departure in map action row")
	check(game.find_child("TravelQuestDetails",true,false)==null,"no quest detail button without active quest")
	var chart=game.find_child("TownMap",true,false)
	chart.zoom=1.4;chart.pan=Vector2(20,10)
	chart.buttons.west.pressed.emit()
	check(game.destination=="west" and chart.selected=="west" and chart.pan==Vector2(20,10) and chart==game.find_child("TownMap",true,false),"destination changes in place and keeps map position")
	var offers=game.campaign().board;var porter=game.roster().filter(func(u):return u.job=="job_porter" and game.campaign().selected.has(u.id))[0]
	await game.act("accept",[offers[0].id,porter.id]);game.navigate("map")
	for i in range(5):await process_frame
	check(game.find_child("TravelQuestSummary",true,false)==null and game.find_child("TownMap",true,false).quest_destination==offers[0].to,"map keeps destination without duplicate summary")
	chart=game.find_child("TownMap",true,false)
	chart.buttons[offers[0].to].pressed.emit()
	game.find_child("DepartButton",true,false).pressed.emit()
	while game.locked:await process_frame
	check(game.campaign().journey.destination==offers[0].to,"depart uses the selected destination")
	for i in range(5):await process_frame
	var strip=game.find_child("TravelRouteStrip",true,false)
	check(strip!=null,"horizontal travel strip mounted")
	check(game.find_child("RouteChoices",true,false)!=null,"route choice buttons")
	check(strip.size.y==216,"compact travel strip spans two grid rows")
	check_grid(game,["TravelRouteStrip","CampActions","RouteChoices"])
	var timing=game.campaign().travelTiming
	check(game.find_child("RouteChoice_short",true,false).text.contains("%d時間" % timing.short) and game.find_child("RouteChoice_short",true,false).text.contains("敵%d人" % int(game.campaign().routeEnemies.short)) and game.find_child("RouteChoice_safe",true,false).text.contains("%d時間" % timing.safe),"route choices show current movement costs")
	if not OS.get_environment("TRAVEL_FIX_CAPTURE").is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("TRAVEL_FIX_CAPTURE").path_join("road-choices.png"))
	game.find_child("TravelMapToggle",true,false).pressed.emit()
	for i in range(5):await process_frame
	var full_map=game.find_child("TravelFullMap",true,false)
	check(full_map!=null and full_map.read_only,"expanded travel map is read only")
	check(not game.find_child("TravelRouteStrip",true,false).is_visible_in_tree() and full_map.is_visible_in_tree(),"expanded map covers the route until the player returns")
	check_grid(game,["TravelFullMap","JourneyMapBar"])
	game.find_child("TravelMapToggle",true,false).pressed.emit()
	for i in range(5):await process_frame
	check(game.find_child("TravelFullMap",true,false)==null and game.find_child("TravelRouteStrip",true,false).is_visible_in_tree(),"collapse restores compact route only")
	check_grid(game,["CampActions","RouteChoices"])
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free()
	for i in range(3):await process_frame
	quit(0 if failures.is_empty() else 1)
