extends Node2D

const MovingObstacle = preload("res://scripts/moving_obstacle.gd")

const SCREEN_SIZE := Vector2(720.0, 1280.0)
const COLS := 9
const ROWS := 10
const CELL := 80.0
const BOARD_TOP := 180.0
const BOARD_LEFT := 0.0
const JUMP_TIME := 0.12
const JUMP_COOLDOWN := 0.10
const ROUND_TIME := 30.0
const SAVE_PATH := "user://leaderboard.json"

const ROW_TYPES := [
	"safe",
	"road",
	"road",
	"road",
	"safe",
	"river",
	"river",
	"river",
	"safe",
	"goal"
]
const RIVER_ROWS := [5, 6, 7]
const ROAD_ROWS := [1, 2, 3]
const GOAL_COLUMNS := [0, 2, 4, 6, 8]

const ASSET_ROOT := "res://Art Assets/"
const ENV_ROOT := ASSET_ROOT + "Other Assets/"
const UI_ROOT := ASSET_ROOT + "UI/"
const FROG_ROOT := ASSET_ROOT + "Frogie/"
const CAR_ROOT := ASSET_ROOT + "Car/"

var game_state := "menu"
var board_root: Node2D
var obstacle_root: Node2D
var player_node: Node2D
var frog_sprite: AnimatedSprite2D
var hud_layer: CanvasLayer
var score_label: Label
var level_label: Label
var timer_label: Label
var status_label: Label
var lives_box: HBoxContainer

var cars: Array = []
var logs: Array = []
var score := 0
var level := 1
var lives := 3
var time_left := ROUND_TIME
var player_row := 0
var player_max_row := 0
var is_jumping := false
var death_lock := false
var combo_clean := true
var next_jump_time := 0.0
var muted := false
var drag_start := Vector2.ZERO
var dragging := false
var final_score := 0
var final_level := 1
var rendered_lives := -1


func _ready() -> void:
	randomize()
	_show_main_menu()


func _process(delta: float) -> void:
	if game_state != "playing":
		return

	time_left -= delta
	if time_left <= 0.0:
		_lose_life("time")
		return

	_handle_river_carry()
	_check_car_collision()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if game_state != "playing":
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_UP, KEY_W:
				_try_move(Vector2(0.0, 1.0))
			KEY_LEFT, KEY_A:
				_try_move(Vector2(-1.0, 0.0))
			KEY_RIGHT, KEY_D:
				_try_move(Vector2(1.0, 0.0))

	if event is InputEventScreenTouch:
		if event.pressed:
			drag_start = event.position
			dragging = true
		elif dragging:
			_handle_swipe(event.position - drag_start)
			dragging = false

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			drag_start = event.position
			dragging = true
		elif dragging:
			_handle_swipe(event.position - drag_start)
			dragging = false


func _handle_swipe(delta: Vector2) -> void:
	if delta.length() < 30.0:
		return
	if abs(delta.x) > abs(delta.y):
		_try_move(Vector2(sign(delta.x), 0.0))
	elif delta.y < 0.0:
		_try_move(Vector2(0.0, 1.0))


func _show_main_menu() -> void:
	game_state = "menu"
	_clear_screen()

	var layer := CanvasLayer.new()
	add_child(layer)
	_add_texture_rect(layer, UI_ROOT + "LandingScreenBg.png", Rect2(Vector2.ZERO, SCREEN_SIZE), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_add_sprite(layer, UI_ROOT + "LogoBg.png", Vector2(360.0, 205.0), Vector2(500.0, 210.0), 0)
	_add_sprite(layer, UI_ROOT + "Logo.png", Vector2(360.0, 205.0), Vector2(430.0, 170.0), 1)
	_add_sprite(layer, UI_ROOT + "Frogie.png", Vector2(360.0, 580.0), Vector2(300.0, 300.0), 1)

	_make_label(layer, "青蛙闯关", Vector2(360.0, 405.0), Vector2(500.0, 70.0), 44, Color(0.96, 1.0, 0.83))
	_make_texture_button(layer, UI_ROOT + "MoreGameBtn.png", Vector2(360.0, 825.0), Vector2(210.0, 210.0), Callable(self, "_show_game"), "开始")
	_make_texture_button(layer, UI_ROOT + "LeaderboardBtn.png", Vector2(250.0, 1045.0), Vector2(140.0, 140.0), Callable(self, "_show_leaderboard"), "排行")
	_make_texture_button(layer, _audio_button_path(), Vector2(470.0, 1045.0), Vector2(130.0, 130.0), Callable(self, "_toggle_audio"), "")


func _show_game() -> void:
	game_state = "playing"
	_clear_screen()

	board_root = Node2D.new()
	board_root.name = "GameBoard"
	add_child(board_root)

	_draw_board()

	obstacle_root = Node2D.new()
	obstacle_root.name = "MovingObstacles"
	board_root.add_child(obstacle_root)

	_create_player()
	_create_hud()
	_start_run()


func _show_leaderboard() -> void:
	game_state = "leaderboard"
	_clear_screen()

	var layer := CanvasLayer.new()
	add_child(layer)
	_add_texture_rect(layer, UI_ROOT + "LeaderboardScreen.png", Rect2(Vector2.ZERO, SCREEN_SIZE), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_make_label(layer, "排行榜", Vector2(360.0, 150.0), Vector2(360.0, 70.0), 44, Color(0.93, 1.0, 0.82))

	var data := _load_leaderboard()
	for i in range(10):
		var y := 260.0 + float(i) * 78.0
		_add_texture_rect(layer, UI_ROOT + "LeaderboardList.png", Rect2(Vector2(86.0, y - 30.0), Vector2(548.0, 60.0)), TextureRect.STRETCH_SCALE)
		var row_text := "%02d. ---" % (i + 1)
		if i < data.size():
			var item: Dictionary = data[i]
			row_text = "%02d. %s 分  第 %s 关" % [i + 1, str(item.get("score", 0)), str(item.get("level", 1))]
		_make_label(layer, row_text, Vector2(360.0, y), Vector2(510.0, 52.0), 28, Color.WHITE)

	_make_texture_button(layer, UI_ROOT + "BackBtn.png", Vector2(130.0, 1135.0), Vector2(120.0, 120.0), Callable(self, "_show_main_menu"), "")


func _show_game_over() -> void:
	game_state = "game_over"
	final_score = score
	final_level = level
	_submit_score()
	_clear_screen()

	var layer := CanvasLayer.new()
	add_child(layer)
	_add_texture_rect(layer, UI_ROOT + "LandingScreenBg.png", Rect2(Vector2.ZERO, SCREEN_SIZE), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_make_label(layer, "本局结束", Vector2(360.0, 185.0), Vector2(440.0, 80.0), 48, Color(0.96, 1.0, 0.83))
	_make_label(layer, "%s 分" % final_score, Vector2(360.0, 305.0), Vector2(420.0, 70.0), 44, Color.WHITE)
	_make_label(layer, "抵达第 %s 关" % final_level, Vector2(360.0, 375.0), Vector2(420.0, 55.0), 30, Color(0.88, 0.95, 1.0))

	var trophy_path := _trophy_path(final_score)
	if trophy_path != "":
		_add_sprite(layer, trophy_path, Vector2(360.0, 560.0), Vector2(240.0, 240.0), 1)
	else:
		_add_sprite(layer, UI_ROOT + "Frogie.png", Vector2(360.0, 560.0), Vector2(240.0, 240.0), 1)

	_make_texture_button(layer, UI_ROOT + "RestartBtn.png", Vector2(260.0, 865.0), Vector2(150.0, 150.0), Callable(self, "_show_game"), "再来")
	_make_texture_button(layer, UI_ROOT + "LeaderboardBtn.png", Vector2(460.0, 865.0), Vector2(140.0, 140.0), Callable(self, "_show_leaderboard"), "排行")
	_make_texture_button(layer, UI_ROOT + "BackBtn.png", Vector2(360.0, 1060.0), Vector2(120.0, 120.0), Callable(self, "_show_main_menu"), "")


func _clear_screen() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	board_root = null
	obstacle_root = null
	player_node = null
	frog_sprite = null
	hud_layer = null
	score_label = null
	level_label = null
	timer_label = null
	status_label = null
	lives_box = null
	cars.clear()
	logs.clear()
	is_jumping = false
	death_lock = false
	rendered_lives = -1


func _draw_board() -> void:
	_add_stretched_sprite(board_root, ENV_ROOT + "Bg.png", SCREEN_SIZE * 0.5, SCREEN_SIZE, -10)

	for row in range(ROWS):
		var row_type := String(ROW_TYPES[row])
		var texture_path := ENV_ROOT + "Floor.png"
		if row_type == "road":
			texture_path = ENV_ROOT + "Street.png"
		elif row_type == "river":
			texture_path = ENV_ROOT + "Water.png"
		_add_stretched_sprite(board_root, texture_path, Vector2(360.0, _row_y(row)), Vector2(720.0, CELL), -2)

	for goal_col in GOAL_COLUMNS:
		_add_sprite(board_root, ENV_ROOT + "accs01.png", _cell_center(goal_col, 9), Vector2(70.0, 46.0), 2)

	for wall_col in [1, 3, 5, 7]:
		_add_sprite(board_root, ENV_ROOT + "Wall.png", _cell_center(wall_col, 9), Vector2(68.0, 58.0), 2)

	_add_stretched_sprite(board_root, ENV_ROOT + "Fence.png", Vector2(360.0, BOARD_TOP + 5.0), Vector2(720.0, 32.0), 3)
	_add_stretched_sprite(board_root, ENV_ROOT + "Floor.png", Vector2(360.0, BOARD_TOP + ROWS * CELL + 6.0), Vector2(720.0, 28.0), 3)

	_add_sprite(board_root, ENV_ROOT + "Bush.png", Vector2(92.0, _row_y(0)), Vector2(86.0, 70.0), 2)
	_add_sprite(board_root, ENV_ROOT + "Fence.png", Vector2(628.0, _row_y(0)), Vector2(110.0, 54.0), 2)
	_add_sprite(board_root, ENV_ROOT + "Tree.png", Vector2(100.0, _row_y(4)), Vector2(96.0, 96.0), 2)
	_add_sprite(board_root, ENV_ROOT + "Bush.png", Vector2(610.0, _row_y(4)), Vector2(86.0, 70.0), 2)
	_add_sprite(board_root, ENV_ROOT + "accs05.png", Vector2(360.0, _row_y(8) + 38.0), Vector2(620.0, 30.0), 2)


func _create_player() -> void:
	player_node = Node2D.new()
	player_node.name = "Player"
	player_node.z_index = 8
	board_root.add_child(player_node)

	frog_sprite = AnimatedSprite2D.new()
	frog_sprite.sprite_frames = _make_frog_frames()
	frog_sprite.animation = "idle_front"
	frog_sprite.play()
	frog_sprite.scale = Vector2(0.155, 0.155)
	player_node.add_child(frog_sprite)


func _create_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "HUD"
	add_child(hud_layer)

	score_label = _make_label(hud_layer, "0", Vector2(360.0, 52.0), Vector2(300.0, 54.0), 30, Color.WHITE)
	level_label = _make_label(hud_layer, "第 1 关", Vector2(360.0, 104.0), Vector2(260.0, 42.0), 24, Color(0.88, 0.96, 1.0))
	timer_label = _make_label(hud_layer, "30", Vector2(620.0, 58.0), Vector2(140.0, 54.0), 30, Color.WHITE)
	status_label = _make_label(hud_layer, "", Vector2(360.0, 1190.0), Vector2(580.0, 42.0), 24, Color(0.96, 1.0, 0.83))

	lives_box = HBoxContainer.new()
	lives_box.position = Vector2(26.0, 34.0)
	lives_box.size = Vector2(190.0, 52.0)
	hud_layer.add_child(lives_box)

	_make_texture_button(hud_layer, UI_ROOT + "Arrow_left.png", Vector2(228.0, 1080.0), Vector2(130.0, 130.0), Callable(self, "_move_left"), "")
	_make_texture_button(hud_layer, UI_ROOT + "Arrow_up.png", Vector2(360.0, 1034.0), Vector2(140.0, 140.0), Callable(self, "_move_up"), "")
	_make_texture_button(hud_layer, UI_ROOT + "Arrow_right.png", Vector2(492.0, 1080.0), Vector2(130.0, 130.0), Callable(self, "_move_right"), "")


func _start_run() -> void:
	score = 0
	level = 1
	lives = 3
	combo_clean = true
	time_left = ROUND_TIME
	player_max_row = 0
	_spawn_obstacles()
	_reset_player()
	game_state = "playing"
	_update_hud()


func _spawn_obstacles() -> void:
	if obstacle_root == null:
		return

	for node in cars:
		if is_instance_valid(node):
			node.queue_free()
	for node in logs:
		if is_instance_valid(node):
			node.queue_free()
	cars.clear()
	logs.clear()

	var difficulty := _difficulty()
	var relief_level := level % 5 == 0

	if not relief_level:
		for row_value in ROAD_ROWS:
			var row := int(row_value)
			var direction := 1 if row != 2 else -1
			var car_type: int = row
			var car_paths := _sequence_paths(CAR_ROOT + "Car%02d/" % car_type, "CarMoving", 20)
			var count := int(difficulty.get("car_count", 3))
			var spacing := (SCREEN_SIZE.x + 330.0) / float(count)
			for i in range(count):
				var car := MovingObstacle.new()
				obstacle_root.add_child(car)
				car.setup(car_paths, 15.0, Vector2(122.0, 74.0), float(difficulty.get("car_speed", 90.0)), direction, "car", row, -170.0, SCREEN_SIZE.x + 170.0)
				var offset := float(i) * spacing + float(row) * 57.0
				car.position = Vector2(-150.0 + offset if direction > 0 else SCREEN_SIZE.x + 150.0 - offset, _row_y(row))
				cars.append(car)
	else:
		status_label.text = "宽松关：没有车流"

	var wood_files := ["Wood01.png", "Wood02.png", "Wood03.png"]
	for i in range(RIVER_ROWS.size()):
		var row := int(RIVER_ROWS[i])
		var direction := -1 if i != 1 else 1
		var count := int(difficulty.get("log_count", 3))
		var spacing := (SCREEN_SIZE.x + 390.0) / float(count)
		var paths := [ENV_ROOT + wood_files[i]]
		for j in range(count):
			var log_node := MovingObstacle.new()
			obstacle_root.add_child(log_node)
			log_node.setup(paths, 1.0, Vector2(188.0, 68.0), float(difficulty.get("log_speed", 45.0)), direction, "log", row, -210.0, SCREEN_SIZE.x + 210.0)
			var offset := float(j) * spacing + float(row) * 49.0
			log_node.position = Vector2(-170.0 + offset if direction > 0 else SCREEN_SIZE.x + 170.0 - offset, _row_y(row))
			logs.append(log_node)


func _difficulty() -> Dictionary:
	var car_speed := 80.0
	var log_speed := 40.0
	var car_count := 2
	var log_count := 3

	if level >= 4 and level <= 7:
		car_speed = 140.0
		log_speed = 70.0
		car_count = 3
		log_count = 3
	elif level >= 8 and level <= 12:
		car_speed = 200.0
		log_speed = 110.0
		car_count = 4
		log_count = 2
	elif level >= 13:
		var wave := randf_range(0.8, 1.2)
		car_speed = 260.0 * wave
		log_speed = 150.0 * wave
		car_count = 5
		log_count = 2

	return {
		"car_speed": car_speed,
		"log_speed": log_speed,
		"car_count": car_count,
		"log_count": log_count,
	}


func _reset_player() -> void:
	player_row = 0
	player_max_row = 0
	is_jumping = false
	death_lock = false
	time_left = ROUND_TIME
	if player_node != null:
		player_node.position = _cell_center(4, 0)
	_set_frog_idle()
	if status_label != null:
		status_label.text = "到达顶部浮萍"


func _move_left() -> void:
	_try_move(Vector2(-1.0, 0.0))


func _move_right() -> void:
	_try_move(Vector2(1.0, 0.0))


func _move_up() -> void:
	_try_move(Vector2(0.0, 1.0))


func _try_move(direction_vector: Vector2) -> void:
	if game_state != "playing" or is_jumping or death_lock or player_node == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < next_jump_time:
		return
	next_jump_time = now + JUMP_COOLDOWN

	var target_row := player_row + int(direction_vector.y)
	var target_x := player_node.position.x + direction_vector.x * CELL

	if target_row < 0 or target_row >= ROWS:
		return
	if target_x < BOARD_LEFT + CELL * 0.45 or target_x > BOARD_LEFT + float(COLS) * CELL - CELL * 0.45:
		return
	if target_row == 9 and not _is_goal_x(target_x):
		return

	is_jumping = true
	_play_jump_animation(target_row)

	var target_position := Vector2(target_x, _row_y(target_row))
	var tween := create_tween()
	tween.tween_property(player_node, "position", target_position, JUMP_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tween.finished

	player_row = target_row
	if target_row > player_max_row:
		score += 10
		player_max_row = target_row

	is_jumping = false
	_set_frog_idle()
	_after_landing()


func _after_landing() -> void:
	if game_state != "playing" or death_lock:
		return
	if player_row == 9:
		_complete_level()
	elif _is_river_row(player_row) and _platform_under_player() == null:
		_lose_life("water")
	else:
		_check_car_collision()


func _complete_level() -> void:
	if game_state != "playing":
		return
	game_state = "level_clear"
	var bonus := 50 + int(ceil(time_left)) * 2
	if combo_clean:
		bonus = int(float(bonus) * 1.5)
	score += bonus
	level += 1
	if status_label != null:
		status_label.text = "通关 +%s" % bonus
	_update_hud()

	await get_tree().create_timer(0.55).timeout
	if game_state != "level_clear":
		return
	combo_clean = true
	_spawn_obstacles()
	_reset_player()
	game_state = "playing"
	_update_hud()


func _lose_life(_reason: String) -> void:
	if game_state != "playing" or death_lock:
		return
	death_lock = true
	lives -= 1
	combo_clean = false
	if status_label != null:
		status_label.text = "生命 -1"
	_update_hud()

	if lives <= 0:
		_show_game_over()
		return

	_reset_player()
	_update_hud()


func _handle_river_carry() -> void:
	if player_node == null or is_jumping or death_lock or not _is_river_row(player_row):
		return

	var platform = _platform_under_player()
	if platform == null:
		_lose_life("water")
		return

	player_node.position.x += platform.last_motion.x
	if player_node.position.x < BOARD_LEFT + 8.0 or player_node.position.x > BOARD_LEFT + float(COLS) * CELL - 8.0:
		_lose_life("edge")


func _check_car_collision() -> void:
	if player_node == null or death_lock or not _is_road_row(player_row):
		return
	var player_rect := _player_rect()
	for car in cars:
		if is_instance_valid(car) and player_rect.intersects(car.game_rect()):
			_lose_life("car")
			return


func _platform_under_player():
	var player_rect := _player_rect()
	for log_node in logs:
		if is_instance_valid(log_node) and log_node.lane_row == player_row and player_rect.intersects(log_node.game_rect()):
			return log_node
	return null


func _player_rect() -> Rect2:
	if player_node == null:
		return Rect2()
	return Rect2(player_node.global_position - Vector2(24.0, 24.0), Vector2(48.0, 48.0))


func _is_river_row(row: int) -> bool:
	return RIVER_ROWS.has(row)


func _is_road_row(row: int) -> bool:
	return ROAD_ROWS.has(row)


func _is_goal_x(x_pos: float) -> bool:
	var col := int(round((x_pos - CELL * 0.5) / CELL))
	return GOAL_COLUMNS.has(col)


func _set_frog_idle() -> void:
	if frog_sprite == null:
		return
	if _is_river_row(player_row):
		frog_sprite.animation = "idle_side"
	else:
		frog_sprite.animation = "idle_front"
	frog_sprite.flip_h = false
	frog_sprite.play()


func _play_jump_animation(target_row: int) -> void:
	if frog_sprite == null:
		return
	if _is_river_row(player_row) or _is_river_row(target_row):
		frog_sprite.animation = "sv_idle_to_jump"
	else:
		frog_sprite.animation = "idle_to_jump_front"
	frog_sprite.play()


func _update_hud() -> void:
	if score_label != null:
		score_label.text = "%s 分" % score
	if level_label != null:
		level_label.text = "第 %s 关" % level
	if timer_label != null:
		timer_label.text = "%02d" % max(0, int(ceil(time_left)))
		var urgent := time_left <= 5.0
		timer_label.add_theme_color_override("font_color", Color(1.0, 0.28, 0.24) if urgent and int(Time.get_ticks_msec() / 250) % 2 == 0 else Color.WHITE)
	_update_lives()


func _update_lives() -> void:
	if lives_box == null:
		return
	if rendered_lives == lives and lives_box.get_child_count() == lives:
		return
	rendered_lives = lives
	for child in lives_box.get_children():
		child.queue_free()
	for i in range(lives):
		var icon := TextureRect.new()
		icon.texture = load(UI_ROOT + "Frogie.png")
		icon.custom_minimum_size = Vector2(42.0, 42.0)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		lives_box.add_child(icon)


func _load_leaderboard() -> Array:
	if not FileAccess.file_exists(SAVE_PATH):
		return []
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return []
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed is Array:
		return parsed
	return []


func _save_leaderboard(data: Array) -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))


func _submit_score() -> void:
	var data := _load_leaderboard()
	data.append({
		"score": final_score if final_score > 0 else score,
		"level": final_level if final_level > 0 else level,
		"date": Time.get_datetime_string_from_system()
	})
	data.sort_custom(func(a, b): return int(a.get("score", 0)) > int(b.get("score", 0)))
	while data.size() > 10:
		data.pop_back()
	_save_leaderboard(data)


func _toggle_audio() -> void:
	muted = not muted
	_show_main_menu()


func _audio_button_path() -> String:
	return UI_ROOT + ("AudioBtn_off.png" if muted else "AudioBtn.png")


func _trophy_path(value: int) -> String:
	if value >= 600:
		return UI_ROOT + "GoldTrophy.png"
	if value >= 300:
		return UI_ROOT + "SilverTrophy.png"
	if value >= 100:
		return UI_ROOT + "BronzeTrophy.png"
	return ""


func _make_frog_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	_add_animation(frames, "idle_front", _sequence_paths(FROG_ROOT + "Idle/", "idle", 20), 12.0, true)
	_add_animation(frames, "idle_to_jump_front", _sequence_paths(FROG_ROOT + "IdleToJump/", "Moving", 20), 24.0, false)
	_add_animation(frames, "idle_side", _sequence_paths(FROG_ROOT + "SV_Idle/", "SV_Idle", 20), 12.0, true)
	_add_animation(frames, "sv_idle_to_jump", _sequence_paths(FROG_ROOT + "SV_IdleToJump/", "SV_IdleToJump", 10), 20.0, false)
	_add_animation(frames, "sv_jump", [FROG_ROOT + "SV_Jump/SV_Jump_0.png"], 1.0, false)
	_add_animation(frames, "sv_jump_to_idle", _sequence_paths(FROG_ROOT + "SV_JumpToIdle/", "SV_JumpToIdle", 10), 20.0, false)
	return frames


func _add_animation(frames: SpriteFrames, anim_name: String, paths: Array, fps: float, loop: bool) -> void:
	frames.add_animation(anim_name)
	frames.set_animation_speed(anim_name, fps)
	frames.set_animation_loop(anim_name, loop)
	for path in paths:
		var texture := load(String(path)) as Texture2D
		if texture != null:
			frames.add_frame(anim_name, texture)


func _sequence_paths(folder: String, prefix: String, count: int) -> Array:
	var paths := []
	for i in range(count):
		paths.append("%s%s_%02d.png" % [folder, prefix, i])
	return paths


func _row_y(row: int) -> float:
	return BOARD_TOP + float(ROWS - 1 - row) * CELL + CELL * 0.5


func _cell_center(col: int, row: int) -> Vector2:
	return Vector2(BOARD_LEFT + CELL * 0.5 + float(col) * CELL, _row_y(row))


func _add_texture_rect(parent: Node, path: String, rect: Rect2, stretch_mode: int) -> TextureRect:
	var texture := load(path) as Texture2D
	var node := TextureRect.new()
	node.texture = texture
	node.position = rect.position
	node.size = rect.size
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = stretch_mode
	parent.add_child(node)
	return node


func _add_sprite(parent: Node, path: String, center: Vector2, max_size: Vector2, z: int) -> Sprite2D:
	var texture := load(path) as Texture2D
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.position = center
	sprite.z_index = z
	if texture != null:
		var scale_factor: float = min(max_size.x / float(texture.get_width()), max_size.y / float(texture.get_height()))
		sprite.scale = Vector2(scale_factor, scale_factor)
	parent.add_child(sprite)
	return sprite


func _add_stretched_sprite(parent: Node, path: String, center: Vector2, size: Vector2, z: int) -> Sprite2D:
	var texture := load(path) as Texture2D
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.position = center
	sprite.z_index = z
	if texture != null:
		sprite.scale = Vector2(size.x / float(texture.get_width()), size.y / float(texture.get_height()))
	parent.add_child(sprite)
	return sprite


func _make_texture_button(parent: Node, path: String, center: Vector2, max_size: Vector2, callback: Callable, label_text: String) -> TextureButton:
	var texture := load(path) as Texture2D
	var button := TextureButton.new()
	button.texture_normal = texture
	button.texture_pressed = texture
	button.texture_hover = texture
	button.focus_mode = Control.FOCUS_NONE
	if texture != null:
		var scale_factor: float = min(max_size.x / float(texture.get_width()), max_size.y / float(texture.get_height()))
		button.scale = Vector2(scale_factor, scale_factor)
		button.position = center - Vector2(texture.get_width(), texture.get_height()) * scale_factor * 0.5
	if callback.is_valid():
		button.pressed.connect(callback)
	parent.add_child(button)

	if label_text != "" and texture != null:
		var label := Label.new()
		label.text = label_text
		label.size = Vector2(texture.get_width(), texture.get_height())
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 44)
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.6))
		label.add_theme_constant_override("shadow_offset_x", 2)
		label.add_theme_constant_override("shadow_offset_y", 2)
		button.add_child(label)

	return button


func _make_label(parent: Node, text: String, center: Vector2, size: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = center - size * 0.5
	label.size = size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	parent.add_child(label)
	return label
