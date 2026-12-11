extends "res://tests/mock_journey_integration.gd"

func run():
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	await game.update({"op":"campaign_start","returningPlayer":false})
	await settle()
	game.character_creator.open()
	var chooser=game.find_child("CreatorDifficulty",true,false)
	check(is_instance_valid(chooser) and chooser.is_visible_in_tree(),"new campaign difficulty selector visible")
	if not is_instance_valid(chooser):quit(1);return
	chooser.select(1)
	chooser.item_selected.emit(1)
	await capture("difficulty-hard")
	game.find_child("CreatorStartSkip",true,false).pressed.emit()
	await settle()
	check(game.campaign().difficulty=="hard","started HARD through character creator")
	game.navigate("map")
	await settle()
	game.find_child("DepartButton",true,false).pressed.emit()
	await settle()
	var button=game.find_child("RouteChoice_short",true,false)
	check(button!=null and button.text.contains("精鋭の奇襲"),"ordinary HARD shortcut previews elite")
	if button==null:quit(1);return
	await capture("hard-road")
	button.pressed.emit()
	await settle()
	check(game.state().get("difficulty")=="hard","battle receives HARD")
	game.engine.close_engine()
	quit(0 if failures.is_empty() else 1)
