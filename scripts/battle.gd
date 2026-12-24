class_name Battle
extends Node3D
## The battle: sets up the sea, sky, camera and ships, then runs the simulation.
## Gunnery, torpedoes, damage, flooding, fires, spotting and the enemy AI all live here.
## The HUD (hud.gd) reads this script's state and calls its order functions.

static var I  # the running battle, so other scripts can reach it

# ---------- settings ----------
var scenario := "dd"          # dd, barges, convoy, cruisers, bbs, fleet (see _setup_*)
var ship_choice := ""          # player's ship class for missions that offer a choice ("" = the mission's default)
var brief := {}                # mission briefing text for the HUD
var weather := "night"
var magazine := "historical"   # player magazine detonations: historical, reduced, off
var aim_mode := "auto"         # "auto" = crew aims, "manual" = point and click
var show_lead := true
var scheme := "m21"
var follow := true
var slow_follow := false

# ---------- state ----------
var t := 0.0                   # battle time in seconds
var speed := 1.0               # 0 = tactical pause, 0.25 slow, 1 normal, 3 fast
var prev_speed := 1.0
var started := false           # false while the briefing is open
var over := ""                 # "", "won", "lost"
var ships: Array = []
var player: Ship
var shells: Array = []
var torps: Array = []
var smokes: Array = []         # smoke screen clouds that block sight lines
var wrecks: Array = []         # where ships went down: burning oil and smoke for a few minutes
var stars: Array = []          # star shells
var events: Array = []         # [time, Callable]
var salvo_n := 0
var shake := 0.0
var report := {}               # where the enemy was last reported
var was_detected := false      # the enemy held the player at the last look
var det_pending := false       # ... and at this one; called once it has held 10 s
var det_said := -99.0
var ever_detected := false
var stats := {"salvos": 0, "shells": 0, "hits": 0, "torps": 0, "torp_hits": 0, "sunk": [], "start_crew": 0}
var mouse_w = null             # world point under the mouse (Vector2) or null
var click_shot = null          # manual-aim click waiting to be fired
var torp_aim := false
var combat_t := -1.0           # when shooting started; friendly boats hold station until then          # torpedo aiming mode (T): mouse sets the bearing, click fires
var vis_timer := 0.0
var _hit_msg_t := {}           # throttle for "no serious damage" messages
var _torp_warn_t := -99.0      # throttle for torpedo wake warnings
var _under_msg := false
var autopilot := false         # test option: the AI also drives the player's ship

# ---------- scene parts ----------
var cam: Camera3D
var sun: DirectionalLight3D
var fill: DirectionalLight3D     # soft light from behind the cinematic camera
var env: Environment
var ocean: MeshInstance3D
var ocean_mat: ShaderMaterial
var fx: Fx
var sfx: Sfx
var crew: Crew
var ai: AI
var air: Air
var terrain: Terrain
var squalls: Squalls           # rain squalls (scripts/squalls.gd)
var lights: Searchlights       # night searchlights (scripts/searchlights.gd)
var training: Training = null  # the guided training battle (scripts/training.gd), scenario "training"
var in_rain := false           # the player is inside a squall
var inshore_said := false      # the player is close under the land (called once)
var inshore_t := -999.0
var was_holding := false       # the player held the target at the last visibility pass
var held_tgt: Ship = null
var island_lost_t := -999.0
var rain_said := -99.0
var support: Array = []        # support ship types bought with reputation for this battle
var tally := {}                # what the player's ship and officers did, for the career (see Career.apply_battle)
var pause_uses := 0
var _spent := 0
var hud
## Camera: x/z where it looks, h height now, th wanted height. focus = "player" or "target" (the
## ship it tracks); free = true after the player drags the view, until Esc or a view button.
var camst := {"x": 0.0, "z": 0.0, "h": 420.0, "th": 420.0, "ox": 0.0, "oz": 0.0, "salvo": null, "hold": 0.0, "impact": null, "focus": "player", "free": false,
	"yaw": 0.0, "tilt": 0.0, "cine": false, "cine_yaw": 0.0, "cine_elev": 9.0, "cine_zoom": 1.0, "cine_hand_t": -99.0}
const VIEWS := {"close": 160.0, "ship": 420.0, "wide": 2200.0, "tac": 9000.0}
const FOV := 32.0


func _ready() -> void:
	I = self
	randomize()
	_build_world()
	sfx = Sfx.new()
	sfx.B = self
	add_child(sfx)
	crew = Crew.new()
	crew.B = self
	add_child(crew)
	ai = AI.new()
	ai.B = self
	air = Air.new()
	air.B = self
	add_child(air)
	terrain = Terrain.new()
	add_child(terrain)
	squalls = Squalls.new()
	squalls.B = self
	add_child(squalls)
	lights = Searchlights.new()
	lights.B = self
	add_child(lights)
	hud = load("res://scripts/hud.gd").new()
	add_child(hud)
	scenario = Game.start_scenario
	Game.graphics_changed.connect(apply_quality)
	apply_quality()
	new_game()
	if Game.pending_load >= 0:
		var d := Game.load_slot(Game.pending_load)
		Game.pending_load = -1
		if not d.is_empty():
			load_state(d)
	_test_args()


## Quality preset from the settings: shadows, glow, particle density, PYROLUX.
func apply_quality() -> void:
	var q: Dictionary = Game.quality_params()
	if sun:
		sun.shadow_enabled = q.shadows
	if env:
		env.glow_enabled = q.glow
	if fx:
		fx.density = q.particles
		fx.use_pyro = Game.settings.pyro and fx.has_pyro()
	if hud and hud.btn.has("pyro"):
		hud.btn.pyro.set_pressed_no_signal(fx.use_pyro)


# ---------- test options (used when running from the command line) ----------
# godot --path . -- --weather=clear --start --close=2500 --run=60 --shot=out.png --quit
var _test := {}
var _dbg := {}
var _sec_msg_t := -99.0

func _test_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=")
		_test[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if _test.has("seed"):
		seed(int(_test.seed))   # repeatable battles for recording
	if _test.has("scenario"):
		set_scenario(_test.scenario)
	if _test.has("load"):
		var d := Game.load_slot(int(_test.load))
		if d.is_empty():
			print("slot empty")
		else:
			load_state(d)
			set_speed(1.0)
			print("loaded slot ", _test.load, " t=", t)
	if _test.has("weather"):
		weather = _test.weather
		apply_weather()
		_setup_squalls()     # the squalls were made for the scenario's own weather
	if _test.has("auto"):
		autopilot = true
	if _test.has("nofollow"):
		follow = false
	if _test.has("aim"):
		aim_mode = _test.aim
	if _test.has("close"):
		# move the enemy closer for testing: the whole force slides in along its bearing until the
		# nearest ship is this far off, keeping its formation
		var near: Ship = null
		for s in ships:
			if s.team != player.team and (near == null or player.range_to(s) < player.range_to(near)):
				near = s
		if near != null:
			var b := player.bearing_to(near.x, near.z)
			var shift := player.range_to(near) - float(_test.close)
			for s in ships:
				if s.team != player.team:
					s.x -= sin(b) * shift
					s.z += cos(b) * shift
	if _test.has("meet"):
		# the other way round: our ships slide in towards the nearest enemy until it is this far
		# off (for scenes where the enemy must stay where it is, e.g. barges under the coast)
		var nearm: Ship = null
		for s in ships:
			if s.team != player.team and (nearm == null or player.range_to(s) < player.range_to(nearm)):
				nearm = s
		if nearm != null:
			var bm := player.bearing_to(nearm.x, nearm.z)
			var sm := player.range_to(nearm) - float(_test.meet)
			# never on to the reef: stop short where the whole group has deep water
			while sm > 0.0:
				var wet := true
				for s in ships:
					if s.team == player.team and terrain.height_at(s.x + sin(bm) * sm, s.z - cos(bm) * sm) > -8.0:
						wet = false
				if wet:
					break
				sm -= 100.0
			sm = maxf(sm, 0.0)
			for s in ships:
				if s.team == player.team and not s.T.get("ground", false):
					s.x += sin(bm) * sm
					s.z -= cos(bm) * sm
					s.h = bm
	if _test.has("start"):
		hud.brief.visible = false
		begin()
		if _test.has("fire"):
			player.fire = true
	if _test.has("view"):
		set_view(_test.view)
		camst.h = camst.th
	if _test.has("height"):
		camst.th = float(_test.height)
		camst.h = camst.th
	# recording: paint scheme and the cinematic camera's framing
	if _test.has("scheme"):
		set_scheme(_test.scheme)
	if _test.has("cinezoom"):
		camst.cine_zoom = float(_test.cinezoom)
	if _test.has("cineelev"):
		camst.cine_elev = float(_test.cineelev)
	if _test.has("cineyaw"):
		camst.cine_yaw = focus_ship().h + deg_to_rad(float(_test.cineyaw))
		camst.cine_hand_t = -99.0
	if _test.has("cam"):
		if _test.cam == "shore":
			# test: look at the first shore target
			for o in ships:
				if o.T.get("ground", false):
					player.target = o
					break
			set_focus("target")
		else:
			set_focus(_test.cam)
		var fs := focus_ship()
		camst.x = fs.x; camst.z = fs.z
	if _test.has("order"):
		# test: give every ship in company an order at t=20
		after(20.0, func():
			var mates := []
			for o in ships:
				if o.team == player.team and o != player and o.alive and o.role() in ["warship", "pt"]:
					mates.append(o)
			if not mates.is_empty():
				hud._give_order(mates, _test.order))
	if _test.has("view") or _test.has("height"):
		# the battle setup picks its own view; put the asked-for one back a moment in
		after(0.3, func():
			if _test.has("view"):
				set_view(_test.view)
			if _test.has("height"):
				camst.th = float(_test.height)
			camst.h = camst.th)
	if _test.has("crewgrid"):
		var cg: PackedStringArray = String(_test.crewgrid).split(",")
		crew.grid_png(cg[0], cg[1])
		get_tree().quit()
		return
	if _test.has("crewcheck"):
		# test: every ship class's deck grid and crew run (scripts/crew.gd clip_check)
		crew.clip_check()
		get_tree().quit()
		return
	if _test.has("rtsfire"):
		# recording: --rtsfire=T: the selected ships are told to fire at the nearest enemy at T s
		after(float(_test.rtsfire), func():
			var best: Ship = null
			for o in ships:
				if o.team != player.team and o.alive and (best == null or player.range_to(o) < player.range_to(best)):
					best = o
			if best != null and not hud.sel.is_empty():
				hud._target_order(best))
	if _test.has("rtsselect"):
		# recording: --rtsselect=T selects every ship in company at T s
		after(float(_test.rtsselect), func(): hud.sel = hud._mates())
	if _test.has("rtsmove"):
		# test: --rtsmove=T,DX,DZ[,DX2,DZ2]: at T s select every ship in company and send it DX,DZ m
		# from the player (a click), or along a line to DX2,DZ2 (a drag); --rtstarget also names the
		# nearest enemy as their target
		var rv: PackedStringArray = String(_test.rtsmove).split(",")
		after(float(rv[0]), func():
			hud.sel = hud._mates()
			if hud.sel.is_empty():
				return
			var b := Vector2(player.x + float(rv[1]), player.z + float(rv[2]))
			if _test.has("rtsnear"):
				# --rtsnear=D: the spot D m short of the nearest enemy, on our side of it
				var ne: Ship = null
				for o in ships:
					if o.team != player.team and o.alive and (ne == null or player.range_to(o) < player.range_to(ne)):
						ne = o
				if ne != null:
					var away := (Vector2(player.x, player.z) - Vector2(ne.x, ne.z)).normalized()
					b = Vector2(ne.x, ne.z) + away * float(_test.rtsnear)
			if rv.size() >= 5:
				hud.order_at(b, Vector2(player.x + float(rv[3]), player.z + float(rv[4])))
			else:
				hud.order_at(null, b)
			if _test.has("rtstarget"):
				var best: Ship = null
				for o in ships:
					if o.team != player.team and o.alive and (best == null or player.range_to(o) < player.range_to(best)):
						best = o
				if best != null:
					hud._target_order(best))
	if _test.has("hitme"):
		# test: --hitme=T,bomb|torp,N[,GAP[,Ship_Name]]: from T s, N bombs (Helldiver size) or
		# aerial torpedoes hit the ship (default the player), GAP s apart (default 8)
		var hv: PackedStringArray = String(_test.hitme).split(",")
		var ht0 := float(hv[0])
		var hk: String = hv[1] if hv.size() > 1 else "bomb"
		var hn := int(hv[2]) if hv.size() > 2 else 3
		var hg := float(hv[3]) if hv.size() > 3 else 8.0
		var ht: Ship = player
		if hv.size() > 4:
			for o in ships:
				if o.ship_name == hv[4].replace("_", " "):
					ht = o
		for j in hn:
			after(ht0 + j * hg, func():
				if not ht.alive:
					return
				var lx := randf_range(-ht.T.L * 0.4, ht.T.L * 0.4)
				var lz := randf_range(-ht.T.B * 0.3, ht.T.B * 0.3)
				var w := ht.to_world_xz(lx, lz)
				if hk == "torp":
					fx.boom(w.x, 2.0, w.y, true)
					fx.shell_splash(w.x, w.y, 2.6)
					damage(ht, lx, 1.0 if randf() < 0.5 else -1.0, 1.0, "torpedo", null)
				else:
					fx.boom(w.x, 8.0, w.y, false)
					damage(ht, lx, lz, 5.0, "bomb", null)
				sfx.play("bomb", w, cam.position, 1.0))
	if _test.has("afhit"):
		# recording: --afhit=T[,N]: a heavy bombardment walks down the airfield from T s; after N
		# hits (default 14) it is wrecked
		var av: PackedStringArray = String(_test.afhit).split(",")
		var at0 := float(av[0])
		var an := int(av[1]) if av.size() > 1 else 14
		for o in ships:
			if o.type_id == "airfield":
				var af: Ship = o
				for j in an:
					after(at0 + j * 0.45 + randf_range(0.0, 0.25), func():
						if not af.alive:
							return
						var lx: float = lerpf(-420.0, 420.0, float(j) / maxf(1.0, an - 1)) + randf_range(-40.0, 40.0)
						var w: Vector2 = af.to_world_xz(lx, randf_range(-30.0, 110.0))
						var gy: float = terrain.height_at(w.x, w.y)
						fx.boom(w.x, gy + 3.0, w.y, j % 3 == 0)
						fx.debris(w.x, gy + 3.0, w.y, 12, 22.0)
						fx.hit_smoke(w.x, gy + 4.0, w.y, true)
						sfx.play("boom", w, cam.position, 1.2)
						if j == an - 1:
							af.crew = 0)
				break
	if _test.has("run"):
		# fast-forward the simulation before the first frame
		var n := int(float(_test.run) / 0.05)
		for i in n:
			if player.target == null:
				for s in ships:
					if not s.is_player and player.contact(s):
						player.target = s
			if _test.has("fire") and aim_mode == "auto":
				player.fire = true
			if _test.has("strike") and i == 400:
				order_strike()
				order_cap()
			if _test.has("airorders"):
				_test_air_orders(i)
			if _test.has("splashtest") and i == n - int(float(_test.get("splashat", "2.5")) / 0.05):
				# test: a 5-inch, an 8-inch and a 16-inch shell splash off the player's beam
				for k in 6:
					var sp: Vector2 = player.to_world_xz(-150.0 + (k % 3) * 150.0, 200.0 if k < 3 else -200.0)
					fx.shell_splash(sp.x, sp.y, [1.0, 1.7, 2.6][k % 3])
			if aim_mode == "manual" and player.target:
				# aim at the lead point, click every 3 seconds
				var tg: Ship = player.target
				var tf := player.tof_for(player.range_to(tg))
				var fv := U.fwd(tg.h)
				mouse_w = Vector2(tg.x + fv.x * tg.v * tf, tg.z + fv.y * tg.v * tf)
				if i % 60 == 0:
					click_shot = {"aim": mouse_w, "salvo": true}
			_step(0.05)
			if training != null:
				training.tick(0.05, 0.05 * speed)
			if _test.has("trace") and i % 300 == 0:
				var line := "t=%d " % t
				for hs in ships:
					line += "| %s %s R=%d crew=%d fl=%d %s " % [hs.ship_name, hs.ai_state, int(player.range_to(hs)), hs.crew, int(hs.flood), "" if hs.alive else ("ESC" if hs.escaped else "SUNK")]
					if not terrain.islands.is_empty() and hs != player and hs.alive:
						line += "shore=%d rdr=%.2f %s%s " % [int(terrain.shore_dist(hs.x, hs.z)), radar_clutter(hs), "S" if player.vis.get(hs.ship_name, false) else "-", "R" if player.radar.get(hs.ship_name, false) else "-"]
				print(line)
		var fs0 := focus_ship()
		camst.x = fs0.x; camst.z = fs0.z
		_update_camera(1.0)   # snap the camera to its framing before the first frame
		if _test.has("save"):
			Game.save_slot(int(_test.save), save_state())
			print("saved slot ", _test.save, " at t=", t)
		print("debug ", _dbg)
		print("tally kills=", tally.kills, " gun=", tally.gun_kills, " torp=", tally.torp_kills, " air=", tally.air_kills, " list=", tally.kill_list, " torps_seen=", tally.torps_seen, " hits=", tally.hits, " fires_out=", tally.fires_out, " sorties=", tally.sorties, " air_hits=", tally.get("air_hits", 0))
		print("ran ", _test.run, "s: t=", t, " player crew ", player.crew, " flood ", player.flood, " salvos ", stats.salvos, " hits ", stats.hits, " sunk ", stats.sunk, " particles ", fx.n, " ", fx.kind_counts())
		for s in ships:
			print("  ", s.ship_name, " alive=", s.alive, " crew=", s.crew, " flood=", int(s.flood), " fires=", s.fires.size(), " range=", int(player.range_to(s)), " vis=", player.vis.get(s.ship_name, false), " radar=", player.radar.get(s.ship_name, false))
		if _test.has("quit") and not _test.has("shot"):
			get_tree().quit()
	if _test.has("salvolive"):
		# recording: --salvolive=T,SIZE,N[,Ship_Name]: N shells straddle a ship T s into the clip
		var sv: PackedStringArray = String(_test.salvolive).split(",")
		var tt := float(sv[0])
		var ssz := float(sv[1]) if sv.size() > 1 else 2.6
		var nn := int(sv[2]) if sv.size() > 2 else 9
		var tn: String = sv[3].replace("_", " ") if sv.size() > 3 else ""
		after(tt, func():
			var tg: Ship = focus_ship()
			for o in ships:
				if o.ship_name == tn:
					tg = o
			for j in nn:
				var lx: float = randf_range(-tg.T.L * 0.5, tg.T.L * 0.5)
				var lz: float = (tg.T.B * 0.5 + randf_range(12.0, 70.0)) * (1.0 if j % 2 == 0 else -1.0)
				after(j * 0.07, func():
					var w := tg.to_world_xz(lx, lz)
					fx.shell_splash(w.x, w.y, ssz)
					sfx.play("splash", w, cam.position, 0.7)))
	if _test.has("crashlive"):
		# recording: --crashlive=T[,fate]: one of our planes in the air is shot down T s into the clip
		var cv: PackedStringArray = String(_test.crashlive).split(",")
		after(float(cv[0]), func():
			for q in air.sqs:
				if q.home == player and q.state in ["cap", "hold", "outbound"] and q.n > 1:
					air._kill_plane(q, cv[1] if cv.size() > 1 else "")
					break)
	if _test.has("lighton"):
		# recording: --lighton=T[,Ship_Name][,OFF]: a ship (the player if not named) opens her searchlights
		# T s into the clip and keeps them on, or douses them at OFF
		var lv: PackedStringArray = String(_test.lighton).split(",")
		var ln: String = lv[1].replace("_", " ") if lv.size() > 1 else player.ship_name
		for o in ships:
			if o.ship_name == ln:
				var who: Ship = o
				after(float(lv[0]), func():
					who.light_hold = true
					lights.switch(who, true))
				if lv.size() > 2:
					after(float(lv[2]), func():
						who.light_hold = false
						lights.switch(who, false))
	if _test.has("torpaim"):
		torp_aim = true
		if player.target:
			var ip: Array = player.torp_intercept(player.target, player.x, player.z)
			player.h = player.bearing_to(ip[0].x, ip[0].y) - deg_to_rad(float(_test.torpaim))
			mouse_w = ip[0]
	if _test.has("train"):
		hud.brief.visible = false
		player.h = 0.0
		for m in player.mounts:
			m.ang = deg_to_rad(float(_test.train))
	if _test.has("rot"):
		# test: player camera turned and tilted (--rot=YAW_DEG,TILT_DEG)
		var rp: PackedStringArray = String(_test.rot).split(",")
		camst.yaw = deg_to_rad(float(rp[0]))
		camst.tilt = float(rp[1]) if rp.size() > 1 else 0.0
	if _test.has("camisland") and not terrain.islands.is_empty():
		# recording: --camisland=N centres the camera on island N (with --height / --tilt)
		var isl: Dictionary = terrain.islands[clampi(int(_test.camisland), 0, terrain.islands.size() - 1)]
		camst.free = true
		camst.ox = float(isl.x); camst.oz = float(isl.z)
		if _test.has("cambeach") and isl.has("map"):
			# --cambeach: on the landing beach instead of the window centre
			var bm: Dictionary = IslandMaps.MAPS[isl.map]
			camst.ox += float(bm.beach[0]); camst.oz += float(bm.beach[1])
		if _test.has("camat"):
			# --camat=DX,DZ: metres east / south of the island window's centre (aim at a landmark)
			var ca: PackedStringArray = String(_test.camat).split(",")
			camst.ox = float(isl.x) + float(ca[0]); camst.oz = float(isl.z) + (float(ca[1]) if ca.size() > 1 else 0.0)
		camst.x = camst.ox; camst.z = camst.oz
	if _test.has("nohud"):
		hud.visible = false
	if _test.has("hudmarks"):
		# recording: only the markers drawn on the sea (orders, selection), no panels
		for c in hud.root.get_children():
			c.visible = c == hud.overlay
	if _test.has("pause"):
		hud.open_pause()
	if _test.has("shot"):
		_shoot.call_deferred()


func _shoot() -> void:
	for i in int(_test.get("frames", "30")):
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(_test.shot)
	print("saved ", _test.shot)
	if _test.has("quit"):
		get_tree().quit()


func _build_world() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)
	fill = DirectionalLight3D.new()
	fill.shadow_enabled = false
	fill.visible = false
	add_child(fill)
	cam = Camera3D.new()
	cam.fov = FOV
	add_child(cam)
	cam.make_current()
	ocean = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	ocean.mesh = pm
	ocean_mat = ShaderMaterial.new()
	ocean_mat.shader = load("res://shaders/ocean.gdshader")
	ocean_mat.set_shader_parameter("foam_tex", load("res://assets/textures/boujie/foam_2.png"))
	ocean_mat.set_shader_parameter("detail_tex", load("res://assets/textures/boujie/ocean_albedo_2.png"))
	ocean.material_override = ocean_mat
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ocean)
	fx = Fx.new()
	fx.billboard = true    # smoke and flashes face the camera in the tilted and cinematic views too
	add_child(fx)


func apply_weather() -> void:
	var W: Dictionary = Data.WEATHER[weather]
	env.background_color = W.sky
	env.ambient_light_color = W.sky.lerp(Color(1, 1, 1), 0.3)
	env.ambient_light_energy = W.ambient
	env.fog_light_color = W.fog
	sun.light_color = W.sun
	sun.light_energy = W.sun_energy
	var d: Vector3 = W.sun_dir.normalized()
	sun.look_at_from_position(Vector3.ZERO, d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)
	ocean_mat.set_shader_parameter("deep_color", W.deep)
	ocean_mat.set_shader_parameter("shallow_color", W.shallow)
	ocean_mat.set_shader_parameter("chop", W.chop)
	ocean_mat.set_shader_parameter("spec", W.spec)
	fx.set_lit(W.lit)


# =====================================================================
# setup
# =====================================================================

func new_game() -> void:
	for s in ships:
		s.queue_free()
	ships.clear(); shells.clear(); torps.clear(); smokes.clear(); stars.clear(); events.clear(); charges.clear(); wrecks.clear()
	squalls.clear()
	lights.clear()
	in_rain = false
	fx.clear()
	t = 0.0; salvo_n = 0; over = ""; shake = 0.0; started = false
	set_meta("settled", false)
	click_shot = null
	_hit_msg_t.clear()
	_pending.clear()
	_torp_warn_t = -99.0
	_under_msg = false
	stats = {"salvos": 0, "shells": 0, "hits": 0, "torps": 0, "torp_hits": 0, "sunk": [], "escaped": [], "start_crew": 0, "rescued": 0}
	log_lines.clear()
	tally = {"salvos": 0, "hits": 0, "torps": 0, "torp_hits": 0, "kills": 0, "combat_min": 0.0, "underway_min": 0.0, "fires_out": 0, "holes_fixed": 0, "contacts": 0,
		"damage_done": 0.0, "sorties": 0, "air_hits": 0, "air_kills": 0, "big_kill": false, "took_command": 0,
		"gun_kills": 0, "torp_kills": 0, "kill_list": [], "torps_seen": 0, "torp_hits_taken": 0, "aa_kills": 0, "night": false}
	pause_uses = 0
	combat_t = -1.0
	ai.reset()
	air.reset()
	terrain.setup([])
	_spent = 0
	for tid in support:
		for it in Missions.SUPPORT:
			if it[0] == tid:
				_spent += it[2]
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if not Game.mission.is_empty() and Game.mission.has("plan"):
		weather = Game.mission.get("weather", weather)
		Missions.build(self, Game.mission.plan, ship_choice)
		scenario = "campaign"
	else:
		match scenario:
			"training":
				if training == null:
					training = Training.new()
					add_child(training)
				training.setup(self)
			"escort":
				Missions.build(self, Missions.convoy_escort(rng), ship_choice)
			"bombard":
				Missions.build(self, Missions.shore_bombardment(rng, String(_test.get("island", Missions.zone_island(String(Game.mission.get("zone", "")), Missions.BOMBARD_ISLANDS)))), ship_choice)
			"rescue":
				Missions.build(self, Missions.rescue(rng, String(_test.get("island", Missions.zone_island(String(Game.mission.get("zone", "")), Missions.RESCUE_ISLANDS)))), ship_choice)
			"barges":
				_setup_barges()
			"convoy":
				_setup_convoy()
			"cruisers":
				_setup_cruisers()
			"bbs":
				_setup_bbs()
			"duel":
				_setup_duel()
			"ddcv":
				_setup_ddcv()
			"fleet":
				_setup_fleet()
			"carriers":
				_setup_carriers()
			"subpatrol":
				_setup_subpatrol()
			"subhunt":
				_setup_subhunt()
			_:
				_setup_dd()
	if scenario != "training" and training != null:
		training.clear()
		training.queue_free()
		training = null
	player.is_player = true
	player.leader_flag = true
	_apply_career_ship()
	_add_support()
	for s in ships:
		air.setup_ship(s)
	if scenario == "ddcv":
		air.clear_team("ijn")
	if not brief.has("level"):
		var et := []
		for s in ships:
			if s.team != player.team:
				et.append(s.type_id)
		var th := Missions.threat(et, weather)
		brief.level = th[0]
	stats.start_crew = player.crew
	player.target = null
	camst.x = player.x; camst.z = player.z; camst.ox = 0.0; camst.oz = 0.0; camst.salvo = null
	camst.focus = "player"; camst.free = false
	set_view("close" if player.T.L < 40.0 else "ship")
	if player.T.L > 150.0:
		camst.th = maxf(VIEWS.ship, player.T.L * 3.2)
	camst.h = camst.th
	apply_weather()
	_setup_squalls()
	set_speed(1.0)
	update_visibility()
	hud.on_new_game()


## Destroyer action: USS O'Bannon against two Kageros coming down from the northeast.
func _setup_dd() -> void:
	var choices := [["fletcher", "USS O'Bannon (Fletcher)"], ["benson", "USS Laffey (Benson)"], ["mahan", "USS Cushing (Mahan)"]]
	var pc := _pick(choices)
	player = _add_ship(pc[0], "us", pc[1].split(" (")[0], 0.0, 0.0, deg_to_rad(10.0), 25.0)
	player.tele = 4
	var brg := deg_to_rad(45.0 + randf_range(-12.0, 12.0))
	var dist := randf_range(11500.0, 13000.0)
	var ex := sin(brg) * dist
	var ez := -cos(brg) * dist
	var eh := deg_to_rad(225.0 + randf_range(-10.0, 10.0))
	var a := _add_ship("kagero", "ijn", "Amagiri", ex, ez, eh, 30.0)
	var f := U.fwd(eh)
	var b := _add_ship("kagero", "ijn", "Hagikaze", ex - f.x * 600.0 + cos(eh) * 250.0, ez - f.y * 600.0 + sin(eh) * 250.0, eh, 30.0)
	for e in [a, b]:
		e.tele = 5
		e.objective = true
		e.group = "DesDiv 11"
	a.leader_flag = true
	b.fstation = Vector2(-600.0, 250.0)
	a.side = 1.0; b.side = -1.0
	report = {"x": ex + randf_range(-900, 900), "z": ez + randf_range(-900, 900), "h": eh + deg_to_rad(randf_range(-8, 8)), "v": 30.0 * Data.KN, "r": 2500.0, "t": 0.0, "active": true}
	brief = {"title": "Intercept the Tokyo Express", "threat": "High (night action; Japanese crews are trained for it)" if weather == "night" else "Moderate", "ships": choices,
		"text": "Coastwatchers report two Japanese destroyers bearing %s from you, about %s away, steering %s at high speed. Expect Kagero-class ships armed with Long Lance torpedoes that outrange ours.\n\nYou command %s, a %s with 5-inch guns, torpedoes and radar. Find the enemy, stop the run, and bring your ship home." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(report.h), player.ship_name, player.T.name]}


## Three PT boats (you and two others) hunt a night barge run.
func _setup_pt_section(name0: String) -> void:
	player = _add_ship("pt_elco", "us", name0, 0.0, 0.0, deg_to_rad(15.0), 10.0)
	player.tele = 2
	var n := int(name0.substr(3))
	var offs := [Vector2(-70.0, -55.0), Vector2(-70.0, 55.0)]
	for i in 2:
		var o: Vector2 = offs[i]
		var w := player.to_world_xz(o.x, o.y)
		var f := _add_ship("pt_elco", "us", "PT-%d" % (n + i + 1), w.x, w.y, player.h, 10.0)
		f.station = o
		f.tele = 2
		f.side = -1.0 if i == 0 else 1.0


## Solomons coasts the barge traffic crept along (New Georgia, Guadalcanal, Bougainville).
const BARGE_ISLANDS := ["munda", "tulagi", "bougainville"]

func _setup_barges() -> void:
	_setup_pt_section("PT-131")
	# a column of Daihatsu barges creeping along a real coast, two of them gun barges
	var brg := deg_to_rad(40.0 + randf_range(-15.0, 15.0))
	var dist := randf_range(4200.0, 5200.0)
	var cx := sin(brg) * dist
	var cz := -cos(brg) * dist
	var ch := deg_to_rad(265.0 + randf_range(-10.0, 10.0))
	var hug := 0.0
	var where := ""
	var iid: String = String(_test.get("island", BARGE_ISLANDS[randi() % BARGE_ISLANDS.size()]))
	if not _test.has("opensea") and IslandMaps.MAPS.has(iid):
		var fr := Missions.island_frame(iid, 6500.0)
		terrain.setup([{"map": iid, "x": fr.cx, "z": fr.cz}])
		var spot := _coast_spot(fr.h, 4000.0, 6000.0)
		if spot.is_empty():
			terrain.setup([])
		else:
			cx = spot.x; cz = spot.z; ch = spot.h
			hug = BARGE_HUG
			where = String(fr.meta.name)
			player.h = U.bearing(0, 0, cx, cz) - deg_to_rad(20.0)
			for s in ships:
				if s != player:
					var w := player.to_world_xz(s.station.x, s.station.y)
					s.x = w.x; s.z = w.y; s.h = player.h
	var f := U.fwd(ch)
	var kinds := ["daihatsu_gun", "daihatsu", "daihatsu", "daihatsu", "daihatsu", "daihatsu_gun"]
	for i in kinds.size():
		var back := i * 140.0
		var side := (60.0 if i % 2 == 0 else -60.0)
		var x := cx - f.x * back + cos(ch) * side
		var z := cz - f.y * back + sin(ch) * side
		var b := _add_ship(kinds[i], "ijn", "Barge %d" % (i + 1), x, z, ch, 7.0)
		b.objective = kinds[i] == "daihatsu"
		b.route_h = ch
		b.tele = 2
		b.dest_dist = 9000.0
		b.side = 1.0 if i % 2 == 0 else -1.0
		b.hug = hug
	report = {"x": cx + randf_range(-500, 500), "z": cz + randf_range(-500, 500), "h": ch, "v": 7.0 * Data.KN, "r": 1500.0, "t": 0.0, "active": true}
	brief = {"title": "Barge hunt", "threat": "Low to moderate (gun barges in the column)",
		"text": ("Off %s. " % where if where != "" else "") + "A coastwatcher reports a string of enemy landing barges bearing %s, about %s away, creeping along the coast on course %s at about 7 knots with supplies for the garrison.\n\nYou lead a section of three Elco PT boats: you in %s, with PT-132 and PT-133 following. Your torpedoes run too deep for barges, so this is a gun fight: close in quietly, then rake them with 40 mm, 37 mm, 20 mm and .50 calibre fire. Watch the gun barges, they shoot back. Sink the supply barges before they reach the beach." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(ch), player.ship_name]
			+ ("\n\nThey keep close under the land, where our radar loses them in the echo off the coast. Use your eyes, and look along the shoreline." if hug > 0.0 else "")}


const BARGE_HUG := 350.0   # barges creep this far off the beach

## A place in the water BARGE_HUG-ish off the coast, between r0 and r1 from us and roughly ahead
## (bearing `ahead`), with the coast's line there as the course: {x, z, h}, or {} if none.
func _coast_spot(ahead: float, r0: float, r1: float) -> Dictionary:
	var best := {}
	var best_score := 1e9
	for i in 72:
		var b := ahead + deg_to_rad(-110.0 + i * (220.0 / 71.0))
		for r in [r0, (r0 + r1) * 0.5, r1]:
			var x: float = sin(b) * r
			var z: float = -cos(b) * r
			var d := terrain.shore_dist(x, z)
			if d < 200.0 or d > 700.0 or terrain.height_at(x, z) > -3.0:
				continue
			# the coast's line here, and enough clear sea along it for the run
			var e := 300.0
			var gx := terrain.shore_dist(x + e, z) - terrain.shore_dist(x - e, z)
			var gz := terrain.shore_dist(x, z + e) - terrain.shore_dist(x, z - e)
			if absf(gx) + absf(gz) < 1.0:
				continue
			var h := atan2(gx, -gz) + PI / 2.0 * (1.0 if randf() < 0.5 else -1.0)
			var fv := U.fwd(h)
			var ok := true
			for k in [-700.0, 400.0, 900.0]:
				if terrain.height_at(x + fv.x * k, z + fv.y * k) > -1.5:
					ok = false
			if not ok:
				continue
			var score := absf(d - BARGE_HUG) + absf(U.ang_d(ahead, b)) * 300.0 + randf() * 400.0
			if score < best_score:
				best_score = score
				best = {"x": x, "z": z, "h": h}
	return best


func _setup_convoy() -> void:
	_setup_pt_section("PT-155")
	# two cargo ships and a tanker with a destroyer escort, heading west
	var brg := deg_to_rad(35.0 + randf_range(-15.0, 15.0))
	var dist := randf_range(6500.0, 7500.0)
	var cx := sin(brg) * dist
	var cz := -cos(brg) * dist
	var ch := deg_to_rad(260.0 + randf_range(-10.0, 10.0))
	var f := U.fwd(ch)
	var r := Vector2(cos(ch), sin(ch))
	var plan := [["cargo_maru", "Nichiyo Maru", 0.0, 0.0], ["tanker_maru", "Hokko Maru", -450.0, 0.0], ["cargo_maru", "Toyo Maru", -900.0, 0.0]]
	for it in plan:
		var x: float = cx + f.x * it[2] + r.x * it[3]
		var z: float = cz + f.y * it[2] + r.y * it[3]
		var m := _add_ship(it[0], "ijn", it[1], x, z, ch, 9.0)
		m.objective = true
		m.route_h = ch
		m.tele = 2
		m.dest_dist = 12000.0
	var ex: float = cx + f.x * 900.0 + r.x * 700.0
	var ez: float = cz + f.y * 900.0 + r.y * 700.0
	var esc := _add_ship("kagero", "ijn", "Hamakaze", ex, ez, ch, 12.0)
	esc.route_h = ch
	esc.tele = 2
	esc.side = 1.0
	esc.escort_group = "convoy"
	report = {"x": cx + randf_range(-700, 700), "z": cz + randf_range(-700, 700), "h": ch, "v": 9.0 * Data.KN, "r": 2000.0, "t": 0.0, "active": true}
	brief = {"title": "Convoy attack", "threat": "High (a destroyer escort)",
		"text": "Search radar has a small convoy bearing %s, about %s away, course %s at 9 knots: two cargo ships and a tanker, with one Kagero-class destroyer screening them.\n\nYou lead three Elco PT boats from %s. Each boat carries four Mark 13 torpedoes that fire straight ahead, so you aim the whole boat: get inside about 2,000 yards, point at the target and press T. Then turn away and lay smoke before the destroyer finds you. Sink the merchant ships." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(ch), player.ship_name]}


## In a campaign the player's ship carries its crew and unrepaired damage from the last battle,
## and its refits (radar, torpedo fixes...).
func _apply_career_ship() -> void:
	if not Game.campaign_active():
		return
	var cs: Dictionary = Career.ship(Game.career)
	if cs.is_empty() or cs.type != player.type_id:
		return
	player.ship_name = cs.name
	player.name = cs.name.replace(" ", "_").replace("'", "")
	# never start a battle with an empty ship (a stale record from a lost ship, say)
	player.crew = mini(player.crew, maxi(int(cs.crew), int(player.T.crew * 0.25)))
	for m in player.modules:
		if cs.damage.has(m.label):
			m.hp = minf(m.hp, float(cs.damage[m.label]))
			if m.ref != null:
				m.ref.hp = m.hp
	if Career.mod("radar") > 0.0:
		player.T = player.T.duplicate()
		player.T.radar = player.T.radar * (1.0 + Career.mod("radar")) if player.T.radar > 0.0 else 5000.0
	if Career.mod("torp_dud") > 0.0 and not player.T.torp.is_empty():
		player.T = player.T.duplicate()
		player.T.torp = player.T.torp.duplicate()
		player.T.torp.dud = player.T.torp.dud * (1.0 - Career.mod("torp_dud"))
	show_lead = Career.DIFFICULTY.get(Game.career.difficulty, Career.DIFFICULTY.officer).lead
	magazine = Game.career.get("magazine", "historical")


## Save the player's ship state for the campaign after a battle.
func _store_career_ship() -> void:
	if not Game.campaign_active():
		return
	var cs: Dictionary = Career.ship(Game.career)
	if cs.is_empty() or cs.type != player.type_id:
		return
	cs.crew = player.crew if player.alive else 0
	var dmg := {}
	for m in player.modules:
		if m.hp < m.max - 0.01:
			dmg[m.label] = m.hp
	cs.damage = dmg
	cs.flood = player.flood / maxf(1.0, player.flood_cap()) if player.alive else 1.0


## Support ships bought with reputation take station astern of the player's group.
func _add_support() -> void:
	var n := 0
	for sh in ships:
		if sh.team == player.team and sh.group == player.group and sh != player:
			n += 1
	var i := 0
	for tid in support:
		i += 1
		var back := 600.0 + (n + i) * 700.0
		var side := (300.0 if i % 2 == 0 else -300.0) * (1 + i / 2)
		var w := player.to_world_xz(-back, side)
		var sh := _add_ship(tid, player.team, _support_name(tid, i), w.x, w.y, player.h, player.v / Data.KN)
		sh.group = player.group if player.group != "" else "TF"
		if player.group == "":
			player.group = "TF"
		sh.fstation = Vector2(-back, side)
		sh.tele = player.tele
		sh.side = 1.0 if i % 2 == 0 else -1.0


const SUPPORT_NAMES := {"fletcher": ["USS Converse", "USS Spence", "USS Thatcher", "USS Claxton"], "benson": ["USS Farenholt", "USS Buchanan", "USS Lansdowne"], "mahan": ["USS Cassin", "USS Shaw", "USS Reid"],
	"buckley": ["USS Reuben James", "USS Fogg"], "atlanta": ["USS Juneau", "USS San Juan"], "cleveland": ["USS Denver", "USS Montpelier"], "brooklyn": ["USS Boise", "USS St. Louis"],
	"northampton": ["USS Chicago", "USS Louisville"], "new_orleans": ["USS Minneapolis", "USS San Francisco"], "baltimore": ["USS Boston", "USS Quincy"],
	"north_carolina": ["USS North Carolina"], "south_dakota": ["USS Indiana", "USS Alabama"], "iowa": ["USS New Jersey", "USS Missouri"], "texas": ["USS Texas"],
	"casablanca": ["USS Kitkun Bay", "USS White Plains"], "independence": ["USS Princeton", "USS Cowpens"], "yorktown": ["USS Hornet"], "essex": ["USS Lexington", "USS Bunker Hill"]}

func _support_name(tid: String, i: int) -> String:
	var names: Array = SUPPORT_NAMES.get(tid, ["USS Support"])
	var taken := []
	for sh in ships:
		taken.append(sh.ship_name)
	for nm in names:
		if not taken.has(nm):
			return nm
	return "%s (%d)" % [names[0], i]


## The player's ship for this mission: the chosen class if it is on the list, else the first.
func _pick(choices: Array) -> Array:
	for c in choices:
		if c[0] == ship_choice:
			return c
	return choices[0]


## Put a group of ships in formation: leader at (x, z) on course h; the others on stations behind.
## Returns the ships. stations = [(back, side), ...] in meters.
func _formation(plan: Array, team: String, group: String, x: float, z: float, h: float, kn: float, objective := false) -> Array:
	var f := U.fwd(h)
	var r := Vector2(cos(h), sin(h))
	var out := []
	for i in plan.size():
		var it: Array = plan[i]          # [type, name, back, side]
		var sx: float = x - f.x * it[2] + r.x * it[3]
		var sz: float = z - f.y * it[2] + r.y * it[3]
		var sh := _add_ship(it[0], team, it[1], sx, sz, h, kn)
		sh.group = group
		sh.fstation = Vector2(-it[2], it[3])
		sh.objective = objective
		sh.tele = 4
		sh.side = 1.0 if i % 2 == 0 else -1.0
		if i == 0:
			sh.leader_flag = true
		out.append(sh)
	return out


## Cruiser night action: a light cruiser and two destroyers against a Tokyo Express led by a Nagara.
func _setup_cruisers() -> void:
	var choices := [["cleveland", "USS Cleveland"], ["brooklyn", "USS Helena (Brooklyn)"], ["atlanta", "USS Atlanta"]]
	var pc := _pick(choices)
	var tf := _formation([[pc[0], pc[1].split(" (")[0], 0.0, 0.0], ["fletcher", "USS Nicholas", 700.0, 0.0], ["fletcher", "USS Radford", 1400.0, 0.0]],
		"us", "TF 18", 0.0, 0.0, deg_to_rad(340.0), 22.0)
	player = tf[0]
	var brg := deg_to_rad(20.0 + randf_range(-15.0, 15.0))
	var dist := randf_range(14000.0, 16000.0)
	var ex := sin(brg) * dist
	var ez := -cos(brg) * dist
	var eh := deg_to_rad(165.0 + randf_range(-10.0, 10.0))
	_formation([["nagara", "Jintsu", 0.0, 0.0], ["fubuki", "Amagiri", 800.0, -300.0], ["fubuki", "Hatsuyuki", 800.0, 300.0], ["kagero", "Yukikaze", 1500.0, -300.0], ["kagero", "Hamakaze", 1500.0, 300.0]],
		"ijn", "Tokyo Express", ex, ez, eh, 28.0, true)
	report = {"x": ex + randf_range(-1200, 1200), "z": ez + randf_range(-1200, 1200), "h": eh + deg_to_rad(randf_range(-10, 10)), "v": 28.0 * Data.KN, "r": 3500.0, "t": 0.0, "active": true}
	brief = {"title": "Cruiser night action", "escape_r": 24000.0, "threat": "High (a cruiser and four destroyers, all with Long Lance torpedoes)", "ships": choices,
		"text": "A PBY reports a Japanese cruiser and destroyers bearing %s, about %s away, steering %s at 28 knots: a Tokyo Express run bringing troops down the Slot.\n\nYou command %s with the destroyers Nicholas and Radford astern of you. Your consorts follow your lead and engage your target; right-click an enemy to point the whole group at it. Use your radar to open fire before they see you, and watch for torpedo wakes when the destroyers turn toward you." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(report.h), player.ship_name]}


## Battleship night action off Savo: Washington and South Dakota with four destroyers meet Kirishima's bombardment group.
func _setup_bbs() -> void:
	var choices := [["north_carolina", "USS Washington (North Carolina)"], ["south_dakota", "USS South Dakota"]]
	var pc := _pick(choices)
	var consort := "south_dakota" if pc[0] == "north_carolina" else "north_carolina"
	var cname := "USS South Dakota" if consort == "south_dakota" else "USS Washington"
	var tf := _formation([[pc[0], pc[1].split(" (")[0], 0.0, 0.0], [consort, cname, 900.0, 0.0],
		["fletcher", "USS Walke", -2500.0, -400.0], ["benson", "USS Benham", -2000.0, 400.0], ["benson", "USS Gwin", -1500.0, -400.0], ["mahan", "USS Preston", -1000.0, 400.0]],
		"us", "TF 64", 0.0, 0.0, deg_to_rad(300.0), 23.0)
	player = tf[0]
	var brg := deg_to_rad(330.0 + randf_range(-15.0, 15.0))
	var dist := randf_range(16000.0, 18000.0)
	var ex := sin(brg) * dist
	var ez := -cos(brg) * dist
	var eh := deg_to_rad(150.0 + randf_range(-10.0, 10.0))
	_formation([["kongo", "Kirishima", 0.0, 0.0], ["takao", "Atago", 900.0, -500.0], ["takao", "Takao", 900.0, 500.0], ["nagara", "Nagara", 1800.0, 0.0],
		["kagero", "Shirayuki", -1500.0, -700.0], ["fubuki", "Hatsuyuki", -1500.0, 700.0]], "ijn", "Bombardment Group", ex, ez, eh, 24.0, true)
	for sh in ships:
		if sh.team == "ijn" and sh.cls() == "dd":
			sh.objective = false
	report = {"x": ex + randf_range(-1500, 1500), "z": ez + randf_range(-1500, 1500), "h": eh + deg_to_rad(randf_range(-10, 10)), "v": 24.0 * Data.KN, "r": 4000.0, "t": 0.0, "active": true}
	brief = {"title": "Battleship night action", "escape_r": 28000.0, "threat": "Severe (a battleship, two heavy cruisers, a light cruiser and destroyers)", "ships": choices,
		"text": "Kirishima, with the heavy cruisers Atago and Takao and their escorts, is coming to bombard Henderson Field. She is reported bearing %s, about %s away, steering %s.\n\nYou command %s with %s astern and four destroyers screening ahead. Your 16-inch guns and radar fire control decide this fight: hold the range, let the screen draw the Long Lances, and put your salvos into the battleship. Sink or drive off Kirishima and the cruisers." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(report.h), player.ship_name, cname]}


## Battleship duel (test/trailer scenario, not in the menu): Washington against Kirishima, alone.
func _setup_duel() -> void:
	var tf := _formation([["north_carolina", "USS Washington", 0.0, 0.0]], "us", "TF 64", 0.0, 0.0, deg_to_rad(300.0), 23.0)
	player = tf[0]
	var dist := float(_test.get("duelrange", "11000"))
	var brg := deg_to_rad(330.0)
	_formation([["kongo", "Kirishima", 0.0, 0.0]], "ijn", "Bombardment Group", sin(brg) * dist, -cos(brg) * dist, deg_to_rad(200.0), 24.0, true)
	brief = {"title": "Battleship duel", "escape_r": 30000.0, "threat": "Severe (a battleship)", "ships": [["north_carolina", "USS Washington"]],
		"text": "Washington and Kirishima, gun to gun."}


## Destroyers against a carrier (test/trailer scenario, not in the menu): two Fletchers make a torpedo attack on Shokaku, whose planes are away.
func _setup_ddcv() -> void:
	var tf := _formation([["fletcher", "USS Johnston", 0.0, 0.0], ["fletcher", "USS Hoel", -300.0, -400.0]], "us", "Taffy 3 screen", 0.0, 0.0, deg_to_rad(60.0), 30.0)
	player = tf[0]
	var dist := float(_test.get("cvrange", "2600"))
	var brg := deg_to_rad(0.0)
	_formation([["shokaku", "Shokaku", 0.0, 0.0]], "ijn", "Carrier Division 5", sin(brg) * dist, -cos(brg) * dist, deg_to_rad(270.0), 22.0, true)
	if _test.has("torpat"):
		# filming: both destroyers launch at the carrier at the given time
		after(float(_test.torpat), func():
			for o in ships:
				if o.team == "us" and o.alive:
					var n := launch_torps(o, ships.filter(func(q): return q.team == "ijn")[0])
					if _test.has("trace"):
						print("  [%.1f] %s launches %d torpedoes" % [t, o.ship_name, n]))
	brief = {"title": "Torpedo attack", "escape_r": 30000.0, "threat": "Moderate (a carrier with her planes away)", "ships": [["fletcher", "USS Johnston"]],
		"text": "Two destroyers against a carrier. Close and fire torpedoes."}


## Daylight fleet action: a US task force with a fast battleship, cruisers and destroyers against Yamato's force.
func _setup_fleet() -> void:
	var choices := [["iowa", "USS Iowa"], ["south_dakota", "USS Massachusetts (South Dakota)"], ["north_carolina", "USS North Carolina"], ["baltimore", "USS Baltimore"]]
	var pc := _pick(choices)
	var tf := _formation([[pc[0], pc[1].split(" (")[0], 0.0, 0.0], ["baltimore", "USS Canberra", 1000.0, 0.0], ["cleveland", "USS Birmingham", 1900.0, 0.0],
		["fletcher", "USS Johnston", -2800.0, -900.0], ["fletcher", "USS Hoel", -2800.0, 900.0], ["fletcher", "USS Heermann", -2200.0, 0.0], ["benson", "USS Laffey", -1500.0, -1200.0]],
		"us", "TF 34", 0.0, 0.0, deg_to_rad(20.0), 22.0)
	player = tf[0]
	var brg := deg_to_rad(10.0 + randf_range(-15.0, 15.0))
	var dist := randf_range(20000.0, 23000.0)
	var ex := sin(brg) * dist
	var ez := -cos(brg) * dist
	var eh := deg_to_rad(190.0 + randf_range(-10.0, 10.0))
	_formation([["yamato", "Yamato", 0.0, 0.0], ["nagato", "Nagato", 1100.0, 0.0], ["kongo", "Kongo", 2200.0, 0.0], ["tone", "Tone", 1000.0, -2000.0], ["myoko", "Haguro", 1000.0, 2000.0],
		["kagero", "Nowaki", -2500.0, -1000.0], ["kagero", "Isokaze", -2500.0, 1000.0], ["akizuki", "Akizuki", -1800.0, 0.0], ["fubuki", "Uranami", 3300.0, 0.0]],
		"ijn", "First Striking Force", ex, ez, eh, 22.0, true)
	for sh in ships:
		if sh.team == "ijn" and sh.cls() == "dd":
			sh.objective = false
	report = {"x": ex + randf_range(-2000, 2000), "z": ez + randf_range(-2000, 2000), "h": eh + deg_to_rad(randf_range(-10, 10)), "v": 22.0 * Data.KN, "r": 5000.0, "t": 0.0, "active": true}
	brief = {"title": "Fleet action", "escape_r": 34000.0, "threat": "Extreme (Yamato, Nagato and Kongo with cruisers and destroyers)", "ships": choices,
		"text": "Scout planes report the Japanese main body bearing %s, about %s away, steering %s: the battleships Yamato, Nagato and Kongo, the cruisers Tone and Haguro, and a destroyer screen.\n\nYou command %s leading a cruiser and destroyer task force. Form your battle line, keep the destroyers out in front for torpedo runs, and concentrate on one battleship at a time. Expect a long fight: Yamato's 18-inch guns outrange yours." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(report.h), player.ship_name]}


## Carrier battle: a US carrier task group against a Japanese carrier division, 30 km apart.
func _setup_carriers() -> void:
	var choices := [["essex", "USS Essex"], ["yorktown", "USS Enterprise (Yorktown)"], ["independence", "USS Bataan (Independence)"]]
	var pc := _pick(choices)
	var tf := _formation([[pc[0], pc[1].split(" (")[0], 0.0, 0.0], ["cleveland", "USS Santa Fe", 1200.0, -1500.0], ["atlanta", "USS San Diego", 1200.0, 1500.0],
		["fletcher", "USS Dewey", -2200.0, -1000.0], ["fletcher", "USS Hull", -2200.0, 1000.0], ["fletcher", "USS Monaghan", -2600.0, 0.0]],
		"us", "TG 58.1", 0.0, 0.0, deg_to_rad(90.0), 20.0)
	player = tf[0]
	var brg := deg_to_rad(300.0 + randf_range(-20.0, 20.0))
	var dist := randf_range(30000.0, 34000.0)
	var ex := sin(brg) * dist
	var ez := -cos(brg) * dist
	var eh := deg_to_rad(80.0 + randf_range(-15.0, 15.0))
	_formation([["shokaku", "Shokaku", 0.0, 0.0], ["shokaku", "Zuikaku", 1500.0, 1800.0], ["zuiho", "Zuiho", 1500.0, -1800.0], ["tone", "Tone", -2500.0, -1500.0], ["myoko", "Myoko", -2500.0, 1500.0],
		["kagero", "Urakaze", -3500.0, 0.0], ["akizuki", "Akizuki", 3000.0, 0.0], ["kagero", "Tanikaze", -4000.0, -2500.0]],
		"ijn", "Carrier Division 1", ex, ez, eh, 20.0, true)
	for sh in ships:
		if sh.team == "ijn" and sh.cls() != "cv" and sh.cls() != "cvl":
			sh.objective = false
	report = {"x": ex + randf_range(-3000, 3000), "z": ez + randf_range(-3000, 3000), "h": eh + deg_to_rad(randf_range(-10, 10)), "v": 20.0 * Data.KN, "r": 6000.0, "t": 0.0, "active": true}
	brief = {"title": "Carrier strike", "escape_r": 60000.0, "threat": "Severe (three enemy carriers with their air groups)", "ships": choices,
		"text": "A search plane has found a Japanese carrier force bearing %s, about %s away, course %s: Shokaku, Zuikaku and Zuiho with cruisers and destroyers. They will have seen our scout too.\n\nYou command %s with a cruiser and destroyer screen. Launch your strike (L) at the reported position before theirs arrives, keep fighters up on patrol, and set the AA guns to protect the carrier. Sink or cripple the enemy carriers; your own flight deck is the thing to protect." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(report.h), player.ship_name]}


## Submarine patrol: a Gato against an escorted convoy. Approach at periscope depth, shoot, go deep.
func _setup_subpatrol() -> void:
	var choices := [["gato", "USS Wahoo (Gato)"]]
	var pc := _pick(choices)
	player = _add_ship(pc[0], "us", "USS Wahoo", 0.0, 0.0, deg_to_rad(30.0), 8.0)
	player.tele = 2
	player.depth = 0
	var brg := deg_to_rad(40.0 + randf_range(-15.0, 15.0))
	var dist := randf_range(8000.0, 9500.0)
	var cx := sin(brg) * dist
	var cz := -cos(brg) * dist
	var ch := deg_to_rad(250.0 + randf_range(-10.0, 10.0))
	var f := U.fwd(ch)
	var r := Vector2(cos(ch), sin(ch))
	for it in [["cargo_maru", "Kinai Maru", 0.0, 0.0], ["tanker_maru", "Nissho Maru", -500.0, 300.0], ["cargo_maru", "Yamazuki Maru", -1000.0, -200.0], ["cargo_maru", "Taiyo Maru", -1500.0, 250.0]]:
		var m := _add_ship(it[0], "ijn", it[1], cx + f.x * it[2] + r.x * it[3], cz + f.y * it[2] + r.y * it[3], ch, 9.0)
		m.objective = true
		m.route_h = ch
		m.tele = 2
		m.dest_dist = 16000.0
	for it in [["kagero", "Shigure", 900.0, -900.0], ["subchaser", "CH-16", 600.0, 900.0], ["subchaser", "CH-22", -1900.0, 0.0]]:
		var e := _add_ship(it[0], "ijn", it[1], cx + f.x * it[2] + r.x * it[3], cz + f.y * it[2] + r.y * it[3], ch, 9.0)
		e.route_h = ch
		e.tele = 2
		e.escort_group = "convoy"
		e.side = 1.0 if it[3] > 0 else -1.0
	report = {"x": cx + randf_range(-700, 700), "z": cz + randf_range(-700, 700), "h": ch, "v": 9.0 * Data.KN, "r": 2500.0, "t": 0.0, "active": true}
	brief = {"title": "Submarine patrol", "escape_r": 20000.0, "threat": "Moderate (a destroyer and two subchasers escort the convoy)", "ships": choices,
		"text": "Ultra intercepts put a Japanese convoy bearing %s, about %s away, course %s at 9 knots: three cargo ships and a tanker with a Kagero-class destroyer and two subchasers.\n\nYou command the submarine %s. Run in on the surface while they are far off, dive to periscope depth (X) before the escorts can see you, get ahead of the convoy and fire from the beam at about 1,500 yards (T). Then go deep (X again), creep away quietly, and come back for the rest. Escorts with a sonar contact will drop depth charges; a slow, deep boat is hard to hold." % [U.deg3(U.bearing(0, 0, report.x, report.z)), U.yards(U.hyp(report.x, report.z)), U.deg3(ch), player.ship_name]}


## Submarine hunt: two destroyer escorts screen an escort carrier against two I-boats.
func _setup_subhunt() -> void:
	var choices := [["buckley", "USS England (Buckley)"], ["fletcher", "USS Nicholas (Fletcher)"]]
	var pc := _pick(choices)
	var tf := _formation([[pc[0], pc[1].split(" (")[0], 0.0, 0.0], ["casablanca", "USS Gambier Bay", 2200.0, 0.0], ["buckley", "USS Raby", 2200.0, 2200.0]],
		"us", "TU 77.4", 0.0, 0.0, deg_to_rad(0.0), 15.0)
	player = tf[0]
	var cve: Ship = tf[1]
	cve.group = ""
	cve.route_h = 0.0
	cve.tele = 3
	var raby: Ship = tf[2]
	raby.group = ""
	raby.escort_group = "cve"
	for i in 2:
		var brg := deg_to_rad((330.0 if i == 0 else 40.0) + randf_range(-15.0, 15.0))
		var dist := randf_range(6500.0, 9000.0)
		var sub := _add_ship("i_boat", "ijn", ["I-175", "I-26"][i], sin(brg) * dist, -cos(brg) * dist, deg_to_rad(180.0 + randf_range(-30, 30)), 3.0)
		sub.objective = true
		sub.depth = 1
		sub.depth_m = DEPTHS[1]
		sub.tele = 2
		sub.side = 1.0 if i == 0 else -1.0
	report = {"x": sin(deg_to_rad(350.0)) * 7500.0, "z": -cos(deg_to_rad(350.0)) * 7500.0, "h": PI, "v": 3.0 * Data.KN, "r": 4000.0, "t": 0.0, "active": true}
	brief = {"title": "Submarine hunt", "escape_r": 30000.0, "threat": "Moderate (two Japanese submarines, and the carrier is their prize)", "ships": choices,
		"text": "Radio direction-finding puts at least two Japanese submarines ahead of us, roughly bearing %s. The escort carrier Gambier Bay is steaming north behind you with USS Raby on her flank.\n\nYou command %s. Listen on sonar (contacts appear as green circles), run down each contact at moderate speed (fast ships deafen their own sets), fire the hedgehog (H) when the contact is 200-300 yards ahead, and drop depth charges (G) as you pass over it. Sink both boats before they get a shot at the carrier." % [U.deg3(U.bearing(0, 0, report.x, report.z)), player.ship_name]}


func _add_ship(type_id: String, team: String, nm: String, x: float, z: float, h: float, kn: float) -> Ship:
	var s := Ship.new()
	add_child(s)
	s.setup(type_id, team, nm, x, z, h, kn, scheme)
	ships.append(s)
	crew.setup_ship(s)
	return s


## Which battle theme fits this fight: the fleet march for heavy ships, the stalking theme
## for night actions and small-boat hunts, the original for the rest.
func _battle_track() -> String:
	var pts := 0.0
	var heavy := false
	for o in ships:
		if o.team == player.team or not o.alive or o.T.get("ground", false):
			continue
		var cls: String = o.T.get("cls", "dd")
		pts += Missions.THREAT_PTS.get(cls, 1.0)
		if cls in ["ca", "bb", "cv", "cvl"]:
			heavy = true
	return Audio.battle_track(pts, weather == "night", heavy)


func begin() -> void:
	started = true
	Audio.music("contact")
	if _spent > 0:
		Game.career.reputation = maxi(0, Game.career.reputation - _spent)
		Game.save_career()
		_spent = 0
		support.clear()   # paid for; the ships are already in the formation


## Buying support: add or remove a ship type before the battle starts (reputation is taken at Begin).
func toggle_support(tid: String) -> void:
	if started:
		return
	var cost := 0
	for it in Missions.SUPPORT:
		if it[0] == tid:
			cost = it[2]
	if support.has(tid):
		support.erase(tid)
		_spent -= cost
	else:
		var cap: int = Missions.RANK_CAP[clampi(Game.career.rank, 0, Missions.RANK_CAP.size() - 1)]
		var in_group := 1
		for sh in ships:
			if sh.team == player.team and sh != player and sh.group == player.group and sh.group != "":
				in_group += 1
		if in_group >= cap:
			say("Your rank allows %d ships in the battle." % cap)
			return
		if _spent + cost > Game.career.reputation:
			say("Not enough reputation (%d needed, %d left)." % [cost, Game.career.reputation - _spent])
			return
		support.append(tid)
		_spent += cost
	var spent := _spent
	new_game()      # rebuilds the formation with the support list
	_spent = spent
	say("Battle stations. Enemy reported bearing %s, about %s, course %s." % [U.deg3(player.bearing_to(report.x, report.z)), U.yards(player.range_to(report)), U.deg3(report.h)])


func set_scenario(sc: String) -> void:
	scenario = sc
	Game.start_scenario = sc
	ship_choice = ""
	support.clear()
	weather = "clear" if sc in ["training", "fleet", "carriers", "subhunt", "subpatrol", "bombard", "rescue"] else ("night" if sc != "dd" or weather == "night" else weather)
	new_game()


func set_scheme(sc: String) -> void:
	scheme = sc
	for s in ships:
		s.load_model(sc)


func after(d: float, fn: Callable) -> void:
	events.append([t + d, fn])


var log_lines: Array = []       # [clock, text] for the after-action report

func say(txt: String, kind := "") -> void:
	if _test.has("trace"):
		print("  [%d] %s" % [int(t), txt])
	log_lines.append(["%02d:%02d" % [int(t) / 60, int(t) % 60], txt])
	if hud:
		hud.log_msg(txt, kind)


func set_speed(v: float) -> void:
	if v == 0.0 and started and over == "" and Game.campaign_active():
		var lim: int = Career.DIFFICULTY.get(Game.career.get("difficulty", "officer"), Career.DIFFICULTY.officer).pause
		if lim == 0:
			say("Tactical pause is off at this difficulty.")
			return
		if lim > 0 and pause_uses >= lim:
			say("No tactical pauses left this battle.")
			return
		if speed > 0.0:
			pause_uses += 1
	speed = v
	if hud:
		hud.on_speed(v)


func set_view(mode: String) -> void:
	if mode == "cine":
		# drop down beside the ship at sea level; it slowly circles until the player drags it round
		if not camst.cine:
			var fs := focus_ship()
			camst.cine_yaw = fs.h + deg_to_rad(120.0)
			camst.cine_hand_t = -99.0
		camst.cine = true
		camst.salvo = null
		return
	camst.cine = false
	camst.th = VIEWS[mode]
	camst.ox = 0.0; camst.oz = 0.0
	camst.free = false
	camst.salvo = null


## Which ship the camera tracks: "player" (own ship) or "target" (the selected enemy).
func set_focus(which: String) -> void:
	if which == "target" and (player.target == null or not player.target.alive):
		say("No enemy target selected. Right-click a contact or press Tab.")
		which = "player"
	camst.focus = which
	camst.free = false
	camst.ox = 0.0; camst.oz = 0.0
	camst.salvo = null
	if hud:
		hud.on_focus()


## The ship the camera is tracking right now.
func focus_ship() -> Ship:
	if _test.has("focus"):
		# recording only: keep the camera on one named ship (underscores for spaces)
		for s in ships:
			if s.ship_name == String(_test.focus).replace("_", " ") and not s.gone:
				return s
	if camst.focus == "target":
		var tg: Ship = player.target
		if tg and not tg.gone and (tg.alive or tg.sink < 12.0):
			return tg
		camst.focus = "player"
		if hud:
			hud.on_focus()
	return player


func mag_chance() -> float:
	match magazine:
		"off":
			return 0.0
		"reduced":
			return 0.25
	return 1.0


# =====================================================================
# save and load
# =====================================================================

## The whole battle as plain data. Shells in flight are not kept (they land within seconds).
func save_state() -> Dictionary:
	var idx := func(sh): return ships.find(sh) if sh != null else -1
	var d := {"v": 1, "scenario": scenario, "weather": weather, "magazine": magazine, "aim_mode": aim_mode, "scheme": scheme,
		"t": t, "over": over, "started": started, "combat_t": combat_t, "salvo_n": salvo_n, "report": report, "stats": stats, "brief": brief,
		"follow": follow, "slow_follow": slow_follow, "show_lead": show_lead, "speed": speed if speed > 0.0 else prev_speed,
		"cam": {"focus": camst.focus, "th": camst.th}}
	var sl := []
	for sh in ships:
		var sd: Dictionary = sh.save()
		sd.target = idx.call(sh.target)
		sl.append(sd)
	d.ships = sl
	var tl := []
	for tp in torps:
		tl.append({"x": tp.x, "z": tp.z, "h": tp.h, "v": tp.v, "left": tp.left, "team": tp.team, "owner": idx.call(tp.owner), "dud": tp.dud, "warned": tp.warned, "depth": tp.get("depth", 3.0)})
	d.torps = tl
	d.smokes = smokes.duplicate(true)
	d.squalls = squalls.save()
	d.stars = stars.duplicate(true)
	d.air = air.save()
	d.terrain = terrain.save()
	d.aa_mode = air.aa_mode
	var cl := []
	for c in charges:
		cl.append({"x": c.x, "z": c.z, "t_fire": c.t_fire, "team": c.team, "owner": ships.find(c.owner), "deep": c.deep, "hh": c.hh})
	d.charges = cl
	d.info = {"title": brief.get("title", "Battle"), "ship": player.ship_name, "clock": "%d:%02d" % [int(t) / 60, int(t) % 60], "date": Game.stamp()}
	return d


func load_state(d: Dictionary) -> void:
	for sh in ships:
		sh.queue_free()
	ships.clear(); shells.clear(); torps.clear(); smokes.clear(); stars.clear(); events.clear(); wrecks.clear()
	fx.clear()
	ai.reset()
	air.reset()
	scenario = d.scenario; weather = d.weather; magazine = d.magazine; aim_mode = d.aim_mode; scheme = d.scheme
	t = d.t; over = d.over; combat_t = d.combat_t; salvo_n = int(d.salvo_n)
	report = d.report; stats = d.stats; brief = d.brief
	for k in ["salvos", "shells", "hits", "torps", "torp_hits", "start_crew"]:
		stats[k] = int(stats[k])
	follow = d.follow; slow_follow = d.slow_follow; show_lead = d.show_lead
	for sd in d.ships:
		var sh := _add_ship(sd.type_id, sd.team, sd.ship_name, sd.x, sd.z, sd.h, 0.0)
		sh.restore(sd)
		if sh.is_player:
			player = sh
	for i in d.ships.size():
		var ti := int(d.ships[i].target)
		ships[i].target = ships[ti] if ti >= 0 else null
	for td in d.torps:
		var oi := int(td.owner)
		torps.append({"x": td.x, "z": td.z, "h": td.h, "v": td.v, "left": td.left, "team": td.team, "owner": ships[oi] if oi >= 0 else null, "dud": td.dud, "warned": td.warned, "depth": td.depth})
	smokes = d.smokes.duplicate(true)
	squalls.restore(d.get("squalls", {}))
	lights.clear()
	stars = d.stars.duplicate(true)
	terrain.setup(d.get("terrain", []))
	air.restore(d.get("air", []))
	charges.clear()
	for c in d.get("charges", []):
		var oi := int(c.owner)
		charges.append({"x": c.x, "z": c.z, "t_fire": c.t_fire, "team": c.team, "owner": ships[oi] if oi >= 0 else null, "deep": c.deep, "hh": c.hh})
	air.aa_mode = d.get("aa_mode", "self")
	for sh in ships:
		for f in sh.fires:
			f.erase("node")
	camst.focus = d.cam.focus; camst.th = d.cam.th; camst.free = false
	camst.x = player.x; camst.z = player.z; camst.h = camst.th
	apply_weather()
	update_visibility()
	hud.on_new_game()
	hud.brief.visible = false
	started = true
	Audio.music(_battle_track() if combat_t >= 0.0 else "contact")
	set_speed(0.0)
	prev_speed = float(d.speed)
	say("Battle resumed. Press %s or pick a time speed to continue." % Game.key_name("pause"))


# =====================================================================
# main loop
# =====================================================================

## Recording: --rtsdrag=T,DX0,DZ0,DX1,DZ1,DUR plays a right-drag (metres from the player at T)
## over DUR s, with the preview outlines, then gives the order.
func _test_rts_drag() -> void:
	var v: PackedStringArray = String(_test.rtsdrag).split(",")
	var t0 := float(v[0])
	var dur := float(v[5])
	if t < t0 or _test.has("rtsdrag_done"):
		return
	if not _test.has("rtsdrag_a"):
		_test.rtsdrag_a = Vector2(player.x, player.z)
		if hud.sel.is_empty():
			hud.sel = hud._mates()
	var o: Vector2 = _test.rtsdrag_a
	var a := o + Vector2(float(v[1]), float(v[2]))
	var b := o + Vector2(float(v[3]), float(v[4]))
	var k := clampf((t - t0) / dur, 0.0, 1.0)
	var cur := a.lerp(b, smoothstep(0.0, 1.0, k))
	hud.drag = {"order": true, "moved": 50.0, "w0": a, "last": hud._p(cur.x, cur.y), "start": hud._p(a.x, a.y)}
	if k >= 1.0:
		hud.drag = {}
		hud.order_at(a, b)
		_test.rtsdrag_done = true


func _process(delta: float) -> void:
	if _test.has("rtsdrag"):
		_test_rts_drag()
	delta = minf(delta, 0.1)
	var sim := delta * speed if started else 0.0
	# small fixed steps keep fast-forward stable
	var sim_all := sim
	while sim > 0.0:
		var h := minf(sim, 0.05)
		sim -= h
		_step(h)
	if training != null:
		training.tick(delta, sim_all)
	_update_camera(delta)
	var ts := clampf(speed, 0.0, 5.0) if started else 0.0
	for n in get_tree().get_nodes_in_group("pyro"):
		n.time_scale = ts
	for s in ships:
		s.update_visual(t)
	lights.render(cam)
	_draw_shells()
	var _fx_t0 := Time.get_ticks_usec()
	fx.render(cam.position)
	if _test.has("fxprof"):
		_dbg["fx_us"] = _dbg.get("fx_us", 0) + Time.get_ticks_usec() - _fx_t0
		_dbg["fx_frames"] = _dbg.get("fx_frames", 0) + 1
		if _dbg.fx_frames % 120 == 0:
			print("fx render avg %.2f ms over %d particles" % [_dbg.fx_us / 120000.0, fx.n])
			_dbg.fx_us = 0
	crew.step(delta * (speed if started else 0.0))
	crew.render(cam.position)
	sfx.step(delta)
	ocean_mat.set_shader_parameter("time_s", t)
	hud.refresh()


func _step(dt: float) -> void:
	t += dt
	if not events.is_empty():
		var due := []
		var keep := []
		for e in events:
			if e[0] <= t:
				due.append(e)
			else:
				keep.append(e)
		events = keep
		for e in due:
			e[1].call()
	vis_timer -= dt
	if vis_timer <= 0.0:
		vis_timer = 0.5
		update_visibility()
	for s in ships:
		if scenario == "ddcv" and s.team == "ijn":
			s.fire = false   # filming scene: the carrier steams straight and holds fire
		elif s.has_meta("dormant"):
			s.fire = false   # training: an abandoned wreck drifts, no one aboard
			s.tele = 1
		elif not s.is_player or autopilot:
			step_ai(s, dt)
		if s.has_meta("hold_fire"):
			s.fire = false
		step_fire_control(s, dt)
		step_ship(s, dt)
		if s.is_sub():
			step_sub(s, dt)
	step_sonar(dt)
	step_charges(dt)
	step_shells(dt)
	step_torps(dt)
	air.step(dt)
	_step_smokes(dt)
	squalls.step(dt)
	lights.step(dt)
	fx.step(dt)
	if report.active:
		var f := U.fwd(report.h)
		report.x += f.x * report.v * dt
		report.z += f.y * report.v * dt
		report.r = minf(report.r + dt * 4.0, 5000.0)
	shake = maxf(0.0, shake - dt * 1.5)
	_flush_hit_reports()
	if player.alive:
		tally.underway_min += dt / 60.0
		if combat_t >= 0.0 and over == "":
			tally.combat_min += dt / 60.0
	_check_end()


## Reputation for the result, paid once when the battle ends.
func _settle() -> void:
	if get_meta("settled", false):
		return
	set_meta("settled", true)
	Audio.music("victory" if over == "won" else "defeat", "")
	if scenario == "training":
		# an exercise: nothing goes on the service record
		stats.rep_gained = 0
		stats.career_lines = []
		return
	if Game.campaign_active():
		for a in SteamHook.check_battle(self):
			say("Achievement: %s" % SteamHook.name_of(a), "good")
	Game.last_result = {"over": over, "sunk": stats.sunk.duplicate(), "lost_friends": stats.get("lost_friends", []).duplicate(), "land": stats.get("land", []).duplicate(), "lost_land": stats.get("lost_land", []).duplicate(), "rescued": stats.get("rescued", 0), "player_alive": player.alive, "crew_lost": stats.start_crew - player.crew,
		"flood": player.flood / maxf(1.0, player.flood_cap()), "mission": Game.mission.duplicate(true)}
	Game.career.missions += 1
	var tons := 0.0
	for s in ships:
		if s.team != player.team and not s.alive and not s.escaped:
			tons += s.T.displacement
	var level: int = int(brief.get("level", 2))
	var gained := 0
	if over == "won":
		Game.career.won += 1
		gained = Missions.reward(level, tons)
	elif over == "escaped" or over == "lost_convoy":
		gained = int(tons / 800.0)
	else:
		gained = -int(level * 20)
	var diff: Dictionary = Career.DIFFICULTY.get(Game.career.get("difficulty", "officer"), Career.DIFFICULTY.officer)
	if gained < 0:
		gained = int(gained * diff.rep_loss)
	Game.career.reputation = maxi(0, Game.career.reputation + gained)
	stats.rep_gained = gained
	stats.career_lines = []
	if Game.campaign_active():
		tally.crew_loss_frac = clampf(float(stats.start_crew - player.crew) / maxf(1.0, float(stats.start_crew)), 0.0, 1.0)
		tally.saved = 1 if player.alive and player.flood > player.flood_cap() * 0.5 else 0
		tally.night = weather == "night"
		tally.summary = "%s: %s. %s" % [brief.get("title", "Battle"), {"won": "mission accomplished", "escaped": "the enemy got through", "lost_convoy": "mission failed"}.get(over, "ship lost"),
			_sunk_line()]
		var day := int(Game.mission.get("day", 0))
		stats.career_lines = Career.apply_battle(Game.career, tally, over, level, day)
		var aar := Story.after_action(brief, stats, log_lines, day, player.ship_name, over if player.alive else "lost", stats.start_crew, player.crew, t)
		stats.aar = aar
		Game.career.log[Game.career.log.size() - 1].aar = aar
		var letter := Story.letter(Game.career, over if player.alive else "lost", stats.career_lines, day, player.ship_name, stats.sunk, stats.start_crew - player.crew)
		if not letter.is_empty():
			Game.career.mail = Game.career.get("mail", [])
			Game.career.mail.append(letter)
			if Game.career.mail.size() > 40:
				Game.career.mail.pop_front()
			Game.last_result_letter = letter
		_store_career_ship()
	Game.save_career()


func _check_end() -> void:
	if over != "":
		if not get_meta("settled", false):
			_settle()
		return
	if not player.alive:
		over = "lost"
		after(4.0, func(): hud.show_end())
		return
	var goal: String = brief.get("goal", "sink")
	if goal == "training":
		return   # the lesson (scripts/training.gd) ends it
	if goal == "protect":
		var alive_p := 0; var safe := 0; var lost := 0; var total := 0
		for o in ships:
			if not o.protect:
				continue
			total += 1
			if o.escaped: safe += 1
			elif not o.alive: lost += 1
			else: alive_p += 1
		var raiders := 0
		for o in ships:
			if o.team != player.team and o.alive and not o.escaped and not o.is_sub() and player.range_to(o) < float(brief.get("escape_r", 16000.0)):
				raiders += 1
		stats.protect_lost = lost
		if lost * 2 > total:
			over = "lost_convoy"
			after(5.0, func(): hud.show_end())
		elif alive_p == 0 or (raiders == 0 and combat_t >= 0.0 and t - combat_t > 240.0):
			over = "won" if safe + alive_p > lost else "lost_convoy"
			after(5.0, func(): hud.show_end())
		return
	if goal == "rescue":
		var left_r := 0
		for o in ships:
			if o.objective and o.alive:
				left_r += 1
		if left_r == 0:
			over = "won" if stats.get("rescued", 0) > 0 else "lost_convoy"
			after(5.0, func(): hud.show_end())
		return
	var left := 0
	var sunk := 0
	var got_away := 0
	for o in ships:
		if not o.objective:
			continue
		if not o.alive and not o.escaped:
			sunk += 1
		elif o.escaped or (combat_t >= 0.0 and player.range_to(o) > float(brief.get("escape_r", 16000.0))):
			got_away += 1
		else:
			left += 1
	if left == 0:
		over = "won" if sunk > 0 and sunk >= got_away else "escaped"
		after(5.0, func(): hud.show_end())


func _step_smokes(dt: float) -> void:
	for s in smokes:
		s.age += dt
		s.x += fx.wind.x * dt
		s.z += fx.wind.y * dt
		s.r = minf(s.rmax, s.r + dt * 2.2)
	smokes = smokes.filter(func(s): return s.age < s.life)
	# burning oil where ships went down, dying away over a few minutes
	for w in wrecks:
		w.age += dt
		w.x += fx.wind.x * dt * 0.3
		w.z += fx.wind.y * dt * 0.3
		var k: float = w.k * (1.0 - w.age / w.life)
		if randf() < dt * 2.2 * k:
			fx.oil_fire(w.x + randf_range(-w.r, w.r), w.z + randf_range(-w.r, w.r), k)
		if randf() < dt * 0.6:
			fx.oil(w.x + randf_range(-w.r, w.r), w.z + randf_range(-w.r, w.r), randf_range(8, 16))
	wrecks = wrecks.filter(func(w): return w.age < w.life)
	for st in stars:
		st.age += dt
	stars = stars.filter(func(s): return s.age < s.life)
	for st in stars:
		var k: float = 1.0 - st.age / st.life
		fx.light(Vector3(st.x, 320.0 - st.age * 7.0, st.z), 2600.0, Color(1.0, 1.0, 0.9), 7.0 * (0.4 + 0.6 * k), 0.06)
		if randf() < dt * 20.0:
			fx.flash(st.x + randf_range(-6, 6), 320.0 - st.age * 7.0, st.z + randf_range(-6, 6), 5.0, 0.0, 0.3, Color(1.0, 1.0, 0.85))


# =====================================================================
# submarines, sonar and depth charges
# =====================================================================

const DEPTHS := [0.0, 11.0, 60.0]   # metres for surfaced, periscope, deep
var charges: Array = []              # {x, z, t_fire, team, owner, deep, hedgehog}
var _sonar_msg_t := -99.0

## Dive and surface: speed falls, the battery drains, the boat sits deeper in the water.
func step_sub(s: Ship, dt: float) -> void:
	var want: float = DEPTHS[s.depth] if s.alive else s.depth_m
	s.depth_m = move_toward(s.depth_m, want, dt * (1.2 if s.depth_m < want else 0.9))
	if s.depth > 0 and s.alive:
		var kn := absf(s.v) / Data.KN
		s.battery = maxf(0.0, s.battery - dt * (0.00012 + 0.00006 * kn * kn / 16.0))
		if s.battery <= 0.0 and s.is_player:
			say("Battery exhausted. We must surface.", "bad")
			s.depth = 0
			hud.on_depth()
	elif s.alive:
		s.battery = minf(1.0, s.battery + dt * 0.0006)
	# engines are limited by depth: the telegraph can't ask for more than the battery gives
	if s.depth > 0 and Data.TELE[s.tele].kn > s.max_kn():
		pass
	if s.depth == 1 and s.alive and s.v > 2.0 * Data.KN and randf() < dt * 3.0:
		var pp := s.to_world_xz(s.T.get("sub_scope_x", -2.0), 0.0)
		fx.foam(pp.x, pp.y, 0, 0, 1.2, 0.6, 3.0, 0.7)


func order_depth(d: int) -> void:
	if not player.is_sub() or not player.alive:
		return
	d = clampi(d, 0, 2)
	if d == player.depth:
		return
	player.depth = d
	match d:
		0: say("Surface the boat. Blow main ballast.")
		1: say("Periscope depth. Up scope.")
		2: say("Take her deep. Rig for silent running.")
	if d > 0 and aim_mode == "manual":
		set_aim("auto")
	hud.on_depth()


## Sonar: escorts with a set listen for submerged boats and share the fix with their side.
func step_sonar(dt: float) -> void:
	for a in ships:
		var rng: float = a.sonar_range()
		if rng <= 0.0 or not a.alive or a.escaped or a.submerged():
			continue
		# a ship's own noise at high speed deafens the set
		var own_kn := absf(a.v) / Data.KN
		if own_kn > 22.0:
			continue
		for b in ships:
			if b.team == a.team or not b.is_sub() or not b.alive or b.depth == 0:
				continue
			var d: float = a.range_to(b)
			if d > rng:
				continue
			var kn := absf(b.v) / Data.KN
			var p: float = 0.35 * (1.0 - d / rng) * (0.4 + 0.3 * kn) * (0.8 if b.depth == 2 else 1.0) * (1.0 - 0.6 * clampf((own_kn - 12.0) / 10.0, 0.0, 1.0))
			if randf() < p * dt:
				var fix := {"x": b.x + U.gauss() * 100.0, "z": b.z + U.gauss() * 100.0, "t": t, "depth": b.depth}
				for c in ships:
					if c.team == a.team and c.alive:
						c.sonar_contacts[b.ship_name] = fix
				if a.team == player.team and t - _sonar_msg_t > 20.0:
					_sonar_msg_t = t
					say("%sSonar contact! Bearing %s, range %s, %s." % ["" if a.is_player else a.ship_name + ": ", U.deg3(player.bearing_to(fix.x, fix.z)), U.yards(U.hyp(fix.x - player.x, fix.z - player.z)), "shallow" if b.depth == 1 else "deep"], "good")
				elif b.is_player and t - _sonar_msg_t > 60.0:
					_sonar_msg_t = t
					say("Pinging! %s has us on sonar." % a.ship_name, "bad")
	# contacts fade
	for a in ships:
		for k in a.sonar_contacts.keys():
			if t - a.sonar_contacts[k].t > 45.0:
				a.sonar_contacts.erase(k)


## Drop a depth-charge pattern astern (six charges), or fire the hedgehog ahead.
func drop_charges(s: Ship, deep: bool) -> bool:
	if s.dc_left <= 0 or s.dc_cd > 0.0 or not s.alive:
		return false
	var n := mini(6, s.dc_left)
	s.dc_left -= n
	s.dc_cd = 12.0
	for i in n:
		var wp := s.to_world_xz(-s.T.L / 2.0 - 4.0 - i * 6.0, (-1.0 if i % 2 == 0 else 1.0) * (s.T.B * 0.5 + 14.0 * (i % 3)))
		charges.append({"x": wp.x, "z": wp.y, "t_fire": t + (14.0 if deep else 7.0), "team": s.team, "owner": s, "deep": deep, "hh": false})
		fx.small_splash(wp.x, wp.y, 0.8)
	if s.is_player:
		say("Depth charges away, set %s. %d left." % ["deep" if deep else "shallow", s.dc_left])
	return true


func fire_hedgehog(s: Ship) -> bool:
	if not s.T.get("hedgehog", s.type_id == "buckley") or s.hh_cd > 0.0 or not s.alive:
		return false
	s.hh_cd = 40.0
	var c := s.to_world_xz(s.T.L / 2.0 + 230.0, 0.0)
	for i in 24:
		var a := randf() * TAU
		var r := randf_range(0.0, 35.0)
		charges.append({"x": c.x + cos(a) * r, "z": c.y + sin(a) * r, "t_fire": t + 3.0, "team": s.team, "owner": s, "deep": false, "hh": true})
	if s.is_player:
		say("Hedgehog fired: 24 contact bombs ahead.")
	return true


func step_charges(dt: float) -> void:
	for s in ships:
		s.dc_cd = maxf(0.0, s.dc_cd - dt)
		s.hh_cd = maxf(0.0, s.hh_cd - dt)
	var keep := []
	for c in charges:
		if t < c.t_fire:
			if not c.hh and randf() < dt * 2.0:
				fx.foam(c.x, c.z, 0, 0, 0.6, 0.3, 1.5, 0.4)
			keep.append(c)
			continue
		# hedgehog bombs only go off on contact; depth charges always do
		var hit: Ship = null
		for b in ships:
			if b.team == c.team or not b.is_sub() or not b.alive:
				continue
			var d := U.hyp(b.x - c.x, b.z - c.z)
			var depth_ok: bool = (c.deep == (b.depth == 2)) or b.depth == 0
			if c.hh:
				if d < 30.0 and b.depth > 0:
					hit = b
			elif d < (40.0 if depth_ok else 80.0):
				hit = b
		if c.hh and hit == null:
			continue
		fx.boom(c.x, 1.0, c.z, not c.hh)
		for i in (12 if not c.hh else 4):
			fx.add(Fx.SPLASH, c.x + randf_range(-8, 8), 2.0, c.z + randf_range(-8, 8), 0, 0, 0, randf_range(5, 9), 12.0, 3.0, 1.0, Color(0.95, 0.98, 1.0), 1.0)
		sfx.play("dc" if not c.hh else "boom", Vector2(c.x, c.z), cam.position, 1.0 if not c.hh else 0.5)
		if hit:
			var l := hit.to_local_xz(c.x, c.z)
			var d := U.hyp(hit.x - c.x, hit.z - c.z)
			var dmg := 2.5 if c.hh else (3.0 if d < 25.0 else (1.5 if d < 45.0 else 0.6))
			damage(hit, clampf(l.x, -hit.T.L * 0.45, hit.T.L * 0.45), 0.0, dmg, "depth charge", c.owner)
			if hit.is_player:
				shake = maxf(shake, 1.5)
	charges = keep


# =====================================================================
# visibility
# =====================================================================

func los_clear(ax: float, az: float, bx: float, bz: float) -> bool:
	var block := 0.0
	var dx := bx - ax
	var dz := bz - az
	var L2 := maxf(dx * dx + dz * dz, 1.0)
	for s in smokes:
		var tt := clampf(((s.x - ax) * dx + (s.z - az) * dz) / L2, 0.0, 1.0)
		var d := U.hyp(s.x - (ax + dx * tt), s.z - (az + dz * tt))
		if d < s.r:
			var fade_in := minf(1.0, s.age / 8.0)
			var fade_out := minf(1.0, (s.life - s.age) / 20.0)
			block += s.density * (1.0 - d / s.r) * fade_in * fade_out
	return block < 0.8


func can_see(obs: Ship, tgt: Ship) -> bool:
	if not obs.alive or tgt.escaped:
		return false
	var W: Dictionary = Data.WEATHER[weather]
	var d := obs.range_to(tgt)
	if tgt.submerged():
		# a periscope feather can be seen close by in daylight; a deep boat never
		return tgt.depth == 1 and tgt.v > 2.0 * Data.KN and d < (700.0 if not W.night else 250.0) and randf() < 0.5
	if obs.submerged():
		# looking through the periscope: shorter horizon, nothing from deep
		if obs.depth == 2:
			return false
		return d < minf(W.vis * tgt.T.get("size_vis", 1.0), 5500.0) * squalls.sight(obs.x, obs.z, tgt.x, tgt.z) and los_clear(obs.x, obs.z, tgt.x, tgt.z)
	if d > detect_range(obs, tgt) * squalls.sight(obs.x, obs.z, tgt.x, tgt.z):
		return false
	return los_clear(obs.x, obs.z, tgt.x, tgt.z) and not land_hides(obs, tgt)


# ---------- the land: islands hide ships, and the coast hides small craft from radar ----------

const MAST_H := 6.0          # land this high always hides a ship ...
const MAST_PER_SIZE := 10.0  # ... plus this much per unit of size_vis (DD 16 m, CL 20 m, BB 26 m)
const CLUTTER_R := 1200.0    # within this of the shore the land's echo swamps a ship's on the scope
const SHORE_DARK := 0.3      # at night a ship close under the land is lost against it (eye range x 1 - this)
var _ridges := {}            # sight-line cache for this visibility pass: "id:id" -> highest ground

## Is there land on the line between two ships taller than the bigger one's masts? Works ashore
## (batteries, airfields) stand on the land and are never hidden by it.
func land_hides(a: Ship, b: Ship) -> bool:
	if terrain.islands.is_empty() or a.T.get("ground", false) or b.T.get("ground", false):
		return false
	var ia := a.get_instance_id()
	var ib := b.get_instance_id()
	var key := "%d:%d" % ([ia, ib] if ia < ib else [ib, ia])
	var top: float
	if _ridges.has(key):
		top = _ridges[key]
	else:
		top = terrain.ridge(a.x, a.z, b.x, b.z)
		_ridges[key] = top
	return top > MAST_H + MAST_PER_SIZE * maxf(a.T.get("size_vis", 1.0), b.T.get("size_vis", 1.0))


## 0..1: how close in under the land a ship lies (1 = on the beach, 0 = CLUTTER_R or more out).
func inshore(s: Ship) -> float:
	if terrain.islands.is_empty() or s.T.get("ground", false):
		return 0.0
	return clampf(1.0 - terrain.shore_dist(s.x, s.z) / CLUTTER_R, 0.0, 1.0)


## Radar range against a ship close inshore, as a fraction of the open-sea figure: a PT boat or a
## barge under the coast is nearly lost in the land echo (x0.15 on the beach), a destroyer
## partly (x0.55), a battleship or carrier stands out (x0.85).
func radar_clutter(s: Ship) -> float:
	var f := inshore(s)
	if f <= 0.0:
		return 1.0
	var k_min: float = clampf(0.15 + 0.4 * (s.T.get("size_vis", 1.0) - 0.5) / 0.5, 0.15, 0.85)
	return lerpf(1.0, k_min, f)


## How far `obs` can see `tgt` right now: the weather's visibility, the target's size (small,
## low craft hide), the observer's night eyes, and the things that give a ship away in the
## dark: gun flashes for three seconds after firing, fires, and star-shell light.
func detect_range(obs: Ship, tgt: Ship) -> float:
	var W: Dictionary = Data.WEATHER[weather]
	var rng: float = W.vis * (obs.T.night_eye if W.night else 1.0) * tgt.T.get("size_vis", 1.0)
	if tgt.is_player:
		rng *= 1.0 - 0.5 * Career.mod("stealth")
	var fire := 0.0
	for f in tgt.fires:
		fire += f.int
	if obs.beam_lit > 0.0 and not tgt.light_on:
		rng *= Searchlights.DAZZLE   # lookouts blinded by the glare
	if W.night and not tgt.light_on:
		rng *= 1.0 - SHORE_DARK * inshore(tgt)   # a dark hull against a dark coast
	if tgt.T.get("ground", false) and not W.night and weather != "fog":
		# works on shore are on the chart and stand against the land: seen from well out by day
		rng = maxf(rng, W.vis * 1.6)
	if W.night or weather == "fog":
		if t - tgt.last_fired < 3.0:
			rng = maxf(rng, flash_range(tgt.gun))
		if fire > 0.0:
			rng = maxf(rng, (2500.0 if W.night else 1600.0) + fire * 1300.0)
		if tgt.illum > 0.0:
			rng = maxf(rng, 6000.0)
		if tgt.beam_lit > 0.0:
			rng = maxf(rng, Searchlights.LIT_VIS)
		if tgt.light_on:
			rng = maxf(rng, Searchlights.SOURCE_VIS)
	else:
		# by day: gun smoke and flashes give a firing ship away out to the reach of the guns
		# she fired, for BLOOM_T seconds after the last salvo; a burning ship trails a smoke
		# column that is seen from farther off
		if t < tgt.bloom_until:
			rng = maxf(rng, minf(tgt.bloom_r, W.vis * BLOOM_VIS))
		if fire > 0.0:
			rng *= 1.0 + minf(fire, 2.0) * 0.15
	return rng


## How far off a gun flash is seen in the dark or fog: a 5-inch salvo 6 km (half scale) at night,
## a 16-inch one nearly 10.
func flash_range(g: Dictionary) -> float:
	var k: float = clampf(g.size, 0.35, 1.0) if g.size <= 1.0 else sqrt(g.size)
	return (6000.0 if Data.WEATHER[weather].night else 2500.0) * k


const BLOOM_T := 20.0       # seconds a ship stays given away after firing by day
const BLOOM_VIS := 2.6      # ... but never farther than this many times the weather's visibility
const HIDE_LINGER := 3.0    # an enemy stays drawn this long after the last sighting
const GHOST_T := 180.0      # the last-known marker fades over this long

## Rain squalls for this battle, scattered over the sea between us and the enemy report.
## Test flags: --squalls=N (how many), --squallat=DX,DZ[,R] (one squall at an offset from us).
func _setup_squalls() -> void:
	if scenario in ["duel", "ddcv"] or player == null:
		squalls.clear()
		return
	var cx: float = player.x
	var cz: float = player.z
	var half := 14000.0
	if report.get("active", false):
		cx = (player.x + report.x) * 0.5
		cz = (player.z + report.z) * 0.5
		half = maxf(12000.0, U.hyp(report.x - player.x, report.z - player.z) * 0.6 + 7000.0)
	var sd: int = int(_test.seed) * 7 + 3 if _test.has("seed") else randi()
	squalls.setup(weather, cx, cz, half, sd, int(_test.squalls) if _test.has("squalls") else -1)
	if _test.has("tele"):
		player.tele = int(_test.tele)    # test: engine order index into Data.TELE
	if _test.has("squallat"):
		var a: PackedStringArray = String(_test.squallat).split(",")
		squalls.add_at(player.x + float(a[0]), player.z + float(a[1]), float(a[2]) if a.size() > 2 else 1500.0)
	if _test.has("trace"):
		for c in squalls.cells:
			print("squall at %d,%d r=%d (from us %d m)" % [c.x, c.z, c.r, U.hyp(c.x - player.x, c.z - player.z)])


## No fog of war: filming scenes and tests that point the camera at the enemy.
func fog_off() -> bool:
	if _test.has("nofog") or scenario in ["duel", "ddcv"]:
		return true
	if _test.has("focus") and player != null:
		# a camera told to follow an enemy ship must be able to see her
		var nm := String(_test.focus).replace("_", " ")
		for s in ships:
			if s.ship_name == nm:
				return s.team != player.team
	return false


## A ship's guns have fired: by day she is given away out to their range for a while.
func note_fired(s: Ship, g: Dictionary) -> void:
	var r: float = g.range_max
	if t >= s.bloom_until or r >= s.bloom_r:
		s.bloom_r = r
		s.bloom_until = t + BLOOM_T
	elif r >= s.bloom_r * 0.6:
		s.bloom_until = t + BLOOM_T


## Is the ship given away by her own gunfire right now (day), or flashing in the dark?
func bloomed(s: Ship) -> bool:
	var W: Dictionary = Data.WEATHER[weather]
	if W.night or weather == "fog":
		return t - s.last_fired < 3.0
	return t < s.bloom_until and s.bloom_r > concealment(s)[0]


## The player's concealment: how far an ordinary enemy lookout sees the ship by sea, and the
## farther distance while her guns are flashing in the dark.
func concealment(s: Ship) -> Array:
	var W: Dictionary = Data.WEATHER[weather]
	var base: float = W.vis * s.T.get("size_vis", 1.0)
	if s.is_player:
		base *= 1.0 - 0.5 * Career.mod("stealth")
	var bloom := base
	if W.night or weather == "fog":
		bloom = maxf(base, flash_range(s.gun))
		if s.beam_lit > 0.0:
			base = maxf(base, Searchlights.LIT_VIS)
		if s.light_on:
			base = maxf(base, Searchlights.SOURCE_VIS)
		bloom = maxf(bloom, base)
	else:
		bloom = maxf(base, minf(s.max_range(), W.vis * BLOOM_VIS))
	return [base, bloom]


## Is any enemy ship holding the player by eye or radar?
func detected(s: Ship) -> bool:
	for o in ships:
		if o.team != s.team and o.alive and not o.has_meta("dormant") and (o.vis.get(s.ship_name, false) or o.radar.get(s.ship_name, false)):
			return true
	return false


func update_visibility() -> void:
	_ridges.clear()
	var clutter := {}
	for b in ships:
		clutter[b] = radar_clutter(b)
	for a in ships:
		for b in ships:
			if a.team == b.team or (not b.alive and b.sink > 12.0) or b.escaped:
				continue
			a.vis[b.ship_name] = can_see(a, b)
			var rr: float = a.T.radar * (0.55 + 0.45 * b.T.get("size_vis", 1.0))
			if squalls.depth_at(b.x, b.z) > 0.3:
				rr *= Squalls.RADAR_CLUTTER   # rain clutter on the scope
			rr *= clutter[b]                  # land clutter close inshore
			a.radar[b.ship_name] = a.alive and a.T.radar > 0.0 and a.mod_health("director") > 0.0 and a.range_to(b) < rr and not b.submerged() and not (a.submerged() and a.depth == 2) and not land_hides(a, b)
	# ships share contacts by radio (TBS), so a target one ship sees can be engaged by its consorts
	for a in ships:
		if not a.alive:
			continue
		for b in ships:
			if a.team == b.team or not b.alive or b.escaped or a.vis.get(b.ship_name, false) or a.radar.get(b.ship_name, false):
				continue
			for c in ships:
				if c != a and c.team == a.team and c.alive and (c.vis.get(b.ship_name, false) or c.radar.get(b.ship_name, false)):
					a.radar[b.ship_name] = true
					break
	var p := player
	# fog of war: enemy ships are drawn only while our side holds them (and wrecks we have seen);
	# the place a lost contact was last seen is remembered for the plot
	var open := fog_off()
	for b in ships:
		if b.team == p.team or open:
			b.shown = true
			continue
		if b.alive and p.contact(b):
			b.lost_t = t
			b.seen_x = b.x; b.seen_z = b.z; b.seen_h = b.h
		b.shown = t - b.lost_t < HIDE_LINGER or (not b.alive and b.spotted_once)
	# the lookouts call it when the enemy first has us in sight, and when we slip away
	var det := detected(p)
	# into and out of a rain squall
	var rd := squalls.depth_at(p.x, p.z)
	if p.alive and started:
		if not in_rain and rd > 0.25:
			in_rain = true
			if t - rain_said > 40.0:
				rain_said = t
				var Wr: Dictionary = Data.WEATHER[weather]
				var inside: float = Wr.vis * exp(-700.0 / Squalls.RAIN_M)   # a destroyer, from 700 m in
				say("Into a rain squall. Lookouts can see about %s; the enemy can barely see us." % U.yards(inside))
		elif in_rain and rd < 0.05:
			in_rain = false
			if t - rain_said > 40.0:
				rain_said = t
				say("Out of the squall.")
	# close under the land, where radar loses us in the echo off the coast
	if p.alive and started and not terrain.islands.is_empty():
		var ins := inshore(p)
		if not inshore_said and ins > 0.5:
			inshore_said = true
			if t - inshore_t > 60.0:
				inshore_t = t
				say("Close under the land. Their radar will have trouble holding us here (%d%% of its range)." % int(round(radar_clutter(p) * 100.0)), "good")
		elif inshore_said and ins < 0.15:
			inshore_said = false
		# the target slips behind an island
		var tg: Ship = p.target
		if tg != null and tg.alive and tg.team != p.team:
			var held := p.contact(tg)
			if was_holding and held_tgt == tg and not held and land_hides(p, tg) and t - island_lost_t > 30.0:
				island_lost_t = t
				say("Lost %s behind the land." % (tg.ship_name if tg.spotted_once else "the target"), "bad")
			was_holding = held
			held_tgt = tg
	# a change is called only once it has held for a while (not every flicker at the edge);
	# the first sighting is called at once
	if det != det_pending:
		det_pending = det
		det_said = t
	if det_pending != was_detected and p.alive and started and (t - det_said >= 10.0 or (det and not ever_detected)):
		was_detected = det_pending
		if det_pending:
			ever_detected = true
			say("We have been sighted.", "bad")
			Audio.ui("bell")
		else:
			say("We are out of their sight.", "good")
	for b in ships:
		if b.team != p.team and b.alive and p.contact(b) and not b.spotted_once:
			b.spotted_once = true
			var how := "Radar contact" if p.radar.get(b.ship_name, false) and not p.vis.get(b.ship_name, false) else "Lookouts report a ship"
			say("%s! Bearing %s, range %s. %s." % [how, U.deg3(p.bearing_to(b.x, b.z)), U.yards(p.range_to(b)), b.T.name], "good")
			if p.target == null or (b.objective and not p.target.objective):
				p.target = b
			report.active = false


# =====================================================================
# gunnery
# =====================================================================

func fire_salvo(s: Ship, tgt: Ship, ready: Array, g: Dictionary) -> void:
	var R := s.range_to(tgt)
	if s.is_player:
		_dbg["salvo " + g.cal] = _dbg.get("salvo " + g.cal, 0) + 1
	var tof := s.tof_for(R, g)
	var seen: bool = s.vis.get(tgt.ship_name, false)
	var W: Dictionary = Data.WEATHER[weather]
	var dir_ok := 1.0 if s.mod_health("director") > 0.0 else 1.8
	# aimed by radar at a ship nobody can see. In the dark this gets poor at long range: the shell
	# splashes cannot be spotted, so night fights are settled close in or under a light
	var vis_pen := 1.7
	if W.night or weather == "fog":
		vis_pen = lerpf(1.4, 3.0, clampf((R - 2000.0) / 8000.0, 0.0, 1.0))
	if seen:
		vis_pen = 1.25 if W.night and tgt.illum <= 0.0 else 1.0
		if W.night and tgt.beam_lit > 0.0:
			vis_pen = Searchlights.LIT_AIM       # pinned in a searchlight
		elif W.night and tgt.light_on:
			vis_pen = Searchlights.SOURCE_AIM    # her own lights are the aiming point
	var e := s.eff()
	var skill: float = s.T.get("gunnery", 1.0)   # crew training: barge and merchant gunners were not navy-trained
	if s.is_player:
		skill *= 1.0 + Career.mod("gun_spread") * 0.6
		if W.night:
			skill *= 1.0 + Career.mod("night_gun") * 0.5
		if R > g.range_max * 0.6:
			skill *= 1.0 + Career.mod("long_gun") * 0.5
	var sig_r: float = R * (0.006 + 0.024 * (1.0 - s.q)) * dir_ok * vis_pen / (e * skill)
	var sig_d: float = R * 0.0025 * dir_ok * vis_pen / (e * skill)
	# aim where the target will be when the shells arrive
	var lead_k := 0.7 + 0.3 * s.q
	var f := U.fwd(tgt.h)
	var ax: float = tgt.x + f.x * tgt.v * tof * lead_k
	var az: float = tgt.z + f.y * tgt.v * tof * lead_k
	var sv := {"n": 0, "shooter": s, "tgt": tgt, "aim": Vector2(ax, az), "manual": false, "shells": 0, "landed": 0, "hits": 0, "over": 0, "short": 0, "gun": g}
	if s.is_player:
		salvo_n += 1
		sv.n = salvo_n
		stats.salvos += 1
	_launch_shells(s, sv, ready, Vector2(ax, az), sig_r, sig_d, R, tof, 0.8, g)
	if s.is_player and g.dmg >= 0.5:
		_follow_salvo(sv)


## Manual fire: shells go where the captain clicked. No automatic lead.
func fire_at(s: Ship, aim: Vector2, ready: Array, g: Dictionary) -> void:
	var R := U.hyp(aim.x - s.x, aim.y - s.z)
	var tof := s.tof_for(R, g)
	var W: Dictionary = Data.WEATHER[weather]
	var e := s.eff()
	var dir_ok := 1.0 if s.mod_health("director") > 0.0 else 1.6
	var sig_r: float = R * 0.007 * dir_ok * (1.2 if W.night else 1.0) / e
	var sig_d: float = R * 0.0022 * dir_ok / e
	var tgt: Ship = null
	var bd := 600.0
	for o in ships:
		if o.team != s.team and o.alive:
			var d := U.hyp(o.x - aim.x, o.z - aim.y)
			if d < bd:
				bd = d; tgt = o
	salvo_n += 1
	stats.salvos += 1
	var sv := {"n": salvo_n, "shooter": s, "tgt": tgt, "aim": aim, "manual": true, "shells": 0, "landed": 0, "hits": 0, "over": 0, "short": 0, "gun": g}
	_launch_shells(s, sv, ready, aim, sig_r, sig_d, R, tof, 0.5, g)
	if g.dmg >= 0.5:
		_follow_salvo(sv)


func _launch_shells(s: Ship, sv: Dictionary, ready: Array, aim: Vector2, sig_r: float, sig_d: float, R: float, tof: float, bias_k: float, g: Dictionary) -> void:
	var brg := s.bearing_to(aim.x, aim.y)
	var Rp := U.hyp(aim.x - s.x, aim.y - s.z)
	var bias_r := U.gauss() * sig_r * bias_k
	var bias_d := U.gauss() * sig_d * bias_k
	var e := s.eff()
	var sz: float = g.size
	var muzzle_y: float = (12.0 if s.T.L > 170.0 else 8.0) if s.T.L > 50.0 else 3.0
	for j in ready.size():
		var m: Dictionary = ready[j]
		after(j * 0.12 * sz, func():
			if not s.alive or m.hp <= 0.0:
				return
			for k in g.per_mount:
				var rr: float = Rp + bias_r + U.gauss() * sig_r * 0.45
				var dd: float = bias_d + U.gauss() * sig_d * 0.6
				var tx: float = s.x + sin(brg) * rr + cos(brg) * dd
				var tz: float = s.z - cos(brg) * rr + sin(brg) * dd
				var side_off: float = (k - 0.5) * 1.5 * sz if g.per_mount > 1 else 0.0
				var mp := s.to_world_xz(m.x + cos(m.ang) * 8.0 * sz, sin(m.ang) * 8.0 * sz + side_off)
				var delay: float = k * 0.15 if sz < 0.5 else 0.0
				shells.append({"sx": mp.x, "sz": mp.y, "sy": muzzle_y, "tx": tx, "tz": tz, "t": -delay, "tof": tof * randf_range(0.98, 1.02),
					"apex": R * g.apex, "salvo": sv, "team": s.team, "pos": Vector3(mp.x, muzzle_y, mp.y), "prev": Vector3(mp.x, muzzle_y, mp.y),
					"dmg": g.dmg, "size": sz, "pen": g.get("pen", g.dmg * 0.3), "main": g == s.gun})
				sv.shells += 1
			m.recoil = 1.5
			var fp := s.to_world_xz(m.x + cos(m.ang) * 9.0 * sz, sin(m.ang) * 9.0 * sz)
			var wb: float = s.h + m.ang
			if s.shown:
				fx.flash(fp.x, muzzle_y + 1.0, fp.y, 7.0 * sz, 30.0 * sz, 0.25 * maxf(sz, 0.5), Color(1.0, 0.85, 0.55))
				fx.light(Vector3(fp.x, muzzle_y + 2.0, fp.y), 520.0 * sz, Color(1.0, 0.7, 0.4), 5.0 * sz, 0.28)
				# cordite smoke blown out ahead of the guns; it hangs over the line of battle and drifts
				fx.gun_smoke(fp.x, muzzle_y + 1.0, fp.y, sin(wb), -cos(wb), sz)
			sfx.gun(sz, fp, cam.position)
		)
	s.last_fired = t
	note_fired(s, g)
	if combat_t < 0.0 and (s.is_player or s.team != player.team):
		combat_t = t
		Audio.music(_battle_track())
	var rk := 1.0 - (Career.mod("gun_reload") * 0.5 if s.is_player else 0.0)
	for m in ready:
		m.reload = g.reload / e * randf_range(0.95, 1.08) * rk


func _follow_salvo(sv: Dictionary) -> void:
	if follow:
		camst.salvo = sv
		camst.hold = 0.0
		if slow_follow and speed > 0.25:
			prev_speed = speed
			set_speed(0.25)


func step_shells(dt: float) -> void:
	for sh in shells:
		sh.t += dt
		var f: float = clampf(sh.t / sh.tof, 0.0, 1.0)
		sh.prev = sh.pos
		sh.pos = Vector3(lerpf(sh.sx, sh.tx, f), sh.sy * (1.0 - f) + sh.apex * 4.0 * f * (1.0 - f), lerpf(sh.sz, sh.tz, f))
		if f >= 1.0 and not sh.get("done", false):
			sh.done = true
			land_shell(sh)
	shells = shells.filter(func(s): return not s.get("done", false))


func _draw_shells() -> void:
	for sh in shells:
		var p: Vector3 = sh.pos
		var dir: Vector3 = (sh.pos - sh.prev)
		if dir.length() < 0.01:
			dir = Vector3(sh.tx - sh.sx, 0, sh.tz - sh.sz).normalized()
		else:
			dir = dir.normalized()
		# same shape as always; main-battery shells are lighter, secondaries darker
		var main: bool = sh.get("main", true)
		var tail := clampf(camst.h * 0.05, 6.0, 120.0)
		var col: Color
		if sh.salvo.shooter == player:
			# your own shells are orange so you can follow them among the friendlies' fire
			col = Color(1.0, 0.6, 0.15) if main else Color(0.85, 0.42, 0.1)
		elif sh.team == "us":
			col = Color(1.0, 0.92, 0.7) if main else Color(0.8, 0.52, 0.28)
		else:
			col = Color(1.0, 0.6, 0.4) if main else Color(0.75, 0.38, 0.25)
		fx.tracer(p - dir * tail, p, col, clampf(camst.h * 0.0025, 0.5, 14.0))


func land_shell(sh: Dictionary) -> void:
	var sv: Dictionary = sh.salvo
	sv.landed += 1
	if _test.has("trace"):
		var k: String = sh.team + ("_hit" if false else "_shell")
		_dbg[k] = _dbg.get(k, 0) + 1
	if sv.shooter.is_player:
		stats.shells += 1
	var hit: Ship = null
	for s in ships:
		if s.team == sh.team or s.sink > 3.0 or s.submerged():
			continue
		if s.inside_hull(sh.tx, sh.tz, 0.5):
			hit = s
			break
	if hit:
		sv.hits += 1
		var l := hit.to_local_xz(sh.tx, sh.tz)
		var dmg: float = sh.get("dmg", 1.0)
		var deck := 2.5 if hit.T.L < 40.0 else 6.0
		if dmg >= 0.5 and hit.T.L < 40.0:
			# a heavy shell on a small boat: a sharp blast, not a destroyer-sized cloud
			fx.small_hit(sh.tx, deck, sh.tz, 0.35)
			fx.pyro_explosion(Vector3(sh.tx, deck, sh.tz), 2.5, 2.5)
			sfx.play("boom", Vector2(sh.tx, sh.tz), cam.position, 0.5)
		elif dmg >= 0.5:
			fx.boom(sh.tx, deck, sh.tz, false)
			sfx.play("boom", Vector2(sh.tx, sh.tz), cam.position, 0.5)
		else:
			fx.small_hit(sh.tx, deck, sh.tz, dmg)
		damage(hit, l.x, l.y, dmg, "shell", sv.shooter, sh.get("pen", dmg * 0.3))
		if sv.shooter.is_player:
			stats.hits += 1
			tally.hits += 1
			tally.damage_done += dmg
	elif terrain.is_land(sh.tx, sh.tz):
		var gy := terrain.height_at(sh.tx, sh.tz)
		fx.boom(sh.tx, gy + 2.0, sh.tz, false)
		for i in 6:
			fx.smoke(sh.tx + randf_range(-6, 6), gy + 3.0, sh.tz + randf_range(-6, 6), randf_range(-2, 2), randf_range(-2, 2), randf_range(5, 9), 2.0, randf_range(6, 10), 0.6, Color(0.5, 0.42, 0.3), 0.5)
		sfx.play("boom", Vector2(sh.tx, sh.tz), cam.position, 0.4)
	else:
		var ssz: float = sh.get("size", 1.0)
		if ssz >= 0.5:
			fx.shell_splash(sh.tx, sh.tz, ssz)
			sfx.play("splash", Vector2(sh.tx, sh.tz), cam.position, 0.4)
		else:
			fx.small_splash(sh.tx, sh.tz, ssz)
		var ref: Vector2 = Vector2(sv.tgt.x, sv.tgt.z) if sv.tgt else sv.aim
		var shooter: Ship = sv.shooter
		var to_shooter := U.hyp(sh.tx - shooter.x, sh.tz - shooter.z) < U.hyp(ref.x - shooter.x, ref.y - shooter.z)
		if to_shooter:
			sv.short += 1
		else:
			sv.over += 1
	if sv.landed == sv.shells:
		var s: Ship = sv.shooter
		# watching the fall of shot (or ranging it by radar) improves the solution
		if sv.tgt and not sv.manual and s.contact(sv.tgt):
			var straddle: bool = sv.short > 0 and sv.over > 0
			s.q = clampf(s.q + (0.28 if straddle else 0.16) * s.eff() * (1.0 + (Career.mod("solution") if s.is_player else 0.0)), 0.0, 0.95)
		# misses are shown by the splashes; hits speak for themselves in damage()
		if camst.salvo == sv:
			camst.hold = 2.0


# =====================================================================
# damage
# =====================================================================

## Apply one hit at ship coordinates (lx, lz). dmg: 5-inch shell = 1.0. kind: "shell" or "torpedo".
## Builds one message that says what the hit did ("Hit aft: Mount 54 knocked out; fire aft").
func damage(s: Ship, lx: float, lz: float, dmg: float, kind: String, shooter: Ship = null, pen := -1.0) -> void:
	if not s.alive:
		return
	if shooter != null:
		s.last_hit_by = shooter
		s.last_hit_kind = kind
	var lamp_hit := lights.hit(s, lx, dmg) if kind == "shell" else ""
	# armour: a shell that cannot get through the belt only scratches the ship
	var ar := s.armor()
	if kind != "torpedo" and ar > 0.0:
		if pen < 0.0:
			pen = dmg * 0.3
		dmg *= clampf(pen / ar, 0.15, 1.0)
	var isp := s.is_player
	var best = null
	var bd := 1e9
	for m in s.modules:
		var d: float = absf(m.x - lx) + (0.0 if m.kind == "mount" or m.kind == "torp" else 1.5)
		if d < bd:
			bd = d; best = m
	var small = s.T.L < 40.0
	var raw := randf_range(18, 40) if kind == "torpedo" else randf_range(3, 10) * dmg * (0.7 if small else 1.0)
	if kind == "depth charge":
		raw = randf_range(1, 4) * dmg
	# light guns barely scratch a big steel ship
	var light_vs_big = kind != "torpedo" and not small and dmg < 0.3
	if light_vs_big:
		raw *= 0.25
	var crew_loss := int(raw) + (1 if randf() < raw - floorf(raw) else 0)
	s.crew = maxi(0, s.crew - crew_loss)
	var seen_by_player: bool = player.contact(s)
	var reach := 14.0 if kind == "torpedo" else (2.5 if small else 7.0)
	var what: Array = []   # what this hit did, in words
	if lamp_hit != "":
		what.append(lamp_hit)
	if best and bd < reach:
		var before: float = best.hp
		best.hp = maxf(0.0, best.hp - dmg * (4.0 if kind == "torpedo" else 1.0))
		if best.ref != null:
			best.ref.hp = best.hp   # the mount or tube itself stops working
		if best.hp <= 0.0 and before > 0.0:
			match best.kind:
				"mount": what.append("%s knocked out" % _pretty(best.label))
				"torp": what.append("%s wrecked" % _pretty(best.label))
				"bridge": what.append("bridge wrecked, conning from aft")
				"director": what.append("gun director destroyed, guns in local control")
				"engine": what.append("%s out of action" % best.label.to_lower())
				"steering": what.append("steering gear destroyed, rudder jammed")
				"magazine": what.append("%s flooded to prevent an explosion" % best.label.to_lower())
				"fuel": what.append("gas tanks holed")
				"cargo": what.append("%s wrecked" % best.label.to_lower())
				"oil": what.append("%s ruptured, oil burning" % best.label.to_lower())
			if best.kind == "steering":
				s.rud_jam_until = 1e9
			if best.kind == "torp" and best.ref.left > 0 and randf() < 0.18:
				var mx: float = best.x
				after(0.4, func():
					var wp := s.to_world_xz(mx, 0.0)
					fx.boom(wp.x, 6.0, wp.y, true)
					sfx.play("boom", wp, cam.position, 1.0)
					say(("Our " if isp else s.ship_name + ": ") + "torpedo warheads detonated!", "bad" if isp else "good")
					s.flood += 160.0
					add_hole(s, mx, 1.0 if randf() < 0.5 else -1.0, 6.0)
					s.crew = maxi(0, s.crew - 25)
					add_fire(s, mx, 0.0, 1.0)
				)
				best.ref.left = 0
		elif best.hp > 0.0 and before > best.hp and dmg >= 0.5:
			# damaged, still working
			match best.kind:
				"mount": what.append("%s damaged" % _pretty(best.label))
				"bridge": what.append("bridge damaged")
				"director": what.append("director hit")
				"engine": what.append("%s hit, losing steam" % best.label.to_lower())
				"torp": what.append("%s damaged" % _pretty(best.label))
		if best.kind == "steering" and best.hp > 0.0 and randf() < 0.3:
			s.rud_jam_until = t + 20.0
			what.append("rudder jammed")
		# gasoline on PT boats and oil in tankers catch fire easily
		if best.kind == "fuel" and randf() < 0.5 * minf(1.0, dmg * 3.0):
			var f1 := add_fire(s, best.x, 0.0, 1.0)
			what.append("gasoline fire" + ("" if f1 == "" else " " + f1))
		if best.kind == "oil" and randf() < 0.6 * minf(1.0, dmg * 2.0):
			var f2 := add_fire(s, best.x, 0.0, 1.2)
			if f2 != "":
				what.append("oil fire " + f2)
		if best.kind == "magazine" and randf() < ((0.12 if s.torp_n() < 3.0 else 0.04) if kind == "torpedo" else 0.035) * ((mag_chance() * (1.0 - Career.mod("magazine"))) if isp else 1.0):
			magazine_boom(s, best.x)
			return
	# carriers: bombs and heavy shells hole the flight deck and start fires among the fuelled planes
	if s.has_fdeck() and kind in ["bomb", "shell"] and dmg >= 1.5:
		_carrier_hit(s, lx, lz, dmg, kind, what)
	# shell holes near the waterline and torpedo hits let the sea in
	if s.T.get("ground", false):
		pass   # concrete and earth don't flood
	elif kind == "depth charge":
		if randf() < 0.5 * minf(1.0, dmg / 2.0):
			what.append(add_hole(s, lx, 1.0 if randf() < 0.5 else -1.0, 2.0 * dmg))
		if dmg >= 2.5 and randf() < 0.3:
			s.flood += s.T.displacement * 0.05
			what.append("pressure hull cracked")
	elif kind == "torpedo":
		# a big hole: the first rush of water comes in at once, then it keeps flooding until patched
		var tn := s.torp_n()
		if tn < 1.6:
			# destroyers and smaller: one torpedo usually finishes her
			what.append(add_hole(s, lx, 1.0 if lz >= 0.0 else -1.0, 12.0 * clampf(s.T.displacement / 2500.0, 0.4, 3.0)))
			s.flood += s.T.displacement * 0.10
		else:
			# big ships: side protection and many compartments. Each torpedo floods about a
			# 1/torp_n share of what sinks her (0.9 at once, the rest through the hole until the
			# damage control parties, more of them on a big ship, shore it up)
			var share := s.flood_cap() / tn
			what.append(add_hole(s, lx, 1.0 if lz >= 0.0 else -1.0, 0.6 * share / 132.0, s.dc_parties()))
			s.flood += share * 0.9
			if s.flood > s.flood_cap() * 0.55 and s.flood - share * 0.9 <= s.flood_cap() * 0.55:
				what.append("listing heavily")
	elif randf() < 0.45 * minf(1.0, dmg * 1.5) * (0.7 if s.T.displacement > 8000.0 else 1.0):
		# big ships have more compartments between a hole and the sea: slower flooding per hit
		var big_k := pow(clampf(2500.0 / s.T.displacement, 0.05, 1.0), 0.5)
		var hole := add_hole(s, lx, 1.0 if lz >= 0.0 else -1.0, randf_range(1.0, 3.0) * dmg * (0.12 if small else big_k))
		if dmg >= 0.5 or small:
			what.append(hole)   # light shells only nick a big hull; not worth a report
	if randf() < (0.8 if kind == "torpedo" else 0.4 * minf(1.0, dmg * 2.0) * (0.3 if light_vs_big else 1.0)):
		var f3 := add_fire(s, lx, lz, 0.8 if kind == "torpedo" else 0.4)
		if f3 != "":
			what.append("fire started " + f3)
	_hit_report(s, lx, what, dmg, kind, seen_by_player, shooter != null and shooter.is_player)


## A bomb or heavy shell on a carrier. It holes the flight deck (no launches or landings until
## the deck crews patch it: about 2-3 minutes a hole, one hole at a time, longer in a Japanese
## carrier), wrecks the planes parked where it lands, and bursts in the hangar, where fuelled and
## armed planes make the fire much worse (Midway: the Japanese carriers were caught refuelling
## and rearming their strike).
func _carrier_hit(s: Ship, lx: float, lz: float, dmg: float, kind: String, what: Array) -> void:
	var fd: Dictionary = s.T.fdeck
	if lx < float(fd.back) or lx > float(fd.front):
		return
	if randf() > (0.9 if kind == "bomb" else 0.5):
		return
	var ijn: bool = s.T.get("nation", "us") == "ijn"
	var secs := (70.0 + 18.0 * dmg) * (1.35 if ijn else 1.0)
	s.deck_holes.append({"lx": lx, "lz": clampf(lz, float(fd.zmin) + 3.0, float(fd.zmax) - 3.0), "fix": 0.0, "t": secs})
	var mm := "%d:%02d" % [int(secs) / 60, int(secs) % 60]
	if s.is_player and s.deck_holes.size() == 1:
		say("The flight deck is holed! No launches or recoveries until it is patched, about %s." % mm, "bad")
	else:
		what.append("flight deck holed" + (" (no flying for about %s)" % mm if s.deck_holes.size() == 1 else ""))
	var wrecked: int = air.deck_hit(s, lx, lz, 9.0)
	if wrecked > 0:
		what.append("%d plane%s wrecked on deck" % [wrecked, "" if wrecked == 1 else "s"])
	# the bomb bursts in the hangar: fuel and ordnance feed the fire
	var fuel: float = air.fuel_load(s)
	var f := add_fire(s, lx, lz, 0.35 + 0.55 * fuel + 0.12 * wrecked)
	if fuel > 0.5 and randf() < 0.35 * fuel:
		what.append("bombs and torpedoes exploding in the hangar")
		s.crew = maxi(0, s.crew - randi_range(20, 60))
		add_fire(s, lx + randf_range(-25.0, 25.0), 0.0, 0.8)
		after(0.8, func():
			var wp := s.to_world_xz(lx, lz)
			fx.boom(wp.x, float(fd.y), wp.y, true)
			sfx.play("boom", wp, cam.position, 1.0))
	elif f != "":
		what.append("hangar fire")


## A big carrier fire spreads along the hangar, and one near the aviation gasoline can set off
## the vapour (Lexington at the Coral Sea, Taiho at the Philippine Sea): a heavy explosion that
## starts more fires and floods, but does not blow her apart like a magazine.
func _carrier_fire_spread(s: Ship, dt: float) -> void:
	var span := maxf(8.0, s.T.L * 0.08)
	var fd: Dictionary = s.T.fdeck
	for i in s.fires.size():
		var f: Dictionary = s.fires[i]
		if f.int > 0.9 and s.fires.size() < 7 and randf() < dt * 0.03 * f.int:
			var nx: float = clampf(f.lx + span * 1.3 * (1.0 if randf() < 0.5 else -1.0), float(fd.back), float(fd.front))
			if add_fire(s, nx, 0.0, 0.45) != "" and s.is_player:
				say("The fire is spreading along the hangar deck!", "bad")
		if f.int > 1.0:
			for m in s.modules:
				if m.kind == "fuel" and absf(m.x - f.lx) < span * 1.2 and not s.get_meta("vapour", false) and randf() < dt * 0.003 * f.int:
					s.set_meta("vapour", true)
					_vapour_blast(s, m.x)
					return


func _vapour_blast(s: Ship, mx: float) -> void:
	var w := s.to_world_xz(mx, 0.0)
	fx.boom(w.x, 12.0, w.y, true)
	fx.boom(w.x + randf_range(-15, 15), 16.0, w.y + randf_range(-15, 15), true)
	fx.debris(w.x, 14.0, w.y, 40, 30.0)
	fx.light(Vector3(w.x, 50.0, w.y), 2600.0, Color(1.0, 0.62, 0.3), 12.0, 2.0)
	sfx.play("boom_big", w, cam.position, 1.3)
	s.crew = maxi(0, s.crew - int(s.T.crew * 0.06))
	s.flood += s.flood_cap() / s.torp_n() * 0.7
	for k in 3:
		add_fire(s, mx + randf_range(-40.0, 40.0), 0.0, 1.0)
	var fd: Dictionary = s.T.fdeck
	s.deck_holes.append({"lx": clampf(mx, float(fd.back), float(fd.front)), "lz": 0.0, "fix": 0.0, "t": 200.0})
	air.deck_hit(s, mx, 0.0, 30.0)
	if s.is_player:
		shake = maxf(shake, 2.2)
		say("Gasoline vapour explosion below decks! Fires all through the hangar.", "bad")
	elif player.contact(s):
		say("%s is shaken by a huge explosion: her gasoline has gone up!" % s.ship_name, "good" if s.team != player.team else "bad")


## Flight deck repairs: one hole at a time, held up by fire nearby. Says when the deck is open.
func _step_deck_repair(s: Ship, dt: float, e: float) -> void:
	if s.deck_holes.is_empty():
		return
	# a fleet carrier's big crew has two deck repair parties, a light or escort carrier one
	var parties := 2 if s.T.crew >= 2000 else 1
	var span := maxf(8.0, s.T.L * 0.08)
	var done := []
	for i in mini(parties, s.deck_holes.size()):
		var dh: Dictionary = s.deck_holes[i]
		var burning := false
		for f in s.fires:
			if absf(f.lx - float(dh.lx)) < span * 1.5 and f.int > 0.6:
				burning = true
		dh.held = burning
		if burning:
			if s.is_player and not dh.get("held_said", false):
				dh.held_said = true
				say("Flight deck: the repair party cannot work on a hole until the fire there is out.", "bad")
			continue
		dh.fix = float(dh.fix) + dt * e * (1.0 + (Career.mod("dc_rate") if s.is_player else 0.0)) / float(dh.t)
		if dh.fix >= 1.0:
			done.append(dh)
	if done.is_empty():
		return
	for dh in done:
		s.deck_holes.erase(dh)
		s.deck_patches.append([dh.lx, dh.lz])
	if s.is_player or player.contact(s):
		if s.deck_holes.is_empty():
			say("Flight deck repaired: ready to launch and recover aircraft again." if s.is_player else "%s has patched her flight deck." % s.ship_name, "good" if s.team == player.team else "bad")
		elif s.is_player:
			var left := s.deck_repair_left()
			say("Flight deck: %s patched, %d to go, about %d:%02d." % ["one hole" if done.size() == 1 else "two holes", s.deck_holes.size(), int(left) / 60, int(left) % 60], "good")


## Hit reports are gathered for half a second so a salvo that lands three shells makes one line:
## "Yamato: hits amidships and aft: Turret 2 knocked out; fire started aft". Hits that broke nothing
## are summed up now and then, and only for the player's own shooting or hits on the player's ship.
## Other friendly ships' hits are only reported when something important broke.
var _pending := {}   # ship name -> {t, who, tone, where: [], what: [], head, isp, mine, dmg}

func _hit_report(s: Ship, lx: float, what: Array, dmg: float, kind: String, seen: bool, mine: bool) -> void:
	var isp := s.is_player
	if not isp and not seen:
		return
	var where := "forward" if lx > s.T.L * 0.15 else ("aft" if lx < -s.T.L * 0.15 else "amidships")
	if s.T.get("ground", false):
		where = ""               # a battery or a dump has no bow and stern
		if not s.alive:
			return
	var key: String = s.ship_name
	if isp and kind == "torpedo":
		shake = maxf(shake, 2.0)
	if not _pending.has(key):
		_pending[key] = {"t": t, "isp": isp, "mine": mine, "where": [], "what": [], "torpedo": false, "dmg": 0.0, "ship": s}
	var pd: Dictionary = _pending[key]
	if not pd.where.has(where):
		pd.where.append(where)
	for w in what:
		if not pd.what.has(w):
			pd.what.append(w)
	pd.torpedo = pd.torpedo or kind == "torpedo"
	pd.dc = pd.get("dc", false) or kind == "depth charge"
	pd.mine = pd.mine or mine
	pd.dmg = maxf(pd.dmg, dmg)


func _flush_hit_reports() -> void:
	if _pending.is_empty():
		return
	var done := []
	for key in _pending:
		var pd: Dictionary = _pending[key]
		if t - pd.t < 0.6:
			continue
		done.append(key)
		var isp: bool = pd.isp
		var who: String = "" if isp else key + ": "
		var tone: String = "bad" if isp else "good"
		var head: String = ("Torpedo hit" if pd.torpedo else "Hit") if pd.where.size() == 1 else ("Torpedo hits" if pd.torpedo else "Hits")
		if pd.get("dc", false):
			head = "Depth charges close aboard"
		var where: String = " and ".join(pd.where) if pd.where.size() <= 2 else "all along the ship"
		if pd.ship is Ship and pd.ship.T.get("ground", false):
			where = "on the position"
		if not pd.what.is_empty():
			var important := false
			for w in pd.what:
				for mark in ["knocked out", "out of action", "wrecked", "destroyed", "flooded to prevent", "jammed", "burnt", "shot out"]:
					if mark in w:
						important = true
			# consorts' hits: only the big news
			if not (isp or pd.mine) and not important:
				continue
			var txt: String = "%s%s %s: %s." % [who, head, where, "; ".join(pd.what)]
			say(txt[0].to_upper() + txt.substr(1), tone)
			continue
		if not (isp or pd.mine):
			continue
		var gap := 6.0 if pd.dmg >= 0.5 else 10.0
		if t - _hit_msg_t.get(key, -99.0) < gap:
			continue
		_hit_msg_t[key] = t
		if pd.dmg >= 0.5:
			say("%s%s %s, no serious damage." % [who, head, where], tone)
		elif isp:
			say("Under light gunfire %s, no serious damage." % where, tone)
		else:
			say("%shit by our light guns %s." % [who, where], tone)
	for key in done:
		_pending.erase(key)


func _pretty(label: String) -> String:
	# "Mount51" -> "Mount 51"
	var out := ""
	var added := false
	for ch in label:
		if not added and ch >= "0" and ch <= "9":
			out += " "
			added = true
		out += ch
	return out


## Opens a hole; returns words for the hit report ("flooding forward, starboard side").
## dc = how many damage control parties work on it (big ships: torpedo holes).
func add_hole(s: Ship, lx: float, side: float, rate: float, dc := 1.0) -> String:
	var hl := {"lx": lx, "side": side, "rate": rate, "fix": 0.0}
	if dc > 1.0:
		hl.dc = dc
	s.holes.append(hl)
	var where := "forward" if lx > s.T.L * 0.15 else ("aft" if lx < -s.T.L * 0.15 else "amidships")
	return "flooding %s, %s side" % [where, "starboard" if side > 0.0 else "port"]


## Starts (or feeds) a fire; returns where it started for the hit report, "" if it only grew.
func add_fire(s: Ship, lx: float, lz: float, intensity: float) -> String:
	var span := maxf(8.0, s.T.L * 0.08) if s.T.L > 50.0 else 3.0
	for f in s.fires:
		if absf(f.lx - lx) < span:
			f.int = minf(1.5, f.int + intensity * 0.6)
			return ""
	s.fires.append({"lx": lx, "lz": clampf(lz, -s.T.B * 0.25, s.T.B * 0.25), "int": intensity})
	return "forward" if lx > s.T.L * 0.15 else ("aft" if lx < -s.T.L * 0.15 else "amidships")


## What we say when a land target is knocked out (it does not sink).
## "Sunk ships. Destroyed shore targets." for the career log.
func _sunk_line() -> String:
	var land: Array = stats.get("land", [])
	var ships_sunk: Array = stats.sunk.filter(func(n): return not land.has(n))
	var out := ""
	if not ships_sunk.is_empty():
		out += "Sunk %s. " % ", ".join(ships_sunk)
	if not land.is_empty():
		out += "Destroyed %s." % ", ".join(land)
	return out.strip_edges()


func _knocked_out_msg(s: Ship) -> String:
	if s.type_id == "airfield":
		return "%s is wrecked: no more planes can take off from it!" % s.ship_name
	if s.type_id == "supply_dump":
		return "%s destroyed! Fires are spreading through the stores." % s.ship_name
	return "%s silenced! The guns are wrecked." % s.ship_name


func magazine_boom(s: Ship, mx: float) -> void:
	var w := s.to_world_xz(mx, 0.0)
	fx.boom(w.x, 10.0, w.y, true)
	fx.boom(w.x + randf_range(-20, 20), 14.0, w.y + randf_range(-20, 20), true)
	fx.debris(w.x, 12.0, w.y, 70, 45.0)
	fx.pyro_explosion(Vector3(w.x, 8.0, w.y), 22.0, 14.0)
	fx.light(Vector3(w.x, 60.0, w.y), 3200.0, Color(1.0, 0.6, 0.25), 16.0, 2.5)
	for i in 40:
		var c := Color(0.1 + randf() * 0.08, 0.09 + randf() * 0.07, 0.08 + randf() * 0.06)
		fx.smoke(w.x + randf_range(-25, 25), randf_range(10, 60), w.y + randf_range(-25, 25), randf_range(-4, 4), randf_range(-4, 4), randf_range(10, 18), randf_range(0.8, 1.4), randf_range(70, 120), randf_range(0.6, 0.85), c, 3.0, 160.0, true)
	s.mag_blown = true
	s.crew = maxi(0, int(round(s.crew * 0.08)))
	s.flood = s.T.displacement * 2.0
	if s.T.get("ground", false):
		say("%s: the ammunition store has gone up!" % s.ship_name, "good" if s.team != player.team else "bad")
	else:
		say("MAGAZINE EXPLOSION! The ship is breaking up!" if s.is_player else "%s has blown up! Magazine explosion!" % s.ship_name, "bad" if s.is_player else "good")
	shake = maxf(shake, 3.0 if s.is_player else 1.0)
	sfx.play("boom_big", w, cam.position, 1.6)


# =====================================================================
# torpedoes
# =====================================================================

func launch_torps(s: Ship, tgt: Ship, only_mount := -1) -> int:
	if s.has_meta("hold_fire"):
		return 0
	# AI: aim at the intercept point
	var ip: Array = s.torp_intercept(tgt, s.x, s.z)
	var p: Vector2 = ip[0]
	var brg := s.bearing_to(p.x, p.y)
	var rb := U.ang_d(s.h, brg)
	var ok: Array = s.torp_mounts_for(brg)
	if only_mount >= 0:
		ok = ok.filter(func(i): return i == only_mount)
	# AI PT boats only fire when the bow is nearly on the mark
	if not ok.is_empty() and s.torps[ok[0]].fixed and absf(rb) > deg_to_rad(12.0):
		return 0
	return fire_torps_along(s, brg, ok)


## Fire torpedoes along a compass bearing from the given mounts.
## Fixed racks (PT boats) fire two at a time, one from each side; trainable mounts fire one
## mount's full load in a fan.
func fire_torps_along(s: Ship, brg: float, mounts: Array) -> int:
	if mounts.is_empty() or (s.is_sub() and s.depth == 2):
		return 0
	var TT: Dictionary = s.T.torp
	var spd := s.torp_speed()
	var e := s.eff()
	var fired := 0
	var fixed: bool = s.torps[mounts[0]].fixed
	var use: Array = mounts.slice(0, 2) if fixed else mounts.slice(0, 1)
	for j in use.size():
		var m: Dictionary = s.torps[use[j]]
		m.ang = 0.0 if m.fixed else U.ang_d(s.h, brg)
		var count: int = m.left
		var spread := deg_to_rad(2.0 if m.fixed else 1.4)
		for k in count:
			var off: float = (k - (count - 1) / 2.0) * spread
			var lz := 0.0
			if m.fixed:
				var sd := -1.0 if j == 0 else 1.0
				off = spread * 0.5 * sd
				lz = s.T.B * 0.4 * sd
			var a: float = brg + off + U.gauss() * deg_to_rad(0.5) / e
			var mp := s.to_world_xz(m.x, lz)
			after(k * 0.6 + j * 0.35, func():
				torps.append({"x": mp.x + sin(a) * 6.0, "z": mp.y - cos(a) * 6.0, "h": a, "v": spd, "left": TT.range, "team": s.team, "owner": s, "dud": randf() < TT.dud, "warned": false, "depth": 3.0})
				sfx.play("torp", mp, cam.position, 0.4)
			)
		m.left = 0
		fired += count
	if s.is_player:
		stats.torps += fired
		tally.torps += fired
	if combat_t < 0.0 and fired > 0 and (s.is_player or s.team != player.team):
		combat_t = t
	return fired


func step_torps(dt: float) -> void:
	for tp in torps:
		var d: float = tp.v * dt
		tp.x += sin(tp.h) * d
		tp.z -= cos(tp.h) * d
		tp.left -= d
		# enemy wakes are invisible until a lookout on one of our ships spots them (see below)
		if randf() < dt * 18.0 and (tp.team == player.team or tp.warned):
			fx.foam(tp.x, tp.z, 0, 0, randf_range(0.8, 1.4), 0.5, randf_range(4, 7), 0.6)
		for s in ships:
			if s.team == tp.team or s.sink > 2.0 or (s.is_sub() and s.depth == 2):
				continue
			if s.inside_hull(tp.x, tp.z, 0.8):
				# torpedoes set to run at warship depth pass under shallow craft
				if s.T.get("draft", 4.0) < tp.get("depth", 3.0) * 0.6:
					if not tp.get("under", false):
						tp.under = true
						if tp.team == "us" and not _under_msg:
							_under_msg = true
							say("Our torpedo ran under %s: too shallow for it. Use the guns." % s.ship_name)
					continue
				tp.dead = true
				if tp.dud:
					if s.is_player or tp.team == "us":
						say("Torpedo hit %s, but it was a dud." % s.ship_name if tp.team == "us" else "Torpedo struck us but did not explode!", "" if tp.team == "us" else "good")
					break
				var l = s.to_local_xz(tp.x, tp.z)
				if _test.has("trace"):
					print("  [%.1f] torpedo from %s hits %s" % [t, tp.owner.ship_name if tp.owner else "?", s.ship_name])
				fx.boom(tp.x, 2.0, tp.z, true)
				for i in 20:
					fx.add(Fx.SPLASH, tp.x + randf_range(-6, 6), 3.0, tp.z + randf_range(-6, 6), 0, 0, 0, randf_range(6, 10), 14.0, 3.5, 1.0, Color(0.95, 0.98, 1.0), 1.0)
				sfx.play("boom_big", Vector2(tp.x, tp.z), cam.position, 1.2)
				if s.is_player:
					shake = maxf(shake, 2.0)
					tally.torp_hits_taken += 1
				if tp.team == "us":
					stats.torp_hits += 1
					if tp.owner == player:
						tally.torp_hits += 1
						tally.damage_done += 8.0
				damage(s, l.x, l.y, 1.0, "torpedo", tp.owner)
				if tp.get("air", false):
					s.last_hit_kind = "air_torpedo"     # dropped by a plane: the air group's work
				break
		# warn the player about wakes the lookouts can see
		if not tp.warned and tp.team != player.team and player.alive:
			var W: Dictionary = Data.WEATHER[weather]
			var see := 450.0 if W.night else (400.0 if weather == "fog" else (800.0 if weather == "overcast" else 1000.0))
			see *= 1.0 + 0.3 * Career.mod("lookouts")
			var dist := 1e9
			for o in ships:
				if o.team == player.team and o.alive and not o.is_sub() and o.T.get("crew", 0) >= 10:
					dist = minf(dist, U.hyp(tp.x - o.x, tp.z - o.z))
			if dist < see:
				tp.warned = true
				if t - _torp_warn_t > 4.0 and U.hyp(tp.x - player.x, tp.z - player.z) < 4000.0:
					_torp_warn_t = t
					say("Torpedo wakes! Bearing %s." % U.deg3(player.bearing_to(tp.x, tp.z)), "bad")
					tally.torps_seen += 1
					sfx.play("alarm", Vector2(player.x, player.z), cam.position, 0.6)
		if tp.left <= 0.0 or terrain.is_land(tp.x, tp.z):
			tp.dead = true
	for tp in torps:
		if tp.get("under", false):
			var still := false
			for o in ships:
				if o.team != tp.team and o.inside_hull(tp.x, tp.z, 1.0):
					still = true
			if not still:
				tp.under = false
	torps = torps.filter(func(tp): return not tp.get("dead", false))


# =====================================================================
# ships
# =====================================================================

func step_ship(s: Ship, dt: float) -> void:
	if s.escaped:
		return
	var TT: Dictionary = s.T
	var e := s.eff()
	if TT.get("ground", false):
		_step_shore(s, dt)
		return
	if s.role() == "survivors":
		_step_raft(s, dt)
		return
	if s.alive:
		var target_v: float = Data.TELE[s.tele].kn * Data.KN
		var mx := s.max_kn() * Data.KN * (1.0 + (Career.mod("speed") if s.is_player else 0.0))
		var want := clampf(target_v, -mx * 0.4, mx)
		var ag: float = 1.0 + (Career.mod("agility") if s.is_player else 0.0)
		s.v += clampf(want - s.v, -0.4 * dt * ag, 0.25 * dt * ag)
		if t > s.rud_jam_until:
			s.rud += clampf(s.rud_cmd - s.rud, -4.0 * dt * ag, 4.0 * dt * ag)
		var turn: float = (s.rud / 35.0) * deg_to_rad(TT.turn) * clampf(s.v / (25.0 * Data.KN), -0.5, 1.15)
		s.h = fposmod(s.h + turn * dt, TAU)
		# flooding, pumping and repairs
		var inflow := 0.0
		var sd := 0.0
		var fw := 0.0
		for hl in s.holes:
			var rate: float = hl.rate * (1.0 - hl.fix)
			inflow += rate
			sd += rate * hl.side
			fw += rate * clampf(hl.lx / 50.0, -1.0, 1.0)
			var was_fixed: bool = hl.fix >= 0.9
			hl.fix = minf(0.92, hl.fix + dt * 0.012 * e * (1.0 + (Career.mod("dc_rate") if s.is_player else 0.0)) / maxf(1.0, hl.rate / (4.0 * float(hl.get("dc", 1.0)))))
			if s.is_player and not was_fixed and hl.fix >= 0.9:
				tally.holes_fixed += 1
		var pump := 1.6 * e * pow(TT.displacement / 2500.0, 0.7) * (1.0 + (Career.mod("pump") if s.is_player else 0.0))
		s.flood = maxf(0.0, s.flood + (inflow - pump) * dt)
		s.flood_side = lerpf(s.flood_side, sd / inflow if inflow > 0.0 else s.flood_side * 0.99, dt * 0.2)
		s.flood_fwd = lerpf(s.flood_fwd, fw / inflow if inflow > 0.0 else s.flood_fwd * 0.99, dt * 0.2)
		# fires spread, hurt crew and equipment; damage control fights them. In a carrier the
		# fuelled and armed planes in the hangar feed the fire, and it spreads along the hangar;
		# US damage control (foam, fog nozzles, trained parties) beat the Japanese
		var cvk := 0.0
		var dck := 1.0
		if s.has_fdeck():
			cvk = 0.004 + 0.02 * air.fuel_load(s)
			dck = 0.75 if TT.get("nation", "us") == "ijn" else 1.0
			_step_deck_repair(s, dt, e)
			_carrier_fire_spread(s, dt)
		for f in s.fires:
			f.int += dt * (0.025 + cvk - 0.06 * e * dck * (1.0 + (Career.mod("fire_fight") if s.is_player else 0.0)))
			# casualties from fire scale with how many men are aboard
			if randf() < dt * 0.25 * f.int * clampf(sqrt(float(TT.crew) / 300.0), 0.2, 3.0):
				s.crew = maxi(0, s.crew - 1)
			for m in s.modules:
				if absf(m.x - f.lx) < 6.0 and m.hp > 0.0:
					m.hp = maxf(0.0, m.hp - dt * 0.02 * f.int)
					if m.ref != null:
						m.ref.hp = m.hp
					if m.hp <= 0.0 and (s.is_player or player.contact(s)):
						say("%s%s burnt out by the fire." % ["" if s.is_player else s.ship_name + ": ", _pretty(m.label)], "bad" if s.is_player else "good")
					if m.kind == "magazine" and f.int > 0.8 and randf() < dt * 0.0015 * ((mag_chance() * (1.0 - Career.mod("magazine"))) if s.is_player else 1.0):
						magazine_boom(s, m.x)
						return
		var nf := s.fires.size()
		s.fires = s.fires.filter(func(f): return f.int > 0.03)
		if s.is_player and nf > s.fires.size():
			say("Fire extinguished.", "good")
			tally.fires_out += nf - s.fires.size()
		var cap := s.flood_cap()
		var fl := s.flood / cap
		s.roll = lerpf(s.roll, deg_to_rad(clampf(s.flood_side * fl * 26.0, -40.0, 40.0)), dt * 0.4)
		s.pitch = lerpf(s.pitch, deg_to_rad(clampf(s.flood_fwd * fl * 4.0, -8.0, 8.0)), dt * 0.4)
		s.sink = lerpf(s.sink, fl * 1.3, dt * 0.3)
		if s.flood >= cap or s.crew <= 0:
			s.alive = false
			s.sinking = 0.001
			s.fire = false
			if s.T.get("ground", false):
				say(_knocked_out_msg(s), "good" if s.team != player.team else "bad")
			else:
				var burnt := s.crew <= 0 and s.fires.size() >= 3
				if s.is_player:
					say("Abandon ship! The fires are out of control." if burnt else "Abandon ship! She is going down.", "bad")
				else:
					say(("%s is burning from end to end and has been abandoned!" if burnt else "%s is sinking!") % s.ship_name, "good" if s.team != player.team else "bad")
				sfx.play("creak", Vector2(s.x, s.z), cam.position, 0.9)
			if s.team != player.team:
				stats.sunk.append(s.ship_name)
				if s.T.get("ground", false):
					stats.land = stats.get("land", [])
					stats.land.append(s.ship_name)
				if s.last_hit_by == player:
					tally.kills += 1
					var by := "torp" if s.last_hit_kind == "torpedo" else ("air" if s.last_hit_kind in ["bomb", "strafe", "air_torpedo"] else "gun")
					tally[by + "_kills"] = int(tally.get(by + "_kills", 0)) + 1
					tally.kill_list.append({"cls": s.cls(), "by": by, "name": s.ship_name})
					if s.cls() in ["bb", "cv", "cvl"]:
						tally.big_kill = true
					if s.is_sub():
						stats.sub_kill = true
			elif s != player and s.T.get("crew", 0) >= 10:
				stats.lost_friends = stats.get("lost_friends", [])
				stats.lost_friends.append(s.ship_name)
				_launch_rafts(s)
	elif s.gone:
		return      # on the bottom: her burning oil is in `wrecks` now
	else:
		s.sinking += dt
		var fast := 3.0 if s.mag_blown else 1.0
		s.v *= exp(-dt * 0.5)
		s.roll = lerpf(s.roll, (1.0 if s.flood_side >= 0.0 else -1.0) * deg_to_rad(30.0 if s.mag_blown else 70.0), dt * 0.03 * fast)
		s.pitch = lerpf(s.pitch, (1.0 if s.flood_fwd >= 0.0 else -1.0) * deg_to_rad(12.0), dt * 0.03 * fast)
		s.sink += dt * 0.12 * fast
		if randf() < dt * 2.0 and not TT.get("ground", false):
			fx.oil(s.x + randf_range(-20, 20), s.z + randf_range(-20, 20), randf_range(8, 18))
		if randf() < dt * 0.8 and not TT.get("ground", false):
			fx.debris(s.x + randf_range(-30, 30), 2.0, s.z + randf_range(-30, 30), 2, 4.0)
		if (not s.fires.is_empty() or s.mag_blown) and randf() < dt * 1.2:
			fx.plume(s.x + randf_range(-TT.L * 0.25, TT.L * 0.25), 4.0, s.z + randf_range(-10, 10), 0.9)
		if s.sink > 16.0:
			s.gone = true
			# burning fuel on the water where she went down
			if TT.L > 60.0 and not TT.get("ground", false) and (not s.fires.is_empty() or s.mag_blown or randf() < 0.5):
				wrecks.append({"x": s.x, "z": s.z, "r": clampf(TT.L * 0.25, 15.0, 60.0), "k": clampf(TT.L / 180.0, 0.4, 1.2) * (1.4 if s.mag_blown else 1.0),
					"age": 0.0, "life": randf_range(160.0, 260.0)})
		for f in s.fires:
			f.int *= exp(-dt * 0.1)
	var fv := U.fwd(s.h)
	# shoal water: a ship that runs onto the beach stops dead and takes damage
	if not terrain.islands.is_empty() and s.alive and not s.is_sub():
		var nx: float = s.x + fv.x * s.v * dt + fv.x * TT.L * 0.5
		var nz: float = s.z + fv.y * s.v * dt + fv.y * TT.L * 0.5
		if terrain.height_at(nx, nz) > -TT.get("draft", 4.0) * 0.8 and s.v > 0.0:
			if not s.aground:
				s.aground = true
				var hard: bool = s.v > 8.0 * Data.KN
				if hard:
					s.flood += TT.displacement * 0.04
					add_hole(s, TT.L * 0.4, 1.0 if randf() < 0.5 else -1.0, 3.0 * clampf(TT.displacement / 2500.0, 0.3, 2.0))
				say(("Aground! %s" % ("The hull is holed forward." if hard else "Back her off slowly.")) if s.is_player else "%s has run aground." % s.ship_name, "bad" if s.is_player else "good")
			s.v = 0.0
		elif s.aground and s.v < 0.0:
			s.aground = false
	s.x += fv.x * s.v * dt
	s.z += fv.y * s.v * dt
	if s.illum > 0.0:
		s.illum -= dt
	if s.star_cd > 0.0 and s.is_player:
		s.star_cd -= dt
	if s.gone:
		return
	# effects: fires, funnel smoke, smoke screen, oil, wake. Fog of war: a ship nobody on our
	# side can see shows no fire, funnel smoke, oil or wake (her smoke screen is still seen)
	var on_screen: bool = s.shown
	_sync_fire_nodes(s)
	var fy := _fire_y(s) - s.sink
	_sync_deck_marks(s)
	for fr in s.fires:
		if not on_screen:
			break
		var wp := s.to_world_xz(fr.lx, fr.lz)
		if randf() < dt * 9.0 * fr.int:
			fx.fire_puff(wp.x + randf_range(-2, 2), fy + 1.0, wp.y + randf_range(-2, 2), randf_range(2, 4) * (0.6 + fr.int))
		if randf() < dt * 1.6 * fr.int:
			# a plume that climbs, leans downwind and trails across the sea
			fx.plume(wp.x, fy + 4.0, wp.y, fr.int)
		if fr.int > 0.2 and randf() < dt * 6.0:
			fx.light(Vector3(wp.x, fy + 8.0, wp.y), 320.0 * (0.6 + fr.int), Color(1.0, 0.5, 0.18), 4.0, 0.3)
	# smoke curling up out of open holes in a flight deck
	for dh in s.deck_holes:
		if not on_screen:
			break
		if randf() < dt * 2.2:
			var hp := s.to_world_xz(float(dh.lx), float(dh.lz))
			fx.smoke(hp.x + randf_range(-2, 2), fy + 2.0, hp.y + randf_range(-2, 2), 0, 0, randf_range(3, 5), 2.0, randf_range(10, 16), 0.6, Color(0.12, 0.11, 0.1), 1.0)
	var eng_dmg := 1.0 - s.mod_health("engine")
	if on_screen and s.alive and randf() < dt * (1.6 + eng_dmg * 2.0):
		var power := clampf(absf(s.v) / (TT.max_kn * Data.KN), 0.0, 1.2)
		for fxp in TT.funnels:
			var wp := s.to_world_xz(fxp, 0.0)
			fx.funnel_smoke(wp.x, TT.funnel_top, wp.y, power, eng_dmg, s.team == "ijn")
	if s.smoke_on and s.alive:
		if randf() < dt * 5.0:
			for fxp in TT.funnels:
				var wp := s.to_world_xz(fxp, 0.0)
				fx.smoke(wp.x, TT.funnel_top, wp.y, randf_range(-1, 1), randf_range(-1, 1), randf_range(6, 9), randf_range(0.6, 0.9), randf_range(110, 150), 0.5, Color(0.13, 0.13, 0.13), 0.15)
		if TT.has("smoke_x") and randf() < dt * 6.0:
			var sp := s.to_world_xz(TT.smoke_x, 0.0)
			fx.smoke(sp.x, 2.0, sp.y, randf_range(-1, 1), randf_range(-1, 1), randf_range(5, 8), randf_range(0.7, 1.0), randf_range(110, 150), 0.55, Color(0.75, 0.76, 0.76), 0.1)
		s.smoke_acc += dt
		if s.smoke_acc > 1.2:
			s.smoke_acc = 0.0
			var wp := s.to_world_xz(TT.get("smoke_x", -50.0) - 8.0, 0.0)
			var sk: float = 1.0 + (Career.mod("smoke") if s.is_player else 0.0)
			smokes.append({"x": wp.x, "z": wp.y, "r": 20.0, "rmax": 95.0 * sk, "density": 0.5, "age": 0.0, "life": 150.0 * sk})
	if s.alive and s.dest_dist > 0.0:
		s.dest_dist -= absf(s.v) * dt
		if s.dest_dist <= 0.0 and not s.escaped:
			s.escaped = true
			s.gone = true
			s.alive = false
			stats.escaped.append(s.ship_name)
			say("%s has reached safety." % s.ship_name, "bad")
	if on_screen and (s.flood > TT.displacement * 0.025 or s.mod_health("engine") < 0.6) and randf() < dt * 0.7 and TT.L > 40.0:
		var wp := s.to_world_xz(-TT.L / 2.0 - 5.0, 0.0)
		fx.oil(wp.x, wp.y, randf_range(5, 9))
	if on_screen:
		_spawn_wake(s, dt)
	for m in s.mounts:
		m.recoil = maxf(0.0, m.recoil - dt * 2.5)
		m.reload = maxf(0.0, m.reload - dt)
	# torpedo tubes reload on a cooldown instead of running dry: a quick-handling crew loads
	# faster; Japanese destroyers (with their reload gear) and PT boats fastest of all
	for tp in s.torps:
		if tp.hp > 0.0 and tp.left == 0:
			tp.reload_t += dt
			var full := torp_reload_time(s)
			if tp.reload_t >= full:
				tp.left = tp.n
				tp.reload_t = 0.0
				if s.is_player:
					say("Torpedo tubes reloaded.", "good")


## Seconds to reload a torpedo mount: 120 s for destroyers and cruisers, 90 for Japanese
## destroyers, 60 for PT boats and submarines; crew efficiency and the torpedo officer help.
func torp_reload_time(s: Ship) -> float:
	var base := 120.0
	if s.doctrine() == "ijn_dd":
		base = 90.0
	if s.role() == "pt" or s.is_sub():
		base = 60.0
	base /= maxf(0.4, s.eff())
	if s.is_player:
		base /= 1.0 + Career.mod("torp_reload")
	return base


## Where a wrecked shore target keeps burning: [lx, lz, size] in its own frame (lx along the
## runway for an airfield; +lz is the hangar side).
func _burn_points(s: Ship) -> Array:
	match s.type_id:
		"airfield":
			return [[220.0, 110.0, 1.6], [236.0, 126.0, 1.4], [-120.0, 96.0, 1.1], [-40.0, 96.0, 1.2], [60.0, 96.0, 1.0],
				[150.0, 84.0, 0.7], [-300.0, 4.0, 0.6], [110.0, -6.0, 0.6], [360.0, 8.0, 0.5], [-180.0, 128.0, 0.6]]
		"supply_dump":
			return [[0.0, 0.0, 1.3], [10.0, -10.0, 1.0], [-14.0, 6.0, 0.9], [12.0, 8.0, 1.1]]
	return [[0.0, 0.0, 1.0], [-4.0, 3.0, 0.6]]


## A shore target that has been knocked out stays as a ruin for the rest of the battle: charred,
## cratered, burning, with secondary explosions in the first minute and smoke columns that thin
## slowly but never quite stop.
func _step_ruin(s: Ship, dt: float) -> void:
	var pts: Array = s.get_meta("burn", [])
	if pts.is_empty():
		pts = _burn_points(s)
		s.set_meta("burn", pts)
		if _test.has("trace"):
			print("  [%d] ruin: %s" % [int(t), s.ship_name])
		_make_ruin(s, pts)
	var k: float = clampf(1.0 - s.sinking / 900.0, 0.4, 1.0)
	for p in pts:
		if randf() < dt * 1.1 * k * float(p[2]):
			var w: Vector2 = s.to_world_xz(p[0], p[1])
			var gy: float = terrain.height_at(w.x, w.y)
			fx.plume(w.x + randf_range(-5, 5), gy + 4.0, w.y + randf_range(-5, 5), k * float(p[2]))
			if float(p[2]) >= 1.0 and randf() < 0.55:
				# the big fires send a tall black column up and away on the wind
				var c := Color(0.05, 0.045, 0.04).lerp(Color(0.14, 0.13, 0.12), randf())
				fx.smoke(w.x + randf_range(-4, 4), gy + 8.0, w.y + randf_range(-4, 4), fx.wind.x * 0.6, fx.wind.y * 0.6,
					randf_range(6.0, 9.0) * k, randf_range(0.9, 1.3), randf_range(120.0, 170.0), randf_range(0.42, 0.6), c,
					randf_range(3.5, 5.0), randf_range(180.0, 260.0), true)
		if randf() < dt * 3.0 * k * float(p[2]):
			var wf: Vector2 = s.to_world_xz(float(p[0]) + randf_range(-8, 8), float(p[1]) + randf_range(-6, 6))
			fx.fire_puff(wf.x, terrain.height_at(wf.x, wf.y) + randf_range(1.0, 4.0), wf.y, randf_range(2.0, 4.5) * float(p[2]))
	# fuel and ammunition going up for a while after
	if s.sinking < 50.0 and randf() < dt * (0.35 if s.type_id != "shore_battery" else 0.15):
		var q: Array = pts[randi() % pts.size()]
		var we: Vector2 = s.to_world_xz(float(q[0]) + randf_range(-10, 10), float(q[1]) + randf_range(-10, 10))
		var ge: float = terrain.height_at(we.x, we.y)
		fx.boom(we.x, ge + 4.0, we.y, float(q[2]) > 1.0)
		fx.debris(we.x, ge + 4.0, we.y, 14, 26.0)
		if float(q[2]) > 1.2:
			fx.pyro_explosion(Vector3(we.x, ge + 6.0, we.y), 14.0, 10.0)
		sfx.play("boom", we, cam.position, 0.9)
	for f in s.fires:
		f.int = maxf(f.int * exp(-dt * 0.002), 0.45 * k)


## Charred buildings, craters and lasting fires on a ruined shore target.
func _make_ruin(s: Ship, pts: Array) -> void:
	# scorch: a dark film over the whole model
	var char_m := StandardMaterial3D.new()
	char_m.albedo_color = Color(0.03, 0.025, 0.02, 0.62)
	char_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	char_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if s.model != null:
		for mi in s.model.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_overlay = char_m
	# craters: a scorch mark, a ring of thrown-up earth and a darker pit, none quite round
	var pit := StandardMaterial3D.new()
	pit.albedo_color = Color(0.17, 0.14, 0.11)
	pit.roughness = 1.0
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.44, 0.38, 0.29)
	rim.roughness = 1.0
	var scorch := StandardMaterial3D.new()
	scorch.albedo_color = Color(0.05, 0.04, 0.03, 0.45)
	scorch.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	scorch.roughness = 1.0
	var n_c := 18 if s.type_id == "airfield" else 5
	for i in n_c:
		var lx: float = randf_range(-460.0, 460.0) if s.type_id == "airfield" else randf_range(-14.0, 14.0)
		var lz: float = randf_range(-30.0, 60.0) if s.type_id == "airfield" else randf_range(-12.0, 12.0)
		var r: float = randf_range(5.0, 11.0) if s.type_id == "airfield" else randf_range(3.0, 6.0)
		var w: Vector2 = s.to_world_xz(lx, lz)
		var gy: float = terrain.height_at(w.x, w.y)
		var squash := Vector3(randf_range(0.7, 1.0), 1.0, randf_range(1.0, 1.4))
		var rot := randf() * TAU
		for layer in 3:
			var c := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = r * [1.9, 1.0, 0.6][layer] * randf_range(0.9, 1.1)
			cm.bottom_radius = cm.top_radius * 1.05
			cm.height = [0.1, 0.35, 0.4][layer]
			cm.radial_segments = 9 + layer * 2
			c.mesh = cm
			c.material_override = [scorch, rim, pit][layer]
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(c)
			c.global_position = Vector3(w.x, gy + [0.08, 0.14, 0.22][layer], w.y)
			c.rotation.y = rot + layer * 0.7
			c.scale = squash
	# lasting flames at the biggest fires
	var big := pts.duplicate()
	big.sort_custom(func(a, b): return float(a[2]) > float(b[2]))
	for i in mini(4, big.size()):
		s.fires.append({"lx": float(big[i][0]), "lz": float(big[i][1]), "int": 0.9})
	_sync_fire_nodes(s)
	var w0: Vector2 = s.to_world_xz(0.0, 0.0)
	fx.light(Vector3(w0.x, 40.0, w0.y), 900.0 if s.type_id == "airfield" else 300.0, Color(1.0, 0.55, 0.25), 6.0, 2.0)


## Shore batteries and dumps: no motion; destroyed when the crew is gone or everything is wrecked.
func _step_shore(s: Ship, dt: float) -> void:
	if not s.alive:
		s.sinking += dt
		_step_ruin(s, dt)
		return
	var intact := 0.0
	var total := 0.0
	for m in s.modules:
		if m.kind != "mount":
			intact += m.hp; total += m.max
	for f in s.fires:
		f.int += dt * (0.02 - 0.03 * s.eff())
		if randf() < dt * 0.3 * f.int:
			s.crew = maxi(0, s.crew - 1)
	s.fires = s.fires.filter(func(f): return f.int > 0.03)
	if s.crew <= 0 or intact / maxf(total, 1.0) < 0.15:
		s.alive = false
		s.sinking = 0.001
		s.fire = false
		say(_knocked_out_msg(s), "good" if s.team != player.team else "bad")
		if s.team != player.team:
			stats.sunk.append(s.ship_name)
			stats.land = stats.get("land", [])
			stats.land.append(s.ship_name)
		else:
			stats.lost_land = stats.get("lost_land", [])
			stats.lost_land.append(s.ship_name)
		var w := s.to_world_xz(0.0, 0.0)
		fx.boom(w.x, 8.0, w.y, true)
		fx.debris(w.x, 6.0, w.y, 30, 30.0)
	_sync_fire_nodes(s)
	for fr in s.fires:
		var wp := s.to_world_xz(fr.lx, fr.lz)
		var gy := terrain.height_at(wp.x, wp.y)
		if randf() < dt * 6.0 * fr.int:
			fx.fire_puff(wp.x, gy + 4.0, wp.y, randf_range(2, 4))
		if randf() < dt * 4.0 * fr.int:
			fx.smoke(wp.x, gy + 8.0, wp.y, 0, 0, randf_range(4, 7), 3.0, randf_range(14, 22), 0.75, Color(0.08, 0.075, 0.07), 1.2)
	for m in s.mounts:
		m.recoil = maxf(0.0, m.recoil - dt * 2.5)
		m.reload = maxf(0.0, m.reload - dt)


## A friendly ship has gone down: her survivors take to rafts that the player can pick up.
func _launch_rafts(s: Ship) -> void:
	if s.role() == "survivors" or s.crew < 6:
		return
	var survivors := int(s.crew * randf_range(0.5, 0.75))
	var n := clampi(int(survivors / 60) + 1, 1, 4)
	for i in n:
		var a := randf() * TAU
		var d := randf_range(40.0, 90.0 + s.T.L * 0.3)
		var r: Ship = _add_ship("raft", s.team, "Survivors of %s" % s.ship_name, s.x + sin(a) * d, s.z - cos(a) * d, randf() * TAU, 0.0)
		r.crew = int(survivors / n)
		r.objective = false
		r.tele = 0
	say("%s's crew is in the water: %d men on rafts. Pick them up when you can." % [s.ship_name, survivors], "")


## Life rafts drift with the wind; the player picks them up by coming alongside slowly.
func _step_raft(s: Ship, dt: float) -> void:
	if not s.alive:
		s.gone = true
		return
	s.x += fx.wind.x * dt * 0.4
	s.z += fx.wind.y * dt * 0.4
	if s.crew <= 0:
		s.alive = false
		say("%s: no survivors left alive." % s.ship_name, "bad")
		return
	# the player, or a friendly ship ordered to rescue, alongside and slow
	var picker: Ship = null
	var d := player.range_to(s)
	var reach: float = 60.0 + player.T.L * 0.6 + 120.0   # boats and lines reach well past the hull
	if player.alive and d < reach and absf(player.v) < 10.0 * Data.KN:
		picker = player
	else:
		for o in ships:
			if o != player and o.team == player.team and o.alive and o.order == "rescue" and o.range_to(s) < 60.0 + o.T.L * 0.6 + 120.0 and absf(o.v) < 10.0 * Data.KN:
				picker = o
				break
	if picker != null:
		s.sinking += dt
		if s.sinking > 8.0:
			s.rescued = true
			s.alive = false
			s.gone = true
			stats.rescued = stats.get("rescued", 0) + s.crew
			# men from our own sunk ships fill the gaps in the crew; the rest are passengers
			var room: int = maxi(0, int(picker.T.crew) - picker.crew)
			var take: int = mini(room, s.crew) if s.team == player.team else 0
			picker.crew += take
			var who := "" if picker == player else picker.ship_name + ": "
			if take > 0 and picker == player:
				say("%d survivors taken aboard from %s; %d of them turn to at our battle stations." % [s.crew, s.ship_name, take], "good")
			else:
				say("%s%d survivors taken aboard from %s." % [who, s.crew, s.ship_name], "good")
	elif d < 400.0 and not s.get_meta("hailed", false):
		s.set_meta("hailed", true)
		say("Men in the water ahead! Slow to under 10 knots and close the raft; the boats will do the rest.")
	else:
		s.sinking = 0.0


## Keep a PYROLUX fire burning on deck for every fire in the ship's list.
func _sync_fire_nodes(s: Ship) -> void:
	var keep := {}
	for fr in s.fires:
		var n = fr.get("node")
		if n == null or not is_instance_valid(n):
			# ship coordinates: forward is -z, starboard is +x, deck about 6 m up
			n = fx.pyro_fire(s, Vector3(fr.lz, _fire_y(s), -fr.lx), 3.0)
			fr.node = n
		if n:
			n.scale = Vector3.ONE * (2.5 + fr.int * 4.0)
			keep[n] = true
	for c in s.get_children():
		if c.is_in_group("pyro_fire") and not keep.has(c) and c.is_burning():
			c.free_when_done = true
			c.extinguish()


## Where a fire burns, in metres above the water: on a carrier at the flight deck (the hangar
## fire shows through the elevator wells and the holes), else about 6 m up.
func _fire_y(s: Ship) -> float:
	return float(s.T.fdeck.y) - 1.0 if s.has_fdeck() else 6.0


## Bomb holes in a flight deck: a charred, ragged hole while open; a plain steel patch plate
## after the deck crews have covered it. Children of the ship, so they ride her roll and heave.
var _hole_tex: Texture2D = null
var _patch_tex: Texture2D = null

func _sync_deck_marks(s: Ship) -> void:
	if not s.has_fdeck():
		return
	var key := "%d/%d" % [s.deck_holes.size(), s.deck_patches.size()]
	if s.get_meta("dmarks_key", "0/0") == key:
		return
	s.set_meta("dmarks_key", key)
	for n in s.get_meta("dmarks", []):
		if is_instance_valid(n):
			n.queue_free()
	if _hole_tex == null:
		_hole_tex = _deck_mark_tex(true)
		_patch_tex = _deck_mark_tex(false)
	var nodes := []
	var y: float = float(s.T.fdeck.y) + 0.12
	for dh in s.deck_holes:
		nodes.append(_deck_mark(s, float(dh.lx), float(dh.lz), y + 0.02, true))
	for pt in s.deck_patches:
		nodes.append(_deck_mark(s, float(pt[0]), float(pt[1]), y, false))
	s.set_meta("dmarks", nodes)


func _deck_mark(s: Ship, lx: float, lz: float, y: float, hole: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var qm := PlaneMesh.new()
	qm.size = Vector2(11.0, 11.0) if hole else Vector2(7.5, 7.5)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _hole_tex if hole else _patch_tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.material = m
	mi.mesh = qm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.add_child(mi)
	mi.position = Vector3(lz, y, -lx)
	mi.rotation.y = randf() * TAU if hole else 0.0
	return mi


func _deck_mark_tex(hole: bool) -> Texture2D:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 if hole else 11
	# a ragged edge: radius wobbles with angle
	var wob := []
	for i in 16:
		wob.append(rng.randf_range(0.75, 1.1))
	for yy in n:
		for xx in n:
			var dx := (xx + 0.5) / n * 2.0 - 1.0
			var dy := (yy + 0.5) / n * 2.0 - 1.0
			var c := Color(0, 0, 0, 0)
			if hole:
				var a := fposmod(atan2(dy, dx) / TAU, 1.0) * 16.0
				var i0 := int(a) % 16
				var r := sqrt(dx * dx + dy * dy) / lerpf(wob[i0], wob[(i0 + 1) % 16], a - floorf(a))
				if r < 0.42:
					c = Color(0.02, 0.018, 0.015, 1.0)              # the hole itself
				elif r < 0.62:
					c = Color(0.16, 0.1, 0.06, 1.0)                 # torn, bent plating
				elif r < 1.0:
					c = Color(0.07, 0.06, 0.05, (1.0 - r) / 0.38 * 0.85)   # scorch on the planks
			else:
				var e := maxf(absf(dx), absf(dy))
				if e < 0.92:
					var g := 0.29 + rng.randf_range(-0.02, 0.02)
					c = Color(g, g * 1.02, g * 1.05, 1.0)
					if e > 0.84 or (absf(dx) > 0.72 and absf(dy) > 0.72):
						c = Color(0.17, 0.17, 0.18, 1.0)            # weld bead round the edge
				elif e < 1.0:
					c = Color(0.08, 0.07, 0.06, (1.0 - e) / 0.08 * 0.5)
			img.set_pixel(xx, yy, c)
	return ImageTexture.create_from_image(img)


func _emit(rate: float, k: float, dt: float) -> int:
	var nn := rate * k * dt
	var c := 0
	while nn > 0.0:
		if randf() < nn:
			c += 1
		nn -= 1.0
	return c


func _spawn_wake(s: Ship, dt: float) -> void:
	var v := absf(s.v)
	var k := clampf(v / (30.0 * Data.KN), 0.0, 1.3)
	if k < 0.04 or s.sink > 4.0:
		return
	var L: float = s.T.L / 2.0
	var B: float = s.T.B
	var f := U.fwd(s.h)
	var r := Vector2(cos(s.h), sin(s.h))
	# bow wave
	for i in _emit(50, k, dt):
		var lx := randf_range(L - 10.0, L - 1.0)
		var sd := -1.0 if randf() < 0.5 else 1.0
		var wp := s.to_world_xz(lx, sd * (s.half_width_at(lx) + 0.4))
		var o := randf_range(4, 8) * k
		fx.foam(wp.x, wp.y, r.x * sd * o + f.x * o * 0.3, r.y * sd * o + f.y * o * 0.3, randf_range(1.6, 3), 0.7, randf_range(4, 6), 0.9)
	# water along the sides
	for i in _emit(60, k, dt):
		var lx := randf_range(-L + 6.0, L - 10.0)
		var sd := -1.0 if randf() < 0.5 else 1.0
		var wp := s.to_world_xz(lx, sd * (s.half_width_at(lx) + 0.5))
		var o := randf_range(0.5, 2) * k
		fx.foam(wp.x, wp.y, r.x * sd * o, r.y * sd * o, randf_range(1.2, 2.2), 0.35, randf_range(4, 6), 0.5)
	# propeller wash astern
	for i in _emit(45, k, dt):
		var wp := s.to_world_xz(-L - 2.0, randf_range(-1, 1) * B * 0.3)
		var o := randf_range(2, 6) * k
		fx.foam(wp.x, wp.y, -f.x * o + r.x * randf_range(-1, 1), -f.y * o + r.y * randf_range(-1, 1), randf_range(2.5, 4.5), 0.7, randf_range(14, 22), 0.6)
	# Kelvin wake arms
	for i in _emit(25, k, dt):
		var sd := -1.0 if randf() < 0.5 else 1.0
		var d := randf_range(5, 40)
		var wp := s.to_world_xz(-L - d, sd * (B * 0.4 + d * 0.36))
		fx.foam(wp.x, wp.y, r.x * sd * 0.6, r.y * sd * 0.6, randf_range(1.2, 2.2), 0.4, randf_range(10, 16), 0.45)


# =====================================================================
# enemy AI
# =====================================================================

func step_ai(s: Ship, dt: float) -> void:
	if not s.alive or s.escaped:
		return
	s.ai_turn -= dt
	if s.ai_turn > 0.0:
		return
	s.ai_turn = 0.5
	ai.step(s)


func star_shell(x: float, z: float, by: Ship = null) -> void:
	stars.append({"x": x, "z": z, "age": 0.0, "life": 28.0})
	fx.flash(x, 300.0, z, 4.0, 0.0, 28.0, Color(1.0, 1.0, 0.9))
	# everything under the flare is lit for its burn time: lookouts see it, gunners hit it
	var lit := []
	for s in ships:
		if s.alive and not s.submerged() and U.hyp(x - s.x, z - s.z) < 1500.0:
			if s.is_player and s.illum <= 0.0:
				say("Star shell bursting overhead. We are lit up!", "bad")
			s.illum = maxf(s.illum, 28.0)
			if by != null and s.team != by.team:
				lit.append(s.ship_name)
	if by != null and by.is_player:
		say("Star shell over the target%s." % (": %s lit up" % ", ".join(lit) if not lit.is_empty() else ""), "good" if not lit.is_empty() else "")


## The player calls for a star shell over the target (or the mouse point).
func order_star() -> void:
	var p := player
	if not Data.WEATHER[weather].night and weather != "fog":
		say("Star shells are for the dark.")
		return
	if p.star_cd > 0.0:
		say("Star shell loading (%d s)." % int(p.star_cd))
		return
	var aim = null
	if p.target and p.target.alive:
		aim = Vector2(p.target.x, p.target.z)
	elif mouse_w != null:
		aim = mouse_w
	if aim == null:
		say("No target for the star shell.")
		return
	if U.hyp(aim.x - p.x, aim.y - p.z) > p.gun.range_max * 1.1:
		say("Too far for a star shell.")
		return
	p.star_cd = 20.0
	var tof := 6.0
	after(tof, func(): star_shell(aim.x + randf_range(-200, 200), aim.y + randf_range(-200, 200), p))


# =====================================================================
# fire control (player and AI)
# =====================================================================

func step_fire_control(s: Ship, dt: float) -> void:
	var tgt: Ship = s.target if s.target and s.target.alive and not s.target.escaped else null
	var has_contact := tgt != null and s.contact(tgt)
	if tgt != s.q_target:
		s.q = 0.0
		s.q_target = tgt
	if absf(s.rud) > 15.0:
		s.q = maxf(0.0, s.q - dt * 0.02)
	if tgt and absf(tgt.rud) > 15.0:
		s.q = maxf(0.0, s.q - dt * 0.015)
	var manual := s.is_player and aim_mode == "manual"
	if s.submerged():
		return   # guns are under water
	var R := s.range_to(tgt) if tgt else 1e9
	var f := U.fwd(tgt.h) if tgt else Vector2.ZERO
	var rb_main = null
	var batteries := {}
	var bat_tgt := {}       # calibre -> the ship that battery shoots at
	for m in s.mounts:
		if m.hp <= 0.0:
			continue
		var g: Dictionary = m.gun
		# secondary and light batteries take the nearest enemy in their own range when the
		# main target is beyond it: the 5-inch and Bofors open up on destroyers closing in
		var bt: Ship = tgt
		var bt_contact := has_contact
		# only the main battery follows the mouse in manual aim; secondaries and AA work themselves
		var man_m: bool = manual and g == s.gun
		if not man_m and g != s.gun and (tgt == null or R > g.range_max):
			bt = _secondary_target(s, g.range_max)
			bt_contact = bt != null
		bat_tgt[g.cal] = bt
		var rbm = null
		if man_m:
			rbm = s.rel_bearing(mouse_w.x, mouse_w.y) if mouse_w != null else null
		elif bt_contact:
			var Rb := s.range_to(bt)
			var fb := U.fwd(bt.h)
			var tof := s.tof_for(Rb, g)
			rbm = s.rel_bearing(bt.x + fb.x * bt.v * tof, bt.z + fb.y * bt.v * tof)
		if g == s.gun:
			rb_main = rbm
		var want: float = m.stow
		if rbm != null:
			want = rbm if Ship.mount_can_bear(m, rbm) else Ship.arc_clamp(m, rbm)
		var light: bool = g.dmg < 0.5
		# light guns swing fast; a 16-inch turret trains at about 4 degrees a second
		var deg_s := 60.0 if light else (15.0 if g.dmg < 1.5 else (8.0 if g.dmg < 6.0 else 4.0))
		var rate := deg_to_rad(deg_s) * (0.6 + 0.4 * s.eff())
		m.ang += clampf(U.ang_d(m.ang, want), -rate * dt, rate * dt)
		m.on = rbm != null and Ship.mount_can_bear(m, rbm) and absf(U.ang_d(m.ang, rbm)) < deg_to_rad(4.0 if light else 1.5)
		m.bears = rbm != null and Ship.mount_can_bear(m, rbm)
		if not batteries.has(g.cal):
			batteries[g.cal] = []
		batteries[g.cal].append(m)
	var dir_want: float = rb_main if rb_main != null else 0.0
	s.dir_ang += clampf(U.ang_d(s.dir_ang, dir_want), -deg_to_rad(40.0) * dt, deg_to_rad(40.0) * dt)
	for i in s.aa_ang.size():
		s.aa_ang[i] += clampf(sin(t * 0.2 + i) * 0.6 - s.aa_ang[i], -dt, dt)
	if manual and click_shot != null:
		# one click fires the next ready gun; a double click (salvo flag) fires every gun that bears
		var aim: Vector2 = click_shot.aim
		var salvo: bool = click_shot.salvo
		click_shot = null
		var Ra := U.hyp(aim.x - s.x, aim.y - s.z)
		var rba := s.rel_bearing(aim.x, aim.y)
		var g: Dictionary = s.gun
		var ok := []
		var any_bear := false
		var any_range := false
		for m in s.mounts:
			if m.gun != g or m.hp <= 0.0:
				continue
			if Ship.mount_can_bear(m, rba):
				any_bear = true
				if Ra <= g.range_max:
					any_range = true
					if m.reload <= 0.0 and absf(U.ang_d(m.ang, rba)) < deg_to_rad(5.0):
						ok.append(m)
		if ok.is_empty():
			if Ra > g.range_max:
				say("Out of gun range.")
			elif not any_bear:
				say("No guns bear on that bearing.")
		else:
			if not salvo:
				# the gun most nearly on the line fires alone
				ok.sort_custom(func(a, b): return absf(U.ang_d(a.ang, rba)) < absf(U.ang_d(b.ang, rba)))
				ok = [ok[0]]
			fire_at(s, aim, ok, g)
	if not s.fire and not manual:
		return
	for cal in batteries:
		var list: Array = batteries[cal]
		var g: Dictionary = list[0].gun
		if manual and g == s.gun:
			continue
		var bt: Ship = bat_tgt.get(cal)
		if bt == null or (bt == tgt and not has_contact):
			continue
		if s.range_to(bt) > g.range_max or s.bat_busy.get(cal, false):
			continue
		var ready := []
		var bearing_n := 0
		for m in list:
			if m.bears:
				bearing_n += 1
				if m.on and m.reload <= 0.0:
					ready.append(m)
		if ready.is_empty():
			continue
		if ready.size() == bearing_n or t - s.bat_last.get(cal, -99.0) > g.reload * 2.2:
			s.bat_busy[cal] = true
			s.bat_last[cal] = t
			if s.is_player and bt != tgt and t - _sec_msg_t > 40.0:
				_sec_msg_t = t
				say("%s battery engaging %s, %s." % [g.cal, bt.ship_name, U.yards(s.range_to(bt))])
			fire_salvo(s, bt, ready, g)
			after(minf(0.8, g.reload * 0.5), func(): s.bat_busy[cal] = false)


## Nearest enemy surface ship in contact within `rng`, for a battery whose main target is out of reach.
func _secondary_target(s: Ship, rng: float) -> Ship:
	var best: Ship = null
	var bd := rng
	for o in ships:
		if o.team == s.team or not o.alive or o.escaped or o.submerged() or o.T.get("ground", false):
			continue
		var d := s.range_to(o)
		if d < bd and s.contact(o):
			bd = d
			best = o
	return best


# =====================================================================
# player orders (called from keys and HUD buttons)
# =====================================================================

func order_tele(i: int) -> void:
	player.tele = clampi(i, 0, Data.TELE.size() - 1)

func order_rudder(deg: float) -> void:
	player.rud_cmd = clampf(deg, -35.0, 35.0)

func toggle_fire() -> void:
	if aim_mode == "manual":
		say("Manual aim: click on the water to fire. Press M for crew aim.")
		return
	if not player.alive:
		return
	if not player.target:
		cycle_target()
	player.fire = not player.fire
	if player.fire and player.target:
		say("Commence firing on %s." % player.target.ship_name)
	elif not player.fire:
		say("Cease fire.")

func set_aim(mode: String) -> void:
	aim_mode = mode
	if mode == "manual":
		player.fire = false
		say("Manual aim. Point and click where the shells should land. Right-click selects a target.")
	else:
		say("Crew aim. The fire-control crew aims at your target. F to open or cease fire.")
	hud.on_aim()

func fire_torpedoes() -> void:
	# T toggles torpedo aiming: the mouse picks the bearing, a click fires
	if not player.alive:
		return
	if player.torps.is_empty() or player.torps_left() == 0:
		say("No torpedoes left.")
		torp_aim = false
		return
	torp_aim = not torp_aim
	if torp_aim:
		say("Torpedo aim. Point the fan at the lead marker and click to fire. T or Esc to cancel.")


## Fire at the bearing the player picked in torpedo aim mode.
func torp_click(w: Vector2) -> void:
	var brg := player.bearing_to(w.x, w.y)
	var ok: Array = player.torp_mounts_for(brg)
	if ok.is_empty():
		if not player.torps.is_empty() and player.torps[0].fixed:
			say("Torpedoes can only be angled 30 degrees off the bow. Turn toward the target.")
		else:
			say("No loaded torpedo mount bears that way. Torpedoes fire off the beam.")
		return
	var n := fire_torps_along(player, brg, ok)
	if n > 0:
		say("Torpedoes away: %d fish running on bearing %s." % [n, U.deg3(brg)])
	if player.torps_left() == 0:
		torp_aim = false


func order_charges() -> void:
	if player.dc_left <= 0 and not player.T.get("hedgehog", player.type_id == "buckley"):
		say("No depth charges aboard.")
		return
	var deep := false
	for k in player.sonar_contacts:
		deep = player.sonar_contacts[k].depth == 2
	if not drop_charges(player, deep):
		if player.dc_left <= 0:
			say("No depth charges left.")
		else:
			say("Depth charge crews still loading.")

func order_hedgehog() -> void:
	if not fire_hedgehog(player):
		say("Hedgehog not ready." if player.T.get("hedgehog", player.type_id == "buckley") else "No hedgehog aboard.")


## Air orders from the HUD (carriers and ships with floatplanes).
func order_strike() -> void:
	if not player.alive:
		return
	var rs: Array = air.ready_squadrons(player, ["dive", "torpedo"])
	if rs.is_empty():
		say("No strike aircraft ready.")
		return
	for sq in rs:
		if sq.rearm > 0.0:
			say("Aircraft still rearming (%d:%02d)." % [int(sq.rearm) / 60, int(sq.rearm) % 60])
			return
	var tgt: Ship = player.target if player.target and player.target.alive else null
	var aim := Vector2(tgt.x, tgt.z) if tgt else Vector2(report.x, report.z)
	var sent: Array = air.launch_strike(player, tgt, aim)
	if sent.is_empty():
		say("No strike aircraft ready.")
		return
	var parts := []
	for sq in sent:
		parts.append("%d %s" % [sq.n, Data.AIRCRAFT[sq.type].name + "s"])
	say("Launching strike: %s, %s." % [", ".join(parts), ("against %s" % tgt.ship_name) if tgt else "to search where the enemy was reported"], "good")

func order_cap() -> void:
	var sq: Dictionary = air.launch_cap(player)
	if sq.is_empty():
		say("No fighters ready for patrol.")
	else:
		say("Launching %d %s for combat air patrol." % [sq.n, Data.AIRCRAFT[sq.type].name + "s"], "good")

func order_scout() -> void:
	var sq: Dictionary = air.launch_scout(player, Vector2(report.x, report.z) if report.active else (Vector2(player.target.x, player.target.z) if player.target else player.to_world_xz(12000.0, 0.0)))
	if sq.is_empty():
		say("No scout plane ready.")
	else:
		say("Scout plane away. It will report what it finds.", "good")


## The player's searchlights: they follow the target, or the mouse when there is none.
func toggle_light() -> void:
	var p := player
	if not p.alive:
		return
	if p.light_on:
		lights.switch(p, false)
		say("Searchlights doused.")
		return
	if Searchlights.count(p.T) == 0:
		say("No searchlights fit for a night action on this ship.")
	elif not Data.WEATHER[weather].night:
		say("Searchlights are for the night.")
	elif p.light_n <= 0:
		say("Our searchlights are shot out.", "bad")
	elif p.submerged():
		say("Surface first.")
	else:
		lights.switch(p, true)
		if p.light_on:
			Audio.ui("click")
			say("Searchlights on, reach %s. Everyone can see us now." % U.yards(Searchlights.reach(p)), "bad")


func toggle_smoke() -> void:
	player.smoke_on = not player.smoke_on
	say("Making smoke." if player.smoke_on else "Secure from making smoke.")

func cycle_target() -> void:
	var list := []
	for s in ships:
		if s.team != "us" and s.alive and not s.escaped and player.contact(s):
			list.append(s)
	if list.is_empty():
		say("No contacts to target.")
		return
	var i := list.find(player.target)
	player.target = list[(i + 1) % list.size()]
	say("Target: %s, range %s." % [player.target.ship_name, U.yards(player.range_to(player.target))])

## --airorders: one squadron each at a different target, a fighter patrol, then land and refit.
func _test_air_orders(i: int) -> void:
	var mine: Array = air.sqs.filter(func(q): return q.home == player)
	var foes := []
	for s in ships:
		if s.team != player.team and s.alive and s.T.has("aircraft"):
			foes.append(s)
	if i == 400 and foes.size() >= 2:
		for q in mine:
			player.radar[foes[0].ship_name] = true
			player.radar[foes[1].ship_name] = true
		var by := {}
		for q in mine:
			by[q.kind] = by.get(q.kind, []) + [q]
		air.command(by.dive[0], "attack", foes[0])
		air.command(by.torpedo[0], "attack", foes[1])
		air.command(by.fighter[0], "attack", foes[0])
		air.command(by.fighter[1], "patrol")
		if _test.has("airpick"):
			hud.air_pick = by.torpedo[1]
	if i % 200 == 0 and i > 400:
		for q in mine:
			if q.state == "hold" and not q.armed:
				air.command(q, "land")
		var line := "air t=%d spares=%d " % [t, air.spares(player)]
		for q in mine:
			line += "| %s %d/%d %s " % [q.name, q.n, q.n0, air.status(q)]
		print(line)


## The enemy contact nearest a point on the sea (within a click's reach), or null.
func enemy_at(w: Vector2) -> Ship:
	var best: Ship = null
	var bd := maxf(300.0, camst.h * 0.1)
	for s in ships:
		if s.team != player.team and s.alive and not s.escaped and player.contact(s):
			var d := U.hyp(s.x - w.x, s.z - w.y)
			if d < bd:
				bd = d; best = s
	return best

func pick_target_at(w: Vector2) -> bool:
	var best: Ship = null
	var bd := maxf(250.0, camst.h * 0.08)
	for s in ships:
		if s.team != "us" and s.alive and player.contact(s):
			var d := U.hyp(s.x - w.x, s.z - w.y)
			if d < bd:
				bd = d; best = s
	if best:
		player.target = best
		say("Target: %s, range %s." % [best.ship_name, U.yards(player.range_to(best))])
		return true
	return false


# =====================================================================
# camera
# =====================================================================

func screen_to_world(sp: Vector2):
	var o := cam.project_ray_origin(sp)
	var d := cam.project_ray_normal(sp)
	if absf(d.y) < 1e-4:
		return null
	var k := -o.y / d.y
	if k < 0.0:
		return null
	var p := o + d * k
	return Vector2(p.x, p.z)


func _update_camera(delta: float) -> void:
	var fs := focus_ship()
	var tx: float = fs.x + camst.ox
	var tz: float = fs.z + camst.oz
	if camst.free:
		tx = camst.ox; tz = camst.oz   # dragged: ox/oz hold an absolute point on the sea
	if _test.has("mid"):
		# recording only: aim halfway between two named ships (--mid=Ship_A,Ship_B)
		var nm: PackedStringArray = String(_test.mid).replace("_", " ").split(",")
		var pts := []
		for o in ships:
			if o.ship_name in nm and not o.gone:
				pts.append(Vector2(o.x, o.z))
		if pts.size() == 2:
			tx = (pts[0].x + pts[1].x) / 2.0; tz = (pts[0].y + pts[1].y) / 2.0
	var sv = camst.salvo
	if sv != null:
		var live := []
		for sh in shells:
			if sh.salvo == sv:
				live.append(sh)
		if not live.is_empty():
			var sx := 0.0
			var sz := 0.0
			for sh in live:
				sx += sh.pos.x; sz += sh.pos.z
			tx = sx / live.size(); tz = sz / live.size()
			# zoom out enough to keep shooter and shells in view
			var need := U.hyp(tx - player.x, tz - player.z)
			camst.h = lerpf(camst.h, maxf(camst.th, need * 1.4), minf(1.0, delta * 1.5))
		elif camst.hold > 0.0:
			camst.hold -= delta * maxf(speed, 0.25)
			var ref: Vector2 = Vector2(sv.tgt.x, sv.tgt.z) if sv.tgt else sv.aim
			tx = ref.x; tz = ref.y
		else:
			camst.salvo = null
			if slow_follow and speed == 0.25:
				set_speed(prev_speed)
	if camst.salvo == null:
		camst.h = lerpf(camst.h, camst.th, minf(1.0, delta * 3.0))
	var k := minf(1.0, delta * (2.5 if camst.salvo != null else 6.0))
	camst.x = lerpf(camst.x, tx, k)
	camst.z = lerpf(camst.z, tz, k)
	var sh_off := Vector2.ZERO
	if shake > 0.0:
		sh_off = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake * camst.h * 0.004
	var hgt: float = camst.h
	cam.near = maxf(0.5, hgt * 0.02)
	cam.far = hgt * 4.0 + 2000.0
	# held rotate keys turn the view (or swing the cinematic camera round the ship)
	var rot := 0.0
	if Input.is_action_pressed("rotate_left"):
		rot -= 1.0
	if Input.is_action_pressed("rotate_right"):
		rot += 1.0
	if rot != 0.0:
		if camst.cine:
			camst.cine_yaw += rot * delta * 1.1
			camst.cine_hand_t = Time.get_ticks_msec() / 1000.0
		else:
			camst.yaw = wrapf(camst.yaw + rot * delta * 1.1, -PI, PI)
	var yaw: float = camst.yaw
	var dist := hgt      # eye-to-target distance: sets the haze and shadow reach
	var fog_ref := hgt
	var chase = _chase_point() if _test.has("chase") else null
	if chase != null:
		# recording only: ride alongside one of our squadrons (--chase=dive|torpedo|fighter,
		# --chasedist=M --chaseyaw=DEG relative to its heading --chaseelev=DEG; --chaseatk follows its lead plane on a run)
		var ap: Vector3 = chase[0]
		var hh: float = chase[1]
		var D2: float = float(_test.get("chasedist", "120"))
		var yw2: float = hh + PI + deg_to_rad(float(_test.get("chaseyaw", "0")))
		var el2 := deg_to_rad(float(_test.get("chaseelev", "12")))
		var f2 := U.fwd(yw2)
		var want_eye := ap + Vector3(f2.x * D2 * cos(el2), D2 * sin(el2), f2.y * D2 * cos(el2))
		if not camst.has("ch_eye"):
			camst.ch_eye = want_eye
			camst.ch_look = ap
		camst.ch_eye = camst.ch_eye.lerp(want_eye, minf(1.0, delta * 2.5))
		camst.ch_look = camst.ch_look.lerp(ap, minf(1.0, delta * 6.0))
		camst.ch_eye.y = maxf(camst.ch_eye.y, 3.0)
		cam.near = 0.5
		cam.far = 26000.0
		cam.look_at_from_position(camst.ch_eye, camst.ch_look, Vector3.UP)
		camst.x = ap.x; camst.z = ap.z
		dist = D2
		fog_ref = clampf(D2 * 6.0, 900.0, 4000.0)
	elif camst.cine:
		var fs2 := focus_ship()
		var L: float = fs2.T.L
		var D: float = maxf(clampf(L * 1.7, 45.0, 520.0) * camst.cine_zoom, L * 0.55 + 12.0)
		# circles slowly on its own; a drag or the rotate keys take over for a few seconds
		if Time.get_ticks_msec() / 1000.0 - camst.cine_hand_t > 4.0:
			camst.cine_yaw += delta * 0.09
		var el := deg_to_rad(camst.cine_elev)
		var cy: float = camst.cine_yaw
		var look := Vector3(fs2.x, 3.0 + L * 0.03 - fs2.sink, fs2.z)
		var eye := look + Vector3(-sin(cy) * D * cos(el), D * sin(el), cos(cy) * D * cos(el))
		eye.y = maxf(eye.y, 2.0)
		cam.near = 0.3
		cam.far = 26000.0
		cam.look_at_from_position(eye + Vector3(sh_off.x * 0.3, 0.0, sh_off.y * 0.3), look, Vector3.UP)
		camst.x = fs2.x; camst.z = fs2.z
		dist = D
		fog_ref = clampf(D * 6.0, 900.0, 4000.0)
	elif _test.has("tilt"):
		# recording only: look down at an angle from the south (yaw turns it round)
		var tl := deg_to_rad(float(_test.tilt))
		var yw := deg_to_rad(float(_test.get("yaw", "0"))) + t * float(_test.get("orbit", "0")) * 0.01
		var back := hgt * tan(tl)
		var eye := Vector3(camst.x + sh_off.x + sin(yw) * back, hgt, camst.z + sh_off.y + cos(yw) * back)
		cam.far = hgt * 12.0 + 6000.0
		cam.look_at_from_position(eye, Vector3(camst.x + sh_off.x, 0.0, camst.z + sh_off.y), Vector3.UP)
	else:
		var target := Vector3(camst.x + sh_off.x, 0.0, camst.z + sh_off.y)
		var tl := deg_to_rad(camst.tilt)
		# zooming in below LOW_START the camera comes down to the water: it tips towards the
		# horizon, stands back far enough to see the whole ship, and looks at its upperworks
		var lowk := clampf((LOW_START - hgt) / (LOW_START - LOW_MIN), 0.0, 1.0)
		camst.low = lowk
		if lowk > 0.0:
			var fsl := focus_ship()
			var Ll: float = fsl.T.L if fsl != null else 100.0
			tl = maxf(tl, deg_to_rad(86.0) * pow(lowk, 0.6))
			var back := maxf(hgt * tan(tl), (Ll * 0.6 + 25.0) * lowk)
			target.y = lerpf(0.0, clampf(Ll * 0.04, 2.0, 9.0), lowk)
			var eye := target + Vector3(-sin(yaw) * back, 0.0, cos(yaw) * back)
			eye.y = maxf(hgt, 2.0)
			cam.near = 0.3
			cam.far = 26000.0
			cam.look_at_from_position(eye, target, Vector3.UP)
			dist = eye.distance_to(target)
			fog_ref = lerpf(dist, clampf(dist * 6.0, 900.0, 4000.0), lowk)
		elif tl < 0.01:
			# straight down; yaw turns which way is up on the screen (0 = north up)
			cam.look_at_from_position(target + Vector3(0.0, hgt, 0.0), target, Vector3(sin(yaw), 0.0, -cos(yaw)))
		else:
			var back := hgt * tan(tl)
			cam.far = hgt * 12.0 + 6000.0
			cam.look_at_from_position(target + Vector3(-sin(yaw) * back, hgt, cos(yaw) * back), target, Vector3.UP)
			dist = hgt / cos(tl)
			fog_ref = dist
	# sea plane follows the camera and always fills the view
	var span := hgt * 2.5 + 4000.0
	if _test.has("tilt") or camst.tilt > 0.5:
		span = hgt * 12.0 + 8000.0
	if camst.get("low", 0.0) > 0.0:
		span = 40000.0
	if camst.cine or chase != null:
		span = 40000.0
	ocean.position = Vector3(camst.x, 0.0, camst.z)
	ocean.scale = Vector3(span, 1.0, span)
	sun.directional_shadow_max_distance = clampf(dist * 2.2, 150.0, 6000.0)
	# haze looks the same at every zoom: thicker per meter when the camera is low
	env.fog_density = Data.WEATHER[weather].fog_k / fog_ref
	# from the side the hulls face away from the high sun: a soft light from behind the camera
	fill.visible = camst.cine
	if camst.cine:
		var Wd: Dictionary = Data.WEATHER[weather]
		fill.light_color = Wd.sun.lerp(Color(1, 1, 1), 0.4)
		fill.light_energy = Wd.sun_energy * 0.45
		fill.global_transform = Transform3D(cam.global_transform.basis.rotated(Vector3.UP, 0.35), Vector3.ZERO)


## The squadron the --chase camera rides with: [position, heading], or null.
func _chase_point():
	if String(_test.chase) == "falling":
		# follow a plane going down; hold on its splash for a few seconds before the next
		var fr = camst.get("fall_ref")
		if fr != null and not air.falling.has(fr):
			if camst.get("fall_end", -1.0) < 0.0:
				camst.fall_end = t
			if t - camst.fall_end < 3.5:
				return camst.get("fall_last")
			fr = null
		if fr == null:
			camst.fall_end = -1.0
			var best = null
			for f in air.falling:
				if is_instance_valid(f.node) and f.sinking < 0.0 and f.node.global_position.y > 120.0:
					if best == null or f.node.global_position.y > best.node.global_position.y:
						best = f
			camst.fall_ref = best
			fr = best
		if fr == null or not is_instance_valid(fr.node):
			return camst.get("fall_last")
		var fp: Vector3 = fr.node.global_position
		var hv: Vector3 = fr.vel
		camst.fall_last = [fp, atan2(hv.x, -hv.z) if Vector2(hv.x, hv.z).length() > 2.0 else camst.get("fall_h", 0.0)]
		camst.fall_h = camst.fall_last[1]
		return camst.fall_last
	for q in air.sqs:
		if q.home != player or q.kind != String(_test.chase) or q.state in ["ready", "lost", "launching"]:
			continue
		if _test.has("chaseatk") and not q.atk.is_empty():
			var a: Dictionary = q.atk[0]
			return [a.pos, atan2(a.dir.x, -a.dir.z)]
		return [Vector3(q.x, q.alt, q.z), q.h]
	return null


const LOW_START := 150.0     # below this height the camera starts to tip towards the horizon
const LOW_MIN := 3.0         # the lowest it goes: just above the waves


func zoom(factor: float) -> void:
	if camst.cine:
		camst.cine_zoom = clampf(camst.cine_zoom * factor, 0.3, 4.0)
		return
	camst.th = clampf(camst.th * factor, LOW_MIN, 14000.0)
	camst.salvo = null


## Middle-mouse drag: turn the view (sideways) and tilt it (up/down). In the cinematic
## camera any drag swings the camera round the ship and raises or lowers it.
func rotate_view(dx_px: float, dy_px: float) -> void:
	if camst.cine:
		camst.cine_yaw += dx_px * 0.006
		camst.cine_elev = clampf(camst.cine_elev - dy_px * 0.08, 0.3, 50.0)
		camst.cine_hand_t = Time.get_ticks_msec() / 1000.0
		return
	camst.yaw = wrapf(camst.yaw + dx_px * 0.005, -PI, PI)
	camst.tilt = clampf(camst.tilt - dy_px * 0.15, 0.0, 60.0)


## Back to straight down, north up.
func reset_view() -> void:
	camst.yaw = 0.0
	camst.tilt = 0.0


## Dragging the view unlocks the camera from the ship it was tracking; Esc or a view button locks it again.
func pan(dx_px: float, dz_px: float) -> void:
	if camst.cine:
		rotate_view(dx_px, dz_px)
		return
	var k = 2.0 * tan(deg_to_rad(FOV) / 2.0) * camst.h / get_viewport().get_visible_rect().size.y
	# a turned view: screen right and down point along the turned axes
	var cy := cos(camst.yaw)
	var sy := sin(camst.yaw)
	var wx := cy * dx_px - sy * dz_px
	var wz := sy * dx_px + cy * dz_px
	dx_px = wx; dz_px = wz
	if not camst.free:
		camst.free = true
		camst.ox = camst.x; camst.oz = camst.z
	camst.ox -= dx_px * k
	camst.oz -= dz_px * k
	camst.salvo = null


## Esc: lock the camera back on the ship it was tracking.
func recenter() -> void:
	camst.free = false
	camst.ox = 0.0; camst.oz = 0.0
