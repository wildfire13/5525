extends SceneTree
var game
var count:=0
var failures: Array[String]=[]
var voices=[]
var effects=[]
var results=[]
var folder=OS.get_temp_dir().path_join("5525-audio-regression-"+str(Time.get_ticks_usec()))
func check(ok: bool,label: String):
	count+=1
	if not ok:failures.append(label)
	print(("PASS " if ok else "FAIL ")+label)
func _initialize():call_deferred("run")
func snapshot():return (await game.engine.request({"op":"campaign_save"})).data
func fresh_app():
	game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=false
	for kind in ["voice","se"]:
		game.audio.muted[kind]=false;game.audio.volumes[kind]=100
	game.audio.apply_levels()
	check(game.audio.audible("voice") and game.audio.audible("se"),"test-local voice and SE enabled without saving preferences")
	game.audio.phase_voice_started.connect(func(id,cue):voices.append(id+"/"+cue))
	game.audio.phase_sound_started.connect(func(id):effects.append(id))
	game.audio.ui_sound_started.connect(func(id):if id in ["victory","failure"]:results.append(id))
func run():
	# Exercise real playback/signals even when the QA runner disables audio.
	# Only the output bus is silenced; no saved preferences are modified.
	var master=AudioServer.get_bus_index("Master")
	var was_muted=AudioServer.is_bus_mute(master);AudioServer.set_bus_mute(master,true)
	await fresh_app()
	var output=[]
	var node=OS.get_environment("NATIVE5525_NODE")
	if node.is_empty():node="node"
	var status=OS.execute(node,PackedStringArray([ProjectSettings.globalize_path("res://tests/audio_fixtures.cjs")]),output,false,false)
	check(status==0,"synthetic start and completed saves validate through real rules")
	if status!=0:await game.close_game();return
	var fixtures=JSON.parse_string("".join(output))
	DirAccess.make_dir_recursive_absolute(folder)
	for name in ["start","finished"]:
		var reply=await game.engine.request({"op":"godot_io","action":"write","path":folder.path_join(name+".json"),"data":fixtures[name]})
		check(reply.get("ok",false),"new fixture file "+name)
	var keys=[]
	for session in range(2):
		if session==1:
			var old_pid=int(game.engine.handles.pid)
			check(await game.audio.finish_audio(),"first app audio resources drained")
			game.engine.close_engine();game.queue_free();await process_frame
			# On Linux the child has already been reaped. Godot logs an engine error if queried again.
			var alive=DirAccess.dir_exists_absolute("/proc/"+str(old_pid)) if OS.get_name()=="Linux" else OS.is_process_running(old_pid)
			check(not alive,"first app closes its owned Node before a fresh launch")
			await fresh_app()
		await game.load_game(folder.path_join("start.json"))
		var reply=await game.engine.request({"op":"act","kind":"action_attack","target":fixtures.enemy,"presentation":true})
		check(reply.get("ok",false) and reply.presentation.phase=="action","real attack presentation begins")
		var p: Dictionary=reply.presentation
		var voice_stream=game.audio.voice_stream(str(fixtures.actor),"attack")
		check(p.get("voiceEvents",[]).any(func(e):return e.get("character_id")==fixtures.actor and e.get("cue")=="attack") and voice_stream!=null,"real current-roster attack supplies a loadable exact-ID voice")
		var voice_delay=voice_stream.get_length()+.04 if voice_stream!=null else .22
		voice_stream=null
		keys.append(str(p.id)+":"+str(p.index)+":"+str(p.action_id))
		var before_voice=voices.size();var before_effect=effects.size()
		var duration=game.audio.phase(p)
		check(duration>=voice_delay and voices.size()==before_voice+1 and effects.size()==before_effect+1,"first phase plays voice and SE and reports clip length, session "+str(session))
		check(game.audio.phase(p)==0.0 and voices.size()==before_voice+1 and effects.size()==before_effect+1,"same phase replay is suppressed, session "+str(session))
		var duplicate=p.duplicate(true);duplicate.index+=100;duplicate.voiceEvents=[]
		game.audio.phase(duplicate)
		check(effects.size()==before_effect+1,"same action impact group remains deduplicated")
		await game.engine.request({"op":"presentation_finish","id":p.id})
	check(keys[0]==keys[1],"fresh apps independently play matching Node serial/action IDs")
	check(voices==[str(fixtures.actor)+"/attack",str(fixtures.actor)+"/attack"] and effects==["attack","attack"],"two fresh apps play exactly two real voices and attack effects")
	await game.new_game();results.clear()
	await game.load_game(folder.path_join("finished.json"))
	check(game.state().get("result")!=null and results==["victory"],"completed battle file load emits victory exactly once")
	var saved=await snapshot()
	var gold=game.campaign().gold
	for i in range(3):game.render()
	check(results==["victory"] and await snapshot()==saved and game.campaign().gold==gold,"redraw repeats neither result SE nor game settlement")
	var music=game.audio.frontend_save()
	game.audio.restore(music);game.render()
	check(results==["victory"],"music-only restore cannot replay an already synchronized result")
	await game.new_game();results.clear()
	await game.load_game(folder.path_join("finished.json"))
	check(results==["victory"],"another explicit load from town emits one result")
	var invalid=fixtures.finished.duplicate(true);invalid.godotFrontend={"version":1,"quest_id":"invalid"}
	await game.engine.request({"op":"godot_io","action":"write","path":folder.path_join("invalid.json"),"data":invalid})
	var before=await snapshot();var before_music=game.audio.frontend_save()
	await game.load_game(folder.path_join("invalid.json"))
	check(await snapshot()==before and game.audio.frontend_save()==before_music and results==["victory"],"rejected metadata changes neither state nor audio deduplication")
	# A later presentation must not stop a line already playing. Use the
	# same mapped clip with two different phase keys on the muted output bus.
	game.audio.stop_voice()
	var line={"id":910,"index":0,"action_id":"910:0:1","phase":"action","voiceEvents":[{"character_id":fixtures.actor,"cue":"attack"}]}
	var before_lines=voices.size()
	game.audio.phase(line)
	line.index=1
	game.audio.phase(line)
	check(voices.size()==before_lines+1 and game.audio.voice_queue.size()==1,"next phase queues without cutting the first voice")
	game.audio.phase(line)
	check(game.audio.voice_queue.size()==1,"repeated phase cannot queue the line twice")
	await create_timer(game.audio.voice.stream.get_length()+.25).timeout
	check(voices.size()==before_lines+2 and game.audio.voice_queue.is_empty(),"voice completion starts the next line once")
	check(await game.audio.finish_audio(),"audio resources drained")
	AudioServer.set_bus_mute(master,was_muted)
	game.engine.close_engine();game.queue_free();await process_frame
	for name in ["start","finished","invalid"]:DirAccess.remove_absolute(folder.path_join(name+".json"))
	DirAccess.remove_absolute(folder)
	print(JSON.stringify({"suite":"audio_regression","checks":count,"failures":failures,"gui":false,"subjective_listening":false,"presentation_keys":keys,"voices":voices,"effects":effects}))
	quit(0 if failures.is_empty() else 1)
