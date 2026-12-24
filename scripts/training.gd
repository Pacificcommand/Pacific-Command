class_name Training
extends Node
## The training battle (scenario "training"): a short guided first fight for new players.
## USS Fletcher and USS Radford, off Guadalcanal the morning after the naval battle of
## 14-15 November 1942, finish off two transports the aircraft left crippled and drifting,
## then meet a Japanese destroyer coming back for them. A card at the bottom of the screen
## gives one thing to do at a time and waits until the player has done it (or skips it).
## Steps: [id, title, text (Callable -> String), goal (Callable -> bool), enter, demo].
## --auto runs the demo of each step itself after a few seconds, so the whole lesson can be
## tested headless.

var B                          # the battle
var steps: Array = []
var i := -1                    # current step
var step_t := 0.0              # seconds of battle time on this step
var real_t := 0.0              # seconds of real time on this step (pause counts)
var done_t := -1.0             # real time the goal was met (the card shows "Done" briefly)
var hulks: Array = []
var mate: Ship = null
var enemy: Ship = null
var finished := false
var _mark := {}                # values noted when a step begins
var _text_t := 0.0

var panel: PanelContainer
var l_head: Label
var l_title: Label
var l_text: Label
var l_keys: Label
var l_state: Label
var b_next: Button
var b_skip: Button


func _k(a: String) -> String:
	return Game.key_name(a)


func _sel_btn() -> String:
	return "right-click" if Game.settings.get("pan_left", false) else "left-click"


func _pan_btn() -> String:
	return "left-click" if Game.settings.get("pan_left", false) else "right-click"


# =====================================================================
# the scenario
# =====================================================================

func setup(battle) -> void:
	B = battle
	B.weather = "clear"
	B.support.clear()
	finished = false
	hulks.clear()
	enemy = null
	var p: Ship = B._add_ship("fletcher", "us", "USS Fletcher", 0.0, 0.0, deg_to_rad(300.0), 10.0)
	B.player = p
	p.tele = 2
	p.group = "TF"
	var w := p.to_world_xz(-650.0, 250.0)
	mate = B._add_ship("fletcher", "us", "USS Radford", w.x, w.y, p.h, 10.0)
	mate.group = "TF"
	mate.fstation = Vector2(-650.0, 250.0)
	mate.tele = 2
	mate.side = 1.0
	mate.order = "follow"
	mate.set_meta("hold_fire", true)
	# two transports of Tanaka's convoy, bombed on the 14th, abandoned and drifting
	var brg := deg_to_rad(40.0)
	var dist := 5300.0
	var hx := sin(brg) * dist
	var hz := -cos(brg) * dist
	var names := ["Nako Maru", "Shinanogawa Maru"]
	for k in 2:
		var o := Vector2(cos(brg), sin(brg)) * (k * 900.0 - 450.0)
		var m: Ship = B._add_ship("cargo_maru", "ijn", names[k], hx + o.x, hz + o.y, deg_to_rad(120.0 + k * 35.0), 0.0)
		m.tele = 1
		m.fire = false
		m.set_meta("dormant", true)
		hulks.append(m)
	B.report = {"x": hx, "z": hz, "h": 0.0, "v": 0.0, "r": 1200.0, "t": 0.0, "active": false}
	B.brief = {"title": "Training: the morning after", "threat": "Low (a training exercise)", "goal": "training", "level": 1,
		"text": "Guadalcanal, 15 November 1942. Last night our battleships beat off the Japanese bombardment force, and yesterday our aircraft caught Admiral Tanaka's transports in the Slot. Two of them, Nako Maru and Shinanogawa Maru, are drifting abandoned off Tassafaronga.\n\nYou command USS Fletcher, the first of the new 2,100-ton destroyers, with USS Radford in company. Sink the wrecks before the Japanese can salvage their cargo, and learn your ship on the way. A card at the bottom of the screen gives you one thing at a time and waits until you have done it."}
	_build_steps()
	i = -1
	_build_ui()
	_go(0)


func _build_steps() -> void:
	steps = [
		["welcome", "Welcome aboard, Captain",
			func(): return "This exercise teaches the controls one at a time. Each card waits until you have done what it asks; if you get stuck, Skip moves on.\n\nYour ship is in the middle of the screen. The plate at the lower left is your bridge: speed, course, rudder and damage. Fire control is at the lower right.",
			func(): return false, Callable(), Callable(), true],
		["engines", "Ring up speed",
			func(): return "You are making 10 knots. Press %s to ring the engines up, one step a press, until the telegraph reads FULL (31 knots). %s rings them down. You can also click the telegraph buttons.\n\nNow: %s." % [_k("tele_up"), _k("tele_down"), Data.TELE[B.player.tele].n],
			func(): return B.player.tele >= 5, Callable(), func(): B.order_tele(5)],
		["steer", "Come round to the targets",
			func(): return "The two wrecks lie bearing %s, %s away (the arrows at the edge of the screen). Press %s to put the rudder over to port and %s to starboard; each press is 5 degrees more. %s puts it amidships. Big ships answer slowly, so ease the rudder off before you are on course.\n\nCourse %s, wanted about %s." % [U.deg3(_hulk_brg()), U.yards(B.player.range_to(_live_hulk())) if _live_hulk() else "-", _k("rudder_left"), _k("rudder_right"), _k("rudder_center"), U.deg3(B.player.h), U.deg3(_hulk_brg())],
			func(): return absf(rad_to_deg(U.ang_d(B.player.h, _hulk_brg()))) < 20.0,
			Callable(), func(): B.order_rudder(25.0 if U.ang_d(B.player.h, _hulk_brg()) > 0.0 else -25.0)],
		["camera", "Look around",
			func(): return "Scroll the mouse wheel to zoom out and see further, and in to look closer. Drag with the middle mouse button (or %s and %s) to turn the view, %s to pan. %s puts the view straight down again and %s locks it back on your ship.\n\nZoom out now to see the wrecks." % [_k("rotate_left"), _k("rotate_right"), _pan_btn() + "-drag on the sea", _k("cam_reset"), _k("recenter")],
			func(): return B.camst.th > float(_mark.get("cam_h", 400.0)) * 1.7,
			func(): _mark.cam_h = B.camst.th, func(): B.zoom(2.2)],
		["target", "Pick a target",
			func(): return "%s on Nako Maru to make her your target (or press %s to step through the contacts). The bracket and the fire control panel show what you are aimed at." % [_sel_btn().capitalize(), _k("next_target")],
			func(): return B.player.target != null and hulks.has(B.player.target),
			Callable(), func(): B.player.target = hulks[0]],
		["fire", "Open fire",
			func(): return "Press %s to open fire. In crew aim the gunnery officer works out the range and the lead for you: watch the SOLUTION bar fill as the fire control settles, and the splashes walk onto the target. %s again ceases fire. (%s switches to manual aim, where you click where the shells should land.)" % [_k("fire"), _k("fire"), _k("aim_mode")],
			func(): return B.player.fire and B.stats.salvos > 0, Callable(), func(): if not B.player.fire: B.toggle_fire()],
		["hits", "Walk the fall of shot on",
			func(): return "Your 5-inch guns fire every few seconds. The first salvos fall short or over; the crew corrects and the hits come. Hits on target: %d of 4.\n\nWhile you wait, try the time controls: %s fast 3x, %s normal, %s slow. %s follows your salvos down with the camera." % [mini(B.stats.hits, 4), _k("fast"), _k("normal"), _k("slow"), _k("follow")],
			func(): return B.stats.hits >= 4 or (_live_hulk() != hulks[0]), Callable(), Callable()],
		["torpedo", "Torpedoes",
			func(): return "Shinanogawa Maru is next, and she is worth a torpedo. Your torpedo tubes train on the beam, so the target must be off your side, not ahead, and inside %s (the reach of the Mark 15). Range now %s.\n\nPress %s for torpedo aim, point the fan at her (the lead marker shows where to aim), and click to fire. %s or Esc puts the fan away." % [U.yards(B.player.T.torp.range) if not B.player.T.torp.is_empty() else "-", U.yards(B.player.range_to(hulks[1])) if hulks[1].alive else "-", _k("torpedo"), _k("torpedo")],
			func(): return B.stats.torps > int(_mark.get("torps", 0)),
			func(): _mark.torps = B.stats.torps; B.player.target = hulks[1] if hulks[1].alive else B.player.target,
			func(): _demo_torps()],
		["torp_run", "Fish in the water",
			func(): return "Torpedoes run at about 45 knots: at this range they take a minute or more. Many American torpedoes of 1942 ran deep or failed to explode; that is not your fault.\n\nTorpedoes still running: %d. Hits: %d." % [_my_torps(), B.stats.torp_hits],
			func(): return step_t > 4.0 and _my_torps() == 0, Callable(), Callable()],
		["contact", "Enemy in sight",
			func(): return "A coastwatcher reports a Japanese destroyer, %s, coming down from the Slot to cover the wrecks (the red arrow). She fired her torpedoes in last night's battle and a hit wrecked her forward gun mount, but her other four 5-inch guns are as good as yours. Leave the wrecks for now.\n\nWhen she shows on your radar, press %s or %s her to take her as your target. %s" % [enemy.ship_name if enemy else "Suzukaze", _k("next_target"), _sel_btn(), ("Range %s." % U.yards(B.player.range_to(enemy))) if enemy and not B.player.contact(enemy) else "She is in sight."],
			func(): return enemy != null and B.player.target == enemy,
			func(): _spawn_enemy(), func(): if B.player.contact(enemy): B.player.target = enemy],
		["orders", "Give Radford an order",
			func(): return "Radford is following you. Ships in company take orders: %s her to select her (or press %s for every ship), then %s %s to send her in to attack. %s on the sea sends her to a place, a %s-drag lays out a line, %s holds her where she is. Esc clears the selection." % [_sel_btn().capitalize(), _k("select_fleet"), _pan_btn(), enemy.ship_name if enemy else "the enemy", _pan_btn().capitalize(), _pan_btn(), _k("hold_pos")],
			func(): return mate == null or not mate.alive or mate.order != "follow",
			func(): if mate: mate.remove_meta("hold_fire"),
			func(): if mate and mate.alive: mate.order = "attack"; mate.order_target = enemy],
		["smoke", "Lay smoke",
			func(): return "A destroyer's best friend is her smoke. Press %s to make smoke from the funnels: the cloud hides you from enemy lookouts (not from radar) and drifts with the wind. Turn behind it to break contact, out of it to shoot. %s again stops." % [_k("smoke"), _k("smoke")],
			func(): return B.player.smoke_on, Callable(), func(): if not B.player.smoke_on: B.toggle_smoke()],
		["pause", "Tactical pause",
			func(): return "Press %s to stop the clock. Everything waits while you think: you can still steer, pick targets and give orders. Press %s again to carry on." % [_k("pause"), _k("pause")],
			func(): return bool(_mark.get("paused", false)) and B.speed > 0.0, Callable(), func(): B.set_speed(0.0 if B.speed > 0.0 else 1.0)],
		["fight", "Sink her or drive her off",
			func(): return "Now it is up to you. Fight %s with everything you have learned: guns, torpedoes (they reload in about two minutes), smoke and Radford. Watch the CREW, FLOODING and fires on your bridge plate.\n\n%s." % [enemy.ship_name if enemy else "the destroyer", _fight_state()],
			func(): return enemy == null or not enemy.alive or enemy.escaped or B.player.range_to(enemy) > 16000.0, Callable(), Callable()],
	]


func _live_hulk() -> Ship:
	for h in hulks:
		if h.alive:
			return h
	return null


func _hulk_brg() -> float:
	var h := _live_hulk()
	if h == null:
		return B.player.h
	return B.player.bearing_to(h.x, h.z)


func _my_torps() -> int:
	var n := 0
	for tp in B.torps:
		if tp.owner == B.player:
			n += 1
	return n


func _fight_state() -> String:
	if enemy == null:
		return ""
	if not B.player.contact(enemy):
		return "Out of sight: search where you last saw her"
	return "%s at %s, %s" % [enemy.ship_name, U.yards(B.player.range_to(enemy)), "on fire" if not enemy.fires.is_empty() else "no fires seen"]


## The demo for the torpedo card (tests): bring the target abeam, then fire.
func _demo_torps() -> void:
	var tg: Ship = hulks[1] if hulks[1].alive else _live_hulk()
	if tg == null:
		return
	if B.launch_torps(B.player, tg) == 0:
		# turn so she bears on the beam
		var rel := U.ang_d(B.player.h, B.player.bearing_to(tg.x, tg.z))
		B.order_rudder(-25.0 if rel > 0.0 else 25.0)


## Suzukaze comes down from the northwest, out of sight at first; tubes empty (fired the night before).
func _spawn_enemy() -> void:
	if enemy != null:
		return
	var p: Ship = B.player
	var brg := p.h - deg_to_rad(35.0)
	var d := 9500.0
	var ex := p.x + sin(brg) * d
	var ez := p.z - cos(brg) * d
	enemy = B._add_ship("kagero", "ijn", "Suzukaze", ex, ez, brg + PI, 30.0)
	enemy.tele = 5
	for tp in enemy.torps:
		tp.hp = 0.0
		tp.left = 0
	# and a hit from last night wrecked her forward mount
	for md in enemy.modules:
		if md.kind == "mount" and md.ref == enemy.mounts[0]:
			md.hp = 0.0
	enemy.mounts[0].hp = 0.0
	B.air.setup_ship(enemy)
	B.report = {"x": ex, "z": ez, "h": brg + PI, "v": 30.0 * Data.KN, "r": 1500.0, "t": B.t, "active": true}
	B.update_visibility()
	B.say("Coastwatcher report: a Japanese destroyer bearing %s, %s, closing fast." % [U.deg3(brg), U.yards(d)], "bad")
	Audio.ui("radio", 0.7, "Radio")


# =====================================================================
# running the lesson
# =====================================================================

func _go(n: int) -> void:
	i = n
	step_t = 0.0
	real_t = 0.0
	done_t = -1.0
	_mark = {}
	if i >= steps.size():
		return
	var st: Array = steps[i]
	if B._test.has("trace"):
		print("  [%d] TRAINING step %d: %s" % [B.t, i + 1, st[0]])
	if st[4] is Callable and st[4].is_valid():
		st[4].call()
	_refresh_card()
	if i > 0:
		Audio.ui("click", 0.6, "UI")


## Called every frame by the battle (real time), and with sim time from _step.
func tick(delta: float, sim_dt: float) -> void:
	if finished or i < 0 or i >= steps.size() or not B.started:
		if panel:
			panel.visible = B.started and not finished and B.over == ""
		return
	panel.visible = B.over == ""
	if B.over != "":
		return
	step_t += sim_dt
	real_t += delta
	var st: Array = steps[i]
	if st[0] == "pause" and B.speed == 0.0:
		_mark.paused = true
	if B.autopilot and done_t < 0.0 and real_t > 3.0 and step_t > 1.0:
		# test run: do what the card asks
		if st.size() > 6 and st[6]:
			_next()
			return
		if st[5] is Callable and st[5].is_valid() and fmod(real_t, 3.0) < delta + 0.001:
			st[5].call()
	var moot: bool = st[0] in ["steer", "target", "fire", "hits", "torpedo"] and _live_hulk() == null
	if done_t < 0.0 and (moot or st[3].call()):
		done_t = real_t
		l_state.text = "Done."
		l_state.add_theme_color_override("font_color", Color(0.31, 0.75, 0.55))
		Audio.ui("click", 0.8, "UI")
		if st[0] == "fight":
			_finish()
			return
	if done_t >= 0.0 and real_t - done_t > 1.6:
		_next()
		return
	_text_t -= delta
	if _text_t <= 0.0:
		_text_t = 0.5
		l_text.text = st[2].call()


func _next() -> void:
	if i + 1 >= steps.size():
		_finish()
		return
	_go(i + 1)


func _finish() -> void:
	if finished:
		return
	finished = true
	panel.visible = false
	if B._test.has("trace"):
		print("  [%d] TRAINING finished, over=%s" % [B.t, B.over])
	if B.over == "":
		B.over = "won"
		B.say("Training complete. Well done, Captain.", "good")
		B.after(3.0, func(): B.hud.show_end())


## Lines for the action report.
func end_lines() -> String:
	var n := 0
	for st in steps:
		n += 1
	return "Lessons done: %d of %d. You are ready for the war: start a campaign from the main menu, or fight single battles to practise." % [mini(i + 1, n), n]


# =====================================================================
# the card
# =====================================================================

func _build_ui() -> void:
	if panel != null:
		panel.queue_free()
	var hud = B.hud
	panel = hud._panel()
	panel.custom_minimum_size = Vector2(658, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	l_head = hud._label("", 11, hud.C_BRASS)
	v.add_child(l_head)
	l_title = hud._label("", 22)
	v.add_child(l_title)
	l_text = hud._label("", 14, Color(0.84, 0.87, 0.86))
	l_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l_text.custom_minimum_size.x = 634
	v.add_child(l_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	l_state = hud._label("", 13, hud.C_MUTED)
	l_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l_state)
	b_next = hud._button("Next", func(): _next())
	row.add_child(b_next)
	b_skip = hud._button("Skip", func(): _next())
	row.add_child(b_skip)
	b_skip.add_theme_font_size_override("font_size", 11)
	v.add_child(row)
	panel.add_child(v)
	hud._place(panel, "bl", 12.0)
	# between the bridge plate (lower left) and fire control (lower right)
	panel.offset_left = 436.0
	panel.offset_right = 436.0
	panel.visible = false


func _refresh_card() -> void:
	if panel == null or i >= steps.size():
		return
	var st: Array = steps[i]
	l_head.text = "TRAINING · %d OF %d" % [i + 1, steps.size()]
	l_title.text = st[1]
	l_text.text = st[2].call()
	_text_t = 0.5
	var info: bool = st.size() > 6 and st[6]
	b_next.visible = info
	b_skip.visible = not info
	l_state.text = "" if info else "Waiting for you..."
	l_state.add_theme_color_override("font_color", B.hud.C_MUTED)


func clear() -> void:
	if panel != null:
		panel.queue_free()
		panel = null
