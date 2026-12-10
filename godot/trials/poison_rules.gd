extends RefCounted
## Standalone opt-in trial; no gameplay or persistence dependency on campaign state.

const MAX_HP := 110
const POISON_RATE := 10
const POISON_CAP := 10
const DURATION := 3
const EXPOSURE_DAMAGE := 13
const PERMITTED_PHASES := ["battle_one", "route", "battle_two", "result"]

static func initial() -> Dictionary:
	return {"phase":"battle_one", "hp":MAX_HP, "poison":0, "antidotes":1, "bandages":1, "hours":0, "foe_hp":1, "notice":""}

static func poison_damage(max_hp: int) -> int:
	return clampi(floori(float(max_hp) * POISON_RATE / 100.0), 1, POISON_CAP)

static func step(source: Dictionary, action: String) -> Dictionary:
	if not actions(source).has(action):
		return source.duplicate()
	var s := source.duplicate()
	s.notice = ""
	match action:
		"exposure":
			s.hp -= EXPOSURE_DAMAGE
			s.poison = DURATION
			s.phase = "route"
			s.notice = "毒霧を受けて戦闘終了。毒は残り3手番のままです。"
		"avoid":
			s.phase = "route"
			s.notice = "毒霧の外へ退避して戦闘終了。毒は受けませんでした。"
		"antidote":
			s.antidotes -= 1
			s.poison = 0
			s.notice = "解毒薬を1個消費。毒を解除しました。"
		"bandage":
			s.bandages -= 1
			s.hours += 2
			s.hp = mini(s.hp + 12, MAX_HP)
			s.notice = "包帯を1個、2時間消費。HPを回復しました。毒は解除しません。"
		"rest":
			s.hours += 4
			s.hp = mini(s.hp + 12, MAX_HP)
			s.notice = "4時間休息し、HPを回復しました。毒は解除しません。"
		"travel":
			s.hours += 3
			s.phase = "battle_two"
			s.foe_hp = 3
			s.notice = "3時間移動。毒の残り手番は移動時間で減りません。"
		"guard", "attack":
			if s.poison > 0:
				var amount := poison_damage(MAX_HP)
				s.hp = maxi(0, s.hp - amount)
				s.poison -= 1
				s.notice = "行動前に毒ダメージ −%d HP。%s" % [amount, "毒が切れました。" if s.poison == 0 else "毒は残り%d手番。" % s.poison]
			if s.hp == 0:
				s.phase = "result"
				s.notice += "倒れたため選んだ行動は実行しません。"
			elif action == "attack":
				s.foe_hp -= 1
				if s.foe_hp == 0:
					s.phase = "result"
					s.notice += " 敵を撃破。試遊完了。"
	if action == "antidote" and s.phase == "battle_two":
		s.notice += " 敵は倒していません。"
	return s

static func actions(s: Dictionary) -> Array[String]:
	var choices: Array[String] = []
	match s.phase:
		"battle_one":
			choices.assign(["exposure", "avoid"])
		"route":
			if s.hp < MAX_HP:
				if s.bandages > 0:
					choices.append("bandage")
				choices.append("rest")
			choices.append("travel")
		"battle_two":
			choices.assign(["attack", "guard"])
	if s.phase in ["route", "battle_two"] and s.antidotes > 0 and s.poison > 0:
		choices.append("antidote")
	return choices

static func read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var source: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not source is Dictionary or source.get("version") != 1:
		return {}
	var s: Variant = source.get("state")
	if not s is Dictionary or not s.get("phase") in PERMITTED_PHASES or not s.get("notice") is String:
		return {}
	var limits := {"hp":MAX_HP, "poison":DURATION, "antidotes":1, "bandages":1, "hours":20, "foe_hp":3}
	for key: String in limits:
		var value: Variant = s.get(key)
		if (not value is float and not value is int) or value != floorf(value) or value < 0 or value > limits[key]:
			return {}
		s[key] = int(value)
	return s

static func save_file(path: String, s: Dictionary) -> Error:
	var staging := path + ".tmp"
	var file := FileAccess.open(staging, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"version":1, "state":s}))
	var status := file.get_error()
	file.close()
	if status != OK:
		return status
	return DirAccess.rename_absolute(staging, path)
