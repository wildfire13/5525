extends "res://tests/battle_review_regression.gd"
var sound_events: Array = []
var confirm_streams: Array = []
var battle_sounds: Array = []
var override_mode := false
func run():
	create_timer(120).timeout.connect(func():print("FAIL watchdog");quit(2))
	root.size=Vector2i(1920,1080)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true
	game.audio.fast_mode=true
	for kind in ["bgm","voice"]:game.audio.set_mute(kind,true)
	game.audio.set_mute("se",false)
	game.audio.ui_sound_started.connect(func(id):
		sound_events.append(id)
		if id=="confirm":confirm_streams.append(game.audio.ui_player.stream))
	game.audio.phase_sound_started.connect(func(id):battle_sounds.append(id))
	override_mode=OS.get_environment("NATIVE5525_EXPECT_CONFIRM_OVERRIDE")=="1"
	check("sfx", (game.audio.confirm_trial_stream!=null)==override_mode,"optional MP3 loads only if valid")
	game.audio.ui("confirm")
	check("sfx",sound_events==["confirm"],"the common confirm cue starts once")
	var common: AudioStream = game.audio.ui_player.stream
	check("sfx", (common is AudioStreamMP3) if override_mode else (common is AudioStreamWAV),"the common cue binds the intended stream type")
	var cancel_override := OS.get_environment("NATIVE5525_EXPECT_CANCEL_OVERRIDE")=="1"
	check("sfx",(game.audio.cancel_trial_stream!=null)==cancel_override,"cancel asset is optional and independent")
	game.audio.ui("cancel")
	var cancel_stream: AudioStream = game.audio.ui_player.stream
	check("sfx",sound_events[-1]=="cancel" and cancel_stream!=common,"cancel remains a different cue")
	check("sfx",(cancel_stream is AudioStreamMP3) if cancel_override else (cancel_stream is AudioStreamWAV),"cancel binds the intended stream type")
	sound_events.clear()
	game.audio.set_mute("se",true)
	game.audio.ui("confirm")
	check("sfx",sound_events.is_empty(),"SE mute suppresses confirm")
	game.audio.set_mute("se",false)
	var output: Array=[]
	var code=OS.execute(OS.get_environment("NATIVE5525_NODE"),PackedStringArray([ProjectSettings.globalize_path("res://tests/battle_review_fixtures.cjs")]),output)
	fixtures=JSON.parse_string("".join(output))
	if code!=0 or not fixtures is Dictionary or not fixtures.has("finish"):quit(2);return
	await restore("finish")
	sound_events.clear()
	game.hud.choose_command("action_attack")
	await settle()
	check("sfx",sound_events==(["confirm"] if override_mode else []),"choosing a command uses the shared cue only in the trial")
	sound_events.clear()
	var target = game.data.choices.action_attack[0]
	var u = game.hud.unit(target)
	game.hud.inspect_hover(str(u.id),game.board)
	await settle()
	check("sfx",sound_events.is_empty(),"hover stays silent")
	await game.on_cell(int(u.pos));await settle()
	check("sfx",sound_events==(["confirm"] if override_mode else []),"accepting a target uses the shared cue only in the trial")
	if override_mode:check("sfx",game.audio.ui_player.stream==common,"command and target use the exact same stream")
	sound_events.clear()
	await game.on_cell(int(u.pos));await settle()
	check("sfx",sound_events.is_empty(),"selecting the same target again adds no confirm")
	game.cancel();await settle()
	check("sfx",sound_events==["cancel"] and game.audio.ui_player.stream==cancel_stream and game.pending==null,"cancelling a real target plays only the matching cue and clears the preview")
	await game.on_cell(int(u.pos));await settle()
	sound_events.clear()
	await game.commit();await settle()
	check("sfx",sound_events.count("confirm")==1 and confirm_streams[-1]==common and battle_sounds.has("attack"),"executing the action triggers one common confirm, separate from attack SE")
	await game.act("finishBattle",[]);await settle()
	check("sfx",game.results_view.active,"completed battle presents the result receipt")
	sound_events.clear()
	await game.results_view.advance()
	await settle()
	check("sfx",sound_events==(["confirm"] if override_mode else []),"closing the battle result uses the shared cue once only in the trial")
	game.closing=true
	await game.audio.finish_audio()
	await game.engine.finish_diagnostics()
	game.engine.close_engine()
	game.queue_free()
	for i in range(8):await process_frame
	quit(0 if failures.is_empty() else 1)
