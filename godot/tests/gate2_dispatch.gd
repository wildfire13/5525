extends Node
## Run as a scene, not --script: exercise the real startup slot and autosaves.
## Requires an isolated pre-Gate-1 porter save. Never opens the normal profile.
const DISPATCH_REGIONS = {"DispatchRoster":"隊一覧", "DispatchQueue":"保留中の出来事", "DispatchActions":"隊の操作"}
var game
var folder: String
var failed := false

func _ready():
	folder = OS.get_environment("NATIVE5525_GATE2_ROOT")
	if folder.is_empty() or not folder.is_absolute_path() or OS.get_environment("NATIVE5525_USER_DATA_DIR") != folder.path_join("gate2-profile") or not OS.get_user_data_dir().begins_with(folder+"/"):
		push_error("Gate 2 requires an isolated QA directory")
		get_tree().quit(2)
		return
	get_tree().create_timer(330).timeout.connect(func(): get_tree().quit(2))
	call_deferred("run")

func check(ok: bool, label: String):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok:
		failed = true
		get_tree().quit(1)

func settle():
	for i in range(3):await get_tree().process_frame
	while not game.memory.layout_ready or game.dispatch_desk.busy or game.locked or game.presenting or game.saving_slot or game.engine.busy or game.loading_screen.active:
		await get_tree().process_frame

func capture(label: String):
	await RenderingServer.frame_post_draw
	check(get_viewport().get_texture().get_image().save_png(folder.path_join(label+".png")) == OK, label)

func press(id):
	await settle()
	var b=game.find_child(id,true,false)
	if not (b is Button and b.is_visible_in_tree() and not b.disabled):
		print("Blocked ",id," ",game.page," ",game.notice)
		check(false,id)
		await get_tree().process_frame
		return
	b.pressed.emit()
	await settle()
	check(not game.slot_failed and game.notice=="",id+" "+game.notice)

func desk():return game.campaign().desk
func resume_board():
	check(game.get_viewport().gui_get_focus_owner()==game.find_child("Offerastaris-west-0-1",true,false),"keyboard focus returns to offer")
	check(desk().focus=="party-1" and game.dispatch_desk.tab=="board" and game.dispatch_desk.selected=="astaris-west-0-1" and game.find_child("OfferLoad",true,false)!=null,"restored focus, screen and offer")

func inspect_dispatch_labels():
	await settle()
	var before=(await game.engine.request({"op":"campaign_save"})).data
	var slot=folder.path_join("gate2-profile/autosave.json")
	var digest=FileAccess.get_sha256(slot)
	var journey=slot.get_base_dir().path_join("first-journey.sqlite3")
	var database=FileAccess.get_sha256(journey)
	var inspector=game.ui_labels
	var viewport=get_viewport()
	var enabled=inspector.enabled
	inspector.set_enabled(true)
	await settle()
	inspector.refresh()
	await RenderingServer.frame_post_draw
	var overlay=inspector.overlays[viewport]
	check(game.page=="dispatch" and desk().parties.size()==2 and overlay.visible,"isolated two-party labels")
	for id in DISPATCH_REGIONS:
		var panel=game.find_child(id,true,false)
		var caption=inspector.CATALOG.data.prefix+DISPATCH_REGIONS[id]
		check(panel is Control and panel.is_visible_in_tree() and panel.size.x>0 and panel.size.y>0 and viewport.get_visible_rect().encloses(panel.get_global_rect()),id+" visible")
		check(overlay.captions.any(func(row):return row[0]==caption and viewport.get_visible_rect().encloses(row[1])),id+" caption "+caption)
	await capture("dispatch-labels")
	inspector.set_enabled(enabled)
	await settle()
	check((await game.engine.request({"op":"campaign_save"})).data==before and not digest.is_empty() and FileAccess.get_sha256(slot)==digest,"dispatch labels preserve campaign and autosave bytes")
	check(not database.is_empty() and FileAccess.get_sha256(journey)==database,"dispatch labels preserve first journey database")

func run():
	game=preload("res://main.tscn").instantiate()
	add_child(game)
	while game.data.is_empty() and not game.slot_failed:await get_tree().process_frame
	await settle()
	check(game.slot_enabled and not game.slot_failed and game.campaign().has("desk"),"dedicated profile")
	if failed:return
	if desk().parties.size()==1:
		await capture("town")
		check(game.find_child("Header_dispatch",true,false)!=null,"town entry")
		await press("HubFacility_board")
		await press("Header_dispatch")
		await press("Splitcharacter_teo")
		await inspect_dispatch_labels()
		await press("Focusparty-2")
		await press("Tabboard")
		await press("Offerastaris-east-0-0")
		await capture("offer")
		await press("Accept")
		await press("Taborders")
		await press("Moveeast")
		await press("Focusparty-1")
		await press("Rest")
		check(desk().now==0,"no elapsed time")
		await press("Advance")
		check(desk().now==2 and desk().parties[1].remaining==8,"rest and travel together")
		await press("Event1")
		await press("Advance")
		await press("Tabboard")
		await press("Offerastaris-west-0-1")
		await press("Event2")
		await capture("interrupt")
		await press("Cancel")
		resume_board()
		await press("Event2")
		await press("Resolve")
		resume_board()
		await capture("restored")
		await press("Advance")
		await press("Event4")
		await press("Resolve")
		check(desk().focus=="party-1" and game.dispatch_desk.tab=="board" and game.find_child("ExpiredOffer",true,false)!=null,"updated board retains selected expired offer")
		check(game.campaign().completed==1 and desk().now==10,"second team delivered")
		check(game.find_child("Event3",true,false)==null,"paid delivery clears linked arrival")
		await press("Taborders")
		await press("Moveeast")
		await press("Advance")
		await press("Event5")
		await press("Resolve")
		await press("Advance")
		await press("Event6")
		check(desk().together,"met in east")
		await press("Tabgoods")
		await press("Give_character_yuno_character_teo_bandage")
		check("19" in game.find_child("TransferWeight",true,false).text,"recipient projected Wt")
		await capture("weight")
		await press("Cancel")
		check(game.campaign().characters.character_yuno.inventory.bandage==1,"cancel retains item")
		await press("Give_character_yuno_character_teo_bandage")
		await press("GiveConfirm")
		for id in ["party-1","party-2"]:
			var receipt=game.find_child("Handed"+id,true,false)
			check(receipt!=null and receipt.is_visible_in_tree() and "Wt" in receipt.text,"both sides pinned "+id)
		check(game.find_child("GiveConfirm",true,false)==null and game.find_child("Give_character_yuno_character_teo_bandage",true,false)==null,"no adjacent transfer after last unit")
		await capture("pinned")
	else:
		await capture("reopened")
	check(desk().together and desk().parties[1].location=="east" and desk().now==20,"same town and clock")
	var c=game.campaign().characters
	check(c.character_teo.inventory.get("bandage",0)==1 and not c.character_yuno.inventory.has("bandage") and game.campaign().completed==1,"exactly one transfer and payment")
	await game.close_game()
