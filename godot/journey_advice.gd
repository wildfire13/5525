extends RefCounted

const Weight = preload("res://party_load.gd")

static func silver_reward(data: Dictionary) -> String:
	var receipt=data.get("materialReceipt")
	var silver=receipt if receipt is Dictionary else data.get("materialReward")
	if not silver is Dictionary or silver.get("itemId")!="north-silver" or silver.get("count")==null:return ""
	var text="北の銀 ×%d" % silver.count
	var terms=receipt if receipt is Dictionary else data
	if terms.get("creditTown")=="north":
		if terms.get("creditDelta")!=null:text+="　ノース信用 +%d" % terms.creditDelta
		elif terms.get("onTimeCredit")!=null:text+="　希望時間内ならノース信用 +%d（上限まで）" % terms.onTimeCredit
	return text

static func risk(c: Dictionary) -> String:
	var toxins=[]
	var tired=[]
	var hours=int(c.get("travelTiming",{}).get("short",0))
	for u in c.get("roster",[]):
		if u.id not in c.selected or u.hp<=0:continue
		if u.get("roadPoison",false):
			var loss=maxi(1,floori(float(u.max)/10))
			toxins.append("%s（毎時−%d HP%s）" % [u.name,loss,"・最短でも戦闘不能" if hours*loss>=u.hp else ""])
		elif u.hp*2<=u.max or (u.get("maxMp",0)>0 and u.mp==0):
			tired.append("%s（HP%d・MP%d）" % [u.name,u.hp,u.mp])
	if toxins.is_empty() and tired.is_empty():return ""
	var lines=[]
	if not toxins.is_empty():lines.append("街道の毒　"+"、".join(toxins))
	if not tired.is_empty():lines.append("消耗　"+"、".join(tired))
	lines.append("ポーションはHP回復と解毒。宿屋は全回復と解毒。")
	lines.append("野営の包帯は1人のHPを回復（1時間）。全員休息はHP・MPを回復（2時間）。どちらも毒は残ります。")
	return "\n".join(lines)

static func packing_title(c: Dictionary,member: Dictionary,offer: String) -> String:
	var load_info: Dictionary = Weight.for_member(c,member.id)
	if load_info.total==null:return "荷重不明"
	var total: float = float(load_info.total)
	var limit: float = float(c.inventoryByCharacter[member.id].weightLimit)
	var quest_deadline: int = 0
	var base_safe_hours: int = int(c.get("travelTiming",{}).get("safe",4))
	if c.get("activeQuest") is Dictionary:
		quest_deadline = int(c.activeQuest.get("deadline",0))
	elif member.job=="job_porter":
		for q in c.get("board",[]):
			if q.id!=offer:continue
			quest_deadline = int(q.get("deadline",0))
			for item in q.get("cargoItems",[{"weight":q.get("weight",0)}]):
				total+=float(item.weight)*int(item.get("quantity",1))
			break
	var excess: float = total-limit
	# Unloaded baseline (two safe legs without overload penalty): distinguish weather/distance delay.
	var unloaded_safe_total: int = (2 if base_safe_hours<=4 else 4)*2
	if quest_deadline>0 and unloaded_safe_total>quest_deadline and excess<=0.0:
		return "荷を下ろしても%d時間超過（天候・距離）" % (unloaded_safe_total-quest_deadline)
	if excess>0.0:
		return "あと%s Wt 軽くする" % Weight.number(excess)
	return "上限内　空き %s Wt" % Weight.number(absf(excess))

static func comparison(preview: Dictionary,sender: String="渡す側",receiver: String="受取側") -> String:
	var lines=[]
	for key in ["sender","receiver"]:
		var a=preview.before.get(key)
		var b=preview.after.get(key)
		if not a is Dictionary or not b is Dictionary:continue
		var parts=[]
		for stat in ["spd","def"]:
			if a.get(stat)!=null and b.get(stat)!=null:
				parts.append("%s %s → %s" % ["物防DEF" if stat=="def" else stat.to_upper(),Weight.number(a[stat]),Weight.number(b[stat])])
				if stat=="spd" and a.get("overloaded") is bool and b.get("overloaded") is bool:
					if a.overloaded and b.overloaded:parts[-1]+="（前後とも超過で半減）"
					elif a.overloaded:parts[-1]+="（変更前は超過で半減）"
					elif b.overloaded:parts[-1]+="（変更後は超過で半減）"
		if not parts.is_empty():lines.append((sender if key=="sender" else receiver)+"　"+"　".join(parts))
	return "" if lines.is_empty() else "\n"+"\n".join(lines)

static func new_losses(before: Dictionary,after: Dictionary) -> Array:
	var living={}
	for u in before.get("roster",[]):
		if not u.get("dead",false):living[u.id]=true
	var lost=[]
	for u in after.get("roster",[]):
		if u.get("dead",false) and living.has(u.id) and u.id in after.get("selected",[]):lost.append(u.name)
	return lost

static func memorial(c: Dictionary) -> Array:
	var names=[]
	var seen=[]
	for entry in c.get("memorial",[])+c.get("roster",[]):
		if entry.id in seen or not (entry.get("dead",false) or entry.get("buried",false) or entry in c.get("memorial",[]) or entry.id in c.get("buriedRecruitIds",[])):continue
		seen.append(entry.id)
		names.append(str(entry.name))
	return names

static func spotlight(c: Dictionary,battle: Dictionary) -> Dictionary:
	var award=c.get("battleMvp")
	if c.has("battleMvp") and award==null:return {}
	if award is Dictionary:
		for u in c.get("roster",[]):
			if u.id==award.id:return {"name":u.name,"reason":award.reason,"member":u}
	# Older battles expose final HP, not per-actor damage or kill totals.
	var best={}
	var ratio=-1.0
	for u in battle.get("units",[]):
		if u.get("side")!="ally" or u.get("hp",0)<=0 or u.get("max",0)<=0:continue
		var value=float(u.hp)/float(u.max)
		if value<=ratio:continue
		ratio=value
		best={"name":u.name,"reason":"残りHP率 %d%%" % roundi(value*100),"member":u}
	return best
