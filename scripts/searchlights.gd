class_name Searchlights
extends Node3D
## Searchlights in night actions. A ship with her lights on trains the beam on her target; every
## enemy the beam touches within reach is lit: the whole side sees her out to LIT_VIS and shoots
## much better at her. The price: the lamps are seen by everyone out to SOURCE_VIS and make a
## fine aiming point, and gunfire puts them out one by one (battle.gd damage()).
##
## Who uses them: Japanese cruisers and battleships open with them (Savo, Guadalcanal), Japanese
## destroyers once they have nothing left to hide, radar-equipped US ships hardly ever (ai.gd
## searchlight()). The player works them with the "light" key: the beam follows the target, or
## the mouse when there is no target. Ship state: light_on, light_n (lamps left), light_brg
## (compass bearing of the beam), beam_lit (seconds left lit), light_cd, light_hits.

const LIT_VIS := 6000.0        # a ship in the beam is seen out to this range
const SOURCE_VIS := 12000.0    # ... and a ship showing lights out to this one
const LIT_AIM := 0.8           # shell spread against a ship in the beam (dark night 1.25, star shell 1.0)
const SOURCE_AIM := 0.9        # ... and against a ship showing her lights
const DAZZLE := 0.75           # lookouts blinded by a beam see this much of their usual range
const TRAIN := 22.0            # degrees a second
const HALF_ANGLE := 1.1        # of the beam, degrees
const LINGER := 1.5            # a ship stays lit this long after the beam slips off her
const DRAWN := 6               # beams with real lights on the sea and the ships, nearest first

const COUNT := {"dd": 1, "de": 1, "cl": 2, "ca": 3, "bb": 4}
const REACH := {"us": {"dd": 3200.0, "de": 2600.0, "cl": 3800.0, "ca": 4200.0, "bb": 4600.0},
	"ijn": {"dd": 3800.0, "de": 2500.0, "cl": 4200.0, "ca": 4800.0, "bb": 5200.0}}

var B
var _tick := 0.0
var _beams: Array = []         # pool: {mesh, mat, spot, lamp, pool}
var _tube: ArrayMesh
var _said := {}


static func count(T: Dictionary) -> int:
	return COUNT.get(T.get("cls", ""), 0) if T.get("role", "warship") == "warship" else 0


static func reach(s: Ship) -> float:
	return REACH.get("ijn" if s.T.get("nation", "us") == "ijn" else "us").get(s.cls(), 0.0)


func dark() -> bool:
	return Data.WEATHER[B.weather].night


func can_use(s: Ship) -> bool:
	return s.light_n > 0 and s.alive and not s.escaped and not s.submerged() and dark()


func clear() -> void:
	_said.clear()
	for b in _beams:
		_hide(b)


## Switch a ship's lights on or off (shutters open and close; the lamps burn on).
func switch(s: Ship, on: bool) -> void:
	if on == s.light_on:
		return
	if on:
		if not can_use(s):
			return
		s.light_brg = _want_brg(s)
		s.light_hits = 0
		s.light_since = B.t
	s.light_on = on
	if B._test.has("trace"):
		print("  [%d] lights %s %s" % [int(B.t), "on" if on else "off", s.ship_name])
	var p: Ship = B.player
	if s.is_player or not B.started or p == null:
		return
	var known: bool = p.contact(s) or p.range_to(s) < SOURCE_VIS * 0.8
	if s.team != p.team and known and p.alive and _may_say("on" + s.ship_name if on else "off" + s.ship_name, 25.0):
		if on:
			B.say("Searchlight! %s has opened her lights, bearing %s." % [_who(s), U.deg3(p.bearing_to(s.x, s.z))], "bad")
		else:
			B.say("%s has doused her searchlights." % _who(s))


func _who(s: Ship) -> String:
	return s.ship_name if s.spotted_once else "An enemy ship"


func _may_say(key: String, gap: float) -> bool:
	if B.t - _said.get(key, -999.0) < gap:
		return false
	_said[key] = B.t
	return true


## Where the beam should point: the target while we hold her, a slow sweep about where she was
## when we have lost her, the mouse when the player has no target.
func _want_brg(s: Ship) -> float:
	var tg: Ship = s.target
	if tg != null and tg.alive and not tg.escaped:
		if s.contact(tg):
			s.light_mark = Vector2(tg.x, tg.z)
			return s.bearing_to(tg.x, tg.z)
		if s.light_mark != Vector2.INF:
			return s.bearing_to(s.light_mark.x, s.light_mark.y) + deg_to_rad(14.0) * sin(B.t * 0.55)
	if s.is_player and not B.autopilot and B.mouse_w != null:
		return s.bearing_to(B.mouse_w.x, B.mouse_w.y)
	if s.light_mark != Vector2.INF:
		return s.bearing_to(s.light_mark.x, s.light_mark.y) + deg_to_rad(18.0) * sin(B.t * 0.45)
	return s.h


func step(dt: float) -> void:
	_tick -= dt
	var look := _tick <= 0.0
	if look:
		_tick = 0.2
	for s in B.ships:
		if s.light_n <= 0 and s.beam_lit <= 0.0 and s.light_glow <= 0.0:
			continue
		if s.beam_lit > 0.0:
			s.beam_lit -= dt
		if s.light_cd > 0.0:
			s.light_cd -= dt
		if s.light_on and not can_use(s):
			s.light_on = false
		s.light_glow = move_toward(s.light_glow, 1.0 if s.light_on else 0.0, dt * 2.0)
		if not s.light_on:
			continue
		var turn := deg_to_rad(TRAIN) * dt
		s.light_brg = fposmod(s.light_brg + clampf(U.ang_d(s.light_brg, _want_brg(s)), -turn, turn), TAU)
		if look and s.light_glow > 0.5:
			_illuminate(s)


## Light every enemy the beam touches.
func _illuminate(s: Ship) -> void:
	var far := reach(s)
	for o in B.ships:
		if o.team == s.team or not o.alive or o.escaped or o.submerged() or o.role() == "survivors":
			continue
		var d := s.range_to(o)
		if d > far or d < 1.0:
			continue
		var brg := s.bearing_to(o.x, o.z)
		var wide: float = absf(sin(U.ang_d(o.h, brg))) * float(o.T.L) * 0.5 + float(o.T.B) * 0.5 + d * tan(deg_to_rad(HALF_ANGLE))
		if absf(U.ang_d(s.light_brg, brg)) > atan2(wide, d):
			continue
		if d > far * B.squalls.sight(s.x, s.z, o.x, o.z) or not B.los_clear(s.x, s.z, o.x, o.z) or _land_between(s, o):
			continue
		var fresh: bool = o.beam_lit <= 0.0
		o.beam_lit = LINGER
		o.lit_by = s
		if not fresh or not B.started:
			continue
		if o.is_player and _may_say("lit", 30.0):
			B.say("We are in %s searchlight! Shoot it out, make smoke or turn away." % ("%s's" % s.ship_name if s.spotted_once else "an enemy"), "bad")
			Audio.ui("bell")
		elif s.is_player and _may_say("mine" + o.ship_name, 30.0):
			B.say("Searchlight on %s, %s. All guns have her." % [o.ship_name, U.yards(d)], "good")


func _land_between(a: Ship, b: Ship) -> bool:
	if B.terrain.islands.is_empty():
		return false
	for i in range(1, 12):
		var k := i / 12.0
		if B.terrain.height_at(lerpf(a.x, b.x, k), lerpf(a.z, b.z, k)) > 12.0:
			return true
	return false


## A hit near the lamps (they stand in the open, above the armour) may smash one. Returns what to
## report, or "". Showing lights draws the fire on to them.
func hit(s: Ship, lx: float, dmg: float) -> String:
	if s.light_n <= 0 or not dark():
		return ""
	if s.light_on and dmg >= 0.3:
		s.light_hits += 1
	var near: float = 2.0 if absf(lx - lamps(s)[0].x) < float(s.T.L) * 0.14 else 0.7
	var chance: float = clampf(0.025 if dmg < 0.3 else 0.05 + 0.03 * dmg, 0.0, 0.25) * near * (2.0 if s.light_on else 0.25)
	if randf() > chance:
		return ""
	s.light_n -= 1
	if not s.light_on and not s.is_player:
		return ""            # nobody would notice a dark lamp breaking
	if s.light_n > 0:
		return "a searchlight shot out"
	s.light_on = false
	return "searchlight shot out"


## Lamp positions in ship coordinates (x forward, y up, z starboard): from the model's searchlights,
## or on a platform abaft the forward funnel where the model has none of its own.
static func lamps(s: Ship) -> Array:
	var out := []
	for l in s.T.get("lights", []):
		out.append(Vector3(l[0], l[1], l[2]))
	if out.is_empty():
		var fn: Array = s.T.get("funnels", [])
		var x: float = (fn[0] + fn[1]) * 0.5 if fn.size() > 1 else (fn[0] - 8.0 if fn.size() == 1 else 0.0)
		var y: float = float(s.T.get("funnel_top", 15.0)) * 0.72
		if s.cls() in ["dd", "de"]:
			out.append(Vector3(x, y, 0.0))
		else:
			var hb: float = float(s.T.B) * 0.2
			out.append(Vector3(x, y, hb))
			out.append(Vector3(x, y, -hb))
	return out


# ---------- visuals ----------

func _make_tube() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 20
	var rings := [0.0, 0.03, 0.12, 0.35, 0.7, 1.0]
	for r in rings.size() - 1:
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var p := [Vector3(cos(a0), sin(a0), -rings[r]), Vector3(cos(a1), sin(a1), -rings[r]), Vector3(cos(a1), sin(a1), -rings[r + 1]), Vector3(cos(a0), sin(a0), -rings[r + 1])]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3(p[k].x, p[k].y, 0.0))
				st.add_vertex(p[k])
	return st.commit()


func _new_beam() -> Dictionary:
	if _tube == null:
		_tube = _make_tube()
	var mi := MeshInstance3D.new()
	mi.mesh = _tube
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/searchlight.gdshader")
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-120, -120, -5200), Vector3(240, 240, 5210))
	add_child(mi)
	# the light itself, on the ships and the sea
	var sp := SpotLight3D.new()
	sp.shadow_enabled = false
	sp.light_color = Color(0.86, 0.93, 1.0)
	sp.spot_angle = 1.8
	sp.spot_attenuation = 0.25
	add_child(sp)
	# the lamp seen head on: a hard white glare
	var lamp := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	lamp.mesh = q
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	lm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	lm.billboard_keep_scale = true
	lm.disable_fog = true
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1)); g.set_color(1, Color(0.7, 0.85, 1.0, 0.0))
	g.add_point(0.12, Color(0.95, 0.98, 1.0, 0.8)); g.add_point(0.35, Color(0.8, 0.9, 1.0, 0.14))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 128; gt.height = 128
	lm.albedo_texture = gt
	lamp.material_override = lm
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamp)
	# the pool of light round the ship at the far end, so she reads from straight above
	var om := OmniLight3D.new()
	om.shadow_enabled = false
	om.light_color = Color(0.86, 0.93, 1.0)
	om.omni_attenuation = 1.3
	add_child(om)
	return {"mesh": mi, "mat": mat, "spot": sp, "lamp": lamp, "pool": om}


func _hide(b: Dictionary) -> void:
	for k in ["mesh", "spot", "lamp", "pool"]:
		b[k].visible = false


## Place the beams for this frame (called by battle.gd after the ships have moved).
func render(cam: Camera3D) -> void:
	var list := []
	for s in B.ships:
		if s.light_glow > 0.01 and s.shown and not s.gone:
			list.append(s)
	if list.is_empty():
		for b in _beams:
			if b.mesh.visible:
				_hide(b)
		return
	var eye := cam.global_position
	list.sort_custom(func(a, b): return a.position.distance_squared_to(eye) < b.position.distance_squared_to(eye))
	var used := 0
	for si in list.size():
		var s: Ship = list[si]
		var far := reach(s)
		var tg: Ship = null         # the ship she is lighting now, nearest first
		for o in B.ships:
			if o.beam_lit > 0.0 and o.lit_by == s and (tg == null or s.range_to(o) < s.range_to(tg)):
				tg = o
		var dist: float = s.range_to(tg) if tg != null else far * 0.7
		var fw := U.fwd(s.light_brg)
		var mark := Vector3(s.x + fw.x * dist, 5.0, s.z + fw.y * dist)
		var ls := lamps(s)
		for i in mini(ls.size(), s.light_n if s.light_n > 0 else 1):
			if used >= _beams.size():
				_beams.append(_new_beam())
			var b: Dictionary = _beams[used]
			used += 1
			var from: Vector3 = s.transform * Vector3(ls[i].z, ls[i].y, -ls[i].x)
			var xf := Transform3D(Basis.looking_at(mark - from, Vector3.UP), from)
			b.mesh.visible = true
			b.mesh.transform = xf
			b.mat.set_shader_parameter("reach", far * 1.15)
			b.mat.set_shader_parameter("r1", far * 1.15 * tan(deg_to_rad(HALF_ANGLE * 1.35)))
			b.mat.set_shader_parameter("level", s.light_glow)
			b.mat.set_shader_parameter("strength", 0.26 if ls.size() > 1 else 0.36)
			b.mat.set_shader_parameter("t", B.t)
			var real: bool = si < DRAWN and i == 0
			b.spot.visible = real
			b.pool.visible = real and tg != null
			if real:
				b.spot.transform = xf
				b.spot.spot_range = far * 1.3
				b.spot.light_energy = 40.0 * s.light_glow
				if tg != null:
					# just above the lit side of the ship, towards the light
					var side := -Vector3(fw.x, 0.0, fw.y) * (float(tg.T.B) * 0.5 + 26.0)
					b.pool.position = Vector3(tg.x, 46.0, tg.z) + side
					b.pool.omni_range = float(tg.T.L) * 1.1 + 90.0
					b.pool.light_energy = 9.0 * s.light_glow
			# the lamp glares at whoever looks up the beam
			var to_eye := (eye - from).normalized()
			var head := clampf(to_eye.dot(-xf.basis.z), 0.0, 1.0)
			b.lamp.visible = true
			b.lamp.position = from
			var size: float = (5.0 + 26.0 * pow(head, 12.0)) * s.light_glow + eye.distance_to(from) * 0.006
			b.lamp.scale = Vector3.ONE * size
	for i in range(used, _beams.size()):
		_hide(_beams[i])
