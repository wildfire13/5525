extends HBoxContainer

const Tokens=preload("res://ui_tokens.gd")
const AP_AVAILABLE=Color("#c5a45c")
const AP_SPENT_PREVIEW=Color("#e7b5a2")

var caption:=Label.new()
var slots:=HBoxContainer.new()
var ap_current:int
var ap_maximum:int
var ap_recovery:int
var terrain:String
var line_bonus:int
var projected:Variant=null

func _ready() -> void:
	name="BattleAPMeter"
	mouse_filter=Control.MOUSE_FILTER_STOP
	add_theme_constant_override("separation",Tokens.SPACE_SM)
	add_child(caption)
	caption.name="BattleAPCaption"
	caption.add_theme_font_size_override("font_size",Tokens.FONT_SM)
	caption.add_theme_color_override("font_color",Tokens.INK)
	caption.mouse_filter=Control.MOUSE_FILTER_IGNORE
	caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	add_child(slots)
	slots.name="BattleAPSlots"
	slots.mouse_filter=Control.MOUSE_FILTER_IGNORE
	slots.add_theme_constant_override("separation",Tokens.SPACE_XS)
	slots.alignment=BoxContainer.ALIGNMENT_END
	slots.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	_refresh()

# Values are authoritative engine data. Never infer action legality here.
func setup(current:int,maximum:int,recovery:int,terrain_id:String="",bonus:int=0) -> void:
	ap_current=current
	ap_maximum=maximum
	ap_recovery=recovery
	terrain=terrain_id
	line_bonus=bonus
	projected=null
	if is_node_ready():_refresh()

func preview_remaining(remaining:Variant=null) -> void:
	projected=remaining
	if is_node_ready():_refresh()

func _refresh() -> void:
	caption.text="AP %d/%d　回復+%d" % [ap_current,ap_maximum,ap_recovery]
	tooltip_text="アクションポイント。手番開始時に%d回復。残り%d／最大%d。" % [ap_recovery,ap_current,ap_maximum]
	tooltip_text+="\n残りは次の自分の手番に持ち越せます。防御はAP1で手番終了。"
	if line_bonus>0:tooltip_text+="\n防衛線による今回の回復補正＋%d（上限まで）"%line_bonus
	if not terrain.is_empty():
		tooltip_text+="\n手番開始位置："+str({"spentHerbs":"採取済み薬草地点","trap":"罠地点"}.get(terrain,terrain))+"（この手番の上限・回復に反映）"
	if projected!=null:
		caption.text="AP %d → %d/%d" % [ap_current,int(projected),ap_maximum]
		tooltip_text+="\nこの行動後：残り%d。" % int(projected)
	for child in slots.get_children():
		slots.remove_child(child)
		child.queue_free()
	# Very large maxima remain readable as numbers rather than widening the HUD.
	if ap_maximum<1 or ap_maximum>8:return
	for i in range(ap_maximum):
		var dot=Panel.new()
		dot.custom_minimum_size=Vector2(13,13)
		dot.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var style=StyleBoxFlat.new()
		style.set_corner_radius_all(3)
		style.bg_color=AP_AVAILABLE if i<ap_current else Tokens.BTN_DISABLED
		if projected!=null and i<ap_current and i>=int(projected):
			style.bg_color=AP_SPENT_PREVIEW
		style.border_color=Tokens.BORDER
		style.set_border_width_all(1)
		dot.add_theme_stylebox_override("panel",style)
		slots.add_child(dot)
