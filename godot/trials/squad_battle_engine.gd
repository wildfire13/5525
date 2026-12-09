extends "res://engine_bridge.gd"

signal leave_requested
var headquarters: Control
var squad: int
var mode := "board"
var menu_label := "本部に戻る"

func start_engine() -> bool:
	connection_generation += 1
	return true

func request(payload: Dictionary, _click_context = null) -> Dictionary:
	if busy or closing: return {"ok":false,"error":"処理中です"}
	busy = true
	var reply: Dictionary = await headquarters.board_request(squad,payload,mode)
	busy = false
	if reply.get("closed",false): leave_requested.emit.call_deferred()
	return reply

func request_leave():
	leave_requested.emit.call_deferred()
