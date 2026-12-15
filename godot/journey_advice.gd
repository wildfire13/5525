extends RefCounted

const Weight = preload("res://party_load.gd")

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
	var load_info=Weight.for_member(c,member.id)
	if load_info.total==null:return "荷重不明"
	var total=float(load_info.total)
	var limit=c.inventoryByCharacter[member.id].weightLimit
	if not c.get("activeQuest") is Dictionary and member.job=="job_porter":
		for q in c.get("board",[]):
			if q.id!=offer:continue
			for item in q.get("cargoItems",[{"weight":q.get("weight",0)}]):
				total+=float(item.weight)*int(item.get("quantity",1))
			break
	var excess=total-float(limit)
	return "あと%s Wt 軽くする" % Weight.number(excess) if excess>0 else "上限内　空き%s Wt" % Weight.number(-excess)

static func comparison(preview: Dictionary) -> String:
	var lines=[]
	for key in ["sender","receiver"]:
		var a=preview.before.get(key)
		var b=preview.after.get(key)
		if not a is Dictionary or not b is Dictionary:continue
		var parts=[]
		for stat in ["spd","def"]:
			if a.get(stat)!=null and b.get(stat)!=null:
				parts.append("%s %s → %s" % [stat.to_upper(),Weight.number(a[stat]),Weight.number(b[stat])])
		if not parts.is_empty():lines.append(("渡す側　" if key=="sender" else "受取側　")+"　".join(parts))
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
