extends SceneTree
# Programmatic real controls + bridge, not OS-input or visual certification.
var game
var checks=[]
func _initialize():call_deferred("run")
func check(ok: bool,label: String):
 checks.append(ok);print(("PASS " if ok else "FAIL ")+label)
func settle():
 for i in range(12):await process_frame
 while game.locked or game.engine.busy or game.presenting or game.preview_pending:await process_frame
func skill_buttons():
 return game.find_children("BattleSkill_skill_heal*","Button",true,false)
func run():
 create_timer(90).timeout.connect(func():print("FAIL watchdog");quit(2))
 if OS.get_environment("NATIVE5525_AUDIO_OFF")!="1":push_error("Audio OFF required");quit(2);return
 game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 await game.new_game();
 game.checks_fast=true;game.audio.fast_mode=true
 await settle()
 var owner="character_merina"
 var save=(await game.engine.request({"op":"campaign_save"})).data
 save.state.location="east";save.state.gold=9999
 await game.update({"op":"campaign_load","data":save})
 check((await game.update({"op":"campaign","action":"buyGear","args":[owner,"staff-silver-1","leftHand"]})).get("ok",false),"current mage equips the real second heal source")
 check((await game.update({"op":"campaign","action":"trial","args":[owner,"staff-wood","rightHand"]})).get("ok",false),"current mage enters real equipment trial");await settle()
 for size in [Vector2i(1920,1080),Vector2i(1180,812),Vector2i(960,540)]:
  root.size=size;game.render();await settle();game.hud.open_skills();await settle()
  var buttons=skill_buttons()
  check(buttons.size()==2,"two heal controls at "+str(size))
  if buttons.size()==2:
   var details=buttons.map(func(button):
    return button.get_parent().find_child("BattleSkillDetails_skill_heal", false, false))
   var icon=game.icons.texture(game.icons.skill("skill_heal",1))
   check(icon!=null and details.all(func(info):return info is Button and info.is_visible_in_tree() and info.icon==icon),"each heal row shows its effect ID on its details button at "+str(size))
   check(buttons.any(func(b):return b.text.contains("右手")) and buttons.any(func(b):return b.text.contains("左手")),"source labels at "+str(size))
   check(buttons.all(func(b):return b.autowrap_mode==TextServer.AUTOWRAP_WORD_SMART),"long source labels wrap at "+str(size))
 var choices=game.data.skillset.filter(func(o):return o.id=="skill_heal")
 await game.select_skill(choices[1].key);await settle()
 check(game.hud.acting().selectedSkillKey==choices[1].key,"second source selected through UI")
 check((await game.update({"op":"act","kind":"action_skill","target":"character_mirei"})).get("ok",false),"heal reaches the current guard recruit");await settle()
 game.hud.open_skills();await settle()
 var buttons=skill_buttons()
 check(buttons.size()==2 and buttons.filter(func(b):return b.disabled).size()==1,"only used source disabled")
 check(buttons.any(func(b):return b.text.contains("クールタイム中")),"cooldown readable as text")
 check(game.audio.muted.bgm and game.audio.muted.voice and game.audio.muted.se,"all audio OFF")
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free()
 for i in range(8):await process_frame
 quit(0 if checks.all(func(ok):return ok) else 1)
