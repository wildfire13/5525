extends RefCounted
## Shared catalog presentation. The engine remains the source of legal actions.
static func definitions(campaign: Dictionary) -> Array:
	return campaign.get("itemDefinitions",[
		{"id":"potion","name":"ポーション","amount":55,"resource":"hp","battleKind":"action_item"},
		{"id":"ether","name":"エーテル","amount":3,"resource":"mp","battleKind":"action_ether","battleRole":"job_porter"}])
const EFFECTS={"delay":"次の敵手番をCT8遅らせる","stun":"スタン（次の行動を中断）","slow":"スロウ（3ターン）","blind":"暗闇（2ターン）","hawk":"鷹の目（2ターン）"}
static func effect(item: Dictionary) -> String:
	if item.has("effect"):return str(EFFECTS.get(item.effect,item.effect))
	return "%s+%d（上限まで）" % [str(item.resource).to_upper(),item.amount]
static func camp_reason(item: Dictionary,u: Dictionary,inventory: Dictionary) -> String:
	if item.has("effect"):return "戦闘中のみ使用可"
	if int(inventory.get(item.id,0))<=0:return "在庫なし"
	if u.hp<=0:return "戦闘不能"
	var limit=u.max if item.resource=="hp" else u.maxMp
	return "全回復" if u.get(item.resource,0)>=limit else ""
