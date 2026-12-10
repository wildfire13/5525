extends VBoxContainer

# Standalone duration comparison. Persist only inputs and replay the short timeline.
const INTERVAL := 6
const DELAY := 5
const LIMIT := 8
var duration := 0
var steps := 0
var ended := false
var path := ""

func _ready() -> void:
	var style := Theme.new()
	var tokens = preload("res://ui_tokens.gd")
	tokens.apply_typefaces(style)
	style.set_color("font_color","Label",tokens.INK)
	preload("res://mock_shell.gd").apply_button_theme(style)
	theme=style
	var profile := OS.get_environment("NATIVE5525_USER_DATA_DIR")
	if not profile.is_absolute_path() or not DirAccess.dir_exists_absolute(profile):
		text_line("試遊ランチャーから起動してください。")
		return
	path = profile.path_join("slow-trial.cfg")
	if FileAccess.file_exists(path):
		var config := ConfigFile.new()
		if config.load(path) != OK:
			text_line("試験記録を読み込めませんでした。")
			return
		var d = config.get_value("trial","duration",-1)
		var s = config.get_value("trial","steps",-1)
		var e = config.get_value("trial","ended",null)
		if typeof(d)!=TYPE_INT or d not in [0,1,2] or typeof(s)!=TYPE_INT or s<0 or s>LIMIT or typeof(e)!=TYPE_BOOL:
			text_line("試験記録の形式が正しくありません。")
			return
		duration=d
		steps=s
		ended=e
	render()

func timeline(count: int) -> Dictionary:
	var ally := 4
	var enemy := 2 + (DELAY if duration>0 else 0)
	var remaining := duration
	var turns := PackedStringArray()
	for i in count:
		if ally <= enemy:
			turns.append("斥候")
			ally += INTERVAL
		else:
			turns.append("敵")
			remaining = maxi(0, remaining-1)
			enemy += INTERVAL + (DELAY if remaining>0 else 0)
	return {"ally":ally,"enemy":enemy,"remaining":remaining,"turns":turns}

func update_trial(d: int, s: int, e: bool) -> void:
	var config := ConfigFile.new()
	config.set_value("trial","duration",d)
	config.set_value("trial","steps",s)
	config.set_value("trial","ended",e)
	var err := config.save(path+".tmp")
	if err == OK:
		err=DirAccess.rename_absolute(path+".tmp",path)
	if err != OK:
		text_line("試験記録を保存できませんでした。")
		return
	duration=d
	steps=s
	ended=e
	render()

func text_line(caption: String, size_: int=24) -> void:
	var item := Label.new()
	item.text=caption
	item.add_theme_font_size_override("font_size",size_)
	add_child(item)

func choice(caption: String, call_: Callable, row: Control, id: String) -> void:
	var item := Button.new()
	item.text=caption
	item.name=id
	if id=="Advance":
		item.theme_type_variation="ActionButton"
	elif id=="Duration%d"%duration:
		item.theme_type_variation="SelectedButton"
	item.custom_minimum_size=Vector2(180,52)
	item.add_theme_font_size_override("font_size",22)
	item.pressed.connect(call_)
	row.add_child(item)

func render() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	text_line("スロウの持続比較",36)
	var choices := HBoxContainer.new()
	add_child(choices)
	for d in [0,1,2]:
		choice(["なし","敵の1手番","敵の2手番"][d],update_trial.bind(d,0,false),choices,"Duration%d"%d)
	var t := timeline(steps)
	text_line("比較条件　%s" % ["スロウなし","敵の1手番","敵の2手番"][duration])
	text_line("手番間隔は6。スロウ中は敵の手番を5遅らせます。重複なし・最大2手番。",20)
	if ended:
		text_line("戦闘終了　　スロウ解除")
	else:
		text_line("次に動くのは%s　　斥候 %d ／ 敵 %d" % ["斥候" if t.ally<=t.enemy else "敵",t.ally,t.enemy])
		text_line("スロウ　残り%d手番" % t.remaining)
	text_line("行動履歴　%s" % ("開始前" if steps==0 else " → ".join(t.turns)))
	if not ended:
		choice("次の手番へ",update_trial.bind(duration,steps+1,steps+1==LIMIT),self,"Advance")
		choice("戦闘を終える",update_trial.bind(duration,steps,true),self,"EndBattle")
	else:
		choice("次戦へ（通常の行動順）",update_trial.bind(0,0,false),self,"NextBattle")
