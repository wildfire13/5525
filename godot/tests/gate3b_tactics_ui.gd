extends SceneTree
# Pure headless unit checks for Gate 3B GDScript helpers (explicit types, Godot 4.7.2 strict).
var checks: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks.append({"passed": ok, "label": label})
	print(("PASS " if ok else "FAIL ") + label)

func run() -> void:
	var board_script: GDScript = preload("res://battle_board.gd")
	var hud_script: GDScript = preload("res://battle_hud.gd")

	# 1. Placement hover summary & caption (blind spot vs inside enemy range)
	var data: Dictionary = {
		"state": {
			"deploying": true,
			"units": [
				{"id": "a1", "side": "ally", "job": "job_archer", "pos": 12, "hp": 100, "reach": 3},
				{"id": "e1", "side": "enemy", "job": "job_warrior", "pos": 25, "hp": 120, "reach": 1},
			],
		},
		"queue": [
			{"id": "a1", "side": "ally"},
			{"id": "e1", "side": "enemy"},
		],
		"deployment": {"a1":{"moveReach":2,"normalReach":3}},
		"allyFirstTurns":{"limit":128,"entries":[{"id":"a1","status":"predicted","rank":1}]},
		"enemyInfo": [
			{"id": "e1", "normalReach": 1},
		],
	}
	var blind: Dictionary = board_script.deployment_hover_summary(data, "a1", 10)
	check(bool(blind.get("isBlindSpot", false)) and int(blind.get("turnRank", 0)) == 1 and int(blind.get("enemyFirstRank", 0)) == 2, "deployment blind-spot summary accurate")
	var caption: String = board_script.deployment_hover_caption(blind)
	check(caption.contains("開戦#1") and caption.contains("敵初手#2") and caption.contains("移動後は注意"), "deployment caption formats rank and blind-spot")
	var exposed: Dictionary = board_script.deployment_hover_summary(data, "a1", 24)
	var unarmed:=exposed.duplicate(true)
	unarmed.reachableEnemies = []
	var warning: String = board_script.deployment_hover_caption(unarmed)
	check(warning.contains("被弾注意") and warning.contains("自分の移動＋射程内 0体"), "zero own targets never implies safety")
	check(bool(exposed.get("inEnemyRange", false)) and (exposed.get("reachableEnemies", []) as Array).has("e1"), "deployment exposed summary flags enemy range and reach")

	# 2. Campaign roadCaster telegraph readout (selection/resolution ONLY, never always-on)
	var threat_state: Dictionary = {
		"actor": "a1",
		"units": [{"id": "a1", "side": "ally", "pos": 23, "hp": 100}],
		"field": {"trap": 25},
		"hardThreat": {"campaign": true, "active": true, "cells": [23, 24], "resolved": null},
	}
	var threat_data: Dictionary = {
		"queue": [{"id": "a1", "side": "ally"}, {"id": "e1", "side": "enemy", "queuedAttack": 2}],
		"choices": {"action_move": [22, 24, 25]},
		"escapePreview":{"actorBeforeCast":true,"actorRank":1,"castRank":2,"safeCells":[22],"inThreatCells":true,"canCancel":false},
	}
	check(hud_script.campaign_threat_readout(threat_state, threat_data, false).is_empty(), "campaign threat readout stays hidden when not selecting/resolving")
	var detail: String = hud_script.campaign_threat_readout(threat_state, threat_data, true)
	check(detail.contains("要退避") and detail.contains("安全マス1箇所"), "campaign threat readout excludes trap and threat cells")

	var unknown=threat_data.duplicate(true)
	unknown.escapePreview.castRank=null
	check(hud_script.campaign_threat_readout(threat_state,unknown,true).contains("未確定"),"unknown cast order does not imply safe escape")

	# 3. Resolved interrupt readout
	var interrupted: Dictionary = threat_state.duplicate(true)
	interrupted.hardThreat.active = false
	interrupted.hardThreat.resolved = "interrupted"
	check(hud_script.campaign_threat_readout(interrupted, threat_data, true) == "阻止成立：詠唱を解除", "interrupted resolution readout matches")

	var all_ok: bool = checks.all(func(c: Dictionary) -> bool: return bool(c.passed))
	quit(0 if all_ok else 1)
