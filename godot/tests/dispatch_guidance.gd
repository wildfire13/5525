extends "res://tests/gate3_rescue.gd"

func run():
	game=preload("res://main.tscn").instantiate()
	add_child(game)
	while game.data.is_empty() and not game.slot_failed:await get_tree().process_frame
	await settle()
	check(game.slot_enabled and not game.slot_failed and game.campaign().has("desk"),"dedicated two-party profile")
	if failed:return
	for id in ["Header_dispatch","Splitcharacter_teo","Tabboard","Offerastaris-east-0-0","Accept","Taborders","Moveeast","Focusparty-2","Tabboard","Offerastaris-west-0-1","Accept","Taborders","Movewest","Advance"]:
		await press(id)
		if failed:return
	var hint=game.find_child("DeskPriority",true,false)
	check(desk().priority.simultaneous and "第1隊" in hint.text and "確定" in hint.text,"priority and release visible")
	check(desk().focus=="party-2" and game.find_child("Event2",true,false).disabled,"focus unchanged; later decision locked")
	var before=(await game.engine.request({"op":"campaign_save"})).data
	await press("Event1")
	var eta=game.find_child("OtherArrival",true,false)
	check(eta!=null and eta.is_visible_in_tree() and "残り 5時間" in eta.text and "10時間目" in eta.text,"other party time and ETA")
	await capture("simultaneous")
	await press("Cancel")
	check((await game.engine.request({"op":"campaign_save"})).data==before,"temporary view and cancel are free")
	await press("Event1")
	await press("Resolve")
	check(desk().priority.partyId=="party-2" and desk().focus=="party-2" and desk().now==5,"release only first decision")
	await press("Event2")
	await press("Resolve")
	await press("Advance")
	check(desk().pending.size()==4 and desk().inbox.size()==2,"four stored notices, two visible decisions")
	check(game.find_child("Event3",true,false)==null and game.find_child("Event5",true,false)==null,"no duplicate confirmation")
	var saved=(await game.engine.request({"op":"campaign_save"})).data
	await press("Event4")
	check("10時間目" in game.find_child("ReceiptArrival",true,false).text and "品質S" in game.find_child("ReceiptCondition",true,false).text,"actual arrival and quality")
	for id in ["Resolve","Cancel"]:
		var button=game.find_child(id,true,false)
		check(button.is_visible_in_tree() and not button.disabled and get_viewport().get_visible_rect().encloses(button.get_global_rect()),id+" inside viewport")
	await capture("combined")
	await press("Cancel")
	check((await game.engine.request({"op":"campaign_save"})).data==saved,"delivery cancellation preserves both")
	await press("Event4")
	await press("Resolve")
	check(game.find_child("Event3",true,false)==null and game.find_child("Event6",true,false)!=null and desk().inbox.size()==1,"only this trip cleared")
	await press("Event6")
	await press("Resolve")
	check(desk().pending.is_empty() and desk().now==10 and game.campaign().completed==2,"two receipts, no stale guidance")
	await capture("paid")
	await game.close_game()
