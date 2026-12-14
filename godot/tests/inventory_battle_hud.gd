extends SceneTree
var game
var checks=[]
var evidence=""
var fixtures={}
func _initialize():call_deferred("run")
func check(id,passed,detail):
	checks.append({"id":id,"passed":bool(passed),"detail":detail});print(("PASS " if passed else "FAIL ")+id+" "+detail)
func settle():
	for i in range(10):await process_frame
	while game.locked or game.engine.busy or game.presenting or game.preview_pending:await process_frame
func node(id):return game.find_child(id,true,false)
func click_button(control: Button):
	var viewport=control.get_viewport()
	var at=control.get_global_transform_with_canvas()*(control.size*0.5)
	var motion=InputEventMouseMotion.new();motion.position=at;motion.global_position=at;viewport.push_input(motion,true)
	for down in [true,false]:
		var event=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_LEFT;event.pressed=down
		event.position=at;event.global_position=at
		viewport.push_input(event,true);await process_frame
	await settle()
func saved():return (await game.engine.request({"op":"campaign_save"})).data
func restore(id):await game.update({"op":"campaign_load","data":fixtures[id]});await settle()
func confirm_prediction(id):
	var before=await saved()
	for effect in game.preview.effectPreview:
		if effect.get("hp",0)==0:continue
		game.hud.inspect_hover(effect.id,game.board);await settle()
		var gauge=game.hud.person_box.find_child("Inspect_hp",true,false)
		var unit=game.hud.unit(effect.id)
		check(id+"-canonical-"+str(effect.id),gauge!=null and gauge.current==unit.hp and gauge.projected==unit.hp+effect.hp,"target HP gauge uses the native preview")
	check(id+"-pure",await saved()==before,"render and prediction do not consume")
func run():
	evidence=OS.get_environment("INVENTORY_QA_ROOT").replace("\\","/")
	if evidence.is_empty() or not OS.get_user_data_dir().replace("\\","/").to_lower().begins_with(evidence.to_lower()+"/"):push_error("User data must be isolated");quit(2);return
	var output=[];var code=OS.execute(OS.get_environment("NATIVE5525_NODE"),PackedStringArray([ProjectSettings.globalize_path("res://tests/inventory_battle_fixtures.cjs")]),output,true,false)
	if code!=0:print(output);quit(2);return
	fixtures=JSON.parse_string("".join(output));if not fixtures is Dictionary:print(output);quit(2);return
	root.size=Vector2i(1920,1080);game=load("res://main.tscn").instantiate();root.add_child(game)
	while game.data.is_empty():await process_frame
	game.checks_fast=true;game.audio.fast_mode=true
	game.preferences.confirm_battle_action=true # Compare forecasts on a pending target before committing.
	await restore("archer");await game.choose_command("items");await settle()
	var empty_potion=node("BattleItem_potion")
	check("HUD-own-empty",empty_potion!=null and empty_potion.disabled and empty_potion.text.contains("0個") and game.state().potions.ally==3,"other owner's stock is not shown as usable; button="+str(empty_potion.text if empty_potion!=null else "missing")+" disabled="+str(empty_potion.disabled if empty_potion!=null else "n/a"))
	await game.choose_command("action_attack");await game.on_cell(25);await settle();await confirm_prediction("HUD-attack")
	var hit=game.preview.damagePreview[0]
	var hit_label=node("HitForecast_"+str(hit.recipientId))
	check("HUD-hit-detail",hit_label!=null and hit_label.text.contains("残HP") and hit_label.text.contains("基礎"),"attack displays health on hit and accuracy breakdown")
	var hit_hover=await game.engine.request({"op":"hover_preview","kind":"action_attack","uid":hit.targetId})
	check("HUD-hit-hover",hit_hover.hover.damagePreview==game.preview.damagePreview and hit_hover.hover.accuracy==hit.accuracy.percent,"hover uses identical hit forecast")
	var original=await saved()
	game.hud.open_skills();await settle()
	await game.select_skill("skill_ambush");await settle()
	var compared=node("HitForecast_"+str(hit.recipientId))
	check("HUD-same-target",game.pending==hit.targetId and compared!=null and compared.text.contains("比較") and compared.text.contains("攻撃"),"switch to skill on the same legal target")
	await game.choose_command("action_move");await settle()
	var cells=game.data.choices.action_move
	await game.on_cell(int(cells[0]));await settle()
	await game.on_cell(int(cells[1]));await settle()
	var routes=node("RouteComparison")
	check("HUD-route-compare",routes!=null and routes.text.contains("前　") and routes.text.contains("今　"),"two destinations against one enemy")
	game.cancel();await settle()
	check("HUD-comparison-clear",game.hud.comparison_enemy.is_empty() and game.state().actions==original.state.battle.actions,"cancel comparison without spending a turn")
	await game.choose_command("action_attack");await game.on_cell(25);await settle()
	var shortcut=InputEventKey.new();shortcut.keycode=KEY_ENTER;shortcut.ctrl_pressed=true;shortcut.pressed=true
	game._input(shortcut);await settle()
	check("HUD-shortcut",game.state().actions>original.state.battle.actions,"confirm a ready normal attack")
	await restore("guard");await game.choose_command("items");await settle()
	var guard_potion=node("BattleItem_potion");var guard_ether=node("BattleItem_ether")
	check("HUD-own-stock",guard_potion!=null and not guard_potion.disabled and guard_potion.text.contains("3個") and guard_ether!=null and guard_ether.disabled and guard_ether.tooltip_text.contains("ポーター専用"),"owner-specific counts are shown; unowned ether remains disabled by role; potion="+str(guard_potion.text if guard_potion!=null else "missing")+" ether="+str(guard_ether.text if guard_ether!=null else "missing")+" disabled="+str(guard_ether.disabled if guard_ether!=null else "missing")+" tooltip="+str(guard_ether.tooltip_text if guard_ether!=null else "missing"))
	guard_potion.pressed.emit();await settle()
	check("HUD-potion-command",game.command=="action_item","presentation item control selects semantic potion action")
	await game.on_cell(int(game.hud.acting().pos));await settle();await confirm_prediction("HUD-heal")
	check("HUD-cost",node("ActionCost").text.contains("3"),"consumption summary uses actor stock")
	var before=await saved();game.hud.open_items();await settle();check("HUD-cancel",await saved()==before,"return from target confirmation is nonconsuming")
	await restore("porter");await game.choose_command("items");await settle();var porter_ether=node("BattleItem_ether");check("HUD-ether",porter_ether!=null and not porter_ether.disabled and porter_ether.text.contains("1個"),"porter sees only owned ether")
	porter_ether.pressed.emit();await settle()
	check("HUD-ether-command",game.command=="action_ether","presentation item control selects semantic ether action")
	await game.on_cell(int(game.hud.unit("character_mirei").pos));await settle()
	check("HUD-ether-preview",game.preview.effectPreview.any(func(e):return e.id=="character_mirei" and e.get("mp")==3),"ether preview retains canonical MP+3")
	await restore("tactical");await game.choose_command("items");await settle()
	var grenade=node("BattleItem_stun-grenade")
	check("HUD-tactical-stock",grenade!=null and not grenade.disabled,"owned counter is selectable")
	grenade.pressed.emit();await settle()
	await game.on_cell(25);await settle()
	var forecast=node("TacticalForecast")
	check("HUD-counter-text",forecast!=null and forecast.text.contains("必中") and forecast.text.contains("詠唱ブレイク"),"selected action shows the forecast")
	var hover=await game.engine.request({"op":"hover_preview","kind":game.command,"uid":game.board.unit_at(25).id})
	check("HUD-counter-hover",hover.get("hover",{}).get("effectPreview",[])==game.preview.effectPreview and hover.hover.accuracy==100,"hover matches selection")
	check("HUD-break-preview",game.can_commit() and game.preview.effectPreview.any(func(e):return e.get("castBreak",false)),"counter interrupts the forecast")
	await game.commit();await settle()
	check("HUD-break-applied",not game.state().hardThreat.active,"normal command resolves the interrupted cast")
	var low: Dictionary=fixtures.tactical.duplicate(true)
	low.state.battle.commandGauge=1
	await game.update({"op":"campaign_load","data":low});await settle()
	game.render();await settle()
	await click_button(game.hud.buttons.orders)
	check("order-low-closed",game.hud.buttons.orders.disabled and node("action_order_assault")==null,"mouse click at 1/3 after redraw cannot open orders")
	await restore("tactical")
	await click_button(game.hud.buttons.orders)
	if node("action_order_assault")==null:
		check("order-full-open",false,"full gauge click opens selector");quit(1);return
	await game.update({"op":"campaign_load","data":low});await settle()
	check("order-stale-closed",node("action_order_assault")==null,"orders close when legal choices expire")
	await restore("tactical")
	for kind in game.data.orders:
		await click_button(game.hud.buttons.orders)
		if node("action_order_assault")==null:
			check(kind,false,"full gauge click opens selector");quit(1);return
		var option: Button=node(kind)
		check(kind+"-enabled",not option.disabled,"full gauge permits this order")
		await click_button(option)
		check(kind,game.command==kind and game.can_commit(),"mouse selection arms order")
		var actor=game.state().actor
		var actions=game.state().actions
		var flag=game.data.orders[kind].effect
		var cancel_button: Button=game.battle_actions.find_children("*","Button",true,false)[-1]
		await click_button(cancel_button)
		check(kind+"-cancel",game.hud.action_menu and game.state().commandGauge==3 and not game.hud.acting().get(flag,false),"cancel preserves gauge and leaves effect unapplied")
		await click_button(game.hud.buttons.orders);await click_button(node(kind))
		var confirm: Button=game.battle_actions.find_children("*","Button",true,false)[0]
		await click_button(confirm)
		check(kind+"-applied",game.hud.acting().get(flag,false) and game.state().actor==actor and game.state().actions==actions and game.state().commandGauge==-1,"effect applied once without consuming the turn")
		check(kind+"-commands",game.hud.action_menu and node("ActionCost")==null and game.hud.decision_footer.find_children("*","Button",true,false).is_empty(),"normal command selection replaces order preview and cancel")
		await click_button(game.hud.buttons.action_attack)
		check(kind+"-next",game.command=="action_attack" and not game.hud.action_menu and game.hud.acting().get(flag,false),"next normal action selectable with order effect still active")
		await click_button(game.hud.buttons.orders)
		check(kind+"-spent",game.hud.buttons.orders.disabled and node("action_order_assault")==null,"mouse cannot order a second time")
		await restore("tactical")
	var f=FileAccess.open(evidence.path_join("inventory-battle-hud.json"),FileAccess.WRITE);f.store_string(JSON.stringify({"checks":checks},"\t"));f.close()
	game.closing=true;game.invalidate_preview();await game.audio.finish_audio();game.engine.close_engine();game.queue_free()
	for i in range(8):await process_frame
	quit(0 if checks.all(func(c):return c.passed) else 1)
