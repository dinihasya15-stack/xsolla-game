extends Node2D
## LARI MAMAK! - a Mario-style platformer starring a mamak uncle running through Kuala Lumpur.
## Everything (level, physics, graphics) is generated in code.

const T := 48                # tile size
const W := 160               # level width in tiles
const H := 15                # level height in tiles
const SCREEN_W := 1280.0
const GROUND_Y := 13         # first ground row
const GRAVITY := 1900.0
const FLAG_X := 150

const PLAYER_SIZE := Vector2(30, 42)
const ENEMY_SIZE := Vector2(40, 36)

# boss arena: flat ground after the stairs
const BOSS_SIZE := Vector2(96, 96)
const BOSS_HP := 3
const ARENA_L := 144.0 * T
const BOSS_TRIGGER_X := 146.0 * T

var grid := {}               # Vector2i -> String tile type
var bumps := {}              # Vector2i -> remaining bump anim time
var coins: Array = []        # Vector2 positions (each one is a piece of food)
var coin_kind: Array = []    # food type per coin, same order as coins
var enemies: Array = []      # Dictionaries
var particles: Array = []    # Dictionaries
var popups: Array = []       # floating score text
var boss := {}               # end-of-level boss state (see reset_boss)
var boss_shots: Array = []   # plasma bolts fired by the boss

var state := "title"         # title, menu, play, dead, over, win

# level select
const PER_PAGE := 4
const COLS := 2
const LEVEL_COUNT := 16     # 4 pages x 4 levels
var levels := [{"name": "Test", "desc": "Neon streets of KL", "open": true}]
var menu_sel := 0
var cur_level := 0
var t := 0.0
var cam_x := 0.0

var p_pos := Vector2.ZERO
var p_vel := Vector2.ZERO
var p_on_floor := false
var p_face := 1
var p_anim := 0.0
var coyote := 0.0
var jump_buffer := 0.0
var jump_prev := false
var checkpoint := Vector2.ZERO
var dead_timer := 0.0

var score := 0
var coin_count := 0
var lives := 3
var time_left := 300.0

# abilities / power-ups
var air_jumps := 1
var dash_unlocked := false
var dash_t := 0.0
var dash_cd := 0.0
var dash_prev := false
var shield := false
var invuln := 0.0
var speed_t := 0.0
var magnet_t := 0.0
var powerups: Array = []     # {p: Vector2, type: String}
var power_blocks := {}       # Vector2i -> power-up type hidden in that ? block

# touch controls
var touches := {}            # finger index -> screen position
var show_touch := false

var font: Font
var settings: CanvasLayer


func _ready() -> void:
	for i in range(2, LEVEL_COUNT + 1):
		levels.append({"name": "Level %d" % i, "desc": "Coming soon", "open": false})
	font = ThemeDB.fallback_font
	settings = preload("res://scripts/settings.gd").new()
	add_child(settings)
	show_touch = DisplayServer.is_touchscreen_available()
	build_level()
	reset_player()


# ---------------------------------------------------------------- level ---

func set_t(x: int, y: int, k: String) -> void:
	grid[Vector2i(x, y)] = k


func build_level() -> void:
	grid.clear()
	coins.clear()
	enemies.clear()
	var gaps := [22, 23, 38, 39, 40, 62, 63, 78, 79, 80, 81, 100, 101, 118, 119]
	for x in W:
		if x in gaps:
			continue
		set_t(x, GROUND_Y, "G")
		set_t(x, GROUND_Y + 1, "D")

	# floating block rows
	block_row(14, 9, "B?B?B")
	block_row(18, 6, "?")
	block_row(30, 9, "BBB")
	block_row(33, 6, "?B?")
	block_row(44, 9, "B?B")
	block_row(52, 8, "BBBBB")
	block_row(54, 5, "??")
	block_row(66, 9, "B?B?B?B")
	block_row(86, 9, "?BBB?")
	block_row(94, 7, "BBB")
	block_row(104, 9, "B?B")
	block_row(110, 6, "?B?B?")
	block_row(122, 9, "BBBB")
	block_row(126, 6, "???")

	# conduits (pipes)
	pipe(28, 2)
	pipe(47, 3)
	pipe(58, 2)
	pipe(72, 4)
	pipe(90, 3)
	pipe(114, 2)

	# stairs before the goal
	for i in 5:
		for j in i + 1:
			set_t(132 + i, GROUND_Y - 1 - j, "S")
	for i in 4:
		for j in 4 - i:
			set_t(140 + i, GROUND_Y - 1 - j, "S")

	# coins: arcs over gaps and lines above blocks
	for g in [22, 38, 62, 78, 100, 118]:
		var span := 2
		if g == 38:
			span = 3
		elif g == 78:
			span = 4
		for k in span:
			var cx: float = (g + k + 0.5) * T
			var arc := sin(float(k + 1) / float(span + 1) * PI)
			coins.append(Vector2(cx, (GROUND_Y - 2.0) * T - arc * 90.0))
	for x in range(30, 33):
		coins.append(Vector2((x + 0.5) * T, 7.5 * T))
	for x in range(52, 57):
		coins.append(Vector2((x + 0.5) * T, 6.5 * T))
	for x in range(86, 91):
		coins.append(Vector2((x + 0.5) * T, 7.5 * T))
	for x in range(94, 97):
		coins.append(Vector2((x + 0.5) * T, 5.5 * T))
	for x in range(122, 126):
		coins.append(Vector2((x + 0.5) * T, 7.5 * T))

	# power-ups hidden in some ? blocks
	powerups.clear()
	power_blocks = {
		Vector2i(18, 6): "shield",
		Vector2i(33, 6): "magnet",
		Vector2i(35, 6): "speed",
		Vector2i(67, 9): "shield",
		Vector2i(86, 9): "speed",
		Vector2i(110, 6): "magnet",
		Vector2i(126, 6): "shield",
	}

	# enemies: walking drones, rolling wheel robots, flying bots
	for ex in [16, 34, 50, 75, 97, 112, 124]:
		add_enemy(ex, "drone")
	for ex in [26, 42, 56, 68, 84, 106, 129]:
		add_enemy(ex, "roller")
	for ex in [40, 60, 82, 98, 120]:
		add_enemy(ex, "flyer")
	assign_foods()
	reset_boss()


func add_enemy(tx: int, kind: String) -> void:
	var y := (GROUND_Y - 1) * T
	if kind == "flyer":
		y = int((GROUND_Y - 3.5) * T)
	enemies.append({
		"p": Vector2(tx * T, y),
		"type": kind,
		"dir": -1,
		"alive": true,
		"squash": 0.0,
		"vy": 0.0,
		"ox": float(tx * T),
		"oy": float(y),
	})


func block_row(x0: int, y: int, s: String) -> void:
	for i in s.length():
		set_t(x0 + i, y, s[i])


func pipe(x: int, h: int) -> void:
	for j in h:
		var y := GROUND_Y - 1 - j
		var top := j == h - 1
		set_t(x, y, "TL" if top else "PL")
		set_t(x + 1, y, "TR" if top else "PR")


func is_solid(tx: int, ty: int) -> bool:
	if tx < 0 or tx >= W:
		return true
	if ty < 0 or ty >= H:
		return false
	return grid.has(Vector2i(tx, ty))


## Axis-separated AABB vs. tile grid movement.
func move_box(p: Vector2, sz: Vector2, v: Vector2, dt: float) -> Dictionary:
	var on_floor := false
	var wall := false
	var heads: Array = []
	var vx0 := v.x
	p.x += v.x * dt
	var x0 := floori(p.x / T)
	var x1 := floori((p.x + sz.x - 0.01) / T)
	var y0 := floori(p.y / T)
	var y1 := floori((p.y + sz.y - 0.01) / T)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if is_solid(tx, ty):
				if vx0 > 0:
					p.x = tx * T - sz.x
				elif vx0 < 0:
					p.x = (tx + 1) * T
				v.x = 0
				wall = true
	var vy0 := v.y
	p.y += v.y * dt
	x0 = floori(p.x / T)
	x1 = floori((p.x + sz.x - 0.01) / T)
	y0 = floori(p.y / T)
	y1 = floori((p.y + sz.y - 0.01) / T)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if is_solid(tx, ty):
				if vy0 > 0:
					p.y = ty * T - sz.y
					on_floor = true
				elif vy0 < 0:
					p.y = (ty + 1) * T
					heads.append(Vector2i(tx, ty))
				v.y = 0
	return {"p": p, "v": v, "floor": on_floor, "wall": wall, "heads": heads}


# ----------------------------------------------------------------- game ---

func reset_player() -> void:
	checkpoint = Vector2(2 * T, (GROUND_Y - 1) * T - 4)
	respawn()


func respawn() -> void:
	if not boss["done"]:
		reset_boss()   # dying mid-fight resets the boss
	p_pos = checkpoint
	p_vel = Vector2.ZERO
	p_face = 1
	shield = false
	speed_t = 0.0
	magnet_t = 0.0
	dash_t = 0.0
	air_jumps = 1
	invuln = 1.0
	expr_t = 0.0
	cam_x = clampf(p_pos.x - 400.0, 0.0, W * T - SCREEN_W)


func page_count() -> int:
	return ceili(float(levels.size()) / PER_PAGE)


func card_rect(i: int) -> Rect2:
	var local := i % PER_PAGE
	return Rect2(285 + (local % COLS) * 370, 200 + (local / COLS) * 200, 340, 180)


func arrow_rect(dir: int) -> Rect2:
	return Rect2(190 if dir < 0 else 1030, 340, 60, 100)


func change_page(dir: int) -> void:
	var page := menu_sel / PER_PAGE + dir
	if page < 0 or page >= page_count():
		return
	menu_sel = mini(page * PER_PAGE + menu_sel % PER_PAGE, levels.size() - 1)


func menu_move(dx: int, dy: int) -> void:
	var local := menu_sel % PER_PAGE
	var page := menu_sel / PER_PAGE
	var col := local % COLS
	var row := local / COLS
	if dx != 0:
		var nc := col + dx
		if nc >= 0 and nc < COLS:
			menu_sel = mini(menu_sel + dx, levels.size() - 1)
		elif dx > 0 and page + 1 < page_count():
			menu_sel = mini((page + 1) * PER_PAGE + row * COLS, levels.size() - 1)
		elif dx < 0 and page > 0:
			menu_sel = (page - 1) * PER_PAGE + row * COLS + COLS - 1
	elif dy != 0:
		var nl := local + dy * COLS
		if nl >= 0 and nl < PER_PAGE and page * PER_PAGE + nl < levels.size():
			menu_sel = page * PER_PAGE + nl


func open_menu() -> void:
	state = "menu"
	touches.clear()


func start_level(i: int) -> void:
	if not levels[i]["open"]:
		return
	cur_level = i
	new_game()


func menu_click(pos: Vector2) -> void:
	if arrow_rect(-1).has_point(pos):
		change_page(-1)
		return
	if arrow_rect(1).has_point(pos):
		change_page(1)
		return
	var first := menu_sel / PER_PAGE * PER_PAGE
	for i in range(first, mini(first + PER_PAGE, levels.size())):
		if card_rect(i).has_point(pos):
			menu_sel = i
			start_level(i)
			return


func new_game() -> void:
	dash_unlocked = false
	score = 0
	coin_count = 0
	lives = 3
	time_left = 300.0
	cut_t = 0.0
	expr_t = 0.0
	bumps.clear()
	particles.clear()
	popups.clear()
	build_level()
	reset_player()
	state = "play"


func _input(event: InputEvent) -> void:
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and settings.blocks(event.position):
		return
	if event is InputEventScreenTouch:
		show_touch = true
		if event.pressed:
			touches[event.index] = event.position
			if state == "title":
				open_menu()
			elif state == "menu":
				menu_click(event.position)
			elif state == "cutscene":
				cut_t = CUT_ZOOM + CUT_BODY
				state = "win"
			elif state == "over" or state == "win":
				new_game()
		else:
			touches.erase(event.index)
		return
	if event is InputEventScreenDrag:
		touches[event.index] = event.position
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if state == "title":
			open_menu()
		elif state == "menu":
			menu_click(event.position)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.keycode
		var confirm := k == KEY_ENTER or k == KEY_SPACE or k == KEY_KP_ENTER
		if k == KEY_ESCAPE:
			if state == "title":
				get_tree().quit()
			elif state == "menu":
				state = "title"
			else:
				open_menu()
		elif state == "title" and confirm:
			open_menu()
		elif state == "menu":
			if k == KEY_LEFT or k == KEY_A:
				menu_move(-1, 0)
			elif k == KEY_RIGHT or k == KEY_D:
				menu_move(1, 0)
			elif k == KEY_UP or k == KEY_W:
				menu_move(0, -1)
			elif k == KEY_DOWN or k == KEY_S:
				menu_move(0, 1)
			elif k == KEY_PAGEUP:
				change_page(-1)
			elif k == KEY_PAGEDOWN:
				change_page(1)
			elif confirm:
				start_level(menu_sel)
		elif state == "cutscene" and confirm:
			cut_t = CUT_ZOOM + CUT_BODY
			state = "win"
		elif state == "over" or state == "win":
			if k == KEY_M:
				open_menu()
			elif confirm:
				new_game()


func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	t += dt
	update_effects(dt)
	expr_t = maxf(0.0, expr_t - dt)
	match state:
		"title", "menu":
			cam_x = fposmod(t * 120.0, W * T - SCREEN_W)
		"play":
			update_play(dt)
		"cutscene":
			update_cutscene(dt)
		"dead":
			dead_timer -= dt
			p_vel.y += GRAVITY * dt
			p_pos += p_vel * dt
			if dead_timer <= 0.0:
				if lives <= 0:
					state = "over"
				else:
					respawn()
					state = "play"
	queue_redraw()


func key_down(keys: Array) -> bool:
	for k in keys:
		if Input.is_key_pressed(k):
			return true
	return false


func btn_left() -> Rect2:
	return Rect2(30, 530, 170, 170)


func btn_right() -> Rect2:
	return Rect2(210, 530, 170, 170)


func btn_jump() -> Rect2:
	return Rect2(1080, 530, 170, 170)


func btn_dash() -> Rect2:
	return Rect2(910, 560, 150, 150)


func touch_in(r: Rect2) -> bool:
	for k in touches:
		if r.has_point(touches[k]):
			return true
	return false


func jump_down() -> bool:
	return key_down([KEY_SPACE, KEY_UP, KEY_W, KEY_Z]) or touch_in(btn_jump())


func update_play(dt: float) -> void:
	time_left -= dt
	if time_left <= 0.0:
		kill_player(true)
		time_left = 300.0
		return

	var left := key_down([KEY_LEFT, KEY_A]) or touch_in(btn_left())
	var right := key_down([KEY_RIGHT, KEY_D]) or touch_in(btn_right())
	var run := key_down([KEY_SHIFT, KEY_X]) or show_touch
	var jump_held := jump_down()
	var dir := int(right) - int(left)

	invuln = maxf(0.0, invuln - dt)
	speed_t = maxf(0.0, speed_t - dt)
	magnet_t = maxf(0.0, magnet_t - dt)
	dash_cd = maxf(0.0, dash_cd - dt)

	# dash (unlocked halfway through the level)
	var dash_held := key_down([KEY_C, KEY_K]) or (dash_unlocked and touch_in(btn_dash()))
	if dash_held and not dash_prev and dash_unlocked and dash_cd <= 0.0 and dash_t <= 0.0:
		dash_t = 0.18
		dash_cd = 0.7
		burst(p_pos + Vector2(15, 21), Color(1, 0.75, 0.3), 12, 200.0)
	dash_prev = dash_held
	dash_t = maxf(0.0, dash_t - dt)

	var max_speed := 340.0 if run else 230.0
	if speed_t > 0.0:
		max_speed *= 1.5
		if randf() < 0.5:
			burst(p_pos + Vector2(15, 38), Color(1, 0.5, 0.15), 1, 60.0)
	var accel := 2400.0 if p_on_floor else 1500.0
	if dir == 0:
		p_vel.x = move_toward(p_vel.x, 0.0, (2200.0 if p_on_floor else 500.0) * dt)
	else:
		p_vel.x = move_toward(p_vel.x, dir * max_speed, accel * dt)
		p_face = dir

	# jump (with coyote time + input buffering)
	if jump_held and not jump_prev:
		jump_buffer = 0.12
	jump_prev = jump_held
	jump_buffer = maxf(0.0, jump_buffer - dt)
	coyote = 0.1 if p_on_floor else maxf(0.0, coyote - dt)
	if p_on_floor:
		air_jumps = 1
	if jump_buffer > 0.0 and coyote > 0.0:
		p_vel.y = -780.0
		jump_buffer = 0.0
		coyote = 0.0
		p_on_floor = false
		burst(p_pos + Vector2(15, 42), Color(1, 0.95, 0.8), 6, 120.0)
	elif jump_buffer > 0.0 and air_jumps > 0:
		# double jump
		air_jumps -= 1
		p_vel.y = -740.0
		jump_buffer = 0.0
		burst(p_pos + Vector2(15, 42), Color(1, 0.9, 0.5), 14, 180.0)

	var g := GRAVITY
	if p_vel.y < 0.0 and not jump_held:
		g = 5200.0  # short hop
	p_vel.y = minf(p_vel.y + g * dt, 900.0)

	if dash_t > 0.0:
		p_vel.x = p_face * 760.0
		p_vel.y = 0.0
		particles.append({
			"pos": p_pos + Vector2(15, 21), "vel": Vector2.ZERO,
			"life": 0.25, "col": Color(1, 0.75, 0.3), "size": 14.0, "grav": false,
		})

	var res := move_box(p_pos, PLAYER_SIZE, p_vel, dt)
	p_pos = res["p"]
	p_vel = res["v"]
	var was_floor := p_on_floor
	p_on_floor = res["floor"]
	if p_on_floor and not was_floor:
		burst(p_pos + Vector2(15, 42), Color(0.95, 0.85, 0.65), 5, 90.0)

	# head bumps
	var heads: Array = res["heads"]
	if heads.size() > 0:
		var best: Vector2i = heads[0]
		var cx := p_pos.x + PLAYER_SIZE.x * 0.5
		for hv in heads:
			if absf((hv.x + 0.5) * T - cx) < absf((best.x + 0.5) * T - cx):
				best = hv
		hit_block(best)

	if p_on_floor and absf(p_vel.x) > 10.0:
		p_anim += dt * absf(p_vel.x) * 0.05
	elif not p_on_floor:
		p_anim = 1.5

	# checkpoint
	if p_pos.x > 75 * T and checkpoint.x < 75 * T:
		checkpoint = Vector2(76 * T, (GROUND_Y - 1) * T - 4)
		popups.append({"pos": p_pos + Vector2(0, -50), "text": "CHECKPOINT!", "life": 1.4, "col": Color(0.6, 1, 0.5)})
		set_expr("happy", 1.0)
		if not dash_unlocked:
			dash_unlocked = true
			popups.append({"pos": p_pos + Vector2(-30, -85), "text": "TARIK DASH UNLOCKED! (C / button)", "life": 2.8, "col": Color(1, 0.7, 0.3)})

	if p_pos.x > 130 * T and checkpoint.x < 130 * T:
		checkpoint = Vector2(131 * T, (GROUND_Y - 1) * T - 4)
		popups.append({"pos": p_pos + Vector2(0, -50), "text": "CHECKPOINT!", "life": 1.4, "col": Color(0.4, 1, 0.6)})

	# fall in a pit
	if p_pos.y > H * T + 60:
		if settings.god_mode:
			p_pos = checkpoint
			p_vel = Vector2.ZERO
			invuln = 1.0
			return
		kill_player(true)
		return

	update_coins(dt)
	update_powerups()
	update_enemies(dt)
	update_boss(dt)

	# goal (only open once the boss is beaten)
	if p_pos.x > FLAG_X * T and state == "play" and boss["done"]:
		var bonus := int(time_left) * 10
		score += 1000 + bonus
		popups.append({"pos": p_pos + Vector2(0, -60), "text": "+%d" % (1000 + bonus), "life": 2.0, "col": Color(1, 0.85, 0.2)})
		state = "cutscene"
		cut_t = 0.0
		p_vel = Vector2.ZERO
		touches.clear()

	cam_x = lerpf(cam_x, clampf(p_pos.x - 440.0 + p_vel.x * 0.25, 0.0, W * T - SCREEN_W), minf(1.0, dt * 8.0))


func hit_block(tp: Vector2i) -> void:
	var k: String = grid.get(tp, "")
	if k == "?":
		grid[tp] = "U"
		bumps[tp] = 0.2
		if power_blocks.has(tp):
			powerups.append({"p": Vector2(tp.x * T + 6, (tp.y - 1) * T + 6), "type": power_blocks[tp]})
			burst(Vector2((tp.x + 0.5) * T, tp.y * T), Color(1, 0.85, 0.4), 14, 240.0)
		else:
			var bk := food_pick(tp.x * 31 + tp.y * 7)
			var bpts: int = FOODS[bk]["pts"]
			var bname: String = FOODS[bk]["name"]
			coin_count += 1
			score += bpts * 2
			popups.append({"pos": Vector2((tp.x + 0.5) * T - 40, tp.y * T - 8), "text": "%s +%d" % [bname, bpts * 2], "life": 1.1, "col": Color(1, 0.95, 0.5)})
			burst(Vector2((tp.x + 0.5) * T, tp.y * T), Color(1, 0.9, 0.2), 10, 220.0)
		kill_enemies_above(tp)
	elif k == "B":
		grid.erase(tp)
		score += 50
		for i in 8:
			particles.append({
				"pos": Vector2((tp.x + 0.5) * T, (tp.y + 0.5) * T),
				"vel": Vector2(randf_range(-240, 240), randf_range(-520, -200)),
				"life": 1.0, "col": Color(1, 0.5, 0.2), "size": 9.0, "grav": true,
			})
		kill_enemies_above(tp)
	elif k == "U" or k == "S" or k == "G":
		bumps[tp] = 0.12


func kill_enemies_above(tp: Vector2i) -> void:
	var r := Rect2(tp.x * T - 4, (tp.y - 1) * T, T + 8, T)
	for e in enemies:
		if e["alive"] and Rect2(e["p"], ENEMY_SIZE).intersects(r):
			squash_enemy(e)


func update_powerups() -> void:
	var pr := Rect2(p_pos, PLAYER_SIZE)
	var names := {"shield": "TEH TARIK KEBAL!", "speed": "SAMBAL PEDAS! LAJU!", "magnet": "DUIT RAYA!"}
	for i in range(powerups.size() - 1, -1, -1):
		var pu: Dictionary = powerups[i]
		var pp: Vector2 = pu["p"]
		if not pr.intersects(Rect2(pp, Vector2(36, 36))):
			continue
		var kind: String = pu["type"]
		match kind:
			"shield":
				shield = true
			"speed":
				speed_t = 8.0
			"magnet":
				magnet_t = 10.0
		score += 300
		popups.append({"pos": pp + Vector2(-20, -10), "text": names[kind], "life": 1.4, "col": Color(1, 0.95, 0.7)})
		match kind:
			"shield":
				set_expr("smug", 1.4)
			"magnet":
				set_expr("stars", 1.6)
			"speed":
				set_expr("chili", 1.2)
		burst(pp + Vector2(18, 18), Color(1, 0.85, 0.4), 16, 240.0)
		powerups.remove_at(i)


func update_coins(dt: float) -> void:
	var pc := p_pos + PLAYER_SIZE * 0.5
	if magnet_t > 0.0:
		for i in coins.size():
			var cpos: Vector2 = coins[i]
			if cpos.distance_to(pc) < 260.0:
				coins[i] = cpos.move_toward(pc, 560.0 * dt)
	for i in range(coins.size() - 1, -1, -1):
		if coins[i].distance_to(pc) < 30.0:
			var fk: int = coin_kind[i]
			var fpts: int = FOODS[fk]["pts"]
			var fname: String = FOODS[fk]["name"]
			burst(coins[i], Color(1, 0.9, 0.5), 8, 160.0)
			popups.append({"pos": coins[i] + Vector2(-30, -20), "text": "%s +%d" % [fname, fpts], "life": 0.8, "col": Color(1, 0.95, 0.7)})
			coins.remove_at(i)
			coin_kind.remove_at(i)
			coin_count += 1
			score += fpts
			if coin_count % 25 == 0:
				lives += 1
				popups.append({"pos": p_pos + Vector2(0, -40), "text": "1UP!", "life": 1.2, "col": Color(0.4, 1, 0.5)})
				set_expr("happy", 1.0)


func update_enemies(dt: float) -> void:
	var pr := Rect2(p_pos, PLAYER_SIZE)
	for e in enemies:
		if not e["alive"]:
			e["squash"] -= dt
			continue
		var ep: Vector2 = e["p"]
		if absf(ep.x - (cam_x + SCREEN_W * 0.5)) > 1000.0:
			continue
		if e["type"] == "flyer":
			# flying bot: hovers back and forth, ignores terrain
			ep.x += e["dir"] * 90.0 * dt
			if absf(ep.x - e["ox"]) > 160.0:
				e["dir"] = -e["dir"]
			ep.y = e["oy"] + sin(t * 2.5 + e["ox"] * 0.01) * 30.0
			e["p"] = ep
		else:
			# walking drone (slow) / rolling wheel robot (fast)
			var spd := 150.0 if e["type"] == "roller" else 70.0
			var vy: float = e["vy"] + GRAVITY * dt
			var res := move_box(ep, ENEMY_SIZE, Vector2(e["dir"] * spd, vy), dt)
			e["p"] = res["p"]
			e["vy"] = 0.0 if res["floor"] else res["v"].y
			if res["wall"]:
				e["dir"] = -e["dir"]
			if e["p"].y > H * T + 100:
				e["alive"] = false
				e["squash"] = 0.0
				continue
		if pr.intersects(Rect2(e["p"], ENEMY_SIZE)):
			var feet := p_pos.y + PLAYER_SIZE.y
			if dash_t > 0.0:
				squash_enemy(e)
			elif p_vel.y > 50.0 and feet < e["p"].y + 24.0:
				squash_enemy(e)
				p_vel.y = -520.0 if jump_down() else -380.0
				air_jumps = 1
			else:
				kill_player()
				return


# ----------------------------------------------------------------- boss ---

func reset_boss() -> void:
	boss = {
		"p": Vector2(7400, GROUND_Y * T - BOSS_SIZE.y),
		"vy": 0.0, "jvx": 0.0, "on_floor": true,
		"hp": BOSS_HP, "active": false, "stun": 0.0,
		"dir": -1, "cd": 1.5, "dying": 0.0, "done": false,
	}
	boss_shots.clear()


func update_boss(dt: float) -> void:
	if boss["done"] or state != "play":
		return
	if not boss["active"]:
		if p_pos.x > BOSS_TRIGGER_X:
			boss["active"] = true
			popups.append({"pos": Vector2(p_pos.x - 80, 200), "text": "BOSS: RAJA DURIAN", "life": 2.2, "col": Color(1, 0.4, 0.5)})
		return

	# energy barrier keeps the player in the arena
	p_pos.x = clampf(p_pos.x, ARENA_L, W * T - PLAYER_SIZE.x)

	var bp: Vector2 = boss["p"]
	if boss["dying"] > 0.0:
		boss["dying"] -= dt
		burst(bp + Vector2(randf() * BOSS_SIZE.x, randf() * BOSS_SIZE.y), Color(1, 0.6, 0.2), 3, 260.0)
		if boss["dying"] <= 0.0:
			boss["done"] = true
			score += 5000
			burst(bp + BOSS_SIZE * 0.5, Color(1, 0.9, 0.3), 60, 420.0)
			popups.append({"pos": bp + Vector2(0, -20), "text": "BOSS DEFEATED! +5000", "life": 2.5, "col": Color(1, 1, 0.3)})
		return

	var rage: int = BOSS_HP - int(boss["hp"])   # 0..2, boss gets nastier as it is hurt
	boss["stun"] = maxf(0.0, boss["stun"] - dt)
	boss["cd"] -= dt
	var stunned: bool = boss["stun"] > 0.0
	var to_player := signf((p_pos.x + PLAYER_SIZE.x * 0.5) - (bp.x + BOSS_SIZE.x * 0.5))

	var vx := 0.0
	if not stunned:
		if boss["on_floor"]:
			if to_player != 0.0:
				boss["dir"] = int(to_player)
			vx = boss["dir"] * (60.0 + rage * 35.0)
			if boss["cd"] <= 0.0:
				if randf() < 0.5:
					boss["vy"] = -950.0               # leap towards the player
					boss["jvx"] = boss["dir"] * (200.0 + rage * 60.0)
					boss["on_floor"] = false
				else:
					boss_shoot(rage)
				boss["cd"] = 1.9 - rage * 0.35
		else:
			vx = boss["jvx"]

	var vy: float = boss["vy"] + GRAVITY * dt
	var res := move_box(bp, BOSS_SIZE, Vector2(vx, vy), dt)
	bp = res["p"]
	bp.x = clampf(bp.x, ARENA_L, W * T - BOSS_SIZE.x)
	boss["p"] = bp
	var landed: bool = res["floor"] and not boss["on_floor"]
	boss["on_floor"] = res["floor"]
	boss["vy"] = 0.0 if res["floor"] else res["v"].y
	if landed:
		burst(bp + Vector2(BOSS_SIZE.x * 0.5, BOSS_SIZE.y), Color(1, 0.8, 1), 14, 220.0)

	# plasma bolts
	for i in range(boss_shots.size() - 1, -1, -1):
		var b: Dictionary = boss_shots[i]
		b["p"] += b["v"] * dt
		if b["p"].x < ARENA_L - 20.0 or b["p"].x > W * T + 20.0:
			boss_shots.remove_at(i)
		elif Rect2(p_pos, PLAYER_SIZE).intersects(Rect2(b["p"] - Vector2(10, 10), Vector2(20, 20))):
			boss_shots.remove_at(i)
			kill_player()
			return

	# touching the boss: stomp (or dash) it, otherwise it hurts. A stunned boss is harmless.
	if Rect2(p_pos, PLAYER_SIZE).intersects(Rect2(bp, BOSS_SIZE)):
		var feet := p_pos.y + PLAYER_SIZE.y
		var stomp := p_vel.y > 50.0 and feet < bp.y + 36.0
		if stunned:
			if stomp:
				p_vel.y = -500.0
		elif stomp or dash_t > 0.0:
			hit_boss()
			p_vel.y = -620.0
			dash_t = 0.0
		else:
			kill_player()


func boss_shoot(rage: int) -> void:
	var bp: Vector2 = boss["p"]
	var d: int = boss["dir"]
	boss_shots.append({
		"p": Vector2(bp.x + BOSS_SIZE.x * 0.5 + d * 60.0, GROUND_Y * T - 26.0),
		"v": Vector2(d * (300.0 + rage * 80.0), 0.0),
	})


func hit_boss() -> void:
	var bp: Vector2 = boss["p"]
	boss["hp"] -= 1
	boss["stun"] = 1.3
	boss["vy"] = -300.0
	boss["on_floor"] = false
	boss["jvx"] = 0.0
	score += 500
	burst(bp + BOSS_SIZE * 0.5, Color(1, 0.5, 0.2), 24, 320.0)
	popups.append({"pos": bp + Vector2(0, -30), "text": "HIT! +500", "life": 1.0, "col": Color(1, 0.9, 0.3)})
	if boss["hp"] <= 0:
		boss["dying"] = 1.6
		boss_shots.clear()


func squash_enemy(e: Dictionary) -> void:
	e["alive"] = false
	e["squash"] = 0.5
	set_expr("happy", 0.4)
	score += 100
	popups.append({"pos": e["p"] + Vector2(0, -10), "text": "+100", "life": 0.8, "col": Color(1, 1, 1)})
	burst(e["p"] + Vector2(20, 20), Color(1, 0.5, 0.2), 10, 200.0)


func kill_player(force := false) -> void:
	if state != "play":
		return
	if not force:
		if settings.god_mode or invuln > 0.0:
			return
		if shield:
			# the shield absorbs one hit
			shield = false
			invuln = 1.5
			p_vel.y = -420.0
			burst(p_pos + Vector2(15, 20), Color(1, 0.8, 0.4), 24, 300.0)
			popups.append({"pos": p_pos + Vector2(-10, -50), "text": "TEH TUMPAH!", "life": 1.0, "col": Color(1, 0.8, 0.4)})
			set_expr("hurt", 0.8)
			return
	lives -= 1
	state = "dead"
	dead_timer = 1.6
	p_vel = Vector2(0, -700)
	burst(p_pos + Vector2(15, 20), Color(1, 0.6, 0.3), 20, 320.0)


func burst(pos: Vector2, col: Color, n: int, speed: float) -> void:
	for i in n:
		var a := randf() * TAU
		particles.append({
			"pos": pos,
			"vel": Vector2(cos(a), sin(a)) * randf_range(0.3, 1.0) * speed,
			"life": randf_range(0.3, 0.7), "col": col, "size": randf_range(3.0, 6.0), "grav": false,
		})


func update_effects(dt: float) -> void:
	for i in range(particles.size() - 1, -1, -1):
		var p: Dictionary = particles[i]
		p["life"] -= dt
		if p["grav"]:
			p["vel"].y += 1500.0 * dt
		p["pos"] += p["vel"] * dt
		if p["life"] <= 0.0:
			particles.remove_at(i)
	for i in range(popups.size() - 1, -1, -1):
		popups[i]["life"] -= dt
		popups[i]["pos"].y -= 40.0 * dt
		if popups[i]["life"] <= 0.0:
			popups.remove_at(i)
	for tp in bumps.keys():
		bumps[tp] -= dt
		if bumps[tp] <= 0.0:
			bumps.erase(tp)


# -------------------------------------------------------------- drawing ---
## Visual theme: sunny, hand-painted Kuala Lumpur. Warm palette, shophouses,
## kopitiam signboards and a mamak uncle hero with facial expressions.

const INK := Color("3b2418")
const CREAM := Color("fff1d6")
const SKIN := Color("c88a5a")
const SKIN_D := Color("9b6038")
const RED := Color("c8372d")
const GOLD := Color("f2b632")
const WOOD := Color("7a4a2a")
const WOOD_D := Color("4f2f1a")
const NAVY := Color("1c2f7a")

const CUT_ZOOM := 1.1        # seconds of zoom-in before the close-up
const CUT_BODY := 8.2        # seconds of close-up (teh tarik, roti canai, finale)

var cut_t := 0.0
var expr := ""
var expr_t := 0.0
var xf := Transform2D.IDENTITY


func set_xf(m: Transform2D) -> void:
	xf = m
	draw_set_transform_matrix(m)


func world_xf(zoom: float, shift: Vector2) -> Transform2D:
	return Transform2D(0.0, Vector2(zoom, zoom), 0.0, Vector2(-cam_x * zoom, 0.0) + shift)


func set_expr(kind: String, dur: float) -> void:
	expr = kind
	expr_t = dur


func cur_expr() -> String:
	if state == "dead" or state == "over":
		return "dizzy"
	if state == "cutscene" or state == "win":
		return "happy"
	if expr_t > 0.0:
		return expr
	if speed_t > 0.0:
		return "chili"
	if dash_t > 0.0:
		return "dash"
	if shield:
		return "smug"
	if not p_on_floor:
		return "jump"
	return "idle"


func hash01(n: int) -> float:
	return fposmod(sin(float(n) * 12.9898) * 43758.5453, 1.0)


func txt(s: String, pos: Vector2, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(font, pos + Vector2(2, 2), s, align, w, size, Color(0.15, 0.06, 0.0, 0.55))
	draw_string(font, pos, s, align, w, size, col)


func ellipse_pts(c: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 33:
		var a := TAU * float(i) / 32.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func star_pts(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var rr := r if i % 2 == 0 else r * 0.45
		var a := -PI * 0.5 + TAU * float(i) / 10.0
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	return pts


func _draw() -> void:
	set_xf(Transform2D.IDENTITY)
	var closeup := (state == "cutscene" and cut_t > CUT_ZOOM) or state == "win"
	if closeup:
		draw_closeup()
		if state == "cutscene" and cut_t < CUT_ZOOM + 0.4:
			draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(1, 0.95, 0.8, 1.0 - (cut_t - CUT_ZOOM) / 0.4))
		draw_hud()
		return

	draw_sky()
	draw_far_skyline()
	draw_landmarks()
	draw_near_buildings()
	draw_monorail()

	var z := 1.0
	var shift := Vector2.ZERO
	if state == "cutscene":
		var k := clampf(cut_t / CUT_ZOOM, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		z = lerpf(1.0, 2.4, k)
		var fs := Vector2(p_pos.x + 15.0 - cam_x, p_pos.y + 20.0)
		shift = Vector2(640.0, 400.0) - fs * z
	set_xf(world_xf(z, shift))
	draw_tiles()
	draw_coins()
	draw_powerups()
	draw_stall()
	if boss["active"] and not boss["done"]:
		draw_rect(Rect2(ARENA_L - 4.0, 0, 6, GROUND_Y * T), Color(1, 0.75, 0.3, 0.35 + 0.15 * sin(t * 6.0)))
	draw_boss()
	for e in enemies:
		draw_enemy(e)
	if state != "title" and state != "menu":
		draw_player()
	for p in particles:
		var a: float = clampf(p["life"] * 2.0, 0.0, 1.0)
		var c: Color = p["col"]
		draw_rect(Rect2(p["pos"] - Vector2(p["size"], p["size"]) * 0.5, Vector2(p["size"], p["size"])), Color(c.r, c.g, c.b, a))
	for pu in popups:
		var c2: Color = pu["col"]
		txt(pu["text"], pu["pos"], 22, Color(c2.r, c2.g, c2.b, clampf(pu["life"] * 2.0, 0.0, 1.0)))
	set_xf(Transform2D.IDENTITY)
	if state == "cutscene" and cut_t > CUT_ZOOM - 0.35:
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(1, 0.95, 0.8, (cut_t - (CUT_ZOOM - 0.35)) / 0.35))

	draw_hud()


# ------------------------------------------------------------ backdrop ---

func draw_cloud(p: Vector2, s: float) -> void:
	var c := Color(1, 1, 1, 0.85)
	draw_circle(p, 26.0 * s, c)
	draw_circle(p + Vector2(30, -12) * s, 34.0 * s, c)
	draw_circle(p + Vector2(66, 0) * s, 26.0 * s, c)
	draw_rect(Rect2(p, Vector2(66, 26) * s), c)


func draw_sky() -> void:
	var top := Color("5fa8d8")
	var mid := Color("ffe2b0")
	var bot := Color("ffb98a")
	var bands := 36
	var bh := (H * T) / float(bands) + 1.0
	for i in bands:
		var f := float(i) / float(bands - 1)
		var c := top.lerp(mid, minf(f * 1.6, 1.0)) if f < 0.625 else mid.lerp(bot, (f - 0.625) / 0.375)
		draw_rect(Rect2(0, i * (H * T) / float(bands), SCREEN_W, bh), c)
	# sun
	var sun := Vector2(930 - cam_x * 0.03, 250)
	draw_circle(sun, 150, Color(1, 0.95, 0.75, 0.2))
	draw_circle(sun, 105, Color(1, 0.95, 0.75, 0.38))
	draw_circle(sun, 70, Color("fff4c9"))
	# drifting clouds
	for i in 7:
		var cx := fposmod(hash01(i + 40) * (SCREEN_W + 400.0) - cam_x * (0.04 + hash01(i) * 0.03) + t * 6.0, SCREEN_W + 400.0) - 200.0
		var cy := 60.0 + hash01(i + 90) * 200.0
		draw_cloud(Vector2(cx, cy), 0.8 + hash01(i + 7) * 0.8)
	# birds
	for i in 4:
		var bx := fposmod(t * (30.0 + i * 8.0) + i * 300.0, SCREEN_W + 100.0) - 50.0
		var by := 120.0 + i * 45.0 + sin(t * 2.0 + i) * 8.0
		var fl := sin(t * 8.0 + i) * 4.0
		draw_polyline(PackedVector2Array([Vector2(bx - 8, by - 4 + fl), Vector2(bx, by), Vector2(bx + 8, by - 4 + fl)]), Color(0.25, 0.2, 0.3, 0.6), 2.0)


func draw_far_skyline() -> void:
	var f := 0.15
	var base := 650.0
	var start := floori(cam_x * f / 70.0)
	var pal := [Color("8fa9c4"), Color("9db3cb"), Color("a9bdd1"), Color("98aec8")]
	for i in range(start, start + 21):
		var bx := i * 70.0 - cam_x * f
		var bw := 50.0 + hash01(i) * 36.0
		var bh := 140.0 + hash01(i + 77) * 200.0
		var c: Color = pal[((i % pal.size()) + pal.size()) % pal.size()]
		draw_rect(Rect2(bx, base - bh, bw, bh), c)
		draw_rect(Rect2(bx, base - bh, bw, 4), c.lightened(0.25))
		var rows := int(bh / 20.0)
		for r in rows:
			for cc in 3:
				if hash01(i * 131 + r * 7 + cc) > 0.6:
					draw_rect(Rect2(bx + 8 + cc * (bw - 16) / 3.0, base - bh + 12 + r * 20, 6, 8), Color(1, 1, 1, 0.45))


func draw_landmarks() -> void:
	var f := 0.35
	var period := 2400.0
	var k0 := floori(cam_x * f / period)
	for k in range(k0 - 1, k0 + 2):
		var ox := k * period - cam_x * f
		draw_petronas(ox + 700.0, 660.0)
		draw_kl_tower(ox + 1500.0, 660.0)
		draw_merdeka(ox + 2050.0, 660.0)


func draw_petronas(x: float, gy: float) -> void:
	var tiers := [[38, 190], [32, 280], [27, 350], [21, 405], [15, 445], [9, 475]]
	for cx in [x - 48.0, x + 48.0]:
		var prev := 0.0
		for i in tiers.size():
			var hw: float = tiers[i][0]
			var hh: float = tiers[i][1]
			draw_rect(Rect2(cx - hw, gy - hh, hw * 2, hh - prev), Color("c3d0e2"))
			draw_rect(Rect2(cx - hw, gy - hh, hw * 1.1, hh - prev), Color("e3ecf8"))
			draw_rect(Rect2(cx + hw * 0.7, gy - hh, hw * 0.3, hh - prev), Color("9fb0c8"))
			var yy := prev
			while yy < hh:
				draw_line(Vector2(cx - hw, gy - yy), Vector2(cx + hw, gy - yy), Color(0.3, 0.4, 0.55, 0.22), 2.0)
				yy += 12.0
			prev = hh
		draw_line(Vector2(cx, gy - 475), Vector2(cx, gy - 545), Color("f4f7fb"), 3.0)
		draw_circle(Vector2(cx, gy - 548), 4.0, Color(1, 0.4, 0.3, 0.6 + 0.4 * sin(t * 4.0)))
	# sky bridge
	draw_rect(Rect2(x - 22, gy - 268, 44, 16), Color("aab8cc"))
	draw_rect(Rect2(x - 22, gy - 268, 44, 4), Color("eef3fa"))


func draw_kl_tower(x: float, gy: float) -> void:
	var shaft := Color("efe8d8")
	draw_colored_polygon(PackedVector2Array([Vector2(x - 11, gy), Vector2(x + 11, gy), Vector2(x + 4, gy - 300), Vector2(x - 4, gy - 300)]), shaft)
	draw_colored_polygon(PackedVector2Array([Vector2(x + 2, gy), Vector2(x + 11, gy), Vector2(x + 4, gy - 300), Vector2(x + 1, gy - 300)]), Color("cfc5ae"))
	draw_circle(Vector2(x, gy - 312), 24, Color("e0793a"))
	draw_circle(Vector2(x, gy - 312), 17, Color("f6ead2"))
	draw_rect(Rect2(x - 26, gy - 316, 52, 8), Color("e0793a"))
	draw_rect(Rect2(x - 7, gy - 345, 14, 22), shaft)
	draw_line(Vector2(x, gy - 345), Vector2(x, gy - 450), Color("f4f7fb"), 3.0)
	draw_circle(Vector2(x, gy - 452), 4.0, Color(1, 0.3, 0.2, 0.5 + 0.5 * sin(t * 5.0)))


func draw_merdeka(x: float, gy: float) -> void:
	var left := PackedVector2Array([Vector2(x - 34, gy), Vector2(x, gy), Vector2(x, gy - 520), Vector2(x - 8, gy - 430)])
	var right := PackedVector2Array([Vector2(x, gy), Vector2(x + 34, gy), Vector2(x + 8, gy - 430), Vector2(x, gy - 520)])
	draw_colored_polygon(left, Color("7fb0c2"))
	draw_colored_polygon(right, Color("a9d0dc"))
	draw_line(Vector2(x, gy - 520), Vector2(x, gy - 580), Color("f4f7fb"), 3.0)
	var yy := 20.0
	while yy < 420.0:
		draw_line(Vector2(x - 30 + yy * 0.06, gy - yy), Vector2(x + 30 - yy * 0.06, gy - yy), Color(1, 1, 1, 0.3), 2.0)
		yy += 16.0


## Jalur Gemilang (Malaysian flag).
func draw_jalur(p: Vector2, w: float, h: float) -> void:
	var sh := h / 14.0
	for i in 14:
		draw_rect(Rect2(p.x, p.y + i * sh, w, sh + 0.5), RED if i % 2 == 0 else Color.WHITE)
	draw_rect(Rect2(p.x, p.y, w * 0.5, sh * 8.0), NAVY)
	draw_circle(p + Vector2(w * 0.2, sh * 4.0), sh * 2.6, GOLD)
	draw_circle(p + Vector2(w * 0.24, sh * 4.0), sh * 2.2, NAVY)
	draw_circle(p + Vector2(w * 0.33, sh * 4.0), sh * 1.0, GOLD)


func draw_near_buildings() -> void:
	var f := 0.6
	var sp := 280.0
	var start := floori(cam_x * f / sp)
	var pal := [Color("f2b48c"), Color("9fd3b4"), Color("f5d77a"), Color("9cc5e3"), Color("eaa3a0")]
	var signs := ["KOPITIAM", "TEH TARIK", "ROTI CANAI", "NASI LEMAK", "KEDAI RUNCIT", "JALAN ALOR", "MEE REBUS", "CENDOL"]
	var base := 640.0
	for i in range(start, start + 6):
		var bx := i * sp - cam_x * f
		var bw := 210.0 + hash01(i + 3) * 40.0
		var floors := 2 + int(hash01(i + 9) * 2.0)
		var fh := 84.0
		var bh := floors * fh + 24.0
		var c: Color = pal[((i % pal.size()) + pal.size()) % pal.size()]
		draw_rect(Rect2(bx, base - bh, bw, bh), c)
		draw_rect(Rect2(bx, base - bh, bw, bh), c.darkened(0.25), false, 3.0)
		# tiled roof edge
		draw_rect(Rect2(bx - 8, base - bh - 14, bw + 16, 14), Color("b5553a"))
		draw_rect(Rect2(bx - 8, base - bh - 14, bw + 16, 4), Color("d9785a"))
		for fl in floors:
			var fy := base - bh + 14.0 + fl * fh
			if fl < floors - 1:
				# shuttered windows
				var cw := (bw - 44.0) / 3.0
				for k in 3:
					var wx := bx + 22.0 + k * cw
					var ww := cw - 16.0
					draw_rect(Rect2(wx, fy + 14, ww, 50), WOOD_D)
					var glass := Color("e9c88a") if hash01(i * 31 + fl * 7 + k) > 0.45 else Color("7fa2b8")
					draw_rect(Rect2(wx + 3, fy + 17, ww - 6, 44), glass)
					for l in 5:
						draw_line(Vector2(wx + 3, fy + 22 + l * 8), Vector2(wx + ww - 3, fy + 22 + l * 8), WOOD, 2.0)
			else:
				# shopfront with striped awning
				draw_rect(Rect2(bx + 12, fy + 10, bw - 24, fh - 10), WOOD_D)
				draw_rect(Rect2(bx + 20, fy + 26, bw - 40, fh - 26), Color(1, 0.8, 0.45, 0.55))
				var aw := (bw - 16.0) / 8.0
				for s in 8:
					draw_rect(Rect2(bx + 8 + s * aw, fy + 2, aw, 18), RED if s % 2 == 0 else CREAM)
		# hanging kopitiam signboard
		var sg: String = signs[((i % signs.size()) + signs.size()) % signs.size()]
		var sx := bx + bw * 0.5 - 66.0
		var sy := base - fh - 52.0
		draw_line(Vector2(sx + 14, sy), Vector2(sx + 14, sy - 10), WOOD_D, 3.0)
		draw_line(Vector2(sx + 118, sy), Vector2(sx + 118, sy - 10), WOOD_D, 3.0)
		draw_rect(Rect2(sx, sy, 132, 28), WOOD_D)
		draw_rect(Rect2(sx + 3, sy + 3, 126, 22), RED)
		draw_string(font, Vector2(sx + 3, sy + 21), sg, HORIZONTAL_ALIGNMENT_CENTER, 126, 17, Color("ffe9a8"))
		# lanterns
		var sway := sin(t * 2.0 + i) * 2.0
		for lx in [bx + 14.0, bx + bw - 14.0]:
			draw_line(Vector2(lx, base - bh + 2), Vector2(lx + sway, base - bh + 18), WOOD_D, 2.0)
			draw_circle(Vector2(lx + sway, base - bh + 28), 10.0, RED)
			draw_rect(Rect2(lx + sway - 4, base - bh + 17, 8, 3), GOLD)
		# some roofs fly the Jalur Gemilang
		if hash01(i + 55) > 0.55:
			draw_rect(Rect2(bx + bw * 0.5, base - bh - 66, 3, 52), Color("d8d4c8"))
			draw_jalur(Vector2(bx + bw * 0.5 + 3, base - bh - 66), 40.0, 22.0)
	# ground band behind the playfield
	draw_rect(Rect2(0, 626, SCREEN_W, 94), Color("6b4a3a"))


func draw_monorail() -> void:
	var f := 0.8
	var ty := 300.0
	draw_rect(Rect2(0, ty, SCREEN_W, 10), Color("bdb5a6"))
	draw_rect(Rect2(0, ty + 10, SCREEN_W, 3), Color("8f8777"))
	var sp := 240.0
	var start := floori(cam_x * f / sp)
	for i in range(start, start + 7):
		var px := i * sp - cam_x * f
		draw_rect(Rect2(px, ty + 13, 14, 340), Color("a9a291"))
		draw_rect(Rect2(px - 10, ty + 13, 34, 8), Color("c9c2b2"))
	var tx := fposmod(t * 220.0, SCREEN_W + 700.0) - 600.0
	for car in 3:
		var cx := tx + car * 188.0
		draw_rect(Rect2(cx, ty - 40, 180, 40), Color("f4f1ea"))
		draw_rect(Rect2(cx, ty - 40, 180, 4), Color("d9d4c6"))
		draw_rect(Rect2(cx, ty - 14, 180, 10), RED)
		for w in 6:
			draw_rect(Rect2(cx + 10 + w * 28, ty - 32, 20, 12), Color("5f8fa8"))
	draw_colored_polygon(PackedVector2Array([Vector2(tx - 20, ty), Vector2(tx, ty - 40), Vector2(tx, ty)]), RED)


# --------------------------------------------------------------- world ---

func tile_rect(tp: Vector2i) -> Rect2:
	var off := 0.0
	if bumps.has(tp):
		off = -sin(bumps[tp] / 0.2 * PI) * 10.0
	return Rect2(tp.x * T, tp.y * T + off, T, T)


func draw_tiles() -> void:
	var x0 := maxi(0, floori(cam_x / T) - 1)
	var x1 := mini(W - 1, floori((cam_x + SCREEN_W) / T) + 1)
	for ty in H:
		for tx in range(x0, x1 + 1):
			var tp := Vector2i(tx, ty)
			if not grid.has(tp):
				continue
			var r := tile_rect(tp)
			match grid[tp]:
				"G":
					draw_rect(r, Color("9b5a34"))
					draw_rect(Rect2(r.position, Vector2(T, 11)), Color("6fa84a"))
					draw_rect(Rect2(r.position, Vector2(T, 4)), Color("9ccf6a"))
					for k in 4:
						var gx := r.position.x + 6.0 + k * 12.0
						draw_colored_polygon(PackedVector2Array([Vector2(gx, r.position.y + 11), Vector2(gx + 4, r.position.y + 11), Vector2(gx + 2, r.position.y + 17)]), Color("6fa84a"))
					draw_line(r.position + Vector2(T / 2.0, 22), r.position + Vector2(T / 2.0, T), Color("7d4727"), 2.0)
				"D":
					draw_rect(r, Color("7a4a2a"))
					draw_rect(r, Color("5e3519"), false, 2.0)
					var m := r.position + Vector2(T / 2.0, T / 2.0)
					draw_polyline(PackedVector2Array([m + Vector2(0, -14), m + Vector2(14, 0), m + Vector2(0, 14), m + Vector2(-14, 0), m + Vector2(0, -14)]), Color("b9783f"), 2.0)
					draw_circle(m, 3.0, Color("d9a05f"))
				"B":
					draw_rect(r, Color("c9573a"))
					draw_rect(r, Color("7a2a18"), false, 3.0)
					draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(T - 6, 5)), Color("e58b6a"))
					draw_line(r.position + Vector2(0, T / 2.0), r.position + Vector2(T, T / 2.0), Color("f0c9a4"), 2.0)
					draw_line(r.position + Vector2(T / 2.0, 0), r.position + Vector2(T / 2.0, T / 2.0), Color("f0c9a4"), 2.0)
					draw_line(r.position + Vector2(T / 4.0, T / 2.0), r.position + Vector2(T / 4.0, T), Color("f0c9a4"), 2.0)
					draw_line(r.position + Vector2(T * 0.75, T / 2.0), r.position + Vector2(T * 0.75, T), Color("f0c9a4"), 2.0)
				"?":
					var glow := 0.75 + 0.25 * sin(t * 6.0 + tx)
					draw_rect(r, Color("f2a925").lerp(Color("ffd25a"), glow - 0.5))
					draw_rect(r, Color("8a5a00"), false, 3.0)
					draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(T - 6, 5)), Color(1, 1, 1, 0.55))
					draw_tudung(r.position + Vector2(T / 2.0, T / 2.0 - 2.0))
				"U":
					draw_rect(r, Color("a48a6a"))
					draw_rect(r, Color("5e4a30"), false, 3.0)
					draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(T - 6, 5)), Color("c9b08e"))
				"S":
					draw_rect(r, Color("d9c3a0"))
					draw_rect(r, Color("8f7650"), false, 3.0)
					draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(T - 6, 6)), Color("f0e0c0"))
					draw_line(r.position + Vector2(8, T - 10), r.position + Vector2(T - 8, T - 10), Color("c0a47c"), 2.0)
				"TL", "TR", "PL", "PR":
					var k: String = grid[tp]
					var left := k.ends_with("L")
					var top := k.begins_with("T")
					draw_rect(r, Color("3f9a6a"))
					if top:
						draw_rect(Rect2(r.position + Vector2(-3 if left else 0, 0), Vector2(T + 3, 14)), Color("7fd0a0"))
						draw_rect(Rect2(r.position + Vector2(-3 if left else 0, 0), Vector2(T + 3, 14)), Color("1f5a3a"), false, 2.0)
					var hx := 8.0 if left else T - 16.0
					draw_rect(Rect2(r.position + Vector2(hx, 16 if top else 0), Vector2(8, T - (16 if top else 0))), Color("a8e6c4"))
					draw_rect(Rect2(r.position + Vector2(0 if left else T - 3, 0), Vector2(3, T)), Color("1f5a3a"))
					if left:
						draw_rect(Rect2(r.position, Vector2(3, T)), Color("1f5a3a"))


func draw_coins() -> void:
	for i in coins.size():
		var cp: Vector2 = coins[i]
		if cp.x < cam_x - 40.0 or cp.x > cam_x + SCREEN_W + 40.0:
			continue
		var y := cp.y + sin(t * 3.0 + cp.x * 0.02) * 3.0
		draw_circle(Vector2(cp.x, y), 24.0, Color(1, 0.9, 0.5, 0.25))
		draw_circle(Vector2(cp.x, y), 20.0, Color(1, 0.95, 0.82, 0.92))
		draw_arc(Vector2(cp.x, y), 20.0, 0, TAU, 24, WOOD, 2.0)
		draw_food(Vector2(cp.x, y), coin_kind[i])


## The finish line: a warung mamak with the Jalur Gemilang flying over it.
func draw_stall() -> void:
	var x := FLAG_X * T + 24.0
	var gy := float(GROUND_Y * T)
	draw_rect(Rect2(x + 108, gy - 330, 5, 330), Color("d8d4c8"))
	draw_circle(Vector2(x + 110.5, gy - 334), 6, GOLD)
	draw_jalur(Vector2(x + 113, gy - 324), 84, 42)
	draw_rect(Rect2(x - 100, gy - 190, 190, 190), Color("f1dcb0"))
	draw_rect(Rect2(x - 100, gy - 190, 190, 190), WOOD_D, false, 4.0)
	draw_rect(Rect2(x - 100, gy - 70, 190, 70), WOOD)
	draw_rect(Rect2(x - 108, gy - 78, 206, 10), Color("a86a3a"))
	for i in 8:
		draw_rect(Rect2(x - 112 + i * 28.0, gy - 232, 28, 46), RED if i % 2 == 0 else CREAM)
		draw_circle(Vector2(x - 98 + i * 28.0, gy - 186), 14, RED if i % 2 == 0 else CREAM)
	draw_rect(Rect2(x - 112, gy - 238, 224, 8), WOOD_D)
	draw_rect(Rect2(x - 92, gy - 285, 184, 40), WOOD_D)
	draw_rect(Rect2(x - 88, gy - 281, 176, 32), RED)
	draw_string(font, Vector2(x - 88, gy - 257), "WARUNG MAMAK", HORIZONTAL_ALIGNMENT_CENTER, 176, 19, Color("ffe9a8"))
	# tea urn with steam
	draw_rect(Rect2(x + 40, gy - 136, 38, 58), Color("c9ccd2"))
	draw_rect(Rect2(x + 40, gy - 136, 10, 58), Color("eef0f4"))
	draw_rect(Rect2(x + 36, gy - 144, 46, 10), Color("9a9ea8"))
	for i in 3:
		var ph := fposmod(t * 0.8 + i * 0.33, 1.0)
		draw_circle(Vector2(x + 59 + sin(t * 2.0 + i) * 6.0, gy - 150 - ph * 50.0), 4.0 + ph * 6.0, Color(1, 1, 1, (1.0 - ph) * 0.6))
	# glasses of teh tarik on the counter
	draw_cup(Vector2(x - 66, gy - 98), 0.0, 0.55, 0.7)
	draw_cup(Vector2(x - 24, gy - 98), 0.0, 0.55, 0.7)


func draw_cup(c: Vector2, rot: float, s: float, fill: float) -> void:
	var outer := xf
	set_xf(outer * Transform2D(rot, Vector2(s, s), 0.0, c))
	var body := PackedVector2Array([Vector2(-22, -38), Vector2(22, -38), Vector2(17, 38), Vector2(-17, 38)])
	draw_colored_polygon(body, Color(1, 1, 1, 0.4))
	var fy := 38.0 - 76.0 * fill
	var fw := lerpf(17.0, 22.0, fill)
	draw_colored_polygon(PackedVector2Array([Vector2(-fw, fy), Vector2(fw, fy), Vector2(17, 38), Vector2(-17, 38)]), Color("b8702f"))
	draw_colored_polygon(ellipse_pts(Vector2(0, fy), fw, 5.0), Color("f6e3bd"))
	draw_polyline(PackedVector2Array([body[0], body[3], body[2], body[1]]), INK, 3.0)
	draw_line(Vector2(-22, -38), Vector2(22, -38), INK, 3.0)
	draw_line(Vector2(-15, -30), Vector2(-12, 28), Color(1, 1, 1, 0.55), 3.0)
	set_xf(outer)


func draw_chili(c: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(6, -12), c + Vector2(11, -7), c + Vector2(4, 6), c + Vector2(-10, 13), c + Vector2(-6, 4), c + Vector2(1, -6)]), Color("d9261c"))
	draw_line(c + Vector2(3, -8), c + Vector2(-5, 7), Color("ff8a7a"), 2.0)
	draw_rect(Rect2(c + Vector2(4, -17), Vector2(5, 7)), Color("3f9a3a"))


func draw_envelope(c: Vector2, s: float) -> void:
	draw_rect(Rect2(c - Vector2(12, 8) * s, Vector2(24, 16) * s), Color("2f9a5a"))
	draw_rect(Rect2(c - Vector2(12, 8) * s, Vector2(24, 16) * s), Color("17613a"), false, 2.0)
	draw_polyline(PackedVector2Array([c + Vector2(-12, -8) * s, c + Vector2(0, 1) * s, c + Vector2(12, -8) * s]), Color("17613a"), 2.0)
	draw_circle(c + Vector2(0, 3) * s, 3.2 * s, GOLD)


func draw_powerups() -> void:
	for pu in powerups:
		var p: Vector2 = pu["p"]
		var c := p + Vector2(18, 18 + sin(t * 4.0 + p.x) * 3.0)
		draw_circle(c, 25, Color(1, 0.9, 0.5, 0.3))
		draw_circle(c, 21, CREAM)
		draw_arc(c, 21, 0, TAU, 28, WOOD, 3.0)
		match pu["type"]:
			"shield":
				draw_cup(c, 0.0, 0.34, 0.7)
			"speed":
				draw_chili(c)
			"magnet":
				draw_envelope(c, 0.8)


## End-of-level boss: Raja Durian, a giant spiky durian king.
func draw_boss() -> void:
	if boss["done"]:
		return
	var o: Vector2 = boss["p"]
	if boss["dying"] > 0.0:
		o += Vector2(randf_range(-4, 4), randf_range(-3, 3))
	var d: int = boss["dir"]
	var stunned: bool = boss["stun"] > 0.0
	var flash := stunned and int(t * 16.0) % 2 == 0
	var body := Color("f6f6d0") if flash else Color("b5c24a")
	var spike := Color("e8e8b0") if flash else Color("5f7d27")
	var c := o + Vector2(48, 54)
	# feet
	draw_rect(Rect2(o + Vector2(14, 86), Vector2(28, 10)), WOOD_D)
	draw_rect(Rect2(o + Vector2(54, 86), Vector2(28, 10)), WOOD_D)
	# spikes
	for i in 16:
		var a := float(i) * TAU / 16.0 + sin(t * 2.0) * 0.04
		draw_colored_polygon(PackedVector2Array([c + Vector2(cos(a - 0.14), sin(a - 0.14)) * 40.0, c + Vector2(cos(a), sin(a)) * 58.0, c + Vector2(cos(a + 0.14), sin(a + 0.14)) * 40.0]), spike)
	draw_circle(c, 44.0, body)
	draw_circle(c + Vector2(-12, -14), 18.0, body.lightened(0.25))
	draw_arc(c, 44.0, 0, TAU, 32, Color("5f7d27"), 3.0)
	# gold crown
	var cr := o + Vector2(48, 6)
	draw_colored_polygon(PackedVector2Array([cr + Vector2(-22, 8), cr + Vector2(-22, -14), cr + Vector2(-11, -2), cr + Vector2(0, -20), cr + Vector2(11, -2), cr + Vector2(22, -14), cr + Vector2(22, 8)]), GOLD)
	draw_polyline(PackedVector2Array([cr + Vector2(-22, 8), cr + Vector2(-22, -14), cr + Vector2(-11, -2), cr + Vector2(0, -20), cr + Vector2(11, -2), cr + Vector2(22, -14), cr + Vector2(22, 8), cr + Vector2(-22, 8)]), Color("a8741a"), 2.5)
	draw_circle(cr + Vector2(0, -2), 4.0, RED)
	# face
	if boss["active"]:
		for s in [-1.0, 1.0]:
			var side: float = s
			var ec := c + Vector2(side * 16.0, -6)
			draw_circle(ec, 10.0, Color.WHITE)
			draw_circle(ec + Vector2(d * 4.0, 1), 5.0, INK)
			draw_line(ec + Vector2(side * 13.0, -15), ec + Vector2(-side * 9.0, -6), INK, 4.0)
	else:
		for s in [-1.0, 1.0]:
			var side2: float = s
			draw_line(c + Vector2(side2 * 16.0 - 8, -6), c + Vector2(side2 * 16.0 + 8, -6), INK, 3.0)
	# toothy mouth
	if stunned:
		draw_colored_polygon(ellipse_pts(c + Vector2(0, 22), 10.0, 8.0), Color("5a1f1a"))
		for i in 3:
			draw_colored_polygon(star_pts(c + Vector2(cos(t * 5.0 + i * 2.1) * 30.0, -52.0 + sin(t * 5.0 + i * 2.1) * 4.0), 6.0), GOLD)
	else:
		draw_colored_polygon(PackedVector2Array([c + Vector2(-22, 14), c + Vector2(22, 14), c + Vector2(16, 32), c + Vector2(-16, 32)]), Color("5a1f1a"))
		for i in 5:
			draw_colored_polygon(PackedVector2Array([c + Vector2(-18.0 + i * 9.0, 14), c + Vector2(-10.0 + i * 9.0, 14), c + Vector2(-14.0 + i * 9.0, 22)]), Color.WHITE)
	# thrown durian seeds
	for b in boss_shots:
		var bp: Vector2 = b["p"]
		for i in 8:
			var a2 := t * 8.0 + float(i) * TAU / 8.0
			draw_colored_polygon(PackedVector2Array([bp + Vector2(cos(a2 - 0.3), sin(a2 - 0.3)) * 8.0, bp + Vector2(cos(a2), sin(a2)) * 15.0, bp + Vector2(cos(a2 + 0.3), sin(a2 + 0.3)) * 8.0]), Color("5f7d27"))
		draw_circle(bp, 10.0, Color("8a5a2b"))
		draw_circle(bp + Vector2(-3, -3), 4.0, Color("c79a5a"))

# ------------------------------------------------------------- enemies ---

func draw_enemy(e: Dictionary) -> void:
	if e["alive"]:
		if e["type"] == "flyer":
			draw_wau(e)
			return
		if e["type"] == "roller":
			draw_durian(e)
			return
	draw_cone(e)


func draw_eyes_angry(c: Vector2, d: int, spread: float, r: float) -> void:
	for s in [-1.0, 1.0]:
		var side: float = s
		var ec := c + Vector2(side * spread + d * 1.5, 0)
		draw_circle(ec, r, Color.WHITE)
		draw_circle(ec + Vector2(d * r * 0.4, 1), r * 0.5, INK)
		draw_line(ec + Vector2(side * r * 1.3, -r * 1.6), ec + Vector2(-side * r * 1.0, -r * 0.7), INK, 2.5)


## Walking traffic cone ("Cone Jam").
func draw_cone(e: Dictionary) -> void:
	var p: Vector2 = e["p"]
	if not e["alive"]:
		if e["squash"] > 0.0:
			draw_rect(Rect2(p.x + 2, p.y + 30, 36, 6), Color("3a3a44"))
			draw_colored_polygon(ellipse_pts(Vector2(p.x + 20, p.y + 29), 17.0, 4.0), Color("f26a1b"))
		return
	var cx := p.x + 20
	var d: int = e["dir"]
	var bob := sin(t * 10.0 + p.x) * 1.5
	draw_rect(Rect2(p.x + 2, p.y + 30, 36, 6), Color("3a3a44"))
	draw_colored_polygon(PackedVector2Array([Vector2(cx, p.y + bob), Vector2(cx + 15, p.y + 30), Vector2(cx - 15, p.y + 30)]), Color("f26a1b"))
	var h1 := 15.0 * 9.0 / 30.0
	var h2 := 15.0 * 14.0 / 30.0
	draw_colored_polygon(PackedVector2Array([Vector2(cx - h1, p.y + 9 + bob), Vector2(cx + h1, p.y + 9 + bob), Vector2(cx + h2, p.y + 14 + bob), Vector2(cx - h2, p.y + 14 + bob)]), Color.WHITE)
	draw_eyes_angry(Vector2(cx, p.y + 21), d, 5.0, 3.6)
	draw_line(Vector2(cx - 4, p.y + 27), Vector2(cx + 4, p.y + 27), INK, 2.0)
	var step := sin(t * 14.0 + p.x) * 2.0
	draw_rect(Rect2(p.x + 6 + step, p.y + 33, 10, 4), INK)
	draw_rect(Rect2(p.x + 24 - step, p.y + 33, 10, 4), INK)


## Rolling durian.
func draw_durian(e: Dictionary) -> void:
	var p: Vector2 = e["p"]
	var c := p + Vector2(20, 18)
	var d: int = e["dir"]
	var ang: float = p.x / 18.0
	for i in 10:
		var a := ang + float(i) * TAU / 10.0
		draw_colored_polygon(PackedVector2Array([c + Vector2(cos(a - 0.2), sin(a - 0.2)) * 14.0, c + Vector2(cos(a), sin(a)) * 23.0, c + Vector2(cos(a + 0.2), sin(a + 0.2)) * 14.0]), Color("5f7d27"))
	draw_circle(c, 17.0, Color("b5c24a"))
	draw_circle(c + Vector2(-4, -5), 7.0, Color("d3dc78"))
	draw_eyes_angry(c + Vector2(0, -2), d, 6.0, 4.0)
	draw_line(c + Vector2(-4, 9), c + Vector2(4, 9), INK, 2.0)


## Flying wau (kite).
func draw_wau(e: Dictionary) -> void:
	var p: Vector2 = e["p"]
	var c := p + Vector2(20, 18)
	var d: int = e["dir"]
	# tail
	var tail := PackedVector2Array()
	for i in 8:
		tail.append(c + Vector2(-d * i * 4.0 + sin(t * 6.0 + i * 0.8) * 3.0, 20.0 + i * 5.0))
	draw_polyline(tail, Color("e0793a"), 2.5)
	for i in range(2, 8, 2):
		draw_circle(tail[i], 3.0, RED)
	# kite body: red top, yellow bottom
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -24), c + Vector2(20, 0), c + Vector2(-20, 0)]), RED)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-20, 0), c + Vector2(20, 0), c + Vector2(0, 24)]), GOLD)
	draw_line(c + Vector2(0, -24), c + Vector2(0, 24), INK, 2.0)
	draw_line(c + Vector2(-20, 0), c + Vector2(20, 0), INK, 2.0)
	draw_polyline(PackedVector2Array([c + Vector2(0, -24), c + Vector2(20, 0), c + Vector2(0, 24), c + Vector2(-20, 0), c + Vector2(0, -24)]), INK, 2.5)
	draw_eyes_angry(c + Vector2(0, -3), d, 5.0, 3.4)


# -------------------------------------------------------------- player ---

func draw_player() -> void:
	if invuln > 0.0 and state == "play" and int(t * 20.0) % 2 == 0:
		return
	var mid := p_pos + Vector2(15, 21)
	var head := p_pos + Vector2(15, 5)
	var moving := p_on_floor and absf(p_vel.x) > 10.0
	# sambal pedas: speed lines behind, steam from the ears
	if speed_t > 0.0:
		for i in 3:
			var o := float(i) * 10.0
			draw_line(mid + Vector2(-p_face * (22.0 + o), -12.0 + o), mid + Vector2(-p_face * (38.0 + o * 1.4), -12.0 + o), Color(1, 0.5, 0.15, 0.6), 3.0)
		for i in 3:
			var ph := fposmod(t * 1.8 + i * 0.33, 1.0)
			draw_circle(head + Vector2((i - 1) * 16.0, -ph * 28.0), 3.0 + ph * 5.0, Color(1, 1, 1, (1.0 - ph) * 0.7))
	if shield:
		draw_circle(mid, 36.0, Color(1, 0.78, 0.35, 0.2))
		draw_arc(mid, 36.0, 0, TAU, 32, Color(GOLD.r, GOLD.g, GOLD.b, 0.9), 3.0)
		for i in 3:
			var wx := mid.x - 14.0 + i * 14.0
			var pts := PackedVector2Array()
			for k in 6:
				pts.append(Vector2(wx + sin(t * 3.0 + i + k * 0.9) * 3.0, mid.y - 34.0 - k * 5.0))
			draw_polyline(pts, Color(1, 1, 1, 0.6), 2.0)
	draw_mamak(p_pos + Vector2(15, 43), 0.8, float(p_face), p_anim, cur_expr(), moving, not p_on_floor)
	if magnet_t > 0.0:
		for i in 3:
			var a := t * 3.0 + i * TAU / 3.0
			draw_envelope(mid + Vector2(cos(a) * 44.0, sin(a) * 26.0), 0.55)


## The mamak uncle. Origin `o` = bottom centre of the feet, local units ~1px at sc 1.
## `ex` picks the facial expression: idle, jump, happy, hurt, dizzy, chili, smug, stars, dash.
func draw_mamak(o: Vector2, sc: float, face: float, anim: float, ex: String, moving: bool, air: bool, front := false, arms := true) -> void:
	var outer := xf
	set_xf(outer * Transform2D(0.0, Vector2(face * sc, sc), 0.0, o))
	var sw := 0.0
	if air:
		sw = 5.0
	elif moving:
		sw = sin(anim * 2.0) * 5.0
	# legs + sandals
	draw_rect(Rect2(-7 + sw * 0.5, -11, 5, 9), SKIN_D)
	draw_rect(Rect2(2 - sw * 0.5, -11, 5, 9), SKIN)
	draw_rect(Rect2(-9 + sw, -3, 10, 3), Color("5a3a22"))
	draw_rect(Rect2(-1 - sw, -3, 10, 3), Color("5a3a22"))
	# kain pelikat (checked sarong)
	draw_colored_polygon(PackedVector2Array([Vector2(-10, -10), Vector2(10, -10), Vector2(9, -28), Vector2(-9, -28)]), Color("2f5fa8"))
	for k in 4:
		draw_line(Vector2(-7.5 + k * 5.0, -11), Vector2(-6.8 + k * 4.5, -28), Color("8fb4e6"), 1.3)
	for k in 3:
		draw_line(Vector2(-9.6, -15.0 - k * 4.5), Vector2(9.6, -15.0 - k * 4.5), Color("1d3f78"), 1.4)
	draw_rect(Rect2(-10, -12, 20, 2), GOLD)
	draw_rect(Rect2(-9.5, -30, 19, 3), INK)
	draw_rect(Rect2(-2, -30, 4, 3), GOLD)
	# white kemeja
	draw_rect(Rect2(-9, -40, 18, 11), Color("f6f3ea"))
	draw_rect(Rect2(-9, -40, 18, 11), Color("c9bd9d"), false, 1.2)
	draw_rect(Rect2(2.5, -37, 4, 4), Color("c9bd9d"), false, 1.0)
	draw_line(Vector2(0, -40), Vector2(0, -29), Color("c9bd9d"), 1.0)
	# towel over the shoulder
	draw_rect(Rect2(4, -42, 6, 16), RED)
	for k in 3:
		draw_line(Vector2(4, -38.0 + k * 4.0), Vector2(10, -38.0 + k * 4.0), Color.WHITE, 1.3)
	if arms:
		var lh := Vector2(-12.5 - sw * 0.15, -27.0 + sw * 0.5)
		var rh := Vector2(12.5 + sw * 0.15, -27.0 - sw * 0.5)
		if air:
			lh = Vector2(-14.0, -45.0)
			rh = Vector2(14.0, -45.0)
		draw_line(Vector2(-9, -37), lh, SKIN_D, 4.4)
		draw_line(Vector2(9, -37), rh, SKIN, 4.4)
		draw_circle(lh, 2.6, SKIN_D)
		draw_circle(rh, 2.6, SKIN)
	draw_rect(Rect2(-13, -40.5, 5, 6), Color("f6f3ea"))
	draw_rect(Rect2(8, -40.5, 5, 6), Color("f6f3ea"))
	# neck + head
	var hc := Vector2(0, -47.5)
	draw_rect(Rect2(-2.5, -42, 5, 4), SKIN_D)
	draw_circle(hc + Vector2(-8.6, 0.5), 2.6, SKIN)
	draw_circle(hc + Vector2(8.6, 0.5), 2.6, SKIN)
	draw_circle(hc, 8.8, SKIN)
	draw_arc(hc, 8.8, 0, TAU, 28, Color("6b4228"), 1.2)
	# kopiah (white skull cap)
	var cap := PackedVector2Array()
	for i in 13:
		var a := PI + PI * float(i) / 12.0
		cap.append(Vector2(0, -52) + Vector2(cos(a) * 9.0, sin(a) * 6.5))
	draw_colored_polygon(cap, Color("f7f3e6"))
	draw_polyline(cap, Color("b9ad8a"), 1.2)
	draw_rect(Rect2(-9, -53.5, 18, 3), Color("e8e0c6"))
	draw_line(Vector2(-9, -50.5), Vector2(9, -50.5), Color("b9ad8a"), 1.0)
	draw_face(ex, 0.0 if front else 2.8, hc)
	set_xf(outer)


func draw_face(ex: String, fx: float, hc: Vector2) -> void:
	var ey := hc.y - 1.0
	var e1 := Vector2(hc.x + fx - 3.4, ey)
	var e2 := Vector2(hc.x + fx + 3.4, ey)
	var blink := fposmod(t, 3.4) < 0.12
	var dark := Color("5a1f1a")
	var eye_kind := "open"
	var brow := 0
	var mouth_kind := "smile"
	match ex:
		"happy":
			eye_kind = "happy"
			mouth_kind = "grin"
		"jump":
			eye_kind = "wide"
			brow = 1
			mouth_kind = "o"
		"dash":
			brow = 2
			mouth_kind = "flat"
		"chili":
			eye_kind = "wide"
			brow = 2
			mouth_kind = "yell"
		"smug":
			eye_kind = "lid"
			brow = 3
			mouth_kind = "smirk"
		"stars":
			eye_kind = "star"
			mouth_kind = "grin"
		"hurt":
			eye_kind = "ouch"
			mouth_kind = "wobble"
		"dizzy":
			eye_kind = "x"
			mouth_kind = "tongue"
		_:
			if blink:
				eye_kind = "blink"
	if ex == "chili":
		draw_circle(hc, 8.6, Color(1, 0.2, 0.1, 0.5))
	# nose
	draw_circle(Vector2(hc.x + fx, hc.y + 1.6), 1.7, SKIN_D)
	# eyes
	for ev in [e1, e2]:
		var ep: Vector2 = ev
		var inner := ep.x - (hc.x + fx)
		match eye_kind:
			"open":
				draw_circle(ep, 2.4, Color.WHITE)
				draw_circle(ep + Vector2(0.6, 0.2), 1.2, INK)
			"wide":
				draw_circle(ep, 3.0, Color.WHITE)
				draw_circle(ep + Vector2(0.6, 0.2), 1.5, INK)
			"blink":
				draw_line(ep + Vector2(-2, 0), ep + Vector2(2, 0), INK, 1.5)
			"happy":
				draw_arc(ep + Vector2(0, 1.2), 2.4, PI, TAU, 8, INK, 1.7)
				draw_circle(ep + Vector2(signf(inner) * 1.8, 4.0), 1.8, Color(1, 0.45, 0.45, 0.55))
			"lid":
				draw_circle(ep, 2.4, Color.WHITE)
				draw_circle(ep + Vector2(0.8, 0.8), 1.2, INK)
				draw_rect(Rect2(ep.x - 2.6, ep.y - 2.8, 5.2, 2.7), SKIN)
				draw_line(ep + Vector2(-2.6, -0.1), ep + Vector2(2.6, -0.1), INK, 1.3)
			"star":
				draw_colored_polygon(star_pts(ep, 3.8), GOLD)
				draw_polyline(star_pts(ep, 3.8), Color("a8741a"), 0.8)
			"ouch":
				var sgn := 1.0 if inner < 0.0 else -1.0
				draw_polyline(PackedVector2Array([ep + Vector2(sgn * -2.0, -2.4), ep + Vector2(sgn * 1.6, 0), ep + Vector2(sgn * -2.0, 2.4)]), INK, 1.6)
			"x":
				draw_line(ep + Vector2(-2, -2), ep + Vector2(2, 2), INK, 1.6)
				draw_line(ep + Vector2(-2, 2), ep + Vector2(2, -2), INK, 1.6)
	# eyebrows
	for sv in [-1.0, 1.0]:
		var side: float = sv
		var bc := Vector2(hc.x + fx + side * 3.4, ey - 3.8)
		match brow:
			0:
				draw_line(bc + Vector2(-2.2, 0.2), bc + Vector2(2.2, -0.2), INK, 1.3)
			1:
				draw_line(bc + Vector2(-2.2, -1.0), bc + Vector2(2.2, -1.6), INK, 1.3)
			2:
				draw_line(bc + Vector2(side * 2.6, -1.6), bc + Vector2(-side * 2.6, 1.2), INK, 1.7)
			3:
				if side > 0.0:
					draw_line(bc + Vector2(-2.2, 0.4), bc + Vector2(2.2, -2.4), INK, 1.3)
				else:
					draw_line(bc + Vector2(-2.2, 0.4), bc + Vector2(2.2, 0.4), INK, 1.3)
	# moustache
	var mc := Vector2(hc.x + fx, hc.y + 3.6)
	draw_colored_polygon(PackedVector2Array([mc + Vector2(-5.2, 0.2), mc + Vector2(-2.0, -1.4), mc + Vector2(0, -0.6), mc + Vector2(2.0, -1.4), mc + Vector2(5.2, 0.2), mc + Vector2(3.0, 1.6), mc + Vector2(0, 0.6), mc + Vector2(-3.0, 1.6)]), INK)
	# mouth
	var m := Vector2(hc.x + fx, hc.y + 5.8)
	match mouth_kind:
		"smile":
			draw_arc(m + Vector2(0, -0.6), 2.4, 0.25, PI - 0.25, 8, dark, 1.3)
		"grin":
			var pts := PackedVector2Array()
			for i in 9:
				var a := PI * float(i) / 8.0
				pts.append(m + Vector2(cos(a) * 3.4, sin(a) * 3.0 - 0.6))
			draw_colored_polygon(pts, dark)
			draw_circle(m + Vector2(0, 1.6), 1.3, Color("e0697a"))
		"o":
			draw_colored_polygon(ellipse_pts(m + Vector2(0, 0.6), 1.8, 2.3), dark)
		"flat":
			draw_line(m + Vector2(-2.4, 0.4), m + Vector2(2.4, 0.4), dark, 1.5)
		"yell":
			draw_colored_polygon(ellipse_pts(m + Vector2(0, 0.8), 3.2, 2.8), dark)
			draw_colored_polygon(ellipse_pts(m + Vector2(0, 1.8), 1.8, 1.0), Color("e0697a"))
		"smirk":
			draw_polyline(PackedVector2Array([m + Vector2(-2.4, 0.6), m + Vector2(0, 1.2), m + Vector2(2.6, -0.8)]), dark, 1.4)
		"wobble":
			draw_polyline(PackedVector2Array([m + Vector2(-3, 0.8), m + Vector2(-1.5, -0.4), m + Vector2(0, 0.8), m + Vector2(1.5, -0.4), m + Vector2(3, 0.8)]), dark, 1.3)
		"tongue":
			draw_colored_polygon(ellipse_pts(m + Vector2(0, 0.4), 2.2, 1.8), dark)
			draw_rect(Rect2(m.x - 1.2, m.y + 0.8, 2.4, 3.6), Color("e0697a"))
	# extras
	if ex == "hurt":
		draw_colored_polygon(PackedVector2Array([hc + Vector2(9.5, -6), hc + Vector2(11.5, -2), hc + Vector2(7.5, -2)]), Color("6bc3ff"))
		draw_circle(hc + Vector2(9.5, -1.2), 2.2, Color("6bc3ff"))
	if ex == "dizzy":
		for i in 3:
			var a2 := t * 5.0 + float(i) * 2.1
			draw_colored_polygon(star_pts(hc + Vector2(cos(a2) * 12.0, -9.0 + sin(a2) * 3.0), 2.6), GOLD)


# ----------------------------------------------------------------- HUD ---

func draw_hud() -> void:
	draw_rect(Rect2(0, 0, SCREEN_W, 52), WOOD_D)
	draw_rect(Rect2(0, 0, SCREEN_W, 4), Color("a86a3a"))
	draw_rect(Rect2(0, 49, SCREEN_W, 3), GOLD)
	txt("MARKAH", Vector2(30, 22), 16, Color("ffd9a0"))
	txt("%06d" % score, Vector2(30, 46), 26, Color.WHITE)
	txt("MAKANAN", Vector2(260, 22), 16, Color("ffe14a"))
	txt("x %02d" % coin_count, Vector2(260, 46), 26, Color.WHITE)
	txt("NEGERI", Vector2(500, 22), 16, Color("b8e6a0"))
	txt(str(levels[cur_level]["desc"]).to_upper(), Vector2(500, 46), 26, Color.WHITE)
	txt("MASA", Vector2(800, 22), 16, Color("9ad8ff"))
	txt("%03d" % maxi(0, int(time_left)), Vector2(800, 46), 26, Color.WHITE)
	txt("NYAWA", Vector2(990, 22), 16, Color("ff9a9a"))
	txt("x %d" % maxi(lives, 0), Vector2(990, 46), 26, Color.WHITE)

	# boss health bar
	if boss["active"] and not boss["done"]:
		var bw := 420.0
		var bx := (SCREEN_W - bw) * 0.5
		txt("RAJA DURIAN", Vector2(bx, 82), 18, Color("ff6a7a"), HORIZONTAL_ALIGNMENT_CENTER, bw)
		draw_rect(Rect2(bx - 3, 90, bw + 6, 20), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(bx, 93, bw * float(maxi(boss["hp"], 0)) / BOSS_HP, 14), Color("ff3f5a"))
		for i in range(1, BOSS_HP):
			draw_rect(Rect2(bx + bw * i / BOSS_HP - 1, 93, 2, 14), Color(0, 0, 0, 0.8))

	# active power-ups / abilities
	if state == "play":
		var hx := 30.0
		if shield:
			draw_cup(Vector2(hx + 10, 82), 0.0, 0.3, 0.7)
			txt("TEH TARIK", Vector2(hx + 28, 90), 20, Color("ffd24a"))
			hx += 150.0
		if speed_t > 0.0:
			draw_chili(Vector2(hx + 10, 82))
			txt("SAMBAL %d" % ceili(speed_t), Vector2(hx + 28, 90), 20, Color("ff7a5a"))
			hx += 150.0
		if magnet_t > 0.0:
			draw_envelope(Vector2(hx + 12, 82), 0.7)
			txt("DUIT RAYA %d" % ceili(magnet_t), Vector2(hx + 32, 90), 20, Color("7be0a0"))
			hx += 190.0
		if dash_unlocked:
			var ready := dash_cd <= 0.0
			txt("TARIK DASH" if ready else "tarik...", Vector2(hx, 90), 20, Color("ffb347") if ready else Color(1, 1, 1, 0.4))

	if show_touch and state == "play":
		var btns := [[btn_left(), "<"], [btn_right(), ">"], [btn_jump(), "JUMP"]]
		if dash_unlocked:
			btns.append([btn_dash(), "DASH"])
		for b in btns:
			var r: Rect2 = b[0]
			var down := touch_in(r)
			draw_rect(r, Color(0.3, 0.15, 0.05, 0.5 if down else 0.28))
			draw_rect(r, Color(1, 0.94, 0.8, 0.7), false, 3.0)
			txt(b[1], Vector2(r.position.x, r.position.y + r.size.y * 0.62), 44, Color(1, 0.94, 0.8, 0.9), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

	if state == "cutscene":
		txt("ENTER: skip", Vector2(0, 704), 18, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_RIGHT, SCREEN_W - 20.0)

	if state == "title":
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(0.25, 0.1, 0.02, 0.45))
		var pulse := 0.5 + 0.5 * sin(t * 4.0)
		txt("LARI MAMAK!", Vector2(4, 134), 92, RED, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("LARI MAMAK!", Vector2(0, 130), 92, CREAM, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Abang Mamak's dash through Kuala Lumpur", Vector2(0, 188), 28, Color("ffe14a"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		var faces := ["idle", "happy", "smug", "stars", "chili", "jump"]
		var fi := int(t / 1.4) % faces.size()
		var bounce := absf(sin(t * 3.0)) * 10.0
		draw_mamak(Vector2(640, 520 - bounce), 4.4, 1.0, 0.0, faces[fi], false, false, true)
		txt("ARROWS / WASD: move    SPACE: jump (again in air = DOUBLE JUMP)    SHIFT: run    C: tarik dash", Vector2(0, 580), 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Stomp cones, durians and kites. Collect kuih, satay, nasi lemak and cendol! Bonk the tudung saji blocks for surprises.", Vector2(0, 610), 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Reach the warung mamak at the end for teh tarik and roti canai!", Vector2(0, 640), 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("PRESS ENTER / SPACE / TAP TO START", Vector2(0, 695), 30, Color(1, 1, 1, 0.55 + pulse * 0.45), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	elif state == "menu":
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(0.25, 0.1, 0.02, 0.62))
		txt("PILIH LEVEL", Vector2(0, 140), 70, CREAM, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		var cur_page := menu_sel / PER_PAGE
		var first := cur_page * PER_PAGE
		for i in range(first, mini(first + PER_PAGE, levels.size())):
			var r := card_rect(i)
			var lv: Dictionary = levels[i]
			var open: bool = lv["open"]
			var sel := i == menu_sel
			var pop := 1.0 + (0.04 * (0.5 + 0.5 * sin(t * 6.0)) if sel else 0.0)
			var rr := Rect2(r.get_center() - r.size * pop * 0.5, r.size * pop)
			draw_rect(rr, CREAM if open else Color(0.5, 0.42, 0.34))
			draw_rect(rr, RED if sel else WOOD, false, 6.0 if sel else 3.0)
			draw_rect(Rect2(rr.position + Vector2(10, 10), Vector2(rr.size.x - 20, 80)), RED if open else Color(0.35, 0.3, 0.26))
			for k in 6:
				var dx := rr.position.x + 40.0 + k * ((rr.size.x - 80.0) / 5.0)
				draw_polyline(PackedVector2Array([Vector2(dx, rr.position.y + 78), Vector2(dx + 8, rr.position.y + 70), Vector2(dx, rr.position.y + 62), Vector2(dx - 8, rr.position.y + 70), Vector2(dx, rr.position.y + 78)]), Color(1, 0.85, 0.5, 0.35), 2.0)
			txt(str(i + 1), rr.position + Vector2(0, 74), 60, Color.WHITE if open else Color(1, 1, 1, 0.35), HORIZONTAL_ALIGNMENT_CENTER, rr.size.x)
			txt(str(lv["name"]), rr.position + Vector2(0, 130), 30, WOOD_D if open else Color(1, 1, 1, 0.4), HORIZONTAL_ALIGNMENT_CENTER, rr.size.x)
			txt(str(lv["desc"]) if open else "LOCKED", rr.position + Vector2(0, 162), 20, RED if open else Color(1, 1, 1, 0.4), HORIZONTAL_ALIGNMENT_CENTER, rr.size.x)
		for d: int in [-1, 1]:
			var ar := arrow_rect(d)
			var can: bool = cur_page + d >= 0 and cur_page + d < page_count()
			var ac := GOLD if can else Color(1, 1, 1, 0.2)
			var m := ar.get_center()
			var pts := PackedVector2Array([m + Vector2(d * 18, 0), m + Vector2(-d * 18, -34), m + Vector2(-d * 18, 34)])
			draw_colored_polygon(pts, ac)
		txt("PAGE %d / %d" % [cur_page + 1, page_count()], Vector2(0, 640), 28, Color("ffe14a"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("ARROWS: choose / change page     ENTER / SPACE / CLICK / TAP: play     ESC: back", Vector2(0, 685), 20, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	elif state == "over":
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(0.2, 0.05, 0.02, 0.7))
		draw_mamak(Vector2(640, 520), 4.0, 1.0, 0.0, "dizzy", false, false, true)
		txt("TAMAT!", Vector2(0, 170), 90, Color("ff6a5a"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Markah %06d  -  ENTER: cuba lagi     M: menu" % score, Vector2(0, 230), 30, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	elif state == "win":
		txt("Markah %06d   -   Makanan %d" % [score, coin_count], Vector2(0, 640), 30, CREAM, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("ENTER: main lagi     M: menu", Vector2(0, 685), 22, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)


# ------------------------------------------------------------- cutscene ---

func draw_arm(s: Vector2, h: Vector2) -> void:
	draw_line(s, h, SKIN, 30.0)
	draw_circle(s, 15.0, Color("f6f3ea"))


## End-of-level close-up: the mamak pulls teh tarik, then tosses roti canai.
func draw_closeup() -> void:
	var u := cut_t - CUT_ZOOM
	# warm wall
	for i in 12:
		draw_rect(Rect2(0, i * 60, SCREEN_W, 61), Color("f6d79c").lerp(Color("e8a766"), float(i) / 11.0))
	for gx in 17:
		for gy2 in 8:
			var c0 := Vector2(gx * 80.0 + (40.0 if gy2 % 2 == 1 else 0.0), 220.0 + gy2 * 48.0)
			draw_polyline(PackedVector2Array([c0 + Vector2(0, -14), c0 + Vector2(14, 0), c0 + Vector2(0, 14), c0 + Vector2(-14, 0), c0 + Vector2(0, -14)]), Color(0.65, 0.35, 0.15, 0.16), 2.0)
	# bunting
	var line_pts := PackedVector2Array()
	for i in 33:
		var bx := float(i) * SCREEN_W / 32.0
		line_pts.append(Vector2(bx, 18.0 + sin(bx / SCREEN_W * PI) * 30.0))
	draw_polyline(line_pts, WOOD_D, 2.0)
	var bcols := [RED, CREAM, NAVY, GOLD]
	for i in 19:
		var bx2 := 20.0 + i * 66.0
		var by2 := 18.0 + sin(bx2 / SCREEN_W * PI) * 30.0
		var bc: Color = bcols[i % 4]
		draw_colored_polygon(PackedVector2Array([Vector2(bx2, by2), Vector2(bx2 + 34, by2), Vector2(bx2 + 17, by2 + 38)]), bc)
	# signboard
	draw_line(Vector2(430, 100), Vector2(430, 50), WOOD_D, 4.0)
	draw_line(Vector2(850, 100), Vector2(850, 50), WOOD_D, 4.0)
	draw_rect(Rect2(380, 95, 520, 92), WOOD_D)
	draw_rect(Rect2(388, 103, 504, 76), RED)
	txt("WARUNG MAMAK", Vector2(380, 146), 54, Color("ffe9a8"), HORIZONTAL_ALIGNMENT_CENTER, 520.0)
	txt("Teh Tarik  •  Roti Canai  •  24 Jam", Vector2(380, 177), 20, CREAM, HORIZONTAL_ALIGNMENT_CENTER, 520.0)
	# lanterns
	for lx in [170.0, 1110.0]:
		var lsw := sin(t * 2.0 + lx) * 6.0
		draw_line(Vector2(lx, 40), Vector2(lx + lsw, 120), WOOD_D, 3.0)
		draw_circle(Vector2(lx + lsw, 160), 46.0, Color(1, 0.8, 0.4, 0.25))
		draw_colored_polygon(ellipse_pts(Vector2(lx + lsw, 160), 34.0, 40.0), RED)
		draw_rect(Rect2(lx + lsw - 16, 116, 32, 8), GOLD)
		draw_rect(Rect2(lx + lsw - 16, 196, 32, 8), GOLD)
		draw_line(Vector2(lx + lsw, 204), Vector2(lx + lsw, 232), GOLD, 3.0)
	# shelf with kuih jars (left) and steel urn (right)
	draw_rect(Rect2(50, 380, 250, 12), WOOD)
	for i in 4:
		var jx := 62.0 + i * 60.0
		draw_rect(Rect2(jx, 322, 46, 58), Color(1, 1, 1, 0.55))
		draw_rect(Rect2(jx, 322, 46, 58), WOOD_D, false, 3.0)
		draw_rect(Rect2(jx - 3, 312, 52, 12), GOLD)
		var kc: Color = [Color("e9a0c0"), Color("7fc79a"), Color("f5d77a"), Color("e58b6a")][i]
		for k in 3:
			draw_circle(Vector2(jx + 12 + k * 11.0, 366), 8.0, kc)
	draw_rect(Rect2(985, 330, 110, 200), Color("c9ccd2"))
	draw_rect(Rect2(985, 330, 28, 200), Color("eef0f4"))
	draw_rect(Rect2(975, 316, 130, 20), Color("9a9ea8"))
	draw_rect(Rect2(1090, 470, 36, 12), Color("9a9ea8"))
	for i in 4:
		var ph := fposmod(t * 0.7 + i * 0.25, 1.0)
		draw_circle(Vector2(1040 + sin(t * 2.0 + i) * 12.0, 300 - ph * 90.0), 10.0 + ph * 14.0, Color(1, 1, 1, (1.0 - ph) * 0.5))

	# the mamak
	var o := Vector2(640, 700)
	var sc := 7.0
	var mex := "happy"
	if u >= 3.6 and u < 7.3:
		mex = "smug"
	elif u >= 7.3:
		mex = "stars"
	draw_mamak(o, sc, 1.0, 0.0, mex, false, false, true, false)
	var sl := o + Vector2(-9.0 * sc, -37.0 * sc)
	var sr := o + Vector2(9.0 * sc, -37.0 * sc)
	# counter
	draw_rect(Rect2(0, 585, SCREEN_W, 135), WOOD)
	for i in 11:
		draw_line(Vector2(i * 120.0, 600), Vector2(i * 120.0, 720), WOOD_D, 3.0)
	draw_rect(Rect2(0, 578, SCREEN_W, 16), Color("b87a46"))

	if u < 3.6:
		# ---- teh tarik: pull the tea between two cups
		var tt := maxf(u, 0.0)
		var k := 0.5 + 0.5 * sin(tt * 2.6)
		var spread := 170.0 + 50.0 * minf(tt / 3.0, 1.0)
		var ya := lerpf(520.0, 250.0, k)
		var yb := lerpf(520.0, 250.0, 1.0 - k)
		var pa := Vector2(640.0 - spread, ya)
		var pb := Vector2(640.0 + spread, yb)
		var ta := clampf((yb - ya) / 270.0, 0.0, 1.0) * 0.85
		var tb := -clampf((ya - yb) / 270.0, 0.0, 1.0) * 0.85
		var ha := pa + Vector2(-34, 20).rotated(ta)
		var hb := pb + Vector2(34, 20).rotated(tb)
		draw_arm(sl, ha)
		draw_arm(sr, hb)
		var from_p := Vector2.ZERO
		var to_p := Vector2.ZERO
		if ya < yb:
			from_p = pa + Vector2(33, -57).rotated(ta)
			to_p = pb + Vector2(0, -50)
		else:
			from_p = pb + Vector2(-33, -57).rotated(tb)
			to_p = pa + Vector2(0, -50)
		var stream := PackedVector2Array()
		for i in 25:
			var f := float(i) / 24.0
			stream.append(Vector2(lerpf(from_p.x, to_p.x, f), lerpf(from_p.y, to_p.y, f * f)))
		draw_polyline(stream, Color("a8642a"), 12.0)
		draw_polyline(stream, Color("d9a05f"), 5.0)
		for i in 6:
			var f2 := fposmod(tt * 1.5 + float(i) / 6.0, 1.0)
			draw_circle(Vector2(lerpf(from_p.x, to_p.x, f2), lerpf(from_p.y, to_p.y, f2 * f2)), 4.0, Color("fbebc8"))
		draw_cup(pa, ta, 1.5, lerpf(0.75, 0.35, k))
		draw_cup(pb, tb, 1.5, lerpf(0.75, 0.35, 1.0 - k))
		draw_circle(ha, 20.0, SKIN)
		draw_circle(hb, 20.0, SKIN)
		if tt < 3.0:
			txt("TARIK! TARIK!", Vector2(0, 234), 40 + int(8.0 * sin(tt * 9.0)), GOLD, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		else:
			txt("TEH TARIK SIAP!", Vector2(0, 234), 52, CREAM, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	elif u < 7.3:
		# ---- roti canai: knead, toss, stretch, land on the griddle
		var rt := u - 3.6
		draw_colored_polygon(ellipse_pts(Vector2(640, 604), 240.0, 44.0), Color("2b2b33"))
		draw_colored_polygon(ellipse_pts(Vector2(640, 600), 220.0, 36.0), Color("45454f"))
		var lh := Vector2(590, 500)
		var rh := Vector2(690, 500)
		if rt < 0.6:
			var ky := 500.0 + sin(rt * 18.0) * 8.0
			lh = Vector2(590, ky)
			rh = Vector2(690, ky)
			draw_arm(sl, lh)
			draw_arm(sr, rh)
			draw_circle(Vector2(640, ky - 6.0), 40.0, Color("f3dca6"))
			draw_arc(Vector2(640, ky - 6.0), 40.0, 0, TAU, 24, Color("d7ae66"), 4.0)
			draw_circle(lh, 20.0, SKIN)
			draw_circle(rh, 20.0, SKIN)
		elif rt < 2.9:
			var tc := (rt - 0.6) / 2.3
			var ph := fposmod(tc * 3.0, 1.0)
			var h := sin(ph * PI) * 210.0
			var base_r := 42.0 + 120.0 * tc
			var spin := tc * 34.0
			var ry := maxf(6.0, base_r * (0.12 + 0.88 * absf(cos(spin))))
			var pos := Vector2(640.0, 470.0 - h)
			var spr := minf(60.0 + base_r * 0.5, 230.0)
			lh = Vector2(640.0 - spr, 490.0 - h * 0.3)
			rh = Vector2(640.0 + spr, 490.0 - h * 0.3)
			draw_arm(sl, lh)
			draw_arm(sr, rh)
			draw_colored_polygon(ellipse_pts(Vector2(640, 602), base_r * 0.9, 12.0), Color(0, 0, 0, 0.25))
			var outer := xf
			set_xf(outer * Transform2D(sin(spin * 0.5) * 0.35, Vector2.ONE, 0.0, pos))
			draw_colored_polygon(ellipse_pts(Vector2.ZERO, base_r, ry), Color("f3dca6"))
			for j in 3:
				var kk := 0.3 + 0.2 * j
				draw_polyline(ellipse_pts(Vector2.ZERO, base_r * kk, ry * kk), Color(0.85, 0.7, 0.4, 0.55), 2.0)
			draw_polyline(ellipse_pts(Vector2.ZERO, base_r, ry), Color("d7ae66"), 4.0)
			set_xf(outer)
			draw_circle(lh, 20.0, SKIN)
			draw_circle(rh, 20.0, SKIN)
			txt("TEBAR! TEBAR!", Vector2(0, 234), 40 + int(8.0 * sin(rt * 9.0)), GOLD, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		else:
			lh = Vector2(500, 560)
			rh = Vector2(780, 560)
			draw_arm(sl, lh)
			draw_arm(sr, rh)
			draw_circle(lh, 20.0, SKIN)
			draw_circle(rh, 20.0, SKIN)
			draw_colored_polygon(ellipse_pts(Vector2(640, 596), 205.0, 36.0), Color("e8c27a"))
			draw_polyline(ellipse_pts(Vector2(640, 596), 205.0, 36.0), Color("c08a3a"), 4.0)
			for j in 3:
				var kk2 := 0.3 + 0.22 * j
				draw_polyline(ellipse_pts(Vector2(640, 596), 205.0 * kk2, 36.0 * kk2), Color(0.75, 0.5, 0.2, 0.5), 2.0)
			for j in 9:
				draw_circle(Vector2(640.0 + (hash01(j) - 0.5) * 300.0, 596.0 + (hash01(j + 20) - 0.5) * 36.0), 4.0, Color("c0782a"))
			for j in 5:
				var sph := fposmod(t * 0.9 + j * 0.2, 1.0)
				draw_circle(Vector2(540.0 + j * 50.0 + sin(t * 3.0 + j) * 8.0, 580.0 - sph * 90.0), 6.0 + sph * 10.0, Color(1, 1, 1, (1.0 - sph) * 0.5))
			txt("ROTI CANAI SIAP!", Vector2(0, 234), 52, CREAM, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	else:
		# ---- finale: arms up, teh tarik + roti canai on the counter
		var wv := sin(t * 6.0) * 14.0
		var lh2 := Vector2(450, 330 + wv)
		var rh2 := Vector2(830, 330 - wv)
		draw_arm(sl, lh2)
		draw_arm(sr, rh2)
		draw_circle(lh2, 20.0, SKIN)
		draw_circle(rh2, 20.0, SKIN)
		draw_cup(Vector2(260, 524), 0.0, 1.4, 0.75)
		draw_colored_polygon(ellipse_pts(Vector2(1000, 600), 170.0, 30.0), Color("f4f1ea"))
		draw_colored_polygon(ellipse_pts(Vector2(1000, 594), 140.0, 24.0), Color("e8c27a"))
		draw_polyline(ellipse_pts(Vector2(1000, 594), 140.0, 24.0), Color("c08a3a"), 3.0)
		draw_colored_polygon(ellipse_pts(Vector2(1135, 570), 44.0, 22.0), Color("8a3a1a"))
		draw_polyline(ellipse_pts(Vector2(1135, 570), 44.0, 22.0), Color("f4f1ea"), 5.0)
		for j in 8:
			var a := t * 1.5 + float(j) * TAU / 8.0
			draw_colored_polygon(star_pts(Vector2(640.0 + cos(a) * 360.0, 330.0 + sin(a) * 150.0), 10.0 + 4.0 * sin(t * 5.0 + j)), Color(GOLD.r, GOLD.g, GOLD.b, 0.8))
		var fa := clampf((u - 7.3) / 0.5, 0.0, 1.0)
		draw_rect(Rect2(0, 196, SCREEN_W, 92), Color(0.23, 0.09, 0.05, 0.85 * fa))
		txt("LEVEL COMPLETE!", Vector2(0, 252), 64, Color(1, 0.88, 0.4, fa), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Teh tarik dan roti canai, siap! Sedap!", Vector2(0, 280), 22, Color(1, 0.94, 0.8, fa), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)


func update_cutscene(dt: float) -> void:
	cut_t += dt
	p_face = 1
	p_vel = Vector2.ZERO
	var stall_x := FLAG_X * T + 36.0
	p_pos.x = move_toward(p_pos.x, stall_x, 140.0 * dt)
	p_pos.y = move_toward(p_pos.y, float(GROUND_Y * T) - PLAYER_SIZE.y, 900.0 * dt)
	p_on_floor = true
	if cut_t >= CUT_ZOOM + CUT_BODY:
		cut_t = CUT_ZOOM + CUT_BODY
		state = "win"


# ----------------------------------------------------------------- food ---

const FOODS := [
	{"name": "KUIH LAPIS", "pts": 100},
	{"name": "SATAY", "pts": 150},
	{"name": "NASI LEMAK", "pts": 200},
	{"name": "CENDOL", "pts": 300},
]


## Common food is cheap, cendol is rare and worth the most.
func food_pick(seed_n: int) -> int:
	var r := int(hash01(seed_n) * 10.0)
	if r < 5:
		return 0
	if r < 8:
		return 1
	if r < 9:
		return 2
	return 3


func assign_foods() -> void:
	coin_kind.clear()
	for c in coins:
		var cp: Vector2 = c
		coin_kind.append(food_pick(int(cp.x) + int(cp.y) * 7))


func draw_food(c: Vector2, kind: int) -> void:
	match kind:
		0:
			# kuih lapis: layered pink and cream steamed cake
			for i in 6:
				draw_rect(Rect2(c + Vector2(-15, -11 + i * 3.6), Vector2(30, 3.6)), Color("e9608f") if i % 2 == 0 else Color("fff0e0"))
			draw_rect(Rect2(c + Vector2(-15, -11), Vector2(30, 22)), INK, false, 2.0)
		1:
			# satay: three skewered meat pieces
			draw_line(c + Vector2(-17, 12), c + Vector2(17, -12), Color("d9b87a"), 3.0)
			for i in 3:
				var sp := c + Vector2(-7.0 + i * 8.0, 6.0 - i * 5.6)
				draw_circle(sp, 6.0, Color("a85a2a"))
				draw_circle(sp + Vector2(-1.5, -1.5), 2.5, Color("d98a4a"))
				draw_line(sp + Vector2(-4, 1), sp + Vector2(4, -1), Color("5e3519"), 1.5)
		2:
			# nasi lemak on a banana leaf
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -17), c + Vector2(18, 0), c + Vector2(0, 14), c + Vector2(-18, 0)]), Color("3f9a4a"))
			draw_polyline(PackedVector2Array([c + Vector2(0, -17), c + Vector2(18, 0), c + Vector2(0, 14), c + Vector2(-18, 0), c + Vector2(0, -17)]), Color("23602c"), 2.0)
			draw_circle(c + Vector2(0, -1), 8.0, Color("fffaf0"))
			draw_circle(c + Vector2(-3, -3), 3.0, RED)
			draw_colored_polygon(ellipse_pts(c + Vector2(7, 5), 5.0, 3.5), Color.WHITE)
			draw_circle(c + Vector2(7, 5), 1.8, GOLD)
			draw_circle(c + Vector2(-8, 5), 2.0, Color("9bd68a"))
		3:
			# cendol: bowl of coconut milk, green jelly, gula melaka
			draw_colored_polygon(PackedVector2Array([c + Vector2(-15, -3), c + Vector2(15, -3), c + Vector2(10, 12), c + Vector2(-10, 12)]), Color("f4f1ea"))
			draw_colored_polygon(ellipse_pts(c + Vector2(0, -4), 15.0, 6.0), Color("fffaf0"))
			for i in 5:
				draw_line(c + Vector2(-9.0 + i * 4.5, -6), c + Vector2(-7.0 + i * 4.5, -1), Color("4fbf5a"), 2.5)
			draw_circle(c + Vector2(0, -9), 5.0, Color("7a3f1a"))
			draw_circle(c + Vector2(-8, -7), 2.0, Color("a8203a"))
			draw_circle(c + Vector2(8, -7), 2.0, Color("a8203a"))
			draw_polyline(PackedVector2Array([c + Vector2(-15, -3), c + Vector2(-10, 12), c + Vector2(10, 12), c + Vector2(15, -3)]), INK, 2.0)


## Woven food cover (tudung saji): replaces the "?" on surprise blocks.
func draw_tudung(c: Vector2) -> void:
	var base := c + Vector2(0, 7)
	var pts := PackedVector2Array()
	for i in 17:
		var a := PI + PI * float(i) / 16.0
		pts.append(base + Vector2(cos(a) * 16.0, sin(a) * 16.0))
	draw_colored_polygon(pts, RED)
	for k in 3:
		draw_arc(base, 5.0 + k * 5.0, PI, TAU, 14, Color(1, 0.85, 0.4, 0.9), 1.6)
	draw_line(base, base + Vector2(0, -16), Color(1, 0.85, 0.4, 0.9), 1.6)
	draw_line(base, base + Vector2(-11, -11), Color(1, 0.85, 0.4, 0.9), 1.6)
	draw_line(base, base + Vector2(11, -11), Color(1, 0.85, 0.4, 0.9), 1.6)
	draw_rect(Rect2(base + Vector2(-18, -1), Vector2(36, 5)), WOOD_D)
	draw_circle(base + Vector2(0, -18), 3.5, GOLD)
