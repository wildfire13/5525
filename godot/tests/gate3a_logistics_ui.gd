extends SceneTree
## Minimal headless check for Gate 3A logistics UI helpers (explicit types for Godot 4.7.2).

var failed: bool = false

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: " + label)
		failed = true
	else:
		print("PASS: " + label)

func _initialize() -> void:
	var advice = preload("res://journey_advice.gd")
	var member: Dictionary = {"id":"p1","job":"job_porter"}
	# Case 1: Overloaded -> prompts weight reduction.
	var c_over: Dictionary = {
		"activeQuest": {"deadline": 10},
		"selected": ["p1"],
		"roster": [{"id":"p1","hp":50,"corpseWeight":0}],
		"inventoryByCharacter": {"p1":{"weight":{"total":18.0},"weightLimit":14.0}},
		"travelTiming": {"safe": 8},
	}
	check("あと4 Wt" in advice.packing_title(c_over, member, ""), "overloaded packing title")
	# Case 2: Not overloaded, but safe route slower than tight deadline -> weather/distance note.
	var c_weather: Dictionary = {
		"activeQuest": {"deadline": 6},
		"selected": ["p1"],
		"roster": [{"id":"p1","hp":50,"corpseWeight":0}],
		"inventoryByCharacter": {"p1":{"weight":{"total":10.0},"weightLimit":14.0}},
		"travelTiming": {"safe": 8},
	}
	check("天候・距離" in advice.packing_title(c_weather, member, ""), "weather/distance deadline note")
	# Case 3: Normal safe route within deadline & weight -> free capacity.
	var c_ok: Dictionary = {
		"activeQuest": {"deadline": 10},
		"selected": ["p1"],
		"roster": [{"id":"p1","hp":50,"corpseWeight":0}],
		"inventoryByCharacter": {"p1":{"weight":{"total":10.0},"weightLimit":14.0}},
		"travelTiming": {"safe": 4},
	}
	check("空き4 Wt" in advice.packing_title(c_ok, member, ""), "normal capacity title")
	quit(1 if failed else 0)
