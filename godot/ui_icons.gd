extends RefCounted
## Semantic IDs are mapped explicitly to the unchanged adopted artwork keys.
var cache: Dictionary={}
var approved: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/approved_v56/recipes.json"))
var equipment_paths: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/equipment_icons_placeholder/mapping.json"))
const TEMP_BADGE="res://assets/approved_v56/assets/icons-review-20261020/temporary-outlined.png"
const ROOT="res://assets/ui_icons/icons64/"
const SLOTS={"rightHand":"right_hand","leftHand":"left_hand","head":"head","upperBody":"body","lowerBody":"trousers","feet":"feet","accessory1":"accessory","accessory2":"accessory"}
const JOBS={"job_warrior":"warrior","job_archer":"scout","job_scout":"scout","job_mage":"mage","job_porter":"porter"}
const SKILL_ARTWORK={"skill_brace":"guard","skill_cover":"guard","skill_snipe":"archer","skill_heal":"mage","skill_ambush":"scout","skill_formation_boost":"porter","skill_stamp":"stamp","skill_item_use":"itemUse","skill_leg_sweep":"legSweep","skill_grapple":"grapple","skill_pole_vault":"poleVault","skill_swift":"swift","skill_retreat_slash":"retreatSlash","skill_knockback":"knockback","skill_split_shot":"splitShot","skill_pincer":"pincer","skill_healing_cross":"healingCross","skill_defense_line":"defenseLine","skill_unravel_mana":"manaGift","skill_mana_gift":"manaGift","skill_return_home":"returnHome","skill_victory_breath":"victoryBreath","skill_lone_wolf":"loneWolf","skill_first_stride":"firstStride","skill_secret_pouch":"secretPouch","skill_hole_pouch":"holePouch","skill_four_dimensional":"fourDimensional","skill_evasion":"evasion","skill_speed_up":"speedUp","skill_speed_down":"speedDown","skill_elf_proof":"elfProof","skill_dwarf_proof":"dwarfProof","skill_spear_throw":"spearThrow","skill_invasion":"invasion"}
const COMMAND_ARTWORK={"action_attack":"attack","action_move":"move","action_skill":"skill","action_defend":"defend","action_return":"accessory","action_item":"potion","action_ether":"ether","items":"items"}
const WEAPONS={"sword":"sheet_one_handed_sword","greatsword":"sheet_two_handed_sword","spear":"sheet_spear","bow":"sheet_bow","hammer":"sheet_hammer","staff":"sheet_staff","shield":"sheet_shield","dagger":"dagger","book":"book","gun":"gun","empty":"unarmed"}
const FACILITIES={"warehouse":"items","firstAid":"inn","supply":"armor_shop","weapon":"weapon_shop","armor":"armor_shop","items":"item_shop","accessory":"accessory_shop","inn":"inn"}
func _init():
	var current={}
	for id in SKILL_ARTWORK:
		if approved.skills.has(SKILL_ARTWORK[id]):current[id]=approved.skills[SKILL_ARTWORK[id]]
	approved.skills=current
func texture(id: String) -> Texture2D:
	if id.is_empty():return null
	if not cache.has(id):
		if id.begins_with("approved:"):
			cache[id]=compose_approved(id)
			return cache[id]
		if id.begins_with("placeholder:"):
			cache[id]=compose_placeholder(id.trim_prefix("placeholder:"))
			return cache[id]
		var path=path_for(id)
		if not ResourceLoader.exists(path):push_error("Unknown adopted UI icon: "+id);return null
		cache[id]=load(path)
	return cache[id]
func path_for(id: String) -> String:
	if id == "snare-cord":return "res://assets/individual_icons/icons64/wave1/snare-cord.png"
	if id in ["north-silver","bandage","stun-grenade","caltrops","smoke-bomb","hawk-elixir"]:return ROOT+"items.png"
	if id in ["deadline","retreat","breakthrough"]:return "res://assets/interface_icons/"+id+".png"
	return str(equipment_paths.get(id.trim_prefix("equipment:"),"")) if id.begins_with("equipment:") else ROOT+id+".png"
func equipment(item: Dictionary) -> String:
	var id=str(item.get("id",""))
	if item.get("virtualDefault",false) or item.get("type")=="fist":return "approved:fist"
	if item.get("type")=="empty":return ""
	if approved.equipment.has(id):return "approved:equipment:"+id
	if equipment_paths.has(id):return "equipment:"+id
	var category=gear(item)
	if category.is_empty():category=slot("rightHand" if item.get("slot")=="weapon" else str(item.get("slot","")))
	return "placeholder:"+(category if not category.is_empty() else "accessory")
func add(parent: Node,id: String,pixels:=32) -> TextureRect:
	var image=TextureRect.new();image.name="Icon_"+id;image.set_meta("ui_icon_id",id)
	image.texture=texture(id);image.custom_minimum_size=Vector2(pixels,pixels)
	image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;image.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter=Control.MOUSE_FILTER_IGNORE;parent.add_child(image);return image
func apply(control: Button,id: String,pixels:=32) -> Button:
	control.icon=texture(id);control.expand_icon=true;control.add_theme_constant_override("icon_max_width",pixels)
	control.custom_minimum_size.x=maxf(control.custom_minimum_size.x,control.get_minimum_size().x+pixels+4)
	control.set_meta("ui_icon_id",id);return control
func line(ui,parent,id: String,text: String,large:=false) -> Label:
	var row=ui.row(parent);add(row,id,32 if large else 24)
	var label=ui.label_(row,text,large)
	if parent is HBoxContainer:label.autowrap_mode=TextServer.AUTOWRAP_OFF
	return label
func skill(id: String,level:=1) -> String:
	if approved.skills.has(id):
		var levels: Dictionary=approved.skills[id].get("levels",{})
		return "approved:skill:"+id+":"+str(level if levels.has(str(level)) else 1)
	return "" if id.is_empty() else "skill"

func approved_image(spec: Dictionary) -> Image:
	var source: Texture2D=load(str(spec.base))
	var result=source.get_image()
	if spec.has("crop"):
		var c=spec.crop;result=result.get_region(Rect2i(int(c[0]),int(c[1]),int(c[2]),int(c[3])))
	result.convert(Image.FORMAT_RGBA8)
	return result
func fit_image(source: Image,pixels: int) -> Image:
	var ratio=float(pixels)/maxi(source.get_width(),source.get_height())
	source.resize(maxi(1,roundi(source.get_width()*ratio)),maxi(1,roundi(source.get_height()*ratio)),Image.INTERPOLATE_LANCZOS)
	return source
func compose_approved(id: String) -> Texture2D:
	var parts=id.split(":");var spec: Dictionary
	if parts[1]=="fist":spec=approved.fist
	elif parts[1]=="equipment":spec=approved.equipment[parts[2]]
	else:spec=approved.skills[parts[2]]
	var levels: Dictionary=spec.get("levels",{});var level=str(parts[3]) if parts.size()>3 else "1"
	if not levels.has(level):level="1"
	var has_level=levels.has(level)
	# Keep artwork and the existing level badge inside the same square canvas.
	var canvas=Image.create_empty(64,64,false,Image.FORMAT_RGBA8)
	var base=fit_image(approved_image(spec),64)
	canvas.blend_rect(base,Rect2i(Vector2i.ZERO,base.get_size()),Vector2i((64-base.get_width())/2,(64-base.get_height())/2))
	if spec.has("badge"):
		var badge=fit_image(approved_image({"base":spec.badge}),30)
		canvas.blend_rect(badge,Rect2i(Vector2i.ZERO,badge.get_size()),Vector2i(64-badge.get_width(),64-badge.get_height()))
	if has_level:
		var badge=fit_image(approved_image(levels[level]),21)
		canvas.blend_rect(badge,Rect2i(Vector2i.ZERO,badge.get_size()),Vector2i(43,0))
	return ImageTexture.create_from_image(canvas)
# Equipment-only fallback. Shared category icons and approved artwork stay exact.
func compose_placeholder(category: String) -> Texture2D:
	var canvas=Image.create_empty(64,64,false,Image.FORMAT_RGBA8)
	canvas.fill(Color("#59451d"))
	canvas.fill_rect(Rect2i(2,2,60,60),Color("#f2cc51"))
	var base=fit_image(approved_image({"base":ROOT+category+".png"}),54)
	canvas.blend_rect(base,Rect2i(Vector2i.ZERO,base.get_size()),Vector2i((64-base.get_width())/2,3))
	var badge=fit_image(approved_image({"base":TEMP_BADGE}),30)
	canvas.blend_rect(badge,Rect2i(Vector2i.ZERO,badge.get_size()),Vector2i(63-badge.get_width(),63-badge.get_height()))
	return ImageTexture.create_from_image(canvas)
func job(id: String) -> String:return JOBS.get(id,"")
func race(id: String) -> String:return id+"_blank_face" if id in ["human","elf","dwarf"] else ""
func slot(id: String) -> String:return SLOTS.get(id,"")
func gear(item: Dictionary) -> String:
	if item.get("type")=="empty":return "unarmed" if item.get("slot","") in ["weapon","rightHand","leftHand"] else slot(str({"armor":"upperBody"}.get(item.get("slot"),item.get("slot",""))))
	if item.get("id")=="javelin-wood":return "sheet_throwing_javelin"
	if item.get("id")=="porter-kit":return "porter"
	if item.get("type")=="accessory":return "accessory"
	if item.get("type")=="armor":return slot({"armor":"upperBody"}.get(item.get("slot"),item.get("slot","")))
	return WEAPONS.get(item.get("type",""),slot(item.get("slot","")))
func command(id: String) -> String:return COMMAND_ARTWORK.get(id,"")
func place(id: String) -> String:return "castle" if id=="astaris" else "village"
func shop(id: String) -> String:return {"east":"weapon_shop","west":"armor_shop","south":"item_shop","north":"accessory_shop"}.get(id,"")
