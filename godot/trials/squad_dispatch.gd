extends Control

const Tokens = preload("res://ui_tokens.gd")
const Shell = preload("res://mock_shell.gd")
const TOWNS = {"astaris":"アスタリス", "east":"イース", "west":"ウエス"}
var pipe = preload("res://pipe_transport.gd").new()
var current: Dictionary = {}
var token := ""
var busy := false
var stack := VBoxContainer.new()
var clock_text := Label.new()
var condition := Label.new()
var notice := Label.new()
var next := Button.new()
var rows: Array[Dictionary] = []

func _ready():
	var surface := ColorRect.new()
	surface.color = Tokens.SURFACE
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(surface)
	var sheet := Theme.new()
	sheet.default_font_size = Tokens.FONT_BODY
	Shell.apply_button_theme(sheet)
	sheet.set_color("font_color", "Label", Tokens.INK)
	theme = sheet
	add_child(stack)
	stack.anchor_left = 0.1
	stack.anchor_top = 0.1
	stack.anchor_right = 0.9
	stack.anchor_bottom = 0.9
	stack.add_theme_constant_override("separation", Tokens.SPACE_XL)
	clock_text.add_theme_font_size_override("font_size", Tokens.FONT_DISPLAY)
	stack.add_child(clock_text)
	stack.add_child(condition)
	for number in [1, 2]:
		var box := VBoxContainer.new()
		stack.add_child(box)
		var title := Label.new()
		title.add_theme_font_size_override("font_size", Tokens.FONT_HEADING)
		box.add_child(title)
		var details := Label.new()
		details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(details)
		var actions := HBoxContainer.new()
		box.add_child(actions)
		var choice := OptionButton.new()
		choice.custom_minimum_size.x = 300
		actions.add_child(choice)
		var apply := Button.new()
		apply.text = "この隊に指示"
		actions.add_child(apply)
		apply.pressed.connect(_perform.bind(number))
		rows.append({"title":title,"details":details,"choice":choice,"apply":apply,"actions":actions})
	next.text = "次の時刻へ"
	next.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	next.pressed.connect(func(): await submit({"op":"advance"}))
	stack.add_child(next)
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(notice)
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		notice.text = "条件セーブと試遊専用フォルダを指定してください。"
		next.disabled = true
		return
	var err = preload("res://runtime_paths.gd").apply(ProjectSettings.globalize_path("res://..").simplify_path())
	if not err.is_empty():
		notice.text = err
		return
	var node := OS.get_environment("NATIVE5525_NODE")
	var script := ProjectSettings.globalize_path("res://../native/trials/two-squads.cjs").simplify_path()
	if not pipe.start(node if not node.is_empty() else "node", PackedStringArray([script, args[0], args[1]])):
		notice.text = "試験用のゲーム処理を起動できませんでした。"
		return
	await submit({"op":"status"})

func _perform(number: int):
	var row := rows[number-1]
	var team: Dictionary = current.squads[number-1]
	var selected := int(row.choice.selected)
	if selected < 0 or selected >= team.options.size(): return
	var option: Dictionary = team.options[selected]
	await submit({"op":"perform","id":number,"revision":team.revision,"action":option.action,"args":option.args})

func submit(request: Dictionary):
	if busy: return
	busy = true
	request.token = token
	var reply: Dictionary = await pipe.exchange(request,self,15000)
	var failed = not reply.get("ok",false)
	var failure_text = str(reply.get("error",reply.get("transport_error","")))
	if failed and not reply.has("transport_error"):
		reply = await pipe.exchange({"op":"status"},self,15000)
	if reply.get("ok",false):
		current = reply.view
		token = reply.token
		_render()
	notice.text = failure_text if failed else ""
	busy = false

func _render():
	clock_text.text = "本部　経過時間：%d時間" % int(current.worldTime)
	var reasons: Array[String] = []
	for item in current.pending:
		reasons.append("第%d隊　%s" % [int(item.squad),item.reason])
	if not reasons.is_empty():
		condition.text = "指示待ち　%s\n全件を処理すると時計を進められます。" % "　／　".join(reasons)
	elif current.canAdvance: condition.text = "両隊の次の予定へ進めます。"
	else: condition.text = "両隊の旅が終了しました。"
	for i in range(rows.size()):
		var team: Dictionary = current.squads[i]
		var row := rows[i]
		var place: String = TOWNS.get(str(team.location),str(team.location))
		if team.destination != null and team.destination != team.location:
			place += " → " + str(TOWNS.get(str(team.destination),team.destination))
		row.title.text = "第%d隊　%s" % [int(team.id),place]
		var people: Array[String] = []
		var carrier := ""
		for member in team.members:
			people.append(str(member.name))
			if member.id == team.carrier: carrier = str(member.name)
		var info := "%s　／　%s　／　ポーション %d個" % [team.name,"・".join(people),int(team.potions)]
		if team.cargo is Dictionary:
			info += "　／　%s Wt%d（%s）" % [team.cargo.name,int(team.cargo.weight),carrier]
		if team.deadline != null: info += "　／　締切 %d時間" % int(team.deadline)
		if team.at != null: info += "　／　次の予定 %d時間" % int(team.at)
		if team.arrivedAt != null: info += "　／　到着 %d時間" % int(team.arrivedAt)
		if team.status == "dispatch" or (team.status == "scheduled" and team.acceptedAt == null):
			info += "　／　近道 %d時間・安全 %d時間（1区間）" % [int(team.costs.short),int(team.costs.safe)]
		if team.result is Dictionary and team.result.get("outcome") == "failed":
			info += "\n依頼失敗　%s" % team.result.get("reason","")
		elif team.result is Dictionary:
			info += "\n納品 %dG・各人 %d EXP・%d RP" % [int(team.result.get("gold",0)),int(team.result.get("xp",0)),int(team.result.get("rp",0))]
		row.details.text = info
		row.choice.clear()
		for option in team.options: row.choice.add_item(option.label)
		row.actions.visible = not team.options.is_empty()
	next.disabled = not current.canAdvance

func _exit_tree():
	pipe.close()
