class_name Squalls
extends Node3D
## Rain squalls in battle: drifting cells of heavy rain that cut visibility for anyone looking
## into, out of or through them. Lookouts lose ships inside a squall; radar mostly sees through
## (rain clutter trims it a little), so a squall is a hiding place against the Japanese, who had
## little radar, and much less against radar-equipped US ships. Ships may run into one to break
## contact (ai.gd "hide").
##
## A squall is {x, z, r, density, age, life, seed}. Sight through rain falls off with the metres
## of rain on the line of sight: range x exp(-rain_m * density / RAIN_M).

const RAIN_M := 950.0          # metres of dense rain that cut visibility to 1/e
const VEIL_Y := 70.0           # height of the rain veil above the sea (over the masts)
const FADE_T := 150.0          # a squall builds up and dies away over this long
const RADAR_CLUTTER := 0.8     # radar range against a ship inside a squall

const PER_WEATHER := {"clear": [0, 2], "overcast": [3, 5], "night": [1, 3], "fog": [0, 0]}

var B
var cells: Array = []
var _nodes: Array = []
var _rng := RandomNumberGenerator.new()
var _area := {"x": 0.0, "z": 0.0, "half": 15000.0}
var _want := 0
var _mat_top: ShaderMaterial
var _mat_side: ShaderMaterial
var _night := false


func clear() -> void:
	cells.clear()
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	_want = 0


## Scatter the battle's squalls over the area between the player and the enemy report.
## `count` < 0 picks the number from the weather.
func setup(weather: String, cx: float, cz: float, half: float, seed_val: int, count := -1) -> void:
	clear()
	_rng.seed = seed_val
	_night = Data.WEATHER[weather].night
	_area = {"x": cx, "z": cz, "half": half}
	var span: Array = PER_WEATHER.get(weather, [0, 0])
	_want = count if count >= 0 else _rng.randi_range(span[0], span[1])
	if weather == "clear" and count < 0 and _rng.randf() < 0.4:
		_want = 0      # most clear days have no squalls at all
	for i in _want:
		var c := _new_cell(false)
		c.age = _rng.randf_range(FADE_T, c.life * 0.6)   # already raining when the battle opens
		cells.append(c)
	_rebuild()


func add_at(x: float, z: float, r: float) -> void:
	var c := _new_cell(false)
	c.x = x; c.z = z; c.r = r; c.age = FADE_T
	c.life = 1e6
	cells.append(c)
	_rebuild()


func _new_cell(upwind: bool) -> Dictionary:
	var h: float = _area.half
	var x: float = _area.x + _rng.randf_range(-h, h)
	var z: float = _area.z + _rng.randf_range(-h, h)
	if upwind and B != null:
		# a new squall comes in from the upwind edge of the area
		var w: Vector2 = B.fx.wind.normalized()
		var side := Vector2(-w.y, w.x)
		var p := Vector2(_area.x, _area.z) - w * h * 1.1 + side * _rng.randf_range(-h, h)
		x = p.x; z = p.y
	return {"x": x, "z": z, "r": _rng.randf_range(900.0, 2100.0), "density": _rng.randf_range(0.75, 1.2),
		"age": 0.0, "life": _rng.randf_range(1200.0, 2600.0), "seed": _rng.randf_range(0.0, 100.0)}


func step(dt: float) -> void:
	if cells.is_empty():
		return
	var w: Vector2 = B.fx.wind * 2.2   # squalls run before the wind faster than smoke drifts
	var dead := []
	for c in cells:
		c.age += dt
		c.x += w.x * dt
		c.z += w.y * dt
		if c.age > c.life:
			dead.append(c)
	if not dead.is_empty():
		for c in dead:
			cells.erase(c)
		while cells.size() < _want:
			cells.append(_new_cell(true))
		_rebuild()
	_sync()


## 0..1: how far the squall has built up (fades in and out at its ends).
func fade_of(c: Dictionary) -> float:
	return clampf(minf(c.age, c.life - c.age) / FADE_T, 0.0, 1.0)


## How deep a point is in rain: 0 outside, 1 at the core of the densest squall.
func depth_at(x: float, z: float) -> float:
	var best := 0.0
	for c in cells:
		var d := U.hyp(x - c.x, z - c.z)
		if d < c.r:
			best = maxf(best, (1.0 - d / c.r) * fade_of(c) * c.density)
	return clampf(best, 0.0, 1.0)


## Metres of rain on the straight line from a to b (weighted by density and build-up).
func rain_on_line(ax: float, az: float, bx: float, bz: float) -> float:
	var total := 0.0
	var dx := bx - ax
	var dz := bz - az
	var L := sqrt(dx * dx + dz * dz)
	if L < 1.0:
		return 0.0
	var ux := dx / L
	var uz := dz / L
	for c in cells:
		var f := fade_of(c)
		if f <= 0.0:
			continue
		# where the line meets the circle: t along the line, in metres from a
		var ox: float = ax - c.x
		var oz: float = az - c.z
		var bq := ox * ux + oz * uz
		var cq: float = ox * ox + oz * oz - c.r * c.r
		var disc := bq * bq - cq
		if disc <= 0.0:
			continue
		var sq := sqrt(disc)
		var t0 := clampf(-bq - sq, 0.0, L)
		var t1 := clampf(-bq + sq, 0.0, L)
		total += maxf(0.0, t1 - t0) * f * c.density
	return total


## Multiplier on how far `a` can see something at `b` (1 = no rain in the way).
func sight(ax: float, az: float, bx: float, bz: float) -> float:
	if cells.is_empty():
		return 1.0
	var rain := rain_on_line(ax, az, bx, bz)
	return exp(-rain / RAIN_M) if rain > 0.0 else 1.0


## The squall nearest a point within `reach` metres, or {}.
func nearest(x: float, z: float, reach: float) -> Dictionary:
	var best := {}
	var bd := reach
	for c in cells:
		if fade_of(c) < 0.5:
			continue
		var d: float = U.hyp(x - c.x, z - c.z) - float(c.r) * 0.5
		if d < bd:
			bd = d; best = c
	return best


# ---------- visuals ----------

func _ensure_mats() -> void:
	if _mat_top != null:
		return
	var sh: Shader = load("res://shaders/squall.gdshader")
	_mat_top = ShaderMaterial.new()
	_mat_top.shader = sh
	_mat_side = ShaderMaterial.new()
	_mat_side.shader = sh


func _rebuild() -> void:
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	if cells.is_empty() or DisplayServer.get_name() == "headless":
		return
	_ensure_mats()
	var tint := Color(0.12, 0.14, 0.17) if _night else Color(0.76, 0.79, 0.82)
	for c in cells:
		var root := Node3D.new()
		add_child(root)
		var top := MeshInstance3D.new()
		var q := PlaneMesh.new()
		q.size = Vector2(c.r * 2.3, c.r * 2.3)
		top.mesh = q
		var mt: ShaderMaterial = _mat_top.duplicate()
		mt.set_shader_parameter("mode", 0)
		mt.set_shader_parameter("seed", c.seed)
		mt.set_shader_parameter("tint", tint)
		mt.set_shader_parameter("strength", 0.5 if _night else 0.55)
		top.material_override = mt
		top.position.y = VEIL_Y
		top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(top)
		var side := MeshInstance3D.new()
		var cy := CylinderMesh.new()
		cy.top_radius = c.r * 0.72
		cy.bottom_radius = c.r * 0.8
		cy.height = VEIL_Y
		cy.cap_top = false
		cy.cap_bottom = false
		cy.radial_segments = 48
		cy.rings = 1
		side.mesh = cy
		var ms: ShaderMaterial = _mat_side.duplicate()
		ms.set_shader_parameter("mode", 1)
		ms.set_shader_parameter("seed", c.seed)
		ms.set_shader_parameter("tint", tint)
		ms.set_shader_parameter("strength", 0.5 if _night else 0.6)
		side.material_override = ms
		side.position.y = VEIL_Y * 0.5
		side.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(side)
		root.set_meta("mats", [mt, ms])
		root.set_meta("side", side)
		_nodes.append(root)
	_sync()


func _sync() -> void:
	var w: Vector2 = B.fx.wind if B != null else Vector2.ZERO
	# the rain curtain is for low, sideways views (cinematic, down at the waterline); from the
	# top-down plot it would only draw a hard ring
	var low := false
	if B != null:
		low = B.camst.get("cine", false) or float(B.camst.get("low", 0.0)) > 0.25
	for i in mini(cells.size(), _nodes.size()):
		var c: Dictionary = cells[i]
		var n: Node3D = _nodes[i]
		n.position = Vector3(c.x, 0.0, c.z)
		(n.get_meta("side") as Node3D).visible = low
		for m in n.get_meta("mats"):
			m.set_shader_parameter("fade", fade_of(c))
			m.set_shader_parameter("drift", w)


# ---------- save ----------

func save() -> Dictionary:
	return {"cells": cells.duplicate(true), "want": _want, "area": _area.duplicate(), "night": _night}


func restore(d: Dictionary) -> void:
	clear()
	cells = d.get("cells", []).duplicate(true)
	_want = int(d.get("want", cells.size()))
	_area = d.get("area", _area)
	_night = d.get("night", false)
	_rebuild()
