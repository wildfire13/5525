extends RefCounted

# Mirror campaign.weightLoads when the single-party view exposes only own weights.
# In combat use the live share, which changes before the next campaign snapshot.
static func for_member(c: Dictionary,id: String) -> Dictionary:
	var own=c.get("inventoryByCharacter",{}).get(id,{}).get("weight",{}).get("total")
	var result={"total":own,"share":0.0}
	if id not in c.get("selected",[]):return result
	if c.get("battle") is Dictionary:
		for u in c.battle.get("units",[]):
			if u.id==id and u.has("carriedWeight"):
				return {"total":float(u.carriedWeight)+float(u.get("fallenWeightShare",0)),"share":float(u.get("fallenWeightShare",0))}
	var living=0
	var burden=0.0
	for member in c.get("roster",[]):
		if member.id not in c.selected:continue
		if float(member.get("hp",1))>0:
			living+=1
		else:
			if member.id==id:return result
			var weight=c.get("inventoryByCharacter",{}).get(member.id,{}).get("weight",{}).get("total")
			if weight==null:return {"total":null,"share":0.0}
			burden+=float(weight)+float(member.get("corpseWeight",0))
	if living>0 and own!=null:
		result.share=burden/living
		result.total=float(own)+result.share
	return result

static func number(value) -> String:
	return "?" if value==null else String.num(float(value),2).trim_suffix(".0")

static func caption(total,limit,share,separator: String="　") -> String:
	var text="Wt %s / %s" % [number(total),number(limit)]
	if share>0:text+=separator+"うち搬送 "+number(share)
	return text
