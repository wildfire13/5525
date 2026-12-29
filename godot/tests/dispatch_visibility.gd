extends "res://tests/gate3_rescue.gd"
## Isolated scene. Run twice with the same slot to check the persisted receipt.
## The header check uses viewport coordinates, not a button signal.
var equal_pay := OS.get_environment("NATIVE5525_EQUAL_PAY")=="1"

func probe(ok: bool, label: String):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok:failed=true

func header():
	await press("HubFacility_board")
	for ratio in [0.5,0.15,0.85]:
		await settle()
		await get_tree().create_timer(0.35).timeout
		var button=game.find_child("Header_dispatch",true,false)
		var banner=game.tutorial_guide.banner
		var rect: Rect2=button.get_global_rect()
		var point=rect.position+rect.size*Vector2(ratio,0.5)
		var guide: Rect2=banner.get_global_rect()
		print("HEADER ",rect," GUIDE ",guide," SAMPLE ",point)
		probe(banner.is_visible_in_tree() and game.tutorial_guide.step_badge.text=="STEP 2/6","step 2 retained")
		probe(not rect.intersects(guide),"no overlap with tutorial")
		probe(guide.end.y<=108 and guide.encloses(game.tutorial_guide.guide_label.get_global_rect()),"guide fits header")
		for id in ["Header_board","HeaderGold","menu"]:
			var other=button.get_parent().get_child(-1) if id=="menu" else game.find_child(id,true,false)
			probe(other!=null and other.is_visible_in_tree() and not rect.intersects(other.get_global_rect()) and not guide.intersects(other.get_global_rect()),"clear of "+id)
		if ratio==0.5:await capture("board")
		var motion=InputEventMouseMotion.new()
		motion.position=point
		motion.global_position=point
		get_viewport().push_input(motion,true)
		await get_tree().process_frame
		var hovered=get_viewport().gui_get_hovered_control()
		print("HIT ",hovered)
		probe(hovered==button or (hovered!=null and button.is_ancestor_of(hovered)),"hit "+str(point))
		for down in [true,false]:
			var e=InputEventMouseButton.new()
			e.position=point
			e.global_position=point
			e.button_index=MOUSE_BUTTON_LEFT
			e.pressed=down
			get_viewport().push_input(e,true)
			await get_tree().process_frame
		await settle()
		probe(game.page=="dispatch","opens dispatch "+str(point))
		if game.page=="dispatch":await press("DeskBack")
		if game.page!="board":break

func deliver(to: String, first: int, detour: bool):
	await press("Taborders")
	await press("Move"+to)
	if first>1:await press("Focusparty-1")
	await press("Advance")
	await press("Event"+str(first))
	await press("Detour" if detour else "Resolve")
	await press("Advance")
	await press("Event"+str(first+2))
	await press("Resolve")

func receipts(stage: String, expected: int):
	await settle()
	var rows=[]
	for node in game.find_children("*","Label",true,false):
		if node.is_visible_in_tree() and "精算済み" in node.text:
			rows.append(node.text)
	# PR33: only ordinary contracts gain the production completion bonus.
	var legacy=OS.get_environment("NODE_ENV")=="test" and OS.get_environment("NATIVE5525_TEST_LEGACY_BALANCE")=="1"
	var expected_xp=(0 if legacy else 40) if equal_pay else 97
	var saved=JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("NATIVE5525_USER_DATA_DIR").path_join("autosave.json"))).state
	print(stage," rows=",rows," saved=",saved.completed," RP=",saved.partyRP)
	probe(rows.size()==expected,"receipt count "+stage)
	probe(saved.completed==game.campaign().completed and saved.partyRP==game.campaign().partyRP and saved.completed==(2 if equal_pay else 1) and saved.partyRP==60*saved.completed,"completed and RP "+stage)
	for i in range(int(saved.completed)):
		var receipt=saved.dispatch.parties[i].settlement
		probe(receipt.rp==60 and receipt.outcome=="late" and receipt.gold==(117 if equal_pay else 0) and receipt.xp==expected_xp,"stored receipt "+str(i))
		var line=game.dispatch_desk.receipt(receipt)
		var party=saved.dispatch.parties[i].id
		var shown=expected==2 or party==desk().focus
		var matches=rows.filter(func(row):return game.dispatch_desk.team(party) in row and line in row)
		probe(matches.size()==(1 if shown else 0),"receipt and visibility for "+party)
		if equal_pay:
			if shown:
				probe(matches.size()==1 and ("　%d EXP　"%expected_xp) in matches[0],"visible EXP "+party+" "+str(expected_xp))
			probe(receipt.get("quality","")=="品質S（無傷）","quality for "+party)
			var detail=receipt.get("freightDetail",{})
			probe(detail.get("hits",-1)==0 and detail.get("repairs",-1)==0,"undamaged freight for "+party)
			if shown:
				probe(matches.size()==1 and "品質S（無傷）" in matches[0],"visible quality for "+party)
	if equal_pay:
		probe(saved.get("qualitySCount",-1)==2 and game.campaign().get("qualitySCount",-1)==2,"both quality S counted once "+stage)
	if expected==1:
		probe(rows.size()==1 and game.dispatch_desk.team(desk().focus) in rows[0],"receipt belongs to focused party")
	if expected==2:
		for id in ["第1隊","第2隊"]:
			probe(rows.filter(func(row):return id in row).size()==1,"separate receipt "+id)
	await capture(stage)

func run():
	game=preload("res://main.tscn").instantiate()
	add_child(game)
	while game.data.is_empty() and not game.slot_failed:await get_tree().process_frame
	await settle()
	check(not game.slot_failed and game.campaign().has("desk") and get_viewport().size==Vector2i(1920,1080),"isolated FHD")
	if failed:return
	if desk().parties.size()==1:
		if not equal_pay:await header()
		# Independently reach the receipt even when the header regression fails.
		await press("Header_dispatch")
		await press("Splitcharacter_teo")
		await press("Tabboard")
		await press("Offerastaris-east-0-0" if equal_pay else "Offerastaris-west-0-1")
		await press("Accept")
		await deliver("east" if equal_pay else "west",1,not equal_pay)
		if equal_pay:
			check(game.find_child("Event2",true,false)==null,"prior guidance cleared")
			await press("Focusparty-2")
			await press("Tabboard")
			await press("Offerastaris-west-1-0")
			await press("Accept")
			await deliver("west",4,false)
		await receipts("settled",2 if equal_pay else 1)
	else:
		await receipts("reopened",1)
		if equal_pay:
			await press("Focusparty-2")
			await receipts("other",1)
	if failed:get_tree().quit(1)
	else:await game.close_game()
