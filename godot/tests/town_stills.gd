extends "res://tests/ui_feedback2_20261016.gd"
func run():
	create_timer(90).timeout.connect(func():quit(2))
	if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
	root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true;await settle()
	var baseline=await saved();var hub=game.pages.hub_view
	check(hub.catalog.has("bridge_outpost"),"opened bridge has a backdrop")
	for town in hub.catalog:
		var variants=hub.catalog[town]
		check(variants.size()==1,"one delivered local map background: "+town)
		var seed=baseline.duplicate(true);seed.state.location=town
		if town=="bridge_outpost":seed.state.bridgeDefenseCompleted=true
		await game.update({"op":"campaign_load","data":seed});game.navigate("hub");await settle()
		for variant in variants:
			hub.location=town;hub.artwork=variant.duplicate(true);game.render();await settle()
			var image=node("TownStill");var texture=image.texture
			check(texture!=null and texture.resource_path==variant.path and texture.get_width()==1920 and texture.get_height()==1080,"actual texture loaded: "+variant.id)
			check(texture.get_image()!=null and not texture.get_image().is_empty(),"decoded pixel image available: "+variant.id)
			check(image.stretch_mode==TextureRect.STRETCH_KEEP_ASPECT_COVERED and image.get_global_rect()==Rect2(Vector2.ZERO,Vector2(root.size)),"full-window aspect-preserved cover image at FHD: "+variant.id)
			check(node("TownArtStyle")==null and node("HeaderLocation").is_visible_in_tree() and node("HeaderLocation").text==game.town_name(town),"duplicate art/location heading removed; shared band identifies town: "+variant.id)
			var landmarks={
				"astaris":{"guild":Vector2(.54,.51),"board":Vector2(.69,.51),"inn":Vector2(.93,.58)},
				"east":{"weapon":Vector2(.11,.45),"board":Vector2(.27,.45)},
				"west":{"armor":Vector2(.84,.50),"board":Vector2(.94,.60)},
				"south":{"items":Vector2(.86,.52),"board":Vector2(.16,.58)},
				"north":{"board":Vector2(.17,.52),"accessory":Vector2(.35,.49)},
			}
			for facility in landmarks.get(town,{}):
				var target=landmarks[town][facility]*Vector2(root.size)
				check(node("HubFacility_"+facility).get_global_rect().has_point(target),"button covers artwork landmark: "+variant.id+"/"+facility)
			var buttons=game.find_children("HubFacility_*","Button",true,false).map(func(b):return b.name)
			for button in buttons:
				await click(button);await click("Header_board" if game.page=="board" else "Header_hub")
				check(hub.artwork==variant and node("TownStill").texture.resource_path==variant.path,"facility return retains picture: "+variant.id+"/"+button)
		var seen={};hub.rng.seed=5525
		for i in range(32):hub.reset();hub.select_art(town);seen[hub.artwork.id]=true
		check(seen.size()==1,"visits select delivered local map background: "+town)
		var rng_state=hub.rng.state;var selected=hub.artwork.duplicate(true)
		for i in range(5):hub.select_art(town)
		check(hub.rng.state==rng_state and hub.artwork==selected,"same visit does not reroll: "+town)
		check(await saved()==seed,"image selection and facilities do not alter campaign: "+town)
	var f=FileAccess.open(evidence.path_join("town-stills.json"),FileAccess.WRITE);f.store_string(JSON.stringify(checks,"\t"));f.close()
	game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames();quit(0 if checks.all(func(c):return c.passed) else 1)
