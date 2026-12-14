extends "res://tests/skill_effect_regression.gd"
## Material semantics, canonical packets, portrait ownership and lifecycle.
## Pixel quality is assessed separately in real rendered frame sequences.
func run():
 if evidence.is_empty() or not OS.get_user_data_dir().begins_with(evidence+"/"):quit(2);return
 var output=[];var code=OS.execute(OS.get_environment("NATIVE5525_NODE"),[ProjectSettings.globalize_path("res://tests/skill_effect_fixtures.cjs")],output,true,false)
 check(code==0,"canonical rule/save/RNG parity fixtures")
 var cases=JSON.parse_string("".join(output)).cases
 game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true
 board=load("res://battle_board.gd").new();board.portraits=game.portraits;board.size=Vector2(1920,1080);root.add_child(board)
 for i in range(5):await process_frame
 var fx=board.skill_effects;fx.set_process(false)
 var manifest=JSON.parse_string(FileAccess.get_file_as_string("res://assets/vfx_production/manifest.json"))
 check(manifest.images.size()==15 and fx.textures.size()==34,"15 original and 19 expanded artwork layers loaded")
 for entry in manifest.images:
  var path="res://assets/vfx_production/"+entry.file
  var im=Image.new();im.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
  check(FileAccess.get_sha256(path)==entry.sha256,"reviewed texture immutable "+entry.name)
  check(im.get_format()==Image.FORMAT_RGBA8 and im.get_size()==Vector2i(entry.size[0],entry.size[1]),"RGBA and declared pixel dimensions "+entry.name)
  check(im.get_pixel(0,0).a==0 and im.get_pixel(im.get_width()-1,im.get_height()-1).a==0,"transparent outer pixels "+entry.name)
 var saved_before=(await game.engine.request({"op":"campaign_save"})).data
 for key in cases:
  var c=cases[key]
  await game.update({"op":"campaign_load","data":c.save})
  for i in range(3):await process_frame
  var native_before=(await game.engine.request({"op":"campaign_save"})).data
  for repeat in range(3):
   board.reset_animation();board.effect_action.clear();board.last_animated_phase=""
   for index in range(c.frames.size()):
    var f=c.frames[index];load_frame(c,f,index);var data_before=board.data.duplicate(true)
    board.animate(f.presentation);fx.set_process(false)
    var e=fx.snapshot().event
    if key=="guard" and f.presentation.phase=="action":
     check(e.get("skill_id")=="action_defend" and e.get("kind")=="action_defend" and is_equal_approx(fx.snapshot().duration,.24),"defend routes to its painted posture, not the cover skill")
     var guard_sheet=board.actors[f.presentation.actor_id].get("sheet")
     if guard_sheet and guard_sheet.includes_guard_effect:
      check(guard_sheet.clip=="guard" and fx.emitters.is_empty(),"embedded shield plays without a duplicate overlay")
     else:
      check(not fx.emitters.is_empty() and fx.emitters.all(func(row):return row.key.begins_with("guard_")),"defend creates shield artwork without cover support wings")
    if not e.is_empty():
     check(not fx.legacy.snapshot().active,key+" painted action never duplicates legacy "+str(index))
     if e.skill_id=="skill_leg_sweep":
      var successes=e.get("resolved_status",[]).filter(func(s):return s.get("success",false)).size()
      check(fx.captions.size()==successes,key+" only confirmed sweep successes have status labels")
      check(fx.captions.all(func(row):return row.text=="手番スキップ"),key+" sweep never invents damage")
      for row in fx.emitters:
       if row.material.get_shader_parameter("ground_masked"):
        var allowed=row.material.get_shader_parameter("allowed_cells")
        check(allowed.size()==50 and range(50).all(func(cell):return allowed[cell]==0 or e.cells.has(cell)),key+" ground paint limited to canonical cells")
     if e.skill_id=="skill_stamp" and e.phase=="action":
      check(fx.emitters.filter(func(row):return row.tag in ["stamp_ground","rubble"]).all(func(row):return row.age<=-.31),key+" no floor debris before contact")
      check(fx.emitters.filter(func(row):return row.tag=="stamp_fall").size()==1,key+" dedicated vertical fall, no sweep brush")
     if e.phase in ["hurt","heal"]:
      check(e.amount==int(f.presentation.to)-int(f.presentation.from),key+" exact committed HP delta")
     if e.skill_id=="action_attack":
      check(fx.emitters.all(func(row):return row.tag not in ["contact","stamp_ground","guard_hit"]),key+" attack preparation cannot claim hit")
      var expected_style="bow" if key=="attackRanged" else "sword" if key=="attackMelee" else ""
      if not expected_style.is_empty():check(e.attack_style==expected_style,key+" actual contributing weapon style")
    fx._process(.15)
    check(board.data==data_before,key+" render processing never changes state "+str(index))
   fx.clear()
   for i in range(3):await process_frame
   check(fx.emitters.is_empty() and fx.captions.is_empty() and fx.reactions.is_empty() and fx.stage.get_child_count()==0,key+" repeat "+str(repeat)+" clears every effect node")
  check((await game.engine.request({"op":"campaign_save"})).data==native_before,key+" render-only replay has exact native save parity")
 # Stamp keeps the current attacker artwork throughout the animation.
 var c=cases.stamp;var stamp_frame=c.frames.filter(func(f):return f.presentation.phase=="action" and f.presentation.kind=="action_skill")[0]
 await game.update({"op":"campaign_load","data":c.save});load_frame(c,stamp_frame,0)
 var actor=str(stamp_frame.presentation.actor_id);var nodes=board.actors[actor]
 var original=nodes.sprite.texture.atlas
 board.animate(stamp_frame.presentation);fx.set_process(false);fx._process(.2)
 check(nodes.sheet.clip=="attack" and nodes.sprite.texture.atlas==original,"stamp animates the current character's attack")
 fx.clear();nodes.sheet._process(nodes.sheet.length)
 check(nodes.sprite.texture==nodes.sheet.frames.get_frame_texture("idle",0) and nodes.sprite.texture.atlas==original,"pose returns to the same character at rest")
 var custom=Image.create(48,72,false,Image.FORMAT_RGBA8)
 custom.fill(Color.WHITE)
 board.portraits.overrides[actor]=custom;board.portraits.textures.clear()
 load_frame(c,stamp_frame,0)
 var portrait=nodes.sprite.texture
 board.last_animated_phase="";board.animate(stamp_frame.presentation);fx.set_process(false);fx._process(.2)
 check(not nodes.has("sheet") and portrait.get_size()==Vector2(48,72) and nodes.sprite.texture==portrait,"stamp preserves custom artwork")
 fx.clear();board.portraits.overrides.erase(actor);board.portraits.textures.clear()
 load_frame(c,stamp_frame,0)
 # Restore must use the current camera geometry, never stale start projection.
 board.last_animated_phase="";board.animate(stamp_frame.presentation);fx.set_process(false);fx._process(.2)
 board.camera_yaw=.35;board.camera_pitch=.6;board.update_camera();fx._process(.05)
 check(is_equal_approx(board.actors[actor].sprite.pixel_size,board.texture_pixel_size(board.actors[actor].sprite.texture)),"in-flight pose follows FHD sizing")
 fx.clear()
 check(nodes.sprite.texture.atlas==original and is_equal_approx(nodes.sprite.pixel_size,board.texture_pixel_size(nodes.sprite.texture)),"FHD cleanup preserves current scale and original artwork")
 check(board.actors[actor].sprite.position.is_equal_approx(board.sprite_origin(board.actors[actor].sprite)),"FHD cleanup restores current camera-aware foot anchor")
 board.size=Vector2(1920,1080)
 for yaw in [-.45,0.0,.45]:
  board.camera_yaw=yaw;board.update_camera()
  var from=board.point(23)+Vector3(0,.83,0);var to=board.point(25)+Vector3(0,.83,0);var direction=(board.project(to)-board.project(from)).normalized()
  fx.play({"skill_id":"action_attack","phase":"action","origin":23,"recipient":25,"attack_style":"bow","cells":[]},.30);fx.set_process(false);fx._process(.14)
  var row=fx.emitters.filter(func(item):return item.tag=="projectile")[0]
  var at=row.node.global_position;var right=(board.project(at+row.node.global_basis.x)-board.project(at)).normalized()
  check(right.dot(direction)>.999,"projectile head points along travel at camera yaw "+str(yaw))
  fx.clear()
 # Check recipient-local materials on both render paths. The chief marker
 # selects artwork only in this replay, never in an authoritative save.
 var melee=cases.attackMelee
 var hurt=melee.frames.filter(func(f):return f.presentation.phase=="hurt")[0]
 for model in [false,true]:
  board.reset_animation();board.last_animated_phase=""
  for raw in [melee.frames[0],hurt]:
   var frame=raw.duplicate(true)
   if model:frame.state.banditChiefId=hurt.presentation.unit_id
   load_frame(melee,frame,frame.presentation.index)
   board.animate(frame.presentation);fx.set_process(false)
  var actual=board.actors[hurt.presentation.unit_id]
  check(not fx.flashes.is_empty() and fx.flashes.all(func(r):return actual.root.is_ancestor_of(r.mesh)),"only recipient flashes, 3D="+str(model))
  check(fx.results.size()==1 and fx.results[0].text.ends_with(str(int(hurt.presentation.to-hurt.presentation.from))),"one committed HP result")
  var overlays=fx.flashes.duplicate()
  check(board.animate(hurt.presentation)==0 and fx.results.size()==1,"duplicate hurt does not repeat flash or text")
  fx._process(.10)
  check(fx.flashes.is_empty() and overlays.all(func(r):return r.mesh.get(r.slot)==r.previous),"flash restores recipient materials")
  board.reset_animation(true);fx._process(.38)
  check(fx.results.size()==1,"handoff allows text to finish without waiting")
  fx._process(.23)
  check(fx.results.is_empty(),"result expires at 700 ms")
 board.deployment_ui=game
 board.last_animated_phase=""
 load_frame(melee,melee.frames[0],0);board.animate(melee.frames[0].presentation)
 load_frame(melee,hurt,1);board.animate(hurt.presentation)
 check(fx.flashes.is_empty() and fx.results.size()==1 and fx.results[0].drift==0,"reduced motion keeps only static amount")
 fx.clear();board.deployment_ui=null
 fx.contact_results({"feedback":[{"cell":25,"kind":"miss"},{"cell":15,"kind":"block"}]})
 check(fx.flashes.is_empty() and fx.results.map(func(r):return r.text)==["MISS","BLOCK"],"zero damage and miss never flash")
 board.hide();check(fx.results.is_empty(),"hidden board forgets feedback")
 board.show()
 check(game.audio.muted.values().all(func(v):return v),"all QA audio OFF")
 var file=FileAccess.open(evidence.path_join("painted-vfx-checks.json"),FileAccess.WRITE);file.store_string(JSON.stringify(checks,"\t"));file.close()
 board.queue_free();game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free()
 for i in range(4):await process_frame
 print("Painted VFX "+str(checks.filter(func(row):return row.passed).size())+"/"+str(checks.size()));quit(0 if checks.all(func(row):return row.passed) else 1)
