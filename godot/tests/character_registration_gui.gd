extends "res://tests/mock_character_migration.gd"

const NEW_MEMBER="character_rio_registered"
const STOCK="character_rio"
const VOICE="recruit-guard-human-male"

func member(id: String) -> Dictionary:
	for m in game.roster():
		if m.id==id:return m
	return {}

func click(id: String) -> bool:
	var button=game.find_child(id,true,false)
	check(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled,"available control: "+id)
	if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:return false
	button.pressed.emit()
	await settle()
	return true

func run():
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	var dir:=OS.get_environment("NATIVE5525_USER_DATA_DIR")
	if dir.is_empty():quit(2);return
	var fixture:String=dir.path_join("registration-receipt.json")
	if not FileAccess.file_exists(fixture):quit(3);return
	await game.load_game(fixture);await settle()
	var creator=game.character_creator
	if not await click("ResultRegisterMember"):quit(1);return
	check(creator.is_open(),"reward opens actual registration UI")
	check(game.campaign().registrationBook,"owned registration book before form")
	if not await click("CreatorCancelRegistration"):quit(1);return
	check(game.campaign().registrationBook and member(NEW_MEMBER).is_empty(),"cancel leaves book and roster unchanged")
	if not await click("ResultRegisterMember"):quit(1);return
	if not await click("CreatorJob_job_scout"):quit(1);return
	var stock=member(STOCK)
	var before=creator.stats_label.text
	creator.name_input.clear()
	creator.name_input.grab_focus()
	var typed=InputEventKey.new()
	typed.keycode=KEY_A
	typed.unicode=97
	typed.pressed=true
	root.push_input(typed,true)
	typed.pressed=false
	root.push_input(typed,true)
	await settle()
	check(creator.name_input.text=="a" and game.campaign().registrationBook,"result overlay lets typed characters reach registration before the book is spent")
	if not await click("CreatorSuggestName"):quit(1);return
	check(not creator.name_input.text.is_empty() and game.roster().all(func(u):return str(u.name)!=creator.name_input.text),"suggested name excludes current roster")
	creator.name_input.text="ミレイ"
	creator.name_input.text_changed.emit("ミレイ")
	check(creator.duplicate_warning.text.contains("同じ名前"),"duplicate name warns without blocking")
	await creator._read_image(ProjectSettings.globalize_path("res://../native/assets/characters/guard-dwarf-male-01.png"))
	await settle()
	var editor=game.find_child("PortraitFraming",true,false)
	check(is_instance_valid(editor),"portrait editor opened for imported image")
	if not is_instance_valid(editor):quit(1);return
	var wheel=InputEventMouseButton.new()
	wheel.button_index=MOUSE_BUTTON_WHEEL_UP
	wheel.pressed=true
	editor._gui_input(wheel)
	var press=InputEventMouseButton.new()
	press.button_index=MOUSE_BUTTON_LEFT
	press.pressed=true
	editor._gui_input(press)
	var motion=InputEventMouseMotion.new()
	motion.relative=Vector2(20,30)
	motion.button_mask=MOUSE_BUTTON_MASK_LEFT
	editor._gui_input(motion)
	check(editor.framing.zoom>1.0 and editor.framing.x<0 and editor.framing.y<0,"wheel and drag use same crop framing")
	var crop: Dictionary=editor.framing.duplicate()
	if not await click("PortraitFramingApply"):quit(1);return
	check(creator.stats_label.text==before and creator.selected_job=="job_scout","image leaves job and equipment preview unchanged")
	check(creator.compact_preview.texture==creator.battle_preview.texture,"compact and battle preview share the same crop texture")
	var chooser=game.find_child("CreatorVoiceSelect",true,false)
	chooser.select(1)
	chooser.item_selected.emit(1)
	var previews={"CreatorVoicePreview":"battle_win","CreatorVoiceAttack":"attack","CreatorVoiceQuestClear":"quest_clear"}
	for button_id in previews:
		if not await click(button_id):quit(1);return
		var cue: String=previews[button_id]
		check(game.audio.voice_stream(VOICE,cue)!=null and creator.image_message.text.begins_with(game.audio.voice_lines[VOICE+"/"+cue]),"registered voice caption and audio: "+cue)
	if not await click("CreatorRegisterMember"):quit(1);return
	var duplicate=game.find_child("CreatorConfirmDuplicate",true,false)
	if not is_instance_valid(duplicate):quit(1);return
	duplicate.canceled.emit()
	await settle()
	check(creator.is_open() and game.campaign().registrationBook,"cancel duplicate keeps draft and book")
	if not await click("CreatorRegisterMember"):quit(1);return
	duplicate=game.find_child("CreatorConfirmDuplicate",true,false)
	if not is_instance_valid(duplicate):quit(1);return
	duplicate.confirmed.emit()
	await settle()
	check(not game.campaign().registrationBook and not creator.is_open(),"register consumes exactly once and closes")
	check(member(NEW_MEMBER).get("job")=="job_scout" and member(NEW_MEMBER).get("weapon")==stock.get("weapon"),"appearance does not change persisted equipment")
	check(not game.campaign().selected.has(NEW_MEMBER),"registered recruit remains in guild reserve")
	check(game.audio.voice_stream(NEW_MEMBER,"attack")!=null and member(NEW_MEMBER).get("voiceKey")==VOICE,"chosen voice is real audio and mapped to the new ID")
	var response: Dictionary=await game.engine.request({"op":"campaign_save"})
	if not response.get("ok",false):quit(1);return
	var envelope: Dictionary=response.data
	envelope.nativePortraits=game.portraits.metadata.duplicate(true)
	var save_path:String=dir.path_join("registered-portrait-%d.json" % Time.get_ticks_usec())
	var written: Dictionary=await game.engine.request({"op":"godot_io","action":"write","path":save_path,"data":envelope})
	check(written.get("ok",false),"canonical save-file adapter accepts new portraits")
	await game.load_game(save_path)
	await settle()
	var loaded_crop: Dictionary=game.portraits.metadata.characters.get(NEW_MEMBER,{}).get("framing",{})
	var same_frame := true
	for field in crop:
		same_frame = same_frame and is_equal_approx(float(loaded_crop.get(field, -9.0)),float(crop[field]))
	check(member(NEW_MEMBER).get("name")=="ミレイ" and same_frame,"saved identity and crop reload intact")
	var face: Texture2D=game.portraits.texture(member(NEW_MEMBER),true)
	check(face!=null and face.get_image().get_pixel(0,0).a<0.1,"rounded battle/list preview persists")
	# Return-to-HQ itself is covered by the ordinary campaign tests. This fixture
	# advances to the standard HQ UI without forcing the receipt through travel RNG.
	var next: Dictionary=(await game.engine.request({"op":"campaign_save"})).data
	next.state.location="astaris"
	next.state.phase="town"
	next.state.result=null
	next.nativePortraits=game.portraits.metadata.duplicate(true)
	var entered: bool=await game.load_envelope(next,"")
	await settle()
	check(entered and game.campaign().phase=="town" and game.campaign().location=="astaris","standard HQ opens with newly registered reserve")
	if not await click("HubFacility_guild"):quit(1);return
	if not await click("FacilityChoice_guild"):quit(1);return
	if not await click("GuildEditRegistered"):quit(1);return
	check(creator.name_input.text=="ミレイ" and not creator.portrait_entry.is_empty(),"edit restores name and portrait")
	var original: Dictionary=creator.portrait_entry.duplicate(true)
	var slots=game.find_child("CreatorPortraitSlot",true,false)
	slots.select(1);slots.item_selected.emit(1)
	check(creator.portrait_entry.is_empty(),"unused slot offers stock portrait")
	await creator._read_image(ProjectSettings.globalize_path("res://../native/assets/characters/guard-dwarf-male-01.png"))
	await settle()
	if not await click("PortraitFramingApply"):quit(1);return
	check(creator.portrait_entry.framing!=original.framing,"second slot has independent framing")
	creator.name_input.text="アデル試験"
	creator.name_input.text_changed.emit(creator.name_input.text)
	var purse=int(game.campaign().gold)
	if not await click("CreatorRegisterMember"):quit(1);return
	check(not creator.is_open() and member(NEW_MEMBER).name=="アデル試験" and game.campaign().gold==purse,"guild saves free edit without registration book")
	if not await click("GuildMember_"+NEW_MEMBER):quit(1);return
	if not await click("GuildAdd"):quit(1);return
	var confirm=game.find_child("GuildImmediateConfirm",true,false)
	if is_instance_valid(confirm) and confirm.is_visible_in_tree():confirm.pressed.emit();await settle()
	check(game.campaign().selected.has(NEW_MEMBER),"guild UI adds registered character to active party")
	var edited: Dictionary=(await game.engine.request({"op":"campaign_save"})).data
	edited.nativePortraits=game.portraits.metadata.duplicate(true)
	var slot_path=dir.path_join("wardrobe.json")
	var slot_write=await game.engine.request({"op":"godot_io","action":"write","path":slot_path,"data":edited})
	check(slot_write.get("ok",false),"save wardrobe to disk")
	await game.load_game(slot_path)
	await settle()
	var persisted: Dictionary=game.portraits.metadata.get("wardrobe",{})
	check(persisted.get("active")==1 and persisted.get("others",{}).get("0",{}).get("sha256")==original.sha256,"active slot and alternate PNG survive disk reload")
	creator.open(true,member(NEW_MEMBER))
	await settle()
	for cancel in [true,false]:
		if not await click("CreatorDeleteMember"):quit(1);return
		var first=game.find_child("CreatorDeleteFirst",true,false)
		first.confirmed.emit()
		await settle()
		var final_dialog=game.find_child("CreatorDeleteFinal",true,false)
		check(final_dialog.dialog_text.contains("ステルスマント") and not final_dialog.dialog_text.contains("ポーターバッグ"),"only this recruit's bound equipment is named")
		if DisplayServer.get_name()!="headless" and cancel:
			await RenderingServer.frame_post_draw
			final_dialog.get_texture().get_image().save_png(dir.path_join("delete-confirm.png"))
		if cancel:final_dialog.canceled.emit()
		else:final_dialog.confirmed.emit()
		await settle()
		if cancel:check(not member(NEW_MEMBER).is_empty() and game.portraits.metadata.has("wardrobe"),"cancel preserves member and wardrobe")
	check(member(NEW_MEMBER).is_empty() and not game.portraits.metadata.has("wardrobe") and not game.portraits.metadata.characters.has(NEW_MEMBER),"confirmed deletion removes registered member and saved images")
	game.engine.close_engine()
	quit(0 if failures.is_empty() else 1)
