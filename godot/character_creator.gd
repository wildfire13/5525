extends CanvasLayer
## Player character creation modal (name, race, job, gender, live portrait & stats).

const Tokens = preload("res://ui_tokens.gd")
const Portraits = preload("res://portraits.gd")
const Grid = preload("res://screen_grid.gd")
const UiMotion = preload("res://ui_motion.gd")
const HelpBadge = preload("res://help_badge.gd")

const RACES := [
	{"id": "human", "label": "人間", "desc": "バランスが良く、どの職業でも扱いやすい。"},
	{"id": "elf", "label": "エルフ", "desc": "高い知性と機敏さを持ち、魔法や斥候が得意。"},
	{"id": "dwarf", "label": "ドワーフ", "desc": "頑強で剛力。重い装備や荷物を扱いやすい。"},
]
const JOBS := [
	{"id": "job_warrior", "label": "戦士", "desc": "前衛の要。剣盾で仲間を守りながら戦う。"},
	{"id": "job_scout", "label": "スカウト", "desc": "素早い行動順と奇襲で敵陣を崩す遊撃手。"},
	{"id": "job_mage", "label": "魔法使い", "desc": "遠距離攻撃や回復で戦況を支える術師。"},
	{"id": "job_porter", "label": "ポーター", "desc": "所持枠は無制限。重さはSTRで制限。陣形強化も担う。"},
]
const SEXES := [
	{"id": "female", "label": "女性", "icon": "res://assets/interface_icons/female_64.png"},
	{"id": "male", "label": "男性", "icon": "res://assets/interface_icons/male_64.png"},
]

var ui
var overlay: ColorRect
var panel: PanelContainer
var name_input: LineEdit
var portrait_rect: TextureRect
var portrait_entry: Dictionary
var preview_texture: Texture2D
var reset_image: Button
var image_message: Label
var reading_image := false
var stats_label: Label
var desc_label: Label
var race_buttons := {}
var job_buttons := {}
var sex_buttons := {}

var selected_race := "human"
var selected_job := "job_porter"
var selected_sex := "female"
var _custom_name_edited := false
var _submitting := false
var registration := false
var editing_id := ""
var portrait_slot := 0
var other_portraits: Dictionary = {}
const NAME_SUGGESTIONS := ["ルカ","シオン","セナ","フィオ","リゼ","ノエル","アデル","リト","ミレイ","イオ","ナギ","エマ"]
var duplicate_warning: Label
var compact_preview: TextureRect
var battle_preview: TextureRect
var registration_button: Button
const REGISTRATION_VOICES := [
	{"id":"recruit-guard-human-female","label":"声A（えいっ！）"},
	{"id":"recruit-guard-human-male","label":"声B（はあっ！）"},
]
var selected_voice := 0
var difficulty := "normal"
var selected_aspiration := ""
const ASPIRATIONS := [
	{"id": "", "label": "後で決める（任意）"},
	{"id": "steady", "label": "堅実な運搬屋（包帯＋1）"},
	{"id": "speed", "label": "俊足の急便（ポーション＋1）"},
	{"id": "trust", "label": "地域の信頼（アスタリス信用＋1）"},
]


func _init(frontend) -> void:
	ui = frontend
	name = "CharacterCreatorLayer"
	layer = 1600


func open_registration() -> void:
	if ui.campaign().get("registrationBook",false):
		open(true)

func open(register := false, existing: Dictionary = {}) -> void:
	if is_instance_valid(overlay):
		return
	registration = register
	editing_id = str(existing.get("id",""))
	selected_voice = 0
	difficulty = "normal"
	selected_aspiration = ""
	_submitting = false
	_custom_name_edited = false
	var wardrobe: Dictionary=ui.portraits.metadata.get("wardrobe",{}) if not editing_id.is_empty() else {}
	portrait_slot=int(wardrobe.get("active",0))
	other_portraits=wardrobe.get("others",{}).duplicate(true)
	portrait_entry = {}
	preview_texture = null
	reading_image = false
	selected_race = "human"
	var returning_player: bool = ui.campaign().get("playerProfile", {}).get("returningPlayer", false)
	selected_job = "job_warrior" if returning_player or registration else "job_porter"
	selected_sex = "female"
	if not editing_id.is_empty():
		selected_race=existing.race
		selected_job=existing.job
		selected_sex=existing.sex
		selected_voice=1 if existing.voiceKey==REGISTRATION_VOICES[1].id else 0

	overlay = ColorRect.new()
	overlay.name = "CharacterCreatorOverlay"
	overlay.theme = ui.theme
	overlay.color = Color(Tokens.OVERLAY_DARK, 0.52)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	panel = PanelContainer.new()
	panel.name = "CharacterCreatorPanel"
	panel.clip_contents = true
	var style := Tokens.elevate(
		Tokens.box(Tokens.SURFACE, Tokens.BORDER_ACCENT, Tokens.RADIUS_LG, 0, Tokens.BORDER_WIDTH_EMPHASIS),
		16,
		6.0,
		Tokens.SHADOW_ELEVATED
	)
	panel.add_theme_stylebox_override("panel", style)
	overlay.add_child(panel)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", Tokens.SPACE_NONE)
	panel.add_child(root_col)

	# Title Bar
	var title_bar := PanelContainer.new()
	var bar_style := Tokens.window_bar_box()
	bar_style.corner_radius_bottom_left = 0
	bar_style.corner_radius_bottom_right = 0
	title_bar.add_theme_stylebox_override("panel", bar_style)
	title_bar.custom_minimum_size.y = 52
	root_col.add_child(title_bar)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", Tokens.SPACE_SM)
	title_bar.add_child(title_row)
	var heading := Label.new()
	heading.name = "CharacterCreatorTitle"
	heading.text = "登録隊員の編集" if not editing_id.is_empty() else "隊員登録" if registration else "主人公キャラクター作成"
	heading.add_theme_font_size_override("font_size", Tokens.FONT_HEADING)
	heading.add_theme_color_override("font_color", Tokens.INK_INVERSE)
	title_row.add_child(heading)

	# Main Content (2 columns: Left = form, Right = live portrait & stats)
	var margin := MarginContainer.new()
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", Tokens.SPACE_XL)
	margin.add_theme_constant_override("margin_right", Tokens.SPACE_XL)
	margin.add_theme_constant_override("margin_top", Tokens.SPACE_MD)
	margin.add_theme_constant_override("margin_bottom", Tokens.SPACE_MD)
	root_col.add_child(margin)

	var content_col := VBoxContainer.new()
	content_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_col.add_theme_constant_override("separation", Tokens.SPACE_SM)
	margin.add_child(content_col)

	var intro := Label.new()
	intro.text = "アスタリスから旅立つ隊商のリーダーを作成してください。作成後、ゲームの流れを一通り体験できるチュートリアルが始まります。"
	if registration:
		intro.text = "隊員登録書を1枚使います。登録先：アスタリスのギルド（待機）。出発する隊に入れるには、ギルドで「編成に加える」を選びます。"
	if not editing_id.is_empty():intro.text="名前・声・立ち絵を変更できます。"
	intro.custom_minimum_size.x = 900
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	intro.add_theme_color_override("font_color", Tokens.MUTED_INK)
	content_col.add_child(intro)

	var body_scroll := ScrollContainer.new()
	body_scroll.name = "CreatorBodyScroll"
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	content_col.add_child(body_scroll)

	var split := HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", Tokens.SPACE_XL)
	body_scroll.add_child(split)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.25
	left.add_theme_constant_override("separation", Tokens.SPACE_SM)
	split.add_child(left)

	# Name field
	var name_head := HBoxContainer.new()
	name_head.add_theme_constant_override("separation", Tokens.SPACE_XS)
	left.add_child(name_head)
	var name_lbl := Label.new()
	name_lbl.text = "名前（1〜16文字・未入力時は種族/職業の候補名が入ります。自由に入力可）"
	name_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	name_head.add_child(name_lbl)

	name_input = LineEdit.new()
	name_input.name = "CreatorNameInput"
	name_input.max_length = 16
	name_input.placeholder_text = "主人公の名前を入力"
	name_input.custom_minimum_size.y = Tokens.BUTTON_MD
	name_input.text_changed.connect(func(_t):
		_custom_name_edited = true
		if registration:_refresh_duplicate()
	)
	left.add_child(name_input)
	if registration:
		name_lbl.text = "名前（1〜16文字）"
		ui.local_button(name_head,"名前候補",_suggest_name).name="CreatorSuggestName"
		name_input.placeholder_text = "登録する隊員の名前"
		name_input.text=str(existing.get("name",""))
		duplicate_warning = Label.new()
		duplicate_warning.name = "DuplicateNameWarning"
		duplicate_warning.add_theme_font_size_override("font_size",Tokens.FONT_XS)
		duplicate_warning.add_theme_color_override("font_color",Tokens.ACCENT)
		left.add_child(duplicate_warning)

	# Race selector
	var race_head := HBoxContainer.new()
	race_head.add_theme_constant_override("separation", Tokens.SPACE_XS)
	left.add_child(race_head)
	var race_lbl := Label.new()
	race_lbl.text = "種族"
	race_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	race_head.add_child(race_lbl)
	HelpBadge.attach(race_head, "種族の違い", "種族によって初期のSTR/INT/AGIや種族専用の頭装備（髪飾り）が変わり、得意な戦い方に影響します。", "CreatorHelpRace")

	var race_row := HBoxContainer.new()
	race_row.add_theme_constant_override("separation", Tokens.SPACE_SM)
	left.add_child(race_row)
	race_buttons.clear()
	for spec in RACES:
		var rid := str(spec["id"])
		var btn: Button = ui.local_button(race_row, str(spec["label"]), func():
			selected_race = rid
			_refresh()
		)
		btn.name = "CreatorRace_" + rid
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		race_buttons[rid] = btn
		btn.disabled=not editing_id.is_empty()

	# Job selector
	var job_head := HBoxContainer.new()
	job_head.add_theme_constant_override("separation", Tokens.SPACE_XS)
	left.add_child(job_head)
	var job_lbl := Label.new()
	job_lbl.text = "職業" if returning_player or registration else "職業（初回はポーター固定）"
	job_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	job_head.add_child(job_lbl)
	HelpBadge.attach(job_head, "職業の役割", "戦士は前衛の壁、スカウトは高機敏の遊撃、魔法使いは遠距離支援・攻撃、ポーターは荷物を無限枠で運べる隊商の要です。", "CreatorHelpJob")

	var job_grid := GridContainer.new()
	job_grid.columns = 2
	job_grid.add_theme_constant_override("h_separation", Tokens.SPACE_SM)
	job_grid.add_theme_constant_override("v_separation", Tokens.SPACE_SM)
	left.add_child(job_grid)
	job_buttons.clear()
	for spec in JOBS:
		var jid := str(spec["id"])
		var btn: Button = ui.local_button(job_grid, str(spec["label"]), func():
			selected_job = jid
			_refresh()
		)
		btn.disabled = not editing_id.is_empty() or not registration and not returning_player and jid != "job_porter"
		btn.name = "CreatorJob_" + jid
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		job_buttons[jid] = btn

	# Sex selector
	var sex_lbl := Label.new()
	sex_lbl.text = "性別・見た目"
	sex_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	left.add_child(sex_lbl)

	var sex_row := HBoxContainer.new()
	sex_row.add_theme_constant_override("separation", Tokens.SPACE_SM)
	left.add_child(sex_row)
	sex_buttons.clear()
	for spec in SEXES:
		var sid := str(spec["id"])
		var btn: Button = ui.local_button(sex_row, str(spec["label"]), func():
			selected_sex = sid
			_refresh()
		)
		btn.name = "CreatorSex_" + sid
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if ResourceLoader.exists(str(spec["icon"])):
			btn.icon = load(str(spec["icon"]))
			btn.expand_icon = true
			btn.add_theme_constant_override("icon_max_width", 24)
		sex_buttons[sid] = btn
		btn.disabled=not editing_id.is_empty()

	if not registration:
		var settings := HBoxContainer.new()
		settings.add_theme_constant_override("separation", Tokens.SPACE_MD)
		left.add_child(settings)
		var diff_col := VBoxContainer.new()
		diff_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		diff_col.size_flags_stretch_ratio = 1.0
		diff_col.add_theme_constant_override("separation", 4)
		settings.add_child(diff_col)
		var diff_lbl: Label = ui.label_(diff_col, "旅の難易度")
		diff_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
		var selector := OptionButton.new()
		selector.name = "CreatorDifficulty"
		selector.custom_minimum_size.y = 40
		selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		selector.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		selector.add_item("NORMAL")
		selector.add_item("HARD")
		diff_col.add_child(selector)
		selector.item_selected.connect(func(index: int): difficulty = "hard" if index == 1 else "normal")
		if not returning_player and editing_id.is_empty():
			var asp_col := VBoxContainer.new()
			asp_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			asp_col.size_flags_stretch_ratio = 2.0
			asp_col.add_theme_constant_override("separation", 4)
			settings.add_child(asp_col)
			var asp_lbl: Label = ui.label_(asp_col, "創設の抱負")
			asp_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
			var asp_sel := OptionButton.new()
			asp_sel.name = "CreatorAspiration"
			asp_sel.custom_minimum_size.y = 40
			asp_sel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			asp_sel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			for spec in ASPIRATIONS:
				asp_sel.add_item(str(spec["label"]))
			asp_col.add_child(asp_sel)
			asp_sel.item_selected.connect(func(idx: int):
				if idx >= 0 and idx < ASPIRATIONS.size():
					selected_aspiration = str(ASPIRATIONS[idx]["id"])
			)
	if registration:
		var voices := HBoxContainer.new()
		voices.add_theme_constant_override("separation",Tokens.SPACE_SM)
		left.add_child(voices)
		var chooser := OptionButton.new()
		chooser.name = "CreatorVoiceSelect"
		chooser.custom_minimum_size.y = Tokens.BUTTON_MD
		voices.add_child(chooser)
		for spec in REGISTRATION_VOICES:chooser.add_item(spec.label)
		chooser.select(selected_voice)
		chooser.item_selected.connect(func(index):selected_voice=index)
		ui.local_button(voices,"試聴",_preview_voice.bind("battle_win")).name="CreatorVoicePreview"
		ui.local_button(voices,"攻撃",_preview_voice.bind("attack")).name="CreatorVoiceAttack"
		ui.local_button(voices,"達成",_preview_voice.bind("quest_clear")).name="CreatorVoiceQuestClear"
	desc_label = Label.new()
	desc_label.name = "CreatorDescription"
	desc_label.custom_minimum_size.x = 560
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	desc_label.add_theme_color_override("font_color", Tokens.MUTED_INK)
	left.add_child(desc_label)

	# Right column: live portrait + computed stats
	var right_card := PanelContainer.new()
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.size_flags_stretch_ratio = 1.0
	right_card.add_theme_stylebox_override("panel", Tokens.box(Tokens.SURFACE_ALT, Tokens.BORDER, Tokens.RADIUS_SM, Tokens.SPACE_MD))
	split.add_child(right_card)

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", Tokens.SPACE_SM)
	right_card.add_child(right)

	portrait_rect = TextureRect.new()
	portrait_rect.name = "CreatorPortraitPreview"
	portrait_rect.custom_minimum_size = Vector2(260, 240)
	portrait_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	portrait_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	right.add_child(portrait_rect)
	if registration:
		portrait_rect.custom_minimum_size.y = 200
		var views := HBoxContainer.new()
		views.alignment = BoxContainer.ALIGNMENT_CENTER
		views.add_theme_constant_override("separation",Tokens.SPACE_LG)
		right.add_child(views)
		compact_preview = _small_preview(views,"一覧","CreatorCompactPreview")
		battle_preview = _small_preview(views,"戦闘","CreatorBattlePreview")

	var image_actions := HBoxContainer.new()
	image_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_child(image_actions)
	if registration:
		var slots := OptionButton.new()
		slots.name="CreatorPortraitSlot"
		for caption in ["通常の立ち絵","職業の立ち絵","イベントの立ち絵"]:slots.add_item(caption)
		slots.select(portrait_slot)
		image_actions.add_child(slots)
		slots.item_selected.connect(_switch_portrait_slot)
	var pick: Button = ui.local_button(image_actions, "画像を選ぶ", _pick_image)
	pick.name = "CreatorPickPortrait"
	reset_image = ui.local_button(image_actions, "元に戻す", _reset_image)
	reset_image.name = "CreatorResetPortrait"
	image_message = Label.new()
	image_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	image_message.hide()
	right.add_child(image_message)

	stats_label = Label.new()
	stats_label.name = "CreatorStatsPreview"
	stats_label.custom_minimum_size.x = 420
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_label.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	right.add_child(stats_label)

	# Bottom action buttons
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", Tokens.SPACE_MD)
	content_col.add_child(actions)

	if registration:
		ui.local_button(actions,"キャンセル",_cancel_registration,"lg_md").name="CreatorCancelRegistration"
		registration_button=ui.action_button(ui.local_button(actions,"変更を保存" if not editing_id.is_empty() else "登録書を使って登録",_request_registration,"lg_md"),"lg_md")
		registration_button.name="CreatorRegisterMember"
		if not editing_id.is_empty():
			ui.local_button(actions,"隊員を削除",_confirm_delete).name="CreatorDeleteMember"
	else:
		_start_actions(actions)

	_layout()
	if not ui.resized.is_connected(_layout):
		ui.resized.connect(_layout)
	var saved: Dictionary=ui.portraits.metadata.characters.get(editing_id,{})
	if not saved.is_empty():_apply_image(saved.duplicate(true))
	else:_refresh()
	UiMotion.reveal(panel, ui, UiMotion.BASE, 0.975)

func _start_actions(actions: HBoxContainer) -> void:
	var skip_btn: Button = ui.local_button(actions, "チュートリアルをスキップして開始", func(): _submit(true), "lg_md")
	skip_btn.name = "CreatorStartSkip"
	skip_btn.custom_minimum_size.x = 300

	var start_btn: Button = ui.action_button(ui.local_button(actions, "この人物で旅を始める（チュートリアル）", func(): _submit(false), "lg_md"), "lg_md")
	start_btn.name = "CreatorStartTutorial"
	start_btn.custom_minimum_size.x = 360


func _small_preview(parent: HBoxContainer,caption: String,id: String) -> TextureRect:
	var group := VBoxContainer.new()
	parent.add_child(group)
	var picture := TextureRect.new()
	picture.name=id
	picture.custom_minimum_size=Vector2(52,52)
	picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	group.add_child(picture)
	var legend := Label.new()
	legend.text=caption
	legend.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	legend.add_theme_font_size_override("font_size",Tokens.FONT_XS)
	group.add_child(legend)
	return picture

func _preview_voice(cue: String) -> void:
	var key := str(REGISTRATION_VOICES[selected_voice].id)
	image_message.text = str(ui.audio.voice_lines.get(key+"/"+cue,""))
	image_message.show()
	if not ui.audio.audible("voice"):
		image_message.text += "（消音中）"
		return
	ui.audio.stop_voice()
	ui.audio.queue_voices([{"character_id":key,"cue":cue}])

func _cancel_registration() -> void:
	if not _submitting and not reading_image:close()

func _name_taken(value: String) -> bool:
	for member in ui.roster():
		if member.id!=editing_id and str(member.name).strip_edges()==value:
			return true
	return false

func _suggest_name() -> void:
	var available := NAME_SUGGESTIONS.filter(func(value):return value!=name_input.text.strip_edges() and not _name_taken(value))
	if available.is_empty():
		duplicate_warning.text="候補はすべて使用中です。名前を入力してください。"
		return
	name_input.text=available.pick_random()
	_refresh_duplicate()

func _confirm_delete() -> void:
	if _submitting or reading_image:return
	var entered := str(ui.campaign().registeredMember.name)
	var first=ui.confirm("「%s」の隊員登録を削除しますか？　通常装備と所持品は倉庫へ返します。" % entered,func():
		var text := "「%s」の登録と立ち絵を削除します。この操作は取り消せません。" % entered
		var lost: Array=ui.campaign().registeredMember.lostEquipment
		if not lost.is_empty():text+="\n一緒に失う専用品："+"、".join(lost)
		var final_dialog=ui.confirm(text,_delete_member)
		final_dialog.name="CreatorDeleteFinal"
		final_dialog.ok_button_text="削除する")
	first.name="CreatorDeleteFirst"
	first.ok_button_text="次へ"

func _delete_member() -> void:
	if _submitting:return
	_submitting=true
	var reply: Dictionary=await ui.update({"op":"campaign","action":"deleteRegisteredMember","args":[editing_id]})
	if reply.get("ok",false):
		close()
		ui.render()
	else:
		_submitting=false
		image_message.text="削除できません。隊の状態や、倉庫へ返せない装備を確認してください。"
		image_message.show()

func _request_registration() -> void:
	if _submitting or reading_image:return
	var entered := name_input.text.strip_edges()
	if _name_taken(entered):
		var dialog=ui.confirm("「%s」という隊員がいます。同じ名前で登録しますか？" % entered,_submit.bind(false))
		dialog.name="CreatorConfirmDuplicate"
		dialog.ok_button_text="この名前で登録"
	else:
		_submit(false)

func _refresh_duplicate() -> void:
	var entered := name_input.text.strip_edges()
	duplicate_warning.text = "同じ名前の隊員がいます（このまま登録できます）。" if _name_taken(entered) else " "
	registration_button.disabled = entered.is_empty() or _submitting

func _layout() -> void:
	if not is_instance_valid(panel):
		return
	panel.custom_minimum_size = Vector2.ZERO
	Grid.place(panel, Grid.cell_rect(ui.size, 1, 1, 8, 8))


func _pick_image() -> void:
	if reading_image or _submitting:return
	if portrait_entry.is_empty():
		ui.file_dialog(FileDialog.FILE_MODE_OPEN_FILE, PackedStringArray([Portraits.FILE_FILTER]), _read_image)
		return
	_open_portrait_editor()

func _open_portrait_editor() -> void:
	if not is_open() or reading_image or _submitting:return
	var member := _preview_member(_matched_member()).duplicate()
	member.name = name_input.text.strip_edges()
	visible = false
	ui.pages.party_view.workspace.show_portrait_editor(member, portrait_entry, _apply_image, _read_image, func():
		if is_open():
			visible = true
	, registration)

func _switch_portrait_slot(index: int) -> void:
	if index==portrait_slot:return
	if not portrait_entry.is_empty():other_portraits[str(portrait_slot)]=portrait_entry
	portrait_slot=index
	var next: Dictionary=other_portraits.get(str(index),{})
	other_portraits.erase(str(index))
	if next.is_empty():_reset_image()
	else:_apply_image(next)

func _read_image(path: String) -> void:
	if not is_open() or reading_image or _submitting:return
	var owner_panel := panel
	reading_image = true
	var kept := 0
	for entry in other_portraits.values():kept+=str(entry.png).length()
	var reply: Dictionary = await ui.read_portrait(path,editing_id,kept if registration else -1)
	if not is_open() or panel != owner_panel:return
	reading_image = false
	if not reply.get("ok", false):
		visible = true
		image_message.text = reply.get("error", "画像を読み込めませんでした")
		image_message.show()
		return
	_apply_image(reply.data)
	_open_portrait_editor()

func _apply_image(entry: Dictionary) -> void:
	portrait_entry = entry
	var image := Portraits.imported_image(entry)
	if entry.has("framing"):
		image = Portraits.framed_image(image, entry.framing)
	preview_texture = ImageTexture.create_from_image(image)
	image_message.hide()
	_refresh()

func _reset_image() -> void:
	portrait_entry = {}
	preview_texture = null
	image_message.hide()
	_refresh()

func _matched_member() -> Dictionary:
	for member in ui.roster():
		if not member.get("registered",false) and str(member.get("race", "")) == selected_race and str(member.get("job", "")) == selected_job and str(member.get("sex", "")) == selected_sex:
			return member
	return ui.roster()[0] if not ui.roster().is_empty() else {}


func _preview_member(member: Dictionary) -> Dictionary:
	var former: Dictionary = ui.campaign().get("predecessor", {})
	if (former.get("hire", false) and former.get("memberId") == member.get("id")) or ui.campaign().get("buriedRecruitIds",[]).has(member.get("id")):
		var successor := member.duplicate()
		successor.id = str(member.id) + "_successor"
		return successor
	return member

func _refresh() -> void:
	for rid in race_buttons:
		ui.mark_selected(race_buttons[rid], rid == selected_race)
	for jid in job_buttons:
		ui.mark_selected(job_buttons[jid], jid == selected_job)
	for sid in sex_buttons:
		ui.mark_selected(sex_buttons[sid], sid == selected_sex)

	var member := _matched_member()
	if not member.is_empty():
		if not registration and (not _custom_name_edited or name_input.text.strip_edges().is_empty()):
			name_input.text = str(member.get("name", "主人公"))
			_custom_name_edited = false
		portrait_rect.texture = preview_texture if preview_texture else ui.portraits.texture(_preview_member(member))
		if registration:
			var sample := member.duplicate()
			sample.id = str(sample.id) + "_preview_registered"
			if preview_texture==null:portrait_rect.texture=ui.portraits.texture(sample)
			var round_texture: Texture2D = ImageTexture.create_from_image(Portraits.round_face(preview_texture.get_image())) if preview_texture else ui.portraits.texture(sample,true)
			compact_preview.texture = round_texture
			battle_preview.texture = round_texture
			_refresh_duplicate()
		reset_image.disabled = portrait_entry.is_empty() or reading_image
		var st: Dictionary = member.get("stats", {})
		var weapon_name := str(member.get("weaponName", "なし"))
		var armor_parts: Array[String] = []
		var accessory_parts: Array[String] = []
		var slots: Variant = member.get("equipmentSlots", null)
		if slots is Array:
			for entry in slots:
				if not entry is Dictionary:
					continue
				var slot_id := str(entry.get("slot", ""))
				var item_id := str(entry.get("id", ""))
				if item_id.begins_with("empty-") or entry.get("occupiedBy") != null:
					continue
				var item_name := str(entry.get("name", ""))
				if item_name.is_empty():
					continue
				if slot_id in ["leftHand", "head", "upperBody", "lowerBody", "feet"]:
					armor_parts.append(item_name)
				elif slot_id in ["accessory1", "accessory2"]:
					accessory_parts.append(item_name)
		else:
			var armor_name := str(member.get("armorName", ""))
			if not armor_name.is_empty():
				armor_parts.append(armor_name)
			var raw_accessories: Variant = member.get("accessoryNames", [])
			if raw_accessories is Array:
				for acc in raw_accessories:
					var acc_name := str(acc)
					if not acc_name.is_empty() and acc_name != "なし":
						accessory_parts.append(acc_name)
		var armor_text := " / ".join(armor_parts) if not armor_parts.is_empty() else "なし"
		var accessory_text := " / ".join(accessory_parts) if not accessory_parts.is_empty() else "なし"
		var skill_name := str(member.get("skillName", "なし"))
		if skill_name.is_empty():
			skill_name = "なし"
		stats_label.text = "職業: %s\nHP: %d  /  MP: %d\nSTR(重量上限): %d  /  INT: %d  /  AGI(SPD): %d\n初期武器: %s\n初期防具: %s\n初期装飾: %s\nスキル: %s" % [
			str(member.get("role", "")),
			int(member.get("max", 0)),
			int(member.get("maxMp", 0)),
			int(st.get("str", 0)),
			int(st.get("int", 0)),
			int(st.get("speed", st.get("agi", 0))),
			weapon_name,
			armor_text,
			accessory_text,
			skill_name,
		]
	var r_desc := ""
	for r in RACES:
		if r["id"] == selected_race:
			r_desc = str(r["desc"])
	var j_desc := ""
	for j in JOBS:
		if j["id"] == selected_job:
			j_desc = str(j["desc"])
	desc_label.text = "【種族】" + r_desc + "\n【職業】" + j_desc


func _submit(skip_tutorial: bool) -> void:
	if _submitting or reading_image:
		return
	_submitting = true
	HelpBadge.dismiss()
	var chosen_name := name_input.text.strip_edges()
	var payload := {
		"name": chosen_name,
		"race": selected_race,
		"job": selected_job,
		"sex": selected_sex,
		"skipTutorial": skip_tutorial,
	}
	var frontend := {} if portrait_entry.is_empty() else {"portrait":portrait_entry}
	if not registration:payload.difficulty=difficulty
	var action := "registerMember" if registration else "createPlayer"
	if not editing_id.is_empty():
		action="editRegisteredMember"
		payload.id=editing_id
		frontend.portrait=portrait_entry
	if registration:
		frontend.wardrobe={"active":portrait_slot,"others":other_portraits}
		payload.voiceKey = REGISTRATION_VOICES[selected_voice].id
		_refresh_duplicate()
	var reply: Dictionary = await ui.update({"op":"campaign","action":action,"args":[payload]},frontend)
	if reply.get("ok", false):
		var asp_choice: String = selected_aspiration
		var prof: Dictionary = ui.campaign().get("playerProfile", {}) if ui.campaign().get("playerProfile") is Dictionary else {}
		var has_asp: bool = ui.campaign().get("aspiration", null) != null or prof.has("aspiration")
		var can_apply_asp: bool = not registration and editing_id.is_empty() and not asp_choice.is_empty() and not bool(prof.get("returningPlayer", false)) and not has_asp
		if can_apply_asp and int(ui.campaign().get("completed", 0)) == 0 and ui.campaign().get("activeQuest") == null:
			await ui.act("chooseAspiration", [asp_choice])
		close()
		if not editing_id.is_empty():ui.render()
		elif registration:ui.results_view.refresh_registration()
		else:ui.tutorial_guide.sync()
	else:
		_submitting = false
		if registration:_refresh_duplicate()
		image_message.text = reply.get("error", "キャラクターを作成できませんでした")
		image_message.show()


func close() -> void:
	HelpBadge.dismiss()
	if ui.resized.is_connected(_layout):
		ui.resized.disconnect(_layout)
	if is_instance_valid(overlay):
		overlay.queue_free()
	overlay = null
	panel = null
	_submitting = false


func is_open() -> bool:
	return is_instance_valid(overlay) and overlay.visible
