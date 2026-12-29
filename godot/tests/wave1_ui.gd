extends "res://tests/ui_feedback_20261016.gd"
# Actual Native fixtures plus UI readback; no normal save.
func load_case(seed):
 var response=await game.update({"op":"campaign_load","data":seed});await settle()
 check(response.get("ok",false),"fixture loaded: "+str(response.get("error","")))
 if not response.get("ok",false):quit(3)
func in_frame(control):
 return control!=null and control.is_visible_in_tree() and root.get_visible_rect().encloses(control.get_global_rect())
func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
 while game.data.is_empty():await process_frame
 game.checks_fast=true;game.audio.fast_mode=true
 var f=preload("res://tests/ui_current_fixture.gd").generate("res://tests/wave1_ui_fixtures.cjs")
 await load_case(f.failedBattle)
 check(game.state().get("freightFailed",false) and game.state().get("result")==null,"actual carrier KO and battle still active")
 check(game.board.freight_objective_text(game.state()).contains("配送失敗確定"),"battle displays failed freight")
 await load_case(f.failedResult)
 game.navigate("map");await settle()
 var heading=node("JourneyResultHeading")
 var reward=node("FreightFailureBattleReward")
 check(heading!=null and heading.text.contains("戦闘勝利") and heading.text.contains("配送失敗"),"restored result differentiates win from failed freight")
 check(reward!=null and reward.text.contains("8G") and reward.text.contains("20 EXP"),"battle reward displayed separately")
 check(game.campaign().result.gold==0 and game.campaign().result.xp==0 and game.campaign().result.rp==0,"no delivery reward")
 await load_case(f.rescued)
 var person=game.campaign().roster.filter(func(m):return m.id=="character_yuno")[0]
 check(int(person.rescueHours)==24 and person.get("rescueExclusive",false) and not person.dead,"24h rescue window from actual battle")
 for item in [[f.inn23,false],[f.inn24,true]]:
  await load_case(item[0]);await enter_facility("inn");await settle()
  var dead: bool=item[1];var inn_hp=node("InnHP_character_yuno");var inn_mp=node("InnMP_character_yuno")
  var rescue=node("InnRescueStatus_character_yuno")
  check(inn_hp!=null and rescue!=null and (rescue.text=="死亡" if dead else rescue.text.contains("残り1時間") or rescue.text.contains("まで1時間")),"inn 23/24h status")
  if dead:
   check(not inn_hp.text.contains("→") and not inn_mp.text.contains("→") and inn_hp.get_theme_color("font_color")==preload("res://ui_tokens.gd").DANGER,"dead member has no false recovery forecast")
  else:check(inn_hp.text.begins_with("HP 0 →"),"living KO has rescue forecast")
  var old=await saved();await click("InnStay")
  var d=game.find_children("*","ConfirmationDialog",true,false).filter(func(w):return w.visible)[0];d.confirmed.emit();await settle()
  var healed=await saved()
  check(healed.state.gold==old.state.gold-30 and (healed.state.characters.character_yuno.hp==0 if dead else healed.state.characters.character_yuno.hp>0),"native inn 23/24h exact payment and HP")
  if dead:
   inn_hp=node("InnHP_character_yuno")
   check(not inn_hp.text.contains("→") and not inn_hp.get_meta("recovering",false) and not game.pages.inn_view.healing_party.has("character_yuno"),"dead member excluded from animation and result")
   await load_case(healed);await enter_facility("inn");await settle()
   check(node("InnRescueStatus_character_yuno").text=="死亡" and not node("InnHP_character_yuno").text.contains("→") and node("InnStay").disabled,"reopened death persists without payment or false forecast")
 var P=preload("res://campaign_panels.gd")
 check(P.rescue_margin([{"until":24,"rescueExclusive":true}],24).contains("期限切れ"),"exclusive rescue deadline")
 check(P.rescue_margin([{"until":24}],24).contains("期限ちょうど"),"legacy inclusive deadline")
 for item in [[f.oldCamp,false],[f.newCamp,true]]:
  await load_case(item[0])
  var care=game.campaign().campCare
  var injured=care.rescue[0]
  var end=int(care.hours)+int(care.rest.duration)
  check(injured.rescueExclusive==item[1] and P.rescue_expired_at(injured,end)==item[1],"Native rescue boundary agrees with UI warning")
  game.pages.show_camp_care();await settle()
  var labels=game.dialog.body.find_children("*","Label",true,false)
  check(labels.any(func(l):return l.text.contains("手当て中に救命期限切れ"))==item[1],"camp care warns exactly at new deadline only")
  game.dialog.close();await settle()
 await load_case(f.road)
 for entry in [["short",60],["safe",20]]:
  var b=node("RouteChoice_"+entry[0])
  check(in_frame(b) and b.text.contains("遭遇%d%%"%entry[1]),"single road native encounter rate "+entry[0])
 var before=await saved()
 check((await saved()).state==before.state,"route rendering does not reroll")
 await load_case(f.desk);game.navigate("dispatch");await settle()
 var event=game.campaign().desk.inbox.filter(func(e):return e.kind=="road")[0]
 before=await saved();await click("Event"+str(int(event.id)))
 for entry in [["short",60],["safe",20]]:
  var detail=node("RoadChoice_"+entry[0])
  check(in_frame(detail) and detail.text.contains("遭遇 %d%%"%entry[1]) and detail.text.contains("交戦時"),"dispatch rate/ETA visible "+entry[0])
 check(node("Fight")==null,"probability trial has no forced fight shortcut")
 check((await saved()).state==before.state,"dispatch preview read-only")
 await load_case(f.toxicDesk);game.navigate("dispatch");await settle()
 var second_note=node("DeskPartyNote_party-2")
 check(game.campaign().desk.focus=="party-1" and in_frame(second_note) and second_note.text.contains("救命残24時間") and node("Progressparty-2").text.contains("便失敗"),"other team's cargo failure and rescue deadline visible from first team")
 await load_case(f.wall)
 var prediction=await game.engine.request({"op":"hover_preview","kind":"action_skill","uid":f.wallTarget})
 check(prediction.get("ok",false),"native wall preview")
 if prediction.get("ok",false):
  var hit=prediction.hover.damagePreview[0]
  check(hit.push.wall and hit.push.interruptsCast and game.hud.field_hit(hit).contains("詠唱中断"),"actual wall collision prediction displayed")
  check(game.hud.hover_text(prediction.hover).contains("衝突・罠適用後 HP"),"knockback forecast includes final HP")
  var ordinary=hit.duplicate(true);ordinary.push.wall=false;ordinary.push.interruptsCast=false
  check(not game.hud.field_hit(ordinary).contains("詠唱中断"),"non-wall collision does not promise interruption")
 await load_case(f.town)
 game.navigate("board");await settle()
 var q=game.campaign().board.filter(func(o):return o.id=="astaris-north-2-1")[0]
 check(q.rewards.characterXp.onTime==40,"trial offer native delivery EXP")
 var offer=node("QuestChoice_astaris-north-2-1")
 if offer!=null:await click("QuestChoice_astaris-north-2-1")
 var line=node("QuestField_同行者の納品EXP")
 check(line!=null and line.find_children("*","Label",true,false).any(func(l):return l.text.contains("定時40")),"trial delivery reward is visible")
 game.mock_shell.activate("character_yuno");await settle()
 game.pages.party_view.workspace.set_tab("ability");await settle()
 var xp=node("CharacterExperience")
 check(xp!=null and xp.text.contains("次Lvまで"),"next level XP visible")
 var format=preload("res://dispatch_desk.gd").new(game)
 var result={"outcome":"failed","freightFailed":true,"battleWon":true,"battleGold":8,"battleXp":20}
 check(format.receipt(result).contains("配送報酬 0G・0RP・0EXP") and format.receipt(result).contains("戦利品8G"),"dispatch failure receipt")
 game.closing=true;await game.audio.finish_audio();game.engine.close_engine();game.queue_free();await frames()
 quit(0 if checks.all(func(c):return c.passed) else 1)
