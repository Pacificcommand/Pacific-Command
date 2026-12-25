class_name EncyclopediaPanel
extends Control
## The encyclopedia screen: categories on the left, entries in the middle, the article on the
## right with a turning 3D model for ships. Text comes from Encyclopedia; ship numbers from
## Data.TYPES; aircraft numbers from Data.AIRCRAFT.

const CATS := ["US ships", "Japanese ships", "Battles", "Aircraft", "Weapons and gear"]

var cat := 0
var list_box: VBoxContainer
var article: VBoxContainer
var view: SubViewport
var view_root: Node3D
var model: Node3D
var view_box: SubViewportContainer
var cat_btns: Array = []
var item_btns: Array = []
var t := 0.0
var art_scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UI.backdrop())
	var p := UI.panel(18)
	var v := UI.column(10)
	v.add_child(UI.label("ENCYCLOPEDIA", 11, UI.BRASS))
	v.add_child(UI.label("Ships, aircraft, weapons and battles of the Pacific war", 20))
	var cats := UI.row([], 6)
	for i in CATS.size():
		var b := UI.button(CATS[i], (func(k): _pick_cat(k)).bind(i), true)
		cats.add_child(b)
		cat_btns.append(b)
	v.add_child(cats)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	# entries
	var lsc := ScrollContainer.new()
	lsc.custom_minimum_size = Vector2(300, 520)
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lsc.clip_contents = true
	list_box = UI.column(2)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lsc.add_child(list_box)
	body.add_child(lsc)
	# article
	var asc := ScrollContainer.new()
	asc.custom_minimum_size = Vector2(760, 520)
	asc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	article = UI.column(8)
	article.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	asc.add_child(article)
	art_scroll = asc
	body.add_child(asc)
	v.add_child(body)
	v.add_child(UI.row([UI.button("Close", func(): queue_free()), UI.label("The grey line under each article gives the game's values; the text gives the historical ones.", 11, UI.MUTED)]))
	p.add_child(v)
	add_child(p)
	UI.center(p)
	_build_view()
	_pick_cat(0)


func _input(e: InputEvent) -> void:
	if Game.pressed(e, "menu"):
		accept_event()
		queue_free()


## A small 3D world of its own to show a ship model turning slowly.
func _build_view() -> void:
	view_box = SubViewportContainer.new()
	view_box.stretch = true
	view_box.custom_minimum_size = Vector2(740, 300)
	view = SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = false
	view.msaa_3d = Viewport.MSAA_2X
	view_box.add_child(view)
	view_root = Node3D.new()
	view.add_child(view_root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.14, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.78, 0.85)
	env.ambient_light_energy = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	view_root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.2
	view_root.add_child(sun)
	sun.look_at_from_position(Vector3(60, 90, 40), Vector3.ZERO, Vector3.UP)
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1200, 1200)
	sea.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.06, 0.2, 0.3)
	mat.roughness = 0.35
	mat.metallic = 0.2
	sea.material_override = mat
	view_root.add_child(sea)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.name = "Cam"
	view_root.add_child(cam)
	cam.make_current()


func _show_model(type_id: String) -> void:
	var T: Dictionary = Data.TYPES.get(type_id, {})
	var models: Dictionary = T.get("models", {})
	if models.is_empty():
		return
	_show_glb(models.values()[0], T.get("L", 100.0), 0.0)


## Load a .glb into the viewer and frame it for a thing about `L` metres long.
func _show_glb(path: String, L: float, lift: float) -> void:
	if model:
		model.queue_free()
		model = null
	if not ResourceLoader.exists(path):
		return
	var scene: PackedScene = load(path)
	model = scene.instantiate()
	model.position.y = lift
	view_root.add_child(model)
	var cam: Camera3D = view_root.get_node("Cam")
	cam.look_at_from_position(Vector3(L * 0.55, lift + L * 0.42, L * 0.75), Vector3(0, lift + L * 0.03, 0), Vector3.UP)


func _process(dt: float) -> void:
	t += dt
	if model:
		model.rotation.y = t * 0.25


func _pick_cat(i: int) -> void:
	cat = i
	for k in cat_btns.size():
		cat_btns[k].set_pressed_no_signal(k == i)
	for c in list_box.get_children():
		c.queue_free()
	item_btns.clear()
	var items: Array = _items()
	for k in items.size():
		var b := UI.button(items[k].label, (func(j): _pick_item(j)).bind(k), true, 12)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size.x = 290
		b.tooltip_text = items[k].label
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list_box.add_child(b)
		item_btns.append(b)
	if not items.is_empty():
		_pick_item(0)


## The entries of the current category: [{label, key}]
func _items() -> Array:
	var out: Array = []
	match cat:
		0, 1:
			var nation := "us" if cat == 0 else "ijn"
			var order := ["pt", "de", "dd", "ss", "cl", "ca", "bb", "cvl", "cve", "cv", "barge", "merchant"]
			var keys: Array = []
			for id in Data.TYPES:
				var T: Dictionary = Data.TYPES[id]
				if T.get("nation", "") == nation and Encyclopedia.has_ship(id):
					keys.append(id)
			keys.sort_custom(func(a, b):
				var ca: int = order.find(Data.TYPES[a].get("cls", "aux")); var cb: int = order.find(Data.TYPES[b].get("cls", "aux"))
				if ca != cb: return ca < cb
				return float(Data.TYPES[a].get("displacement", 0)) < float(Data.TYPES[b].get("displacement", 0)))
			for id in keys:
				out.append({"label": Data.TYPES[id].name, "key": id})
		2:
			for i in Encyclopedia.BATTLES.size():
				out.append({"label": Encyclopedia.BATTLES[i].title, "key": i})
		3:
			for id in Data.AIRCRAFT:
				if Encyclopedia.AIRCRAFT.has(id):
					var A: Dictionary = Data.AIRCRAFT[id]
					out.append({"label": "%s %s" % [A.get("name", id), "(US)" if A.get("nation", "us") == "us" else "(Japan)"], "key": id})
		4:
			for i in Encyclopedia.WEAPONS.size():
				out.append({"label": Encyclopedia.WEAPONS[i].title, "key": i})
	return out


func _pick_item(k: int) -> void:
	for j in item_btns.size():
		item_btns[j].set_pressed_no_signal(j == k)
	for c in article.get_children():
		if c != view_box:
			c.queue_free()
	if view_box.get_parent():
		view_box.get_parent().remove_child(view_box)
	var it: Dictionary = _items()[k]
	match cat:
		0, 1:
			_ship_article(it.key)
		2:
			var b: Dictionary = Encyclopedia.BATTLES[it.key]
			article.add_child(UI.label(b.title, 22))
			article.add_child(UI.label(b.date, 13, UI.BRASS))
			article.add_child(UI.wrap(b.text, 740, 14))
		3:
			var A: Dictionary = Data.AIRCRAFT[it.key]
			var E: Dictionary = Encyclopedia.AIRCRAFT[it.key]
			article.add_child(UI.label(A.get("name", it.key), 22))
			article.add_child(UI.wrap(E.real, 740, 12, UI.BRASS))
			if A.has("model"):
				article.add_child(view_box)
				_show_glb(A.model, 14.0, 6.0)
			article.add_child(UI.wrap(E.text, 740, 14))
			article.add_child(UI.wrap("In the game: %s · speed %d kn · rating %.1f%s" % [A.get("kind", ""), int(A.get("speed", 0)), float(A.get("rating", 0)), (" · bomb %.1f" % float(A.bomb)) if A.has("bomb") else ""], 740, 12, UI.MUTED))
		4:
			var w: Dictionary = Encyclopedia.WEAPONS[it.key]
			article.add_child(UI.label(w.title, 22))
			article.add_child(UI.wrap(w.text, 740, 14))
			if w.get("extra", "") == "spotting":
				_spotting_guide()


func _ship_article(id: String) -> void:
	var T: Dictionary = Data.TYPES[id]
	var E: Dictionary = Encyclopedia.SHIPS[id]
	article.add_child(UI.label(T.name, 22))
	article.add_child(UI.wrap(E.real, 740, 12, UI.BRASS))
	article.add_child(view_box)
	_show_model(id)
	article.add_child(UI.wrap(E.text, 740, 14))
	if E.get("ships", "") != "":
		article.add_child(UI.wrap("Ships of the class: %s." % E.ships, 740, 12, UI.MUTED))
	# the game's figures
	var guns := {}
	for m in T.get("mounts", []):
		var g: String = m.get("gun", T.get("gun", ""))
		if g != "" and Data.GUNS.has(g):
			var cal: String = Data.GUNS[g].cal
			guns[cal] = guns.get(cal, 0) + 1
	var gparts := []
	for cal in guns:
		gparts.append("%d x %s" % [guns[cal], cal])
	var tubes := 0
	for tb in T.get("torps", []):
		tubes += int(tb.get("n", 0))
	var line := "In the game: %s tons · %d m · %d kn · %d crew" % [str(int(T.get("displacement", 0))), int(T.get("L", 0)), int(T.get("max_kn", 0)), int(T.get("crew", 0))]
	if not gparts.is_empty():
		line += " · " + ", ".join(gparts)
	if tubes > 0:
		line += " · %d torpedo tubes (%s)" % [tubes, T.get("torp", {}).get("name", "")]
	if T.has("armor"):
		line += " · armour %.1f" % float(T.armor)
	if T.get("radar", 0.0) > 0.0:
		line += " · radar"
	if T.has("hangar"):
		line += " · carrier (%s air group)" % T.hangar
	if T.get("dive_kn", 0.0) > 0.0:
		line += " · submarine"
	article.add_child(UI.wrap(line, 740, 12, UI.MUTED))
	_spotting(id)


# ---------- spotting and concealment: the game's own figures, read live from Data ----------

const BAR_KM := 17.0      # the right-hand end of every spotting bar
const BAR_W := 330.0


## One labelled bar: a name, a bar to scale (km), the figure; `sub` = small grey note after it.
func _bar(name: String, m: float, col: Color, sub := "") -> Control:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	var l := UI.label(name, 12)
	l.custom_minimum_size = Vector2(250, 0)
	l.clip_text = true
	r.add_child(l)
	var track := Control.new()
	track.custom_minimum_size = Vector2(BAR_W, 14)
	var bg := ColorRect.new()
	bg.color = Color(1, 1, 1, 0.06)
	bg.size = Vector2(BAR_W, 10)
	bg.position = Vector2(0, 3)
	track.add_child(bg)
	var fg := ColorRect.new()
	fg.color = col
	fg.size = Vector2(clampf(m / 1000.0 / BAR_KM, 0.0, 1.0) * BAR_W, 10)
	fg.position = Vector2(0, 3)
	track.add_child(fg)
	# tick every 5 km so bars can be read against each other
	for k in range(5, int(BAR_KM), 5):
		var tk := ColorRect.new()
		tk.color = Color(1, 1, 1, 0.18)
		tk.size = Vector2(1, 14)
		tk.position = Vector2(BAR_W * k / BAR_KM, 1)
		track.add_child(tk)
	r.add_child(track)
	r.add_child(UI.label("%.1f km" % (m / 1000.0), 12, UI.INK))
	if sub != "":
		r.add_child(UI.label(sub, 11, UI.MUTED))
	return r


## A colour key: two swatches with their meaning.
func _key(a: Color, ta: String, b: Color, tb: String) -> Control:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 6)
	for p in [[a, ta], [b, tb]]:
		var sw := ColorRect.new()
		sw.color = p[0]
		sw.custom_minimum_size = Vector2(18, 10)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(sw)
		r.add_child(UI.label(p[1] + "     ", 11, UI.MUTED))
	return r


## The best night eyes among the other side's warships (the Japanese picked lookouts are x1.5).
static func best_night_eye(nation: String) -> float:
	var best := 1.0
	for id in Data.TYPES:
		var T: Dictionary = Data.TYPES[id]
		if T.get("nation", "") != nation and T.get("role", "") == "warship" and not T.get("ground", false):
			best = maxf(best, float(T.get("night_eye", 1.0)))
	return best


## Where a class ranks for being hard to see among the classes the encyclopedia lists: [rank, of].
static func concealment_rank(id: String) -> Array:
	var sv: float = Data.TYPES[id].get("size_vis", 1.0)
	var n := 0
	var below := 0
	for k in Data.TYPES:
		if Encyclopedia.has_ship(k):
			n += 1
			if float(Data.TYPES[k].get("size_vis", 1.0)) < sv:
				below += 1
	return [below + 1, n]


func _spotting(id: String) -> void:
	var T: Dictionary = Data.TYPES[id]
	var W: Dictionary = Data.WEATHER
	var sv: float = T.get("size_vis", 1.0)
	var foe := "ijn" if T.get("nation", "us") == "us" else "us"
	var eye := best_night_eye(T.get("nation", "us"))
	article.add_child(UI.label("SPOTTING AND CONCEALMENT", 11, UI.BRASS))
	var rk: Array = concealment_rank(id)
	var size_word := "very small and low" if sv < 0.6 else ("small" if sv < 0.9 else ("destroyer-sized" if sv < 1.2 else ("large" if sv < 1.8 else "very large")))
	article.add_child(UI.wrap("A %s target (size %.2f; a destroyer is 1.00). %s of %d classes for being hard to see." % [size_word, sv, _ordinal(rk[0]), rk[1]], 740, 12))
	var hide := Color(0.31, 0.62, 0.5)
	var seen := Color(0.89, 0.55, 0.3)
	article.add_child(_key(seen, "how far off she is seen", hide, "how far she sees"))
	var box := UI.column(3)
	box.add_child(_bar("Enemy lookouts see her, clear day", W.clear.vis * sv, seen))
	box.add_child(_bar("... overcast", W.overcast.vis * sv, seen))
	box.add_child(_bar("... at night", W.night.vis * sv * eye, seen, "%s lookouts, eyes x%.1f" % ["Japanese" if foe == "ijn" else "US", eye]))
	box.add_child(_bar("... in fog", W.fog.vis * sv, seen))
	var gr := 0.0
	for m in T.get("mounts", []):
		var g: String = m.get("gun", T.get("gun", ""))
		if Data.GUNS.has(g):
			gr = maxf(gr, float(Data.GUNS[g].range_max))
	if gr > 0.0:
		box.add_child(_bar("After she fires (clear day, 20 s)", maxf(W.clear.vis * sv, minf(gr, W.clear.vis * 2.6)), seen, "gun smoke and flash"))
	var ne: float = T.get("night_eye", 1.0)
	box.add_child(_bar("Her lookouts see a destroyer at night", W.night.vis * ne, hide, "eyes x%.1f" % ne))
	var rad: float = T.get("radar", 0.0)
	if rad > 0.0:
		box.add_child(_bar("Her radar holds a destroyer", rad, hide, "PT boat %.1f km, battleship %.1f km" % [rad * (0.55 + 0.45 * 0.5) / 1000.0, rad * (0.55 + 0.45 * 2.0) / 1000.0]))
	article.add_child(box)
	var notes := []
	if rad <= 0.0 and not T.get("ground", false):
		notes.append("no surface radar: she fights by eye")
	var lamps := Searchlights.count(T) if T.get("role", "warship") == "warship" else 0
	if lamps > 0:
		notes.append("%d searchlight%s" % [lamps, "" if lamps == 1 else "s"])
	if T.get("smoke", false):
		notes.append("can lay a smoke screen")
	if T.get("dive_kn", 0.0) > 0.0:
		notes.append("submerged she is seen only by a periscope feather close by, and found by sonar")
	if not notes.is_empty():
		var nt: String = ", ".join(notes)
		article.add_child(UI.wrap(nt.left(1).to_upper() + nt.substr(1) + ".", 740, 12, UI.MUTED))
	article.add_child(UI.wrap("Half-scale game ranges, before rain squalls, land, fires, star shell and searchlights; see Weapons and gear: How ships are seen.", 740, 11, UI.MUTED))


static func _ordinal(n: int) -> String:
	if n == 1:
		return "The hardest"
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s hardest" % [n, suf]


## The tables under the "How ships are seen" article, from the live game constants.
func _spotting_guide() -> void:
	var W: Dictionary = Data.WEATHER
	article.add_child(UI.label("HOW FAR A DESTROYER IS SEEN", 11, UI.BRASS))
	var box := UI.column(3)
	var seen := Color(0.89, 0.55, 0.3)
	for k in ["clear", "overcast", "night", "fog"]:
		box.add_child(_bar(W[k].name, W[k].vis, seen, "" if k != "night" else "Japanese lookouts %.1f km" % (W[k].vis * best_night_eye("us") / 1000.0)))
	article.add_child(box)
	article.add_child(UI.label("SIZE: HOW MUCH FARTHER OFF A SHIP IS SEEN THAN A DESTROYER", 11, UI.BRASS))
	var ex := [["pt_elco", "PT boat"], ["daihatsu", "Landing barge"], ["fletcher", "Destroyer"], ["cleveland", "Light cruiser"], ["new_orleans", "Heavy cruiser"], ["iowa", "Battleship"], ["essex", "Fleet carrier"]]
	var box2 := UI.column(3)
	for e in ex:
		var id: String = e[0]
		if not Data.TYPES.has(id):
			continue
		var sv: float = Data.TYPES[id].get("size_vis", 1.0)
		box2.add_child(_bar("%s  x%.2f" % [e[1], sv], W.clear.vis * sv, seen, Data.TYPES[id].name))
	article.add_child(box2)
	article.add_child(UI.label("THE RULES", 11, UI.BRASS))
	var rules := [
		"By day a ship that fires is seen out to the reach of the guns she fired (at most %.1f km) for %d seconds after the salvo; a burning ship is seen 15%% farther for each fire, up to 30%%." % [W.clear.vis * 2.6 / 1000.0, 20],
		"At night and in fog a gun flash shows for 3 seconds: a 5-inch salvo %.1f km off, a 16-inch one %.1f km. Fires show at %.1f km and more; a ship under star shell is seen at 6 km." % [6.0, 6.0 * sqrt(2.6), 2.5],
		"A ship in a searchlight beam is seen by the whole enemy side to %.0f km and is shot at much more accurately; the ship showing the light is seen to %.0f km, and her lookouts lose nothing, but the target's are dazzled." % [Searchlights.LIT_VIS / 1000.0, Searchlights.SOURCE_VIS / 1000.0],
		"Rain squalls cut eyesight along any line that crosses them: x%.2f through 500 m of heavy rain, x%.2f through 1,500 m. Radar sees through rain, losing only %d%% of its range against a ship inside a squall." % [exp(-500.0 / Squalls.RAIN_M), exp(-1500.0 / Squalls.RAIN_M), int(round((1.0 - Squalls.RADAR_CLUTTER) * 100.0))],
		"Radar range depends on the target: x%.2f against a PT boat, x1.00 a destroyer, x%.2f a battleship. Close under the land small craft are nearly lost in the land echo (x0.15 on the beach), destroyers partly (x0.55), big ships stand out (x0.85)." % [0.55 + 0.45 * 0.5, 0.55 + 0.45 * 2.0],
		"High ground between two ships hides them from eyes, radar and searchlights. At night a dark hull close to a dark coast is seen up to 30% closer.",
		"Ships in company share what they see by TBS radio, so every ship can shoot at a contact one ship holds. Enemies you lose stay on the plot as a fading last-known marker for 3 minutes.",
		"A submerged submarine is invisible except for a periscope feather close by in daylight (700 m); sonar finds her.",
	]
	for r in rules:
		article.add_child(UI.wrap("•  " + r, 740, 13))


## Test hook (--encscroll=PX): scroll the article once it has been laid out.
func scroll_article(px: int) -> void:
	for i in 10:
		await get_tree().process_frame
	art_scroll.scroll_vertical = px


## Test hook (--encall): open every article of every category once and report the count.
func check_all() -> void:
	var n := 0
	for c in CATS.size():
		_pick_cat(c)
		for k in _items().size():
			_pick_item(k)
			n += 1
			await get_tree().process_frame
	print("ENCYCLOPEDIA checked %d articles" % n)
	get_tree().quit()


## Recording hook (--encglide=PX): after a moment, scroll the article smoothly down to PX.
func glide_article(px: int) -> void:
	for i in 45:
		await get_tree().process_frame
	var tw := create_tween()
	tw.tween_property(art_scroll, "scroll_vertical", px, 2.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
