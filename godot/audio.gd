extends Node
const PortraitCatalog=preload("res://portraits.gd")
var bgm: AudioStreamPlayer
var quest: AudioStreamPlayer
var voice: AudioStreamPlayer
var effects: Array[AudioStreamPlayer] = []
var ui_player: AudioStreamPlayer
var confirm_trial_stream: AudioStreamMP3
var cancel_trial_stream: AudioStreamMP3
var trial_effects: Dictionary = {}
const TRIAL_SFX_FILES = {
	"confirm":"confirm-02.mp3", "cancel":"cancel-04.mp3",
	"heal_magic":"heal-magic-02.mp3", "heal_item":"heal-item-02.mp3",
	"inn_rescue":"inn-rescue-04.mp3", "failure":"failure-shock-06.mp3",
}
var bgm_catalog: Dictionary = {}
var voices: Dictionary = {}
var event_voices: Dictionary = {}
var voice_lines: Dictionary = {}
var voice_keys: Dictionary = {}
var voice_queue: Array = []
var quest_voice_keys: Dictionary = {}
var suppress_result_voice_once := false
var sounds: Dictionary = {}
var streams: Dictionary = {}
const ROAD_TRACK := "road_01"
const PREVIOUS_ROAD_TRACKS := ["quest_01_open_road", "quest_02_woodland", "quest_03_quiet_horizon"]
var quest_id := ""
var journey_key := ""
var current_bgm := ""
var quest_loaded := ""
const UserDataPaths=preload("res://user_data_paths.gd")
const SETTINGS_FILE="audio-settings-v1.cfg"
func _settings_path() -> String:
	return UserDataPaths.file_path(SETTINGS_FILE)
# 100% retains the delivered mix; the control scales its amplitude, not dB.
const MIX_DB={"bgm":-6.0,"voice":0.0,"se":-4.0,"ui":-6.0}
var muted := {"bgm":false,"voice":false,"se":false}
var volumes := {"bgm":100,"voice":100,"se":100}
var test_silence := false
signal settings_changed
var seen: Dictionary = {}
var connection_generation:=-1
var result_key := ""
var fast_mode := false
var effect_cursor := 0
signal ui_sound_started(id: String)
signal phase_voice_started(character_id: String,cue: String)
signal phase_sound_started(id: String)
func follow_connection(generation: int):
	if generation==connection_generation:return
	connection_generation=generation;seen.clear();result_key=""
	stop_voice()
	quest_voice_keys.clear()
	for sound in effects:sound.stop()
func player(volume: float) -> AudioStreamPlayer:
	var p = AudioStreamPlayer.new()
	p.volume_db = volume
	add_child(p)
	return p
func _ready():
	bgm=player(-6); quest=player(-6); voice=player(0); ui_player=player(-6)
	voice.finished.connect(_next_voice)
	for i in range(4): effects.append(player(-4))
	load_settings()
	# QA silence is an explicit process override; it never resets saved choices.
	test_silence=OS.get_environment("NATIVE5525_AUDIO_OFF")=="1"
	if test_silence:
		for kind in muted:muted[kind]=true
	apply_levels()
	var base = ProjectSettings.globalize_path("res://../native/assets")
	var m = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("music/manifest.json")))
	for t in m.tracks: bgm_catalog[t.id]=base.path_join("music").path_join(t.filename)
	bgm_catalog["battle2"]=bgm_catalog[m.routes.battle]
	for person in PortraitCatalog.catalog_by_id(PortraitCatalog.read_character_catalog()).values():
		voice_keys[person.id]=person.voiceKey
	var v = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("voices/manifest.json")))
	for c in v.characters:
		for cue in c.prepared: voices[c.id+"/"+cue] = base.path_join("voices").path_join(c.prepared[cue].path)
	var event_base=base.path_join("event-voices")
	var event_manifest=JSON.parse_string(FileAccess.get_file_as_string(event_base.path_join("manifest.json")))
	for uid in event_manifest.characters:
		for cue in event_manifest.characters[uid]:
			voice_lines[uid+"/"+cue]=event_manifest.characters[uid][cue].get("text","")
			event_voices[uid+"/"+cue]=event_base.path_join(event_manifest.characters[uid][cue].file)
	var s = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("se/manifest.json")))
	for e in s.se: sounds[e.id]=base.path_join("se").path_join(e.filename)
	# Optional trial asset lives outside the checkout and is never required by
	# the shipped game. The same stream covers all confirm cues in this trial.
	var trial_root := OS.get_environment("NATIVE5525_TRIAL_SFX_DIR").strip_edges()
	if not trial_root.is_empty():
		for id in TRIAL_SFX_FILES:
			var clip := load_trial_cue(trial_root.path_join(TRIAL_SFX_FILES[id]))
			if clip!=null:trial_effects[id]=clip
	confirm_trial_stream=load_trial_cue(OS.get_environment("NATIVE5525_CONFIRM_SFX"))
	cancel_trial_stream=load_trial_cue(OS.get_environment("NATIVE5525_CANCEL_SFX"))
	if confirm_trial_stream==null:confirm_trial_stream=trial_effects.get("confirm")
	if cancel_trial_stream==null:cancel_trial_stream=trial_effects.get("cancel")
	var trial_music=JSON.parse_string(FileAccess.get_file_as_string("res://assets/music/trial_overrides.json"))
	for track in trial_music.get("tracks",[]):bgm_catalog[str(track.id)]=str(track.path)
func load_trial_cue(path: String) -> AudioStreamMP3:
	path=path.strip_edges()
	if path.is_empty() or not FileAccess.file_exists(path):return null
	var stream := AudioStreamMP3.load_from_file(path)
	return stream if stream!=null and stream.get_length()>0.0 else null

func load_wav(path: String, loop := false) -> AudioStreamWAV:
	if path.is_empty() or not FileAccess.file_exists(path): return null
	var key = path + str(loop)
	if streams.has(key): return streams[key]
	var stream = AudioStreamWAV.load_from_file(path)
	if stream != null:stream.resource_name=path.get_file()
	if stream != null and loop:
		stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin=0
		stream.loop_end=int(round(stream.get_length()*stream.mix_rate))
	streams[key]=stream
	return stream
func load_bgm(path: String,loop:=true) -> AudioStream:
	if path.get_extension().to_lower()=="mp3":
		var key=path+str(loop)
		if streams.has(key):return streams[key]
		var stream: AudioStreamMP3 = null
		if FileAccess.file_exists(path):
			stream = AudioStreamMP3.load_from_file(path)
		if stream == null and ResourceLoader.exists(path):
			stream = load(path) as AudioStreamMP3
		if stream!=null:
			stream.resource_name=path.get_file()
			stream.loop=loop
			if loop:stream.loop_offset=0.0
			streams[key]=stream
		return stream
	return load_wav(path,loop)
func choose_journey(c: Dictionary) -> void:
	var j = c.get("journey")
	if j == null:
		journey_key="";quest_id="";quest.stop();quest_loaded=""
		return
	var key = str(j.token)+":"+str(j.origin)+":"+str(j.destination)
	if key == journey_key and not quest_id.is_empty(): return
	journey_key=key
	quest_id=ROAD_TRACK
	quest.stop(); quest_loaded=""
func frontend_save() -> Dictionary:
	return {"version":1,"journey_key":journey_key,"quest_id":quest_id}
func valid_metadata(data) -> bool:
	if not data is Dictionary:return false
	if data.is_empty():return true
	if data.get("version") != 1 or not data.get("journey_key","") is String or data.get("journey_key","").length()>200:return false
	var id = data.get("quest_id","")
	return id == "" or id == ROAD_TRACK or id in PREVIOUS_ROAD_TRACKS
func restore(data: Dictionary) -> bool:
	if not valid_metadata(data):return false
	# Music metadata does not reset presentation/result deduplication.
	journey_key=data.get("journey_key","")
	quest_id="" if data.get("quest_id","")=="" else ROAD_TRACK
	quest.stop();quest_loaded=""
	return true
func sync(d: Dictionary, town_route := "", first_death_pending := false) -> void:
	var c: Dictionary = d.get("campaign",{})
	choose_journey(c)
	var state: Dictionary = d.get("state") if d.get("state") is Dictionary else {}
	for person in c.get("roster",[])+state.get("units",[]):
		if not str(person.get("voiceKey","")).is_empty():voice_keys[str(person.id)]=str(person.voiceKey)
	var phase = c.get("phase","town")
	var battle = (phase=="battle" or d.get("trial") != null) and state.get("result")==null
	var on_road = phase in ["road","battle","camp"] and not battle and d.get("trial")==null
	var key = "battle2" if battle else str(c.get("location","astaris")) if not on_road else ""
	if d.get("trial")==null:
		if battle:key="road_battle"
		elif phase=="deployment":key="deployment"
		elif phase=="town" and bgm_catalog.has(town_route):key=town_route
	if phase=="arrival": key=str(c.get("journey",{}).get("destination",key))
	if first_death_pending or (d.get("trial")==null and c.get("playerDeath",false)):
		on_road=false
		key="rip"
	if key != current_bgm:
		bgm.stop();current_bgm=key
		bgm.stream=load_bgm(str(bgm_catalog.get(key,"")),true)
		if bgm.stream: bgm.play()
	bgm.stream_paused=not audible("bgm")
	if on_road:
		if quest_loaded != quest_id:
			quest.stop();quest_loaded=quest_id
			quest.stream=load_bgm(str(bgm_catalog.get(quest_id,"")))
			if quest.stream:quest.play()
		quest.stream_paused=not audible("bgm")
	else: quest.stream_paused=true
	if state.get("result")==null:result_key=""
	if state.get("result") != null and (d.get("presentation")==null or d.presentation.phase=="settled"):
		var rk=str(connection_generation)+":"+str(state.get("campaignToken","trial"))+":"+str(state.get("campaignStage",0))+":"+str(state.result)
		if rk!=result_key:
			result_key=rk; ui("failure" if state.get("failure") else "victory")
			if not suppress_result_voice_once and not state.get("failure") and not state.get("units",[]).any(func(u):return u.get("side")=="enemy" and u.get("hp",0)>0):
				celebrate(state.get("units",[]),"battle_win")
	suppress_result_voice_once=false
func close_audio() -> void:
	voice_queue.clear()
	for p in [bgm,quest,voice,ui_player]+effects:
		if is_instance_valid(p):p.stop();p.stream=null
	streams.clear()
func finish_audio() -> bool:
	# AudioServer releases stopped playback on its mix/main-thread cleanup.
	# Wait for weak references, never hold WAVs alive during the drain.
	var watched=streams.values().map(func(stream):return weakref(stream))
	close_audio()
	var deadline=Time.get_ticks_msec()+1000
	while watched.any(func(ref):return ref.get_ref()!=null) and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
	return watched.all(func(ref):return ref.get_ref()==null)
func _exit_tree():
	close_audio()
func set_mute(kind: String, value: bool) -> void:
	if not muted.has(kind):return
	muted[kind]=value
	apply_levels();save_settings();settings_changed.emit()
func audible(kind: String) -> bool:return not muted.get(kind,true) and int(volumes.get(kind,0))>0
func effective_volume(kind: String) -> int:return 0 if muted.get(kind,true) else int(volumes.get(kind,0))
func set_sound_level(kind: String,value: float) -> void:
	if not volumes.has(kind) or not is_finite(value):return
	volumes[kind]=clampi(int(round(value/10.0))*10,0,100)
	muted[kind]=int(volumes[kind])==0
	apply_levels();save_settings();settings_changed.emit()
func set_volume(kind: String,value: float) -> void:
	if not volumes.has(kind) or not is_finite(value):return
	volumes[kind]=clampi(int(round(value/10.0))*10,0,100)
	apply_levels();save_settings();settings_changed.emit()
func apply_levels():
	for pair in [[bgm,"bgm","bgm"],[quest,"bgm","bgm"],[voice,"voice","voice"],[ui_player,"se","ui"]]:
		var p=pair[0];var percent=int(volumes[pair[1]])
		p.volume_db=float(MIX_DB[pair[2]])+(linear_to_db(percent/100.0) if percent>0 else -80.0)
	for p in effects:p.volume_db=float(MIX_DB.se)+(linear_to_db(int(volumes.se)/100.0) if int(volumes.se)>0 else -80.0)
	if not audible("bgm"):bgm.stream_paused=true;quest.stream_paused=true
	if not audible("voice"):stop_voice()
	if not audible("se"):
		for p in effects: p.stop()
		ui_player.stop()
func load_settings():
	var config=ConfigFile.new()
	if config.load(_settings_path())!=OK:return
	for kind in muted:
		var mute=config.get_value(kind,"muted",muted[kind]);var percent=config.get_value(kind,"volume",volumes[kind])
		if mute is bool:muted[kind]=mute
		if (percent is int or percent is float) and is_finite(float(percent)):volumes[kind]=clampi(int(round(float(percent)/10.0))*10,0,100)
func save_settings():
	if test_silence:return
	# Read before write so independent local preferences are not discarded.
	var path := _settings_path()
	var config=ConfigFile.new();config.load(path)
	for kind in muted:
		config.set_value(kind,"muted",muted[kind]);config.set_value(kind,"volume",volumes[kind])
	var error=config.save(path)
	if error!=OK:push_warning("Audio preferences could not be saved: %s" % error)
func sluice_signal() -> void:
	if audible("se"):
		ui_player.stream = preload("res://assets/sluice_signal.wav")
		ui_player.play()

func trial_confirm() -> void:
	if confirm_trial_stream!=null:ui("confirm")

func ui(id: String) -> void:
	if not audible("se"): return
	var trial_stream: AudioStreamMP3 = trial_effects.get(id)
	match id:
		"confirm":trial_stream=confirm_trial_stream
		"cancel":trial_stream=cancel_trial_stream
	ui_player.stream=trial_stream if trial_stream!=null else load_wav(str(sounds.get(id,"")))
	if ui_player.stream:
		ui_player.play();ui_sound_started.emit(id)
func campaign_trial_cue(request: Dictionary, before: Dictionary, reply: Dictionary) -> String:
	if not reply.get("ok",false) or request.get("op")!="campaign":return ""
	var after: Dictionary = reply.get("campaign",{})
	var action: String = str(request.get("action",""))
	if action=="completeQuest":
		var result = after.get("result")
		return "failure" if trial_effects.has("failure") and result is Dictionary and result.get("outcome")=="failed" else ""
	var args: Array = request.get("args",[])
	var item_use: bool = action=="useItem" or (action=="inventoryAction" and args.size()>=3 and args[2]=="use")
	if action!="inn" and not item_use:return ""
	var old_roster: Dictionary = {}
	for u in before.get("roster",[]):old_roster[u.id]=u
	for u in after.get("roster",[]):
		if not old_roster.has(u.id):continue
		var prior: Dictionary = old_roster[u.id]
		if action=="inn":
			if trial_effects.has("inn_rescue") and before.get("selected",[]).has(u.id) and prior.get("hp",0)==0 and not prior.get("dead",false) and u.get("hp",0)>0:
				return "inn_rescue"
		elif trial_effects.has("heal_item") and (u.get("hp",0)>prior.get("hp",0) or u.get("mp",0)>prior.get("mp",0)):
			return "heal_item"
	return ""

func trial_recovery_cue(p: Dictionary) -> String:
	var source: String = str(p.get("source_kind",""))
	if p.get("phase")=="heal" and p.get("to",0)>p.get("from",0):
		if source=="action_item" and trial_effects.has("heal_item"):return "heal_item"
		if source=="action_skill" and trial_effects.has("heal_magic"):return "heal_magic"
	if p.get("phase")=="resource" and source=="action_ether" and p.get("to",0)>p.get("from",0) and trial_effects.has("heal_item"):
		return "heal_item"
	return ""

func phase(p: Dictionary, minimum := 0.22) -> float:
	var key=str(connection_generation)+":phase:"+str(p.id)+":"+str(p.index)
	if seen.has(key): return 0.0
	seen[key]=true
	if seen.size()>800: seen.erase(seen.keys()[0])
	var duration := minimum
	if not p.get("voiceEvents",[]).is_empty():
		# Continue the current line while the visual queue advances.
		duration=maxf(duration,queue_voices(p.voiceEvents))
	var se_id=""
	if p.phase=="action":
		if p.get("kind")=="action_attack":se_id="attack"
		elif p.get("kind") in ["action_skill","action_return"]:
			se_id="attack" if p.get("skill_id") in ["skill_snipe","skill_ambush","skill_stamp","skill_retreat_slash","skill_knockback","skill_split_shot","skill_pincer"] else "skill"
		elif p.get("kind")=="action_ether" and not trial_effects.has("heal_item"):se_id="heal"
	elif p.phase=="hurt":se_id="hit"
	elif p.phase=="heal":se_id="heal"
	var trial_cue := trial_recovery_cue(p)
	if not trial_cue.is_empty():se_id=trial_cue
	var group=str(connection_generation)+":group:"+str(p.action_id)+":"+p.phase+":"+str(p.get("impact_group_id",0))
	if not se_id.is_empty() and audible("se") and not seen.has(group):
		seen[group]=true
		var sound=effects[effect_cursor%effects.size()];effect_cursor+=1
		var baseline := load_wav(str(sounds.get("heal" if not trial_cue.is_empty() else se_id,"")))
		sound.stream=trial_effects.get(trial_cue) if not trial_cue.is_empty() else baseline
		if sound.stream:
			sound.play();phase_sound_started.emit(se_id)
			# Candidate lengths must not slow the tactical animation or turn flow.
			if baseline!=null:duration=maxf(duration,baseline.get_length())
	return 0.0 if fast_mode else duration

# New roster voices are exact-ID assets, never inferred from an unknown portrait/job.
func voice_stream(uid: String,cue: String) -> AudioStream:
	var asset_key=str(voice_keys.get(uid,uid))
	var event_cue="attack" if cue.begins_with("skill:") else "damage" if cue=="hurt" else cue
	var path=str(event_voices.get(asset_key+"/"+event_cue,""))
	if path.is_empty():return load_wav(str(voices.get(asset_key+"/"+cue,"")))
	if not streams.has(path):streams[path]=AudioStreamMP3.load_from_file(path)
	return streams[path]
func stop_voice() -> void:
	voice_queue.clear()
	if is_instance_valid(voice):voice.stop()
func reset_character_events() -> void:
	stop_voice();quest_voice_keys.clear();result_key=""
func _next_voice() -> void:
	if not audible("voice"):stop_voice();return
	if voice_queue.is_empty():return
	var entry=voice_queue.pop_front()
	voice.stream=entry.stream;voice.play()
	phase_voice_started.emit(entry.uid,entry.cue)
func queue_voices(events: Array) -> float:
	if not audible("voice"):return 0.0
	var seconds:=0.0
	var added: Dictionary={}
	for e in events:
		var uid=str(e.get("character_id",""));var cue=str(e.get("cue",""))
		var key=uid+"/"+cue
		if added.has(key):continue
		added[key]=true
		var stream=voice_stream(uid,cue)
		if stream==null:continue
		voice_queue.append({"uid":uid,"cue":cue,"stream":stream})
		seconds+=stream.get_length()+0.04
	if not voice.playing:_next_voice()
	return seconds
func celebrate(units: Array,cue: String) -> void:
	# One random mapped participant per accepted event; result keys prevent rerolls.
	var candidates: Array=[]
	for u in units:
		var uid=str(u.get("id",""))
		if u.get("side","ally")=="ally" and (cue!="battle_win" or u.get("hp",0)>0) and event_voices.has(str(voice_keys.get(uid,uid))+"/"+cue):
			candidates.append(uid)
	if not candidates.is_empty():queue_voices([{"character_id":candidates[randi()%candidates.size()],"cue":cue}])
func quest_completed(c: Dictionary) -> void:
	var key=str(c.get("completed",0))
	if quest_voice_keys.has(key):return
	quest_voice_keys[key]=true
	var units: Array=[]
	for uid in c.get("selected",[]):
		for u in c.get("roster",[]):
			if u.get("id")==uid:units.append(u);break
	celebrate(units,"quest_clear")
