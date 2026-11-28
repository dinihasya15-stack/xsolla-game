extends Node2D
## NEO KL RUNNER - a Mario-style platformer starring a robot in futuristic Kuala Lumpur.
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
var coins: Array = []        # Vector2 positions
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
		elif state == "over" or state == "win":
			if k == KEY_M:
				open_menu()
			elif confirm:
				new_game()


func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	t += dt
	update_effects(dt)
	match state:
		"title", "menu":
			cam_x = fposmod(t * 120.0, W * T - SCREEN_W)
		"play":
			update_play(dt)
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
		burst(p_pos + Vector2(15, 21), Color(1, 0.4, 0.9), 12, 200.0)
	dash_prev = dash_held
	dash_t = maxf(0.0, dash_t - dt)

	var max_speed := 340.0 if run else 230.0
	if speed_t > 0.0:
		max_speed *= 1.5
		if randf() < 0.5:
			burst(p_pos + Vector2(15, 38), Color(1, 0.9, 0.2), 1, 60.0)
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
		burst(p_pos + Vector2(15, 42), Color(0.5, 1, 1), 6, 120.0)
	elif jump_buffer > 0.0 and air_jumps > 0:
		# double jump
		air_jumps -= 1
		p_vel.y = -740.0
		jump_buffer = 0.0
		burst(p_pos + Vector2(15, 42), Color(1, 0.6, 1), 14, 180.0)

	var g := GRAVITY
	if p_vel.y < 0.0 and not jump_held:
		g = 5200.0  # short hop
	p_vel.y = minf(p_vel.y + g * dt, 900.0)

	if dash_t > 0.0:
		p_vel.x = p_face * 760.0
		p_vel.y = 0.0
		particles.append({
			"pos": p_pos + Vector2(15, 21), "vel": Vector2.ZERO,
			"life": 0.25, "col": Color(1, 0.4, 0.9), "size": 14.0, "grav": false,
		})

	var res := move_box(p_pos, PLAYER_SIZE, p_vel, dt)
	p_pos = res["p"]
	p_vel = res["v"]
	var was_floor := p_on_floor
	p_on_floor = res["floor"]
	if p_on_floor and not was_floor:
		burst(p_pos + Vector2(15, 42), Color(1, 0.8, 1), 5, 90.0)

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
		popups.append({"pos": p_pos + Vector2(0, -50), "text": "CHECKPOINT!", "life": 1.4, "col": Color(0.4, 1, 0.6)})
		if not dash_unlocked:
			dash_unlocked = true
			popups.append({"pos": p_pos + Vector2(-30, -85), "text": "DASH UNLOCKED! (C / button)", "life": 2.8, "col": Color(1, 0.5, 0.95)})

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
		popups.append({"pos": p_pos + Vector2(0, -60), "text": "+%d" % (1000 + bonus), "life": 2.0, "col": Color(1, 1, 0.3)})
		state = "win"

	cam_x = lerpf(cam_x, clampf(p_pos.x - 440.0 + p_vel.x * 0.25, 0.0, W * T - SCREEN_W), minf(1.0, dt * 8.0))


func hit_block(tp: Vector2i) -> void:
	var k: String = grid.get(tp, "")
	if k == "?":
		grid[tp] = "U"
		bumps[tp] = 0.2
		if power_blocks.has(tp):
			powerups.append({"p": Vector2(tp.x * T + 6, (tp.y - 1) * T + 6), "type": power_blocks[tp]})
			burst(Vector2((tp.x + 0.5) * T, tp.y * T), Color(0.5, 1, 1), 14, 240.0)
		else:
			coin_count += 1
			score += 200
			popups.append({"pos": Vector2((tp.x + 0.5) * T - 10, tp.y * T - 8), "text": "+200", "life": 0.9, "col": Color(1, 0.9, 0.2)})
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
	var names := {"shield": "SHIELD!", "speed": "SPEED BOOST!", "magnet": "MAGNET!"}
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
		popups.append({"pos": pp + Vector2(-20, -10), "text": names[kind], "life": 1.4, "col": Color(0.5, 1, 1)})
		burst(pp + Vector2(18, 18), Color(0.5, 1, 1), 16, 240.0)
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
			burst(coins[i], Color(1, 0.95, 0.3), 8, 160.0)
			coins.remove_at(i)
			coin_count += 1
			score += 100
			if coin_count % 25 == 0:
				lives += 1
				popups.append({"pos": p_pos + Vector2(0, -40), "text": "1UP!", "life": 1.2, "col": Color(0.4, 1, 0.5)})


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
			popups.append({"pos": Vector2(p_pos.x - 80, 200), "text": "BOSS: KL OVERLORD", "life": 2.2, "col": Color(1, 0.4, 0.5)})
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
			burst(p_pos + Vector2(15, 20), Color(0.4, 0.9, 1), 24, 300.0)
			popups.append({"pos": p_pos + Vector2(-10, -50), "text": "SHIELD BROKEN", "life": 1.0, "col": Color(0.5, 1, 1)})
			return
	lives -= 1
	state = "dead"
	dead_timer = 1.6
	p_vel = Vector2(0, -700)
	burst(p_pos + Vector2(15, 20), Color(0.3, 1, 1), 20, 320.0)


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

func hash01(n: int) -> float:
	return fposmod(sin(float(n) * 12.9898) * 43758.5453, 1.0)


func txt(s: String, pos: Vector2, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(font, pos + Vector2(2, 2), s, align, w, size, Color(0, 0, 0, 0.55))
	draw_string(font, pos, s, align, w, size, col)


func _draw() -> void:
	draw_sky()
	draw_far_skyline()
	draw_landmarks()
	draw_near_buildings()
	draw_monorail()

	draw_set_transform(Vector2(-cam_x, 0))
	draw_tiles()
	draw_coins()
	draw_powerups()
	if boss["done"]:
		draw_portal()
	if boss["active"] and not boss["done"]:
		draw_rect(Rect2(ARENA_L - 4.0, 0, 6, GROUND_Y * T), Color(0.2, 0.9, 1.0, 0.35 + 0.15 * sin(t * 6.0)))
	draw_boss()
	for e in enemies:
		draw_enemy(e)
	if state != "title" and state != "menu":
		draw_robot()
	for p in particles:
		var a: float = clampf(p["life"] * 2.0, 0.0, 1.0)
		var c: Color = p["col"]
		draw_rect(Rect2(p["pos"] - Vector2(p["size"], p["size"]) * 0.5, Vector2(p["size"], p["size"])), Color(c.r, c.g, c.b, a))
	for pu in popups:
		var c2: Color = pu["col"]
		txt(pu["text"], pu["pos"], 22, Color(c2.r, c2.g, c2.b, clampf(pu["life"] * 2.0, 0.0, 1.0)))
	draw_set_transform(Vector2.ZERO)

	draw_hud()


func draw_sky() -> void:
	var top := Color("2a1bd6")
	var mid := Color("d63cd8")
	var bot := Color("ffb067")
	var bands := 36
	var bh := (H * T) / float(bands) + 1.0
	for i in bands:
		var f := float(i) / float(bands - 1)
		var c := top.lerp(mid, minf(f * 1.6, 1.0)) if f < 0.625 else mid.lerp(bot, (f - 0.625) / 0.375)
		draw_rect(Rect2(0, i * (H * T) / float(bands), SCREEN_W, bh), c)
	# stars
	for i in 70:
		var sx := fposmod(hash01(i) * SCREEN_W - cam_x * 0.02, SCREEN_W)
		var sy := hash01(i + 500) * 330.0
		var tw := 0.5 + 0.5 * sin(t * 2.0 + i)
		draw_circle(Vector2(sx, sy), 1.2 + tw, Color(1, 1, 1, 0.4 + tw * 0.5))
	# giant neon sun with scan stripes
	var sun := Vector2(900 - cam_x * 0.03, 330)
	draw_circle(sun, 150, Color(1, 0.35, 0.65, 0.25))
	draw_circle(sun, 120, Color(1, 0.85, 0.35))
	draw_circle(sun, 95, Color(1, 0.55, 0.6))
	for i in 6:
		var sy2 := sun.y + 10.0 + i * 18.0
		draw_rect(Rect2(sun.x - 130, sy2, 260, 3 + i * 2.5), Color("d63cd8"))


func draw_far_skyline() -> void:
	var f := 0.15
	var base := 650.0
	var start := floori(cam_x * f / 70.0)
	var pal := [Color("ff4fa8"), Color("32e0ff"), Color("8f5bff"), Color("ffd23f"), Color("3dffb0")]
	for i in range(start, start + 21):
		var bx := i * 70.0 - cam_x * f
		var bw := 50.0 + hash01(i) * 36.0
		var bh := 140.0 + hash01(i + 77) * 230.0
		var c: Color = pal[i % pal.size()]
		var dark := c.darkened(0.45)
		draw_rect(Rect2(bx, base - bh, bw, bh), dark)
		draw_rect(Rect2(bx, base - bh, bw, 4), c)
		var rows := int(bh / 18.0)
		for r in rows:
			for cc in 4:
				if hash01(i * 131 + r * 7 + cc) > 0.55:
					draw_rect(Rect2(bx + 6 + cc * (bw - 12) / 4.0, base - bh + 12 + r * 18, 6, 8), Color(1, 1, 0.8, 0.85))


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
	var cols := [Color("5ff3ff"), Color("8affea"), Color("5ff3ff"), Color("8affea"), Color("5ff3ff"), Color("b8fff5")]
	for cx in [x - 48.0, x + 48.0]:
		var prev := 0.0
		for i in tiers.size():
			var hw: float = tiers[i][0]
			var hh: float = tiers[i][1]
			draw_rect(Rect2(cx - hw, gy - hh, hw * 2, hh - prev), cols[i])
			# magenta edge glow + window ribs
			draw_rect(Rect2(cx - hw, gy - hh, 4, hh - prev), Color("ff4fd8"))
			draw_rect(Rect2(cx + hw - 4, gy - hh, 4, hh - prev), Color("ff4fd8"))
			var yy := prev
			while yy < hh:
				draw_line(Vector2(cx - hw, gy - yy), Vector2(cx + hw, gy - yy), Color(1, 1, 1, 0.35), 2.0)
				yy += 12.0
			prev = hh
		draw_line(Vector2(cx, gy - 475), Vector2(cx, gy - 545), Color.WHITE, 3.0)
		draw_circle(Vector2(cx, gy - 548), 5.0, Color(1, 0.3, 0.5, 0.6 + 0.4 * sin(t * 4.0)))
	# sky bridge
	draw_rect(Rect2(x - 22, gy - 268, 44, 16), Color("ffe14a"))
	draw_rect(Rect2(x - 22, gy - 268, 44, 4), Color.WHITE)


func draw_kl_tower(x: float, gy: float) -> void:
	var shaft := Color("ffd23f")
	draw_colored_polygon(PackedVector2Array([Vector2(x - 11, gy), Vector2(x + 11, gy), Vector2(x + 4, gy - 300), Vector2(x - 4, gy - 300)]), shaft)
	draw_colored_polygon(PackedVector2Array([Vector2(x + 2, gy), Vector2(x + 11, gy), Vector2(x + 4, gy - 300), Vector2(x + 1, gy - 300)]), Color("ff9f3f"))
	draw_circle(Vector2(x, gy - 312), 24, Color("ff4fa8"))
	draw_circle(Vector2(x, gy - 312), 17, Color("ffe9a8"))
	draw_rect(Rect2(x - 26, gy - 316, 52, 8), Color("ff4fa8"))
	draw_rect(Rect2(x - 7, gy - 345, 14, 22), shaft)
	draw_line(Vector2(x, gy - 345), Vector2(x, gy - 450), Color.WHITE, 3.0)
	draw_circle(Vector2(x, gy - 452), 5.0, Color(1, 0.2, 0.3, 0.5 + 0.5 * sin(t * 5.0)))


func draw_merdeka(x: float, gy: float) -> void:
	var left := PackedVector2Array([Vector2(x - 34, gy), Vector2(x, gy), Vector2(x, gy - 520), Vector2(x - 8, gy - 430)])
	var right := PackedVector2Array([Vector2(x, gy), Vector2(x + 34, gy), Vector2(x + 8, gy - 430), Vector2(x, gy - 520)])
	draw_colored_polygon(left, Color("8f5bff"))
	draw_colored_polygon(right, Color("c9a3ff"))
	draw_line(Vector2(x, gy - 520), Vector2(x, gy - 580), Color.WHITE, 3.0)
	var yy := 20.0
	while yy < 420.0:
		draw_line(Vector2(x - 30 + yy * 0.06, gy - yy), Vector2(x + 30 - yy * 0.06, gy - yy), Color(1, 1, 1, 0.3), 2.0)
		yy += 16.0


func draw_near_buildings() -> void:
	var f := 0.6
	var sp := 280.0
	var start := floori(cam_x * f / sp)
	var pal := [Color("19c7ff"), Color("ff3fa0"), Color("9a5bff"), Color("2fe0a0"), Color("ff8a2b")]
	var signs := ["KL", "MAMAK 2099", "TEH TARIK", "ROTI CANAI", "NASI LEMAK", "ROBO-KOPI", "JALAN ALOR", "BUKIT BINTANG"]
	for i in range(start, start + 6):
		var bx := i * sp - cam_x * f
		var bw := 200.0 + hash01(i + 3) * 40.0
		var bh := 170.0 + hash01(i + 9) * 150.0
		var c: Color = pal[(i % pal.size() + pal.size()) % pal.size()]
		var base := 640.0
		draw_rect(Rect2(bx, base - bh, bw, bh), c.darkened(0.55))
		draw_rect(Rect2(bx, base - bh, bw, 6), c)
		draw_rect(Rect2(bx - 6, base - bh - 8, bw + 12, 8), c.lightened(0.3))
		for r in int(bh / 26.0):
			for cc in 5:
				var lit := hash01(i * 97 + r * 13 + cc) > 0.4
				var wc := c.lightened(0.55) if lit else c.darkened(0.7)
				draw_rect(Rect2(bx + 14 + cc * (bw - 28) / 5.0, base - bh + 22 + r * 26, 16, 14), wc)
		# neon sign
		var sg: String = signs[((i % signs.size()) + signs.size()) % signs.size()]
		var sy := base - bh * 0.5
		var pulse := 0.75 + 0.25 * sin(t * 3.0 + i)
		draw_rect(Rect2(bx + bw * 0.5 - 4, sy - 36, 8, 36), c)
		draw_rect(Rect2(bx + 8, sy - 6, bw - 16, 34), Color(0.05, 0.02, 0.15))
		draw_rect(Rect2(bx + 8, sy - 6, bw - 16, 34), c.lightened(0.3), false, 3.0)
		draw_string(font, Vector2(bx + 8, sy + 19), sg, HORIZONTAL_ALIGNMENT_CENTER, bw - 16, 22, Color(1, 1, 1, pulse))
	# ground glow band behind the playfield
	draw_rect(Rect2(0, 626, SCREEN_W, 94), Color("2b0f6e"))


func draw_monorail() -> void:
	var f := 0.8
	var ty := 300.0
	var track := Color("ffe14a")
	draw_rect(Rect2(0, ty, SCREEN_W, 8), track)
	draw_rect(Rect2(0, ty + 8, SCREEN_W, 3), Color("ff4fa8"))
	var sp := 240.0
	var start := floori(cam_x * f / sp)
	for i in range(start, start + 7):
		var px := i * sp - cam_x * f
		draw_rect(Rect2(px, ty + 11, 12, 340), Color("5b3bd6"))
		draw_rect(Rect2(px - 10, ty + 11, 32, 6), Color("8f6bff"))
	# train
	var tx := fposmod(t * 220.0, SCREEN_W + 700.0) - 600.0
	for car in 3:
		var cx := tx + car * 188.0
		draw_rect(Rect2(cx, ty - 40, 180, 40), Color("ff3fa0"))
		draw_rect(Rect2(cx, ty - 40, 180, 8), Color("ffd0ec"))
		draw_rect(Rect2(cx, ty - 12, 180, 4), Color("32e0ff"))
		for w in 6:
			draw_rect(Rect2(cx + 10 + w * 28, ty - 30, 20, 12), Color("b8fbff"))
	draw_colored_polygon(PackedVector2Array([Vector2(tx - 20, ty), Vector2(tx, ty - 40), Vector2(tx, ty)]), Color("ff3fa0"))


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
					draw_rect(r, Color("2a1a8f"))
					draw_rect(Rect2(r.position, Vector2(T, 10)), Color("ff4fd8"))
					draw_rect(Rect2(r.position + Vector2(0, 10), Vector2(T, 4)), Color("32e0ff"))
					draw_line(r.position + Vector2(T / 2.0, 14), r.position + Vector2(T / 2.0, T), Color("4a37c8"), 2.0)
				"D":
					draw_rect(r, Color("1d1170"))
					draw_rect(r, Color("3a2aa8"), false, 2.0)
					draw_rect(Rect2(r.position + Vector2(8, 8), Vector2(8, 8)), Color("32e0ff", 0.6))
					draw_rect(Rect2(r.position + Vector2(30, 28), Vector2(8, 8)), Color("ff4fd8", 0.6))
				"B":
					draw_rect(r, Color("ff8a2b"))
					draw_rect(r, Color("7a2a00"), false, 3.0)
					draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(T - 6, 6)), Color("ffd08a"))
					draw_line(r.position + Vector2(0, T / 2.0), r.position + Vector2(T, T / 2.0), Color("7a2a00"), 2.0)
					draw_line(r.position + Vector2(T / 2.0, 0), r.position + Vector2(T / 2.0, T / 2.0), Color("7a2a00"), 2.0)
					for rv in [Vector2(7, 7), Vector2(T - 10, 7), Vector2(7, T - 10), Vector2(T - 10, T - 10)]:
						draw_rect(Rect2(r.position + rv, Vector2(4, 4)), Color("fff2c4"))
				"?":
					var glow := 0.75 + 0.25 * sin(t * 6.0 + tx)
					draw_rect(r, Color("ffd21f").lerp(Color("ffef7a"), glow - 0.5))
					draw_rect(r, Color("8a5a00"), false, 3.0)
					draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(T - 6, 5)), Color(1, 1, 1, 0.6))
					draw_string(font, r.position + Vector2(0, 36), "?", HORIZONTAL_ALIGNMENT_CENTER, T, 34, Color("8a2f00"))
				"U":
					draw_rect(r, Color("8a86b0"))
					draw_rect(r, Color("3a3660"), false, 3.0)
					for rv in [Vector2(7, 7), Vector2(T - 10, 7), Vector2(7, T - 10), Vector2(T - 10, T - 10)]:
						draw_rect(Rect2(r.position + rv, Vector2(4, 4)), Color("d8d6f0"))
				"S":
					draw_rect(r, Color("a35bff"))
					draw_rect(r, Color("4a1f9a"), false, 3.0)
					draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(T - 6, 6)), Color("d6b0ff"))
					draw_line(r.position + Vector2(6, T - 8), r.position + Vector2(T - 6, T - 8), Color("32e0ff"), 3.0)
				"TL", "TR", "PL", "PR":
					var k: String = grid[tp]
					var left := k.ends_with("L")
					var top := k.begins_with("T")
					var base := Color("1fe08a")
					draw_rect(r, base)
					if top:
						draw_rect(Rect2(r.position + Vector2(-3 if left else 0, 0), Vector2(T + 3, 14)), Color("66ffb8"))
						draw_rect(Rect2(r.position + Vector2(-3 if left else 0, 0), Vector2(T + 3, 14)), Color("0a6a45"), false, 2.0)
					var hx := 8.0 if left else T - 16.0
					draw_rect(Rect2(r.position + Vector2(hx, 16 if top else 0), Vector2(8, T - (16 if top else 0))), Color("b8ffe0"))
					draw_rect(Rect2(r.position + Vector2(0 if left else T - 3, 0), Vector2(3, T)), Color("0a6a45"))
					if left:
						draw_rect(Rect2(r.position, Vector2(3, T)), Color("0a6a45"))


func draw_coins() -> void:
	for c in coins:
		var w := absf(cos(t * 5.0 + c.x * 0.01)) * 9.0 + 2.5
		var y: float = c.y + sin(t * 3.0 + c.x * 0.02) * 3.0
		draw_circle(Vector2(c.x, y), 17.0, Color(1, 0.9, 0.2, 0.25))
		draw_colored_polygon(PackedVector2Array([Vector2(c.x, y - 13), Vector2(c.x + w, y), Vector2(c.x, y + 13), Vector2(c.x - w, y)]), Color("ffd21f"))
		draw_colored_polygon(PackedVector2Array([Vector2(c.x, y - 8), Vector2(c.x + w * 0.5, y), Vector2(c.x, y + 8), Vector2(c.x - w * 0.5, y)]), Color("fff7a0"))


func ellipse_pts(c: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 33:
		var a := TAU * float(i) / 32.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func draw_portal() -> void:
	var x := FLAG_X * T + 24.0
	var gy := GROUND_Y * T
	var c := Vector2(x, gy - 95.0)
	var pulse := 0.5 + 0.5 * sin(t * 3.0)
	# landing pad
	draw_rect(Rect2(x - 56, gy - 12, 112, 12), Color("5b3bd6"))
	draw_rect(Rect2(x - 56, gy - 12, 112, 4), Color("32e0ff"))
	# glow, swirl, ring
	draw_colored_polygon(ellipse_pts(c, 66.0 + pulse * 6.0, 108.0 + pulse * 6.0), Color(1, 0.3, 0.85, 0.2))
	draw_colored_polygon(ellipse_pts(c, 46.0, 84.0), Color("1a0a5a"))
	draw_colored_polygon(ellipse_pts(c, 38.0, 74.0), Color("7a2bff"))
	draw_colored_polygon(ellipse_pts(c, 26.0 + pulse * 4.0, 54.0 + pulse * 4.0), Color("32e0ff"))
	draw_colored_polygon(ellipse_pts(c, 14.0, 30.0), Color("e8ffff"))
	draw_polyline(ellipse_pts(c, 46.0, 84.0), Color("ff4fd8"), 6.0)
	for i in 8:
		var a := t * 2.5 + float(i) * TAU / 8.0
		draw_circle(c + Vector2(cos(a) * 32.0, sin(a) * 66.0), 3.5, Color(1, 1, 1, 0.9))
	txt("PORTAL", Vector2(x - 60, gy - 212), 22, Color("ffe14a"), HORIZONTAL_ALIGNMENT_CENTER, 120.0)


func draw_powerups() -> void:
	for pu in powerups:
		var p: Vector2 = pu["p"]
		var c := p + Vector2(18, 18 + sin(t * 4.0 + p.x) * 3.0)
		draw_circle(c, 24, Color(1, 1, 1, 0.18))
		draw_circle(c, 19, Color("2b1a5a"))
		match pu["type"]:
			"shield":
				draw_circle(c, 11, Color(0.2, 0.9, 1, 0.45))
				draw_arc(c, 11, 0, TAU, 24, Color("32e0ff"), 4.0)
			"speed":
				draw_colored_polygon(PackedVector2Array([
					c + Vector2(4, -14), c + Vector2(-8, 3), c + Vector2(-1, 3),
					c + Vector2(-4, 14), c + Vector2(9, -4), c + Vector2(1, -4)]), Color("ffe14a"))
			"magnet":
				draw_arc(c + Vector2(0, 1), 9, 0, PI, 14, Color("ff3f5a"), 6.0)
				draw_rect(Rect2(c + Vector2(-12, -11), Vector2(6, 12)), Color("ff3f5a"))
				draw_rect(Rect2(c + Vector2(6, -11), Vector2(6, 12)), Color("ff3f5a"))
				draw_rect(Rect2(c + Vector2(-12, -11), Vector2(6, 4)), Color.WHITE)
				draw_rect(Rect2(c + Vector2(6, -11), Vector2(6, 4)), Color.WHITE)


func draw_boss() -> void:
	if boss["done"]:
		return
	var o: Vector2 = boss["p"]
	if boss["dying"] > 0.0:
		o += Vector2(randf_range(-4, 4), randf_range(-3, 3))
	var d: int = boss["dir"]
	var flash: bool = boss["stun"] > 0.0 and int(t * 16.0) % 2 == 0
	var body := Color("f0f0ff") if flash else Color("3b2a8f")
	var trim := Color("ff4fd8")
	var eye := Color("ff3f5a") if boss["active"] else Color("7a4a6a")
	# treads
	draw_rect(Rect2(o + Vector2(0, 76), Vector2(96, 20)), Color("1a0a5a"))
	draw_rect(Rect2(o + Vector2(0, 76), Vector2(96, 5)), Color("32e0ff"))
	# cannon arm (points where the boss faces)
	draw_rect(Rect2(o + Vector2(88.0 if d > 0 else -16.0, 40), Vector2(24, 16)), Color("1a0a5a"))
	draw_rect(Rect2(o + Vector2(104.0 if d > 0 else -16.0, 44), Vector2(8, 8)), trim)
	# torso
	draw_rect(Rect2(o + Vector2(8, 24), Vector2(80, 56)), body)
	draw_rect(Rect2(o + Vector2(8, 24), Vector2(80, 6)), trim)
	draw_circle(o + Vector2(48, 54), 13.0, Color("1a0a5a"))
	draw_circle(o + Vector2(48, 54), 8.0 + sin(t * 6.0) * 2.0, Color("32e0ff"))
	# head, antenna, eyes
	draw_rect(Rect2(o + Vector2(18, 0), Vector2(60, 30)), body)
	draw_rect(Rect2(o + Vector2(45, -18), Vector2(6, 18)), Color("9ad8ff"))
	draw_circle(o + Vector2(48, -20), 6.0, trim)
	draw_rect(Rect2(o + Vector2(26, 10), Vector2(18, 10)), eye)
	draw_rect(Rect2(o + Vector2(52, 10), Vector2(18, 10)), eye)
	draw_rect(Rect2(o + Vector2(26, 8), Vector2(18, 4)), Color("1a0a5a"))
	draw_rect(Rect2(o + Vector2(52, 8), Vector2(18, 4)), Color("1a0a5a"))
	# plasma bolts
	for b in boss_shots:
		draw_circle(b["p"], 11.0, Color(1, 0.3, 0.85, 0.6))
		draw_circle(b["p"], 6.0, Color.WHITE)


func draw_enemy(e: Dictionary) -> void:
	if e["alive"]:
		if e["type"] == "flyer":
			draw_flyer(e)
			return
		if e["type"] == "roller":
			draw_roller(e)
			return
	draw_drone(e)


func draw_flyer(e: Dictionary) -> void:
	var p: Vector2 = e["p"]
	var c := p + Vector2(20, 20)
	var d: int = e["dir"]
	var rl := 10.0 + 14.0 * absf(sin(t * 30.0))
	# rotor
	draw_line(c + Vector2(0, -10), c + Vector2(0, -18), Color("e8e8ff"), 3.0)
	draw_line(c + Vector2(-rl, -18), c + Vector2(rl, -18), Color("e8e8ff"), 3.0)
	# wings
	draw_colored_polygon(PackedVector2Array([c + Vector2(-14, 0), c + Vector2(-32, -6 + sin(t * 20.0) * 4.0), c + Vector2(-14, 8)]), Color("32e0ff"))
	draw_colored_polygon(PackedVector2Array([c + Vector2(14, 0), c + Vector2(32, -6 + sin(t * 20.0) * 4.0), c + Vector2(14, 8)]), Color("32e0ff"))
	# body
	draw_circle(c + Vector2(0, 2), 17.0, Color("8f5bff"))
	draw_rect(Rect2(c + Vector2(-14, 8), Vector2(28, 8)), Color("2b1a5a"))
	draw_circle(c + Vector2(d * 4, 0), 9.0, Color.WHITE)
	draw_circle(c + Vector2(d * 7, 1), 4.5, Color("ff00aa"))
	draw_circle(c + Vector2(0, 17), 3.0, Color(1, 0.9, 0.3, 0.6 + 0.4 * sin(t * 12.0)))


func draw_roller(e: Dictionary) -> void:
	var p: Vector2 = e["p"]
	var c := p + Vector2(20, 18)
	var d: int = e["dir"]
	var ang: float = p.x / 18.0
	draw_circle(c, 18.0, Color("2b1a5a"))
	draw_circle(c, 13.0, Color("ffb02b"))
	for i in 4:
		var a := ang + float(i) * PI * 0.5
		draw_line(c, c + Vector2(cos(a), sin(a)) * 13.0, Color("ff4a2b"), 3.0)
	draw_circle(c, 4.0, Color("2b1a5a"))
	# angry eye
	draw_circle(c + Vector2(d * 3, -6), 6.0, Color.WHITE)
	draw_circle(c + Vector2(d * 5, -5), 3.0, Color("ff00aa"))
	draw_line(c + Vector2(d * 3 - 8, -14), c + Vector2(d * 3 + 8, -9), Color("2b1a5a"), 3.0) if d > 0 else draw_line(c + Vector2(d * 3 + 8, -14), c + Vector2(d * 3 - 8, -9), Color("2b1a5a"), 3.0)


func draw_drone(e: Dictionary) -> void:
	var p: Vector2 = e["p"]
	if not e["alive"]:
		if e["squash"] > 0.0:
			draw_rect(Rect2(p.x, p.y + 26, 40, 10), Color("ff5a2b"))
			draw_rect(Rect2(p.x, p.y + 32, 40, 4), Color("3a1a5a"))
		return
	var cx := p.x + 20
	var d: int = e["dir"]
	var bob := sin(t * 10.0 + p.x) * 1.5
	draw_line(Vector2(cx, p.y + 4), Vector2(cx, p.y - 6 + bob), Color("e8e8ff"), 2.0)
	draw_circle(Vector2(cx, p.y - 7 + bob), 4.0, Color("ffe14a"))
	draw_circle(Vector2(cx, p.y + 20), 19.0, Color("ff4a2b"))
	draw_rect(Rect2(p.x + 1, p.y + 20, 38, 10), Color("c92a1a"))
	draw_rect(Rect2(p.x, p.y + 28, 40, 8), Color("2b1a5a"))
	for i in 3:
		draw_circle(Vector2(p.x + 8 + i * 12, p.y + 32), 4.0, Color("8f6bff"))
	draw_circle(Vector2(cx + d * 5, p.y + 17), 9.0, Color.WHITE)
	draw_circle(Vector2(cx + d * 8, p.y + 18), 4.5, Color("ff00aa"))
	draw_line(Vector2(cx - 10, p.y + 6), Vector2(cx + 10, p.y + 11), Color("2b1a5a"), 3.0) if d > 0 else draw_line(Vector2(cx + 10, p.y + 6), Vector2(cx - 10, p.y + 11), Color("2b1a5a"), 3.0)


func draw_robot() -> void:
	var px := p_pos.x
	var py := p_pos.y
	if invuln > 0.0 and state == "play" and int(t * 20.0) % 2 == 0:
		return  # blink while invulnerable
	var f := float(p_face)
	var cx := px + 15.0
	var swing := sin(p_anim * 2.0) * 6.0 if p_on_floor else 5.0
	if p_on_floor and absf(p_vel.x) < 10.0:
		swing = 0.0
	# legs
	draw_rect(Rect2(cx - 10, py + 30, 8, 8 + swing * 0.3), Color("2a3fd6"))
	draw_rect(Rect2(cx + 2, py + 30, 8, 8 - swing * 0.3), Color("2a3fd6"))
	draw_rect(Rect2(cx - 12 + swing, py + 37, 12, 5), Color("ff8a2b"))
	draw_rect(Rect2(cx + 0 - swing, py + 37, 12, 5), Color("ff8a2b"))
	# arms
	draw_rect(Rect2(px - 4, py + 18 + swing * 0.4, 6, 12), Color("ff8a2b"))
	draw_rect(Rect2(px + 28, py + 18 - swing * 0.4, 6, 12), Color("ff8a2b"))
	# body
	draw_rect(Rect2(px + 3, py + 17, 24, 15), Color("19d8ff"))
	draw_rect(Rect2(px + 3, py + 17, 24, 15), Color("0a5a9a"), false, 2.0)
	draw_rect(Rect2(cx - 6, py + 21, 12, 7), Color("ffe14a"))
	draw_rect(Rect2(cx - 2, py + 22, 4, 5), Color("ff3fa0"))
	# head
	draw_rect(Rect2(px - 1, py + 7, 4, 8), Color("ff3fa0"))
	draw_rect(Rect2(px + 27, py + 7, 4, 8), Color("ff3fa0"))
	draw_rect(Rect2(px + 1, py + 2, 28, 17), Color("f2f2ff"))
	draw_rect(Rect2(px + 1, py + 2, 28, 17), Color("5a5a9a"), false, 2.0)
	draw_rect(Rect2(px + 4, py + 6, 22, 9), Color("120a3a"))
	var blink := 1.0 if fposmod(t, 3.0) > 0.12 else 0.2
	draw_rect(Rect2(cx - 8 + f * 2, py + 8, 5, 5 * blink), Color("3dff8a"))
	draw_rect(Rect2(cx + 3 + f * 2, py + 8, 5, 5 * blink), Color("3dff8a"))
	# antenna
	draw_line(Vector2(cx, py + 2), Vector2(cx, py - 5), Color("e8e8ff"), 2.0)
	draw_circle(Vector2(cx, py - 6), 3.5, Color(1, 0.2, 0.4, 0.6 + 0.4 * sin(t * 8.0)))
	var mid := Vector2(cx, py + 21)
	if shield:
		draw_circle(mid, 36.0, Color(0.3, 0.9, 1, 0.2))
		draw_arc(mid, 36.0, 0, TAU, 32, Color(0.5, 1, 1, 0.85), 3.0)
	if magnet_t > 0.0:
		draw_arc(mid, 44.0 + sin(t * 8.0) * 4.0, 0, TAU, 32, Color(1, 0.3, 0.4, 0.5), 2.0)


func draw_hud() -> void:
	draw_rect(Rect2(0, 0, SCREEN_W, 52), Color(0.05, 0.02, 0.2, 0.7))
	draw_rect(Rect2(0, 52, SCREEN_W, 3), Color("32e0ff"))
	txt("SCORE", Vector2(30, 22), 16, Color("ff9ae0"))
	txt("%06d" % score, Vector2(30, 46), 26, Color.WHITE)
	txt("ENERGY", Vector2(260, 22), 16, Color("ffe14a"))
	txt("x %02d" % coin_count, Vector2(260, 46), 26, Color.WHITE)
	txt("WORLD", Vector2(500, 22), 16, Color("7affc8"))
	txt(str(levels[cur_level]["name"]).to_upper(), Vector2(500, 46), 26, Color.WHITE)
	txt("TIME", Vector2(740, 22), 16, Color("9ad8ff"))
	txt("%03d" % maxi(0, int(time_left)), Vector2(740, 46), 26, Color.WHITE)
	txt("LIVES", Vector2(980, 22), 16, Color("ff9a9a"))
	txt("x %d" % maxi(lives, 0), Vector2(980, 46), 26, Color.WHITE)

	# boss health bar
	if boss["active"] and not boss["done"]:
		var bw := 420.0
		var bx := (SCREEN_W - bw) * 0.5
		txt("KL OVERLORD", Vector2(bx, 82), 18, Color("ff6a7a"), HORIZONTAL_ALIGNMENT_CENTER, bw)
		draw_rect(Rect2(bx - 3, 90, bw + 6, 20), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(bx, 93, bw * float(maxi(boss["hp"], 0)) / BOSS_HP, 14), Color("ff3f5a"))
		for i in range(1, BOSS_HP):
			draw_rect(Rect2(bx + bw * i / BOSS_HP - 1, 93, 2, 14), Color(0, 0, 0, 0.8))

	# active power-ups / abilities
	if state == "play":
		var hx := 30.0
		if shield:
			txt("SHIELD", Vector2(hx, 84), 20, Color("32e0ff"))
			hx += 110.0
		if speed_t > 0.0:
			txt("SPEED %d" % ceili(speed_t), Vector2(hx, 84), 20, Color("ffe14a"))
			hx += 130.0
		if magnet_t > 0.0:
			txt("MAGNET %d" % ceili(magnet_t), Vector2(hx, 84), 20, Color("ff6a7a"))
			hx += 150.0
		if dash_unlocked:
			var ready := dash_cd <= 0.0
			txt("DASH" if ready else "dash...", Vector2(hx, 84), 20, Color("ff4fd8") if ready else Color(1, 1, 1, 0.4))

	if show_touch and state == "play":
		var btns := [[btn_left(), "<"], [btn_right(), ">"], [btn_jump(), "JUMP"]]
		if dash_unlocked:
			btns.append([btn_dash(), "DASH"])
		for b in btns:
			var r: Rect2 = b[0]
			var down := touch_in(r)
			draw_rect(r, Color(1, 1, 1, 0.28 if down else 0.12))
			draw_rect(r, Color(1, 1, 1, 0.5), false, 3.0)
			txt(b[1], Vector2(r.position.x, r.position.y + r.size.y * 0.62), 44, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

	if state == "title":
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(0.05, 0.0, 0.2, 0.55))
		var pulse := 0.5 + 0.5 * sin(t * 4.0)
		txt("NEO KL RUNNER", Vector2(0, 250), 96, Color("32e0ff"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("NEO KL RUNNER", Vector2(-4, 246), 96, Color("ff4fd8"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("A robot's dash through Kuala Lumpur, 2099", Vector2(0, 310), 30, Color("ffe14a"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("ARROWS / WASD: move     SPACE: jump (again in air = DOUBLE JUMP)     SHIFT: run     C: dash", Vector2(0, 405), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Stomp drones, wheelbots and flybots. Collect energy crystals. Bonk ? blocks for power-ups.", Vector2(0, 440), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Reach the PORTAL at the end of the level!   (Dash unlocks at the checkpoint.)", Vector2(0, 475), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("PRESS ENTER / SPACE / TAP TO START", Vector2(0, 560), 34, Color(1, 1, 1, 0.5 + pulse * 0.5), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	elif state == "menu":
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(0.05, 0.0, 0.2, 0.72))
		txt("SELECT LEVEL", Vector2(0, 140), 70, Color("32e0ff"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		var cur_page := menu_sel / PER_PAGE
		var first := cur_page * PER_PAGE
		for i in range(first, mini(first + PER_PAGE, levels.size())):
			var r := card_rect(i)
			var lv: Dictionary = levels[i]
			var open: bool = lv["open"]
			var sel := i == menu_sel
			var pop := 1.0 + (0.04 * (0.5 + 0.5 * sin(t * 6.0)) if sel else 0.0)
			var rr := Rect2(r.get_center() - r.size * pop * 0.5, r.size * pop)
			draw_rect(rr, Color("1d1170") if open else Color(0.12, 0.1, 0.25))
			draw_rect(rr, Color("ff4fd8") if sel else Color("5b3bd6"), false, 6.0 if sel else 3.0)
			draw_rect(Rect2(rr.position + Vector2(10, 10), Vector2(rr.size.x - 20, 80)), Color("ff8a2b") if open else Color(0.25, 0.22, 0.4))
			txt(str(i + 1), rr.position + Vector2(0, 78), 64, Color.WHITE if open else Color(1, 1, 1, 0.35), HORIZONTAL_ALIGNMENT_CENTER, rr.size.x)
			txt(str(lv["name"]), rr.position + Vector2(0, 130), 32, Color("ffe14a") if open else Color(1, 1, 1, 0.4), HORIZONTAL_ALIGNMENT_CENTER, rr.size.x)
			txt(str(lv["desc"]) if open else "LOCKED", rr.position + Vector2(0, 162), 20, Color.WHITE if open else Color(1, 1, 1, 0.4), HORIZONTAL_ALIGNMENT_CENTER, rr.size.x)
		# page arrows + indicator
		for d: int in [-1, 1]:
			var ar := arrow_rect(d)
			var can: bool = cur_page + d >= 0 and cur_page + d < page_count()
			var ac := Color("ff4fd8") if can else Color(1, 1, 1, 0.2)
			var m := ar.get_center()
			var pts := PackedVector2Array([m + Vector2(d * 18, 0), m + Vector2(-d * 18, -34), m + Vector2(-d * 18, 34)])
			draw_colored_polygon(pts, ac)
		txt("PAGE %d / %d" % [cur_page + 1, page_count()], Vector2(0, 640), 28, Color("32e0ff"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("ARROWS: choose / change page     ENTER / SPACE / CLICK / TAP: play     ESC: back", Vector2(0, 685), 20, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	elif state == "over":
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(0.1, 0.0, 0.1, 0.65))
		txt("GAME OVER", Vector2(0, 340), 90, Color("ff4f6a"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Score %06d  -  ENTER: retry     M: menu" % score, Vector2(0, 410), 30, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
	elif state == "win":
		draw_rect(Rect2(0, 0, SCREEN_W, 720), Color(0.0, 0.1, 0.2, 0.55))
		txt("LEVEL COMPLETE!", Vector2(0, 320), 90, Color("ffe14a"), HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
		txt("Final score %06d  -  ENTER: play again     M: menu" % score, Vector2(0, 400), 30, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, SCREEN_W)
