extends Control

const Rules = preload("res://trials/poison_rules.gd")
const LABELS := {
	"avoid":"範囲外へ退避（被害・毒なし）",
	"antidote":"解毒薬を使う（残り手番を0にする）", "bandage":"包帯で手当て（＋2時間）",
	"rest":"全員休息（＋4時間）", "travel":"次の戦闘へ進む（＋3時間）",
	"attack":"攻撃する", "guard":"防御する"
}
const PHASE_TEXT := {
	"battle_one":"第1戦　毒霧を受ける／避ける",
	"route":"戦闘間　手当て・解毒の選択",
	"battle_two":"第2戦　毒の残り手番を確認",
	"result":"終了　もう一つの選択を比較"
}

var state: Dictionary
var save_path := ""
var body: VBoxContainer

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#e7eee8")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(890, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#fdfefa")
	style.set_corner_radius_all(18)
	style.set_border_width_all(1)
	style.border_color = Color("#908e78")
	style.content_margin_left = 36
	style.content_margin_right = 36
	style.content_margin_top = 30
	style.content_margin_bottom = 32
	card.add_theme_stylebox_override("panel", style)
	center.add_child(card)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	card.add_child(body)
	var dir := OS.get_environment("NATIVE5525_USER_DATA_DIR")
	if not dir.is_absolute_path() or not DirAccess.dir_exists_absolute(dir):
		label("隔離試遊フォルダを設定したランチャーから起動してください。", 28)
		return
	save_path = dir.path_join("poison-trial-v1.json")
	state = Rules.read_file(save_path)
	if state.is_empty():
		state = Rules.initial()
	draw_state()

func label(msg: String, size_: int, ink := Color("#23362c")) -> void:
	var node := Label.new()
	node.text = msg
	node.add_theme_font_size_override("font_size", size_)
	node.add_theme_color_override("font_color", ink)
	body.add_child(node)

func button_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	return style

func button(id: String, caption: String, callback: Callable) -> void:
	var node := Button.new()
	node.name = id
	node.text = caption
	node.custom_minimum_size = Vector2(320, 48)
	node.add_theme_font_size_override("font_size", 22)
	var primary := id in ["exposure", "avoid", "travel", "attack", "guard", "antidote"]
	var normal := Color("#23634d") if primary else Color("#f0f4ee")
	var hover := Color("#174b39") if primary else Color("#dce8df")
	var ink := Color.WHITE if primary else Color("#243e32")
	node.add_theme_stylebox_override("normal", button_style(normal, Color("#668c78")))
	node.add_theme_stylebox_override("hover", button_style(hover, Color("#668c78")))
	node.add_theme_stylebox_override("pressed", button_style(hover, Color("#254c37")))
	for font_state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		node.add_theme_color_override(font_state, ink)
	node.pressed.connect(callback)
	body.add_child(node)

func draw_state() -> void:
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	label("5525  /  バランス試遊　毒の持ち越し", 34, Color("#1b5a42"))
	label(PHASE_TEXT[state.phase], 27)
	label("HP %d / %d   ・   毒 %s   ・   解毒薬 %d   ・   包帯 %d   ・   経過 %d時間" % [
		state.hp, Rules.MAX_HP, "なし" if state.poison == 0 else "残り%d手番" % state.poison,
		state.antidotes, state.bandages, state.hours], 22)
	label("自分の行動前に最大HPの10%（切り捨て、最小1・最大10）。3手番で自然解除。", 19)
	if state.phase == "battle_two":
		label("敵の耐久：%d / 3　｜　次の攻撃・防御：毒ダメージ %d HP" % [
			state.foe_hp, 0 if state.poison == 0 else Rules.poison_damage(Rules.MAX_HP)], 21)
	label("通常キャンペーンとは別の試作です。解毒薬は即時解除、包帯と休息はHPのみ。", 18)
	if not state.notice.is_empty():
		label(state.notice, 20, Color("#465f2f"))
	for action in Rules.actions(state):
		var caption := str(LABELS.get(action,""))
		if action == "exposure":
			caption = "毒霧を受けて決着（HP−%d、毒%d手番が次戦に残る）" % [Rules.EXPOSURE_DAMAGE, Rules.DURATION]
		elif action == "travel" and state.poison > 0:
			caption = "次の戦闘へ（＋3時間、毒は残り%d手番のまま）" % state.poison
		elif action in ["bandage","rest"] and state.poison > 0:
			caption = caption.trim_suffix("）") + "、毒は残る）"
		button(action, caption, perform.bind(action))
	var divider := HSeparator.new()
	body.add_child(divider)
	button("ReloadTrial", "試遊の保存状態を読み直す", reload_trial)
	button("RestartTrial", "試遊だけ最初から", restart_trial)

func perform(action: String) -> void:
	state = Rules.step(state, action)
	persist()
	draw_state()

func persist() -> void:
	var result := Rules.save_file(save_path, state)
	if result != OK:
		state.notice += " 保存できませんでした（%d）。" % result

func reload_trial() -> void:
	var parsed := Rules.read_file(save_path)
	if parsed.is_empty():
		state.notice = "この試遊の保存がまだないか、読み込めませんでした。"
	else:
		state = parsed
		state.notice = "試遊を再読込しました。毒・HP・経過時間は保存時と同じです。"
	draw_state()

func restart_trial() -> void:
	state = Rules.initial()
	persist()
	draw_state()
