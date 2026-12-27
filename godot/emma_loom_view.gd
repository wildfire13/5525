extends RefCounted
## One story-specific illustration, shown on demand to preserve quest controls.
const BEFORE="res://assets/story_events/emma_loom_before.png"
const AFTER="res://assets/story_events/emma_loom_after.png"

static func stage(campaign: Dictionary) -> String:
	var goal=campaign.get("emmaWorkshop")
	if not goal is Dictionary:return ""
	return str(goal.stage) if goal.get("stage") in ["available","accepted","restored"] else ""

static func attach(ui,parent) -> Button:
	var current=stage(ui.campaign())
	if current.is_empty():return null
	var button=ui.local_button(parent,"織機の様子を見る（復旧後）" if current=="restored" else "織機の様子を見る（修復前）",open.bind(ui),"md")
	button.name="EmmaLoomImage"
	return button

static func open(ui):
	var current=stage(ui.campaign())
	if current.is_empty() or ui.locked:return
	var restored=current=="restored"
	var path=AFTER if restored else BEFORE
	var texture=load(path)
	ui.dialog.open("ウエス・仕立屋エマの織機",func(body,actions):
		ui.label_(body,"修復後" if restored else "修復前")
		var picture=TextureRect.new()
		picture.name="EmmaLoomIllustration";picture.texture=texture
		picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.custom_minimum_size.y=550
		picture.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
		body.add_child(picture)
		ui.local_button(actions,"閉じる",ui.dialog.close,"md").name="EmmaLoomClose"
	)
