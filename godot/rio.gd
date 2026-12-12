extends "res://battle_model.gd"
## The local character asset is optional. Keep the portrait usable on clean checkouts.
const PATH := "res://assets/rio_trial.scn"
const CONTACT := 11.0 / 30.0
static var model_scene: PackedScene

static func available(unit: Dictionary, roster: Array) -> bool:
	if unit.id!="character_rio" or unit.side!="ally":return false
	for member in roster:
		if member.id!=unit.id:continue
		var gear=member.get("equipmentDetails",{}).get("rightHand")
		if not gear is Dictionary or gear.get("type")!="dagger":return false
		for weapon in unit.get("attackWeapons",[]):
			if weapon.slot=="rightHand" and weapon.itemId==gear.id:
				if model_scene==null and ResourceLoader.exists(PATH):
					model_scene=load(PATH)
				return model_scene!=null
		return false
	return false

func _ready():
	var model=model_scene.instantiate()
	add_child(model)
	player=model.get_node("AnimationPlayer")
	rotation.y=PI/2
	player.play("Idle")
	player.advance(0)

func present(packet: Dictionary, destination: Vector3, effect: Dictionary) -> float:
	face_cell(destination)
	match packet.phase:
		"move":
			if effect.get("skill_id")=="skill_ambush":
				play_once("Thrust")
				return CONTACT
			return play_once("Stride",.32 if packet.get("jump",false) else .24)
		"hurt":return play_once("Hurt")
		"action":
			if packet.kind=="action_defend":return play_once("Brace")
			# A distant ambush starts its thrust on the move packet instead.
			var adjacent=abs(int(effect.get("origin",-1))-int(effect.get("recipient",-1))) in [1,10]
			if packet.kind=="action_attack" or (packet.get("skill_id")=="skill_ambush" and adjacent):
				play_once("Thrust")
				return CONTACT
	return 0.0
