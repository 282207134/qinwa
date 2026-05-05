extends Node2D

const MovingObstacle = preload("res://scripts/moving_obstacle.gd")

const SCREEN_SIZE := Vector2(720.0, 1280.0)
const COLS := 9
const VISIBLE_ROWS := 11
const BUFFER_ROWS := 5
const PLAYER_LOCK_SLOT := 4
const CELL := 80.0
const BOARD_TOP := 120.0
const BOARD_LEFT := 0.0
const JUMP_TIME := 0.12
const JUMP_COOLDOWN := 0.10
const SAVE_PATH := "user://leaderboard.json"

const ROW_SAFE := "safe"
const ROW_ROAD := "road"
const ROW_RIVER := "river"

const ASSET_ROOT := "res://Art Assets/"
const ENV_ROOT := ASSET_ROOT + "Other Assets/"
const UI_ROOT := ASSET_ROOT + "UI/"
const FROG_ROOT := ASSET_ROOT + "Frogie/"
const CAR_ROOT := ASSET_ROOT + "Car/"

var game_state := "menu"
var board_root: Node2D
var row_root: Node2D
var obstacle_root: Node2D
var player_node: Node2D
var frog_sprite: AnimatedSprite2D
var hud_layer: CanvasLayer
var score_label: Label
var level_label: Label
var distance_label: Label
var status_label: Label
var lives_box: HBoxContainer

var row_nodes: Dictionary = {}
var row_types: Dictionary = {}
var row_configs: Dictionary = {}
var highest_generated_row := -1
var viewport_bottom_row := 0
var checkpoint_row := 0
var checkpoint_x := 360.0

var cars: Array = []
var logs: Array = []
var score := 0
var level := 1
var lives := 3
var player_row := 0
var player_max_row := 0
var is_jumping := false
var death_lock := false
var next_jump_time := 0.0
var muted := false
var drag_start := Vector2.ZERO
var dragging := false
var final_score := 0
var final_level := 1
var final_distance := 0
var rendered_lives := -1


func _ready() -> void:
	randomize()
	_show_main_menu()


func _process(_delta: float) -> void:
	if game_state != "playing":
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

	_draw_board_shell()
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
			var distance_value := int(item.get("distance", item.get("level", 0)))
			row_text = "%02d. %s 分  %s 行" % [i + 1, str(item.get("score", 0)), distance_value]
		_make_label(layer, row_text, Vector2(360.0, y), Vector2(510.0, 52.0), 28, Color.WHITE)

	_make_texture_button(layer, UI_ROOT + "BackBtn.png", Vector2(130.0, 1135.0), Vector2(120.0, 120.0), Callable(self, "_show_main_menu"), "")


func _show_game_over() -> void:
	game_state = "game_over"
	final_score = score
	final_level = level
	final_distance = player_max_row
	_submit_score()
	_clear_screen()

	var layer := CanvasLayer.new()
	add_child(layer)
	_add_texture_rect(layer, UI_ROOT + "LandingScreenBg.png", Rect2(Vector2.ZERO, SCREEN_SIZE), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_make_label(layer, "本局结束", Vector2(360.0, 185.0), Vector2(440.0, 80.0), 48, Color(0.96, 1.0, 0.83))
	_make_label(layer, "%s 分" % final_score, Vector2(360.0, 305.0), Vector2(420.0, 70.0), 44, Color.WHITE)
	_make_label(layer, "前进 %s 行  阶段 %s" % [final_distance, final_level], Vector2(360.0, 375.0), Vector2(520.0, 55.0), 30, Color(0.88, 0.95, 1.0))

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
	row_root = null
	obstacle_root = null
	player_node = null
	frog_sprite = null
	hud_layer = null
	score_label = null
	level_label = null
	distance_label = null
	status_label = null
	lives_box = null
	row_nodes.clear()
	row_types.clear()
	row_configs.clear()
	cars.clear()
	logs.clear()
	highest_generated_row = -1
	viewport_bottom_row = 0
	is_jumping = false
	death_lock = false
	rendered_lives = -1


func _draw_board_shell() -> void:
	_add_stretched_sprite(board_root, ENV_ROOT + "Bg.png", SCREEN_SIZE * 0.5, SCREEN_SIZE, -10)

	row_root = Node2D.new()
	row_root.name = "Rows"
	row_root.z_index = 0
	board_root.add_child(row_root)

	obstacle_root = Node2D.new()
	obstacle_root.name = "MovingObstacles"
	obstacle_root.z_index = 5
	board_root.add_child(obstacle_root)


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
	level_label = _make_label(hud_layer, "阶段 1", Vector2(360.0, 104.0), Vector2(260.0, 42.0), 24, Color(0.88, 0.96, 1.0))
	distance_label = _make_label(hud_layer, "0 行", Vector2(620.0, 58.0), Vector2(150.0, 54.0), 30, Color.WHITE)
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
	player_row = 0
	player_max_row = 0
	checkpoint_row = 0
	checkpoint_x = _cell_x(4)
	viewport_bottom_row = 0
	highest_generated_row = -1
	next_jump_time = 0.0
	row_nodes.clear()
	row_types.clear()
	row_configs.clear()
	cars.clear()
	logs.clear()
	_generate_rows_until(VISIBLE_ROWS + BUFFER_ROWS)
	_ensure_world_for_player()
	_reset_player_to_checkpoint()
	game_state = "playing"
	if status_label != null:
		status_label.text = "无限模式：向上前进"
	_update_hud()


func _generate_rows_until(max_row: int) -> void:
	while highest_generated_row < max_row:
		highest_generated_row += 1
		_generate_row_data(highest_generated_row)


func _generate_row_data(row: int) -> void:
	if row_types.has(row):
		return

	var row_type := _choose_row_type(row)
	var rng := _rng_for_row(row, 37)
	var stage := _stage_for_row(row)
	var direction := 1 if rng.randf() < 0.5 else -1

	if row_configs.has(row - 1) and row_types.get(row - 1, "") == row_type:
		var previous_config: Dictionary = row_configs[row - 1]
		var previous_direction := int(previous_config.get("direction", 1))
		if rng.randf() < 0.72:
			direction = -previous_direction

	var config: Dictionary = {
		"direction": direction,
		"offset": rng.randf_range(0.0, 260.0),
	}

	if row_type == ROW_ROAD:
		config["car_type"] = rng.randi_range(1, 3)
		config["count"] = min(5, 2 + int(stage / 3))
		config["speed"] = min(320.0, 72.0 + float(stage) * 17.0 + rng.randf_range(-12.0, 18.0))
	elif row_type == ROW_RIVER:
		var count: int = max(2, 4 - int(stage / 5))
		if rng.randf() < 0.28:
			count += 1
		config["count"] = min(4, count)
		config["speed"] = min(190.0, 36.0 + float(stage) * 9.0 + rng.randf_range(-8.0, 12.0))
		config["platform"] = rng.randi_range(0, 3)
	elif row_type == ROW_SAFE:
		config["blockers"] = _build_safe_blockers(row, rng)

	row_types[row] = row_type
	row_configs[row] = config


func _build_safe_blockers(row: int, rng: RandomNumberGenerator) -> Array:
	if row <= 1:
		return []

	var blockers: Array = []
	var occupied: Array = []
	for i in range(COLS):
		occupied.append(false)

	var stage := _stage_for_row(row)
	var blocker_budget: int = min(5, 2 + int(stage / 3))
	var blocker_defs: Array = [
		{
			"path": ENV_ROOT + "Tree.png",
			"cells": 1,
			"size": Vector2(76.0, 104.0),
			"y": -18.0,
			"weight": 24,
		},
		{
			"path": ENV_ROOT + "Bush.png",
			"cells": 1,
			"size": Vector2(76.0, 66.0),
			"y": 4.0,
			"weight": 16,
		},
		{
			"path": ENV_ROOT + "Fence.png",
			"cells": 2,
			"size": Vector2(144.0, 42.0),
			"y": 14.0,
			"weight": 18,
		},
		{
			"path": ENV_ROOT + "Wall.png",
			"cells": 2,
			"size": Vector2(148.0, 46.0),
			"y": 11.0,
			"weight": 14,
		},
		{
			"path": ENV_ROOT + "Building01.png",
			"cells": 2,
			"size": Vector2(132.0, 168.0),
			"y": -48.0,
			"weight": 9,
		},
		{
			"path": ENV_ROOT + "Building02.png",
			"cells": 3,
			"size": Vector2(190.0, 168.0),
			"y": -48.0,
			"weight": 7,
		},
	]

	var attempts := blocker_budget * 8
	while blockers.size() < blocker_budget and attempts > 0:
		attempts -= 1
		var def: Dictionary = _weighted_blocker_def(blocker_defs, rng)
		var cells := int(def.get("cells", 1))
		var max_col := COLS - cells
		if max_col < 0:
			continue

		var col := rng.randi_range(0, max_col)
		if _blocker_overlaps(occupied, col, cells):
			continue
		if _open_cell_count_after(occupied, col, cells) < 4:
			continue

		var blocker := {
			"path": String(def.get("path", "")),
			"col": col,
			"cells": cells,
			"size": def.get("size", Vector2(80.0, 80.0)),
			"y": float(def.get("y", 0.0)),
		}
		blockers.append(blocker)
		for i in range(col, col + cells):
			occupied[i] = true

	return blockers


func _weighted_blocker_def(defs: Array, rng: RandomNumberGenerator) -> Dictionary:
	var total_weight := 0
	for def in defs:
		total_weight += int(def.get("weight", 1))

	var pick := rng.randi_range(1, max(1, total_weight))
	var cursor := 0
	for def in defs:
		cursor += int(def.get("weight", 1))
		if pick <= cursor:
			return def
	return defs[0]


func _blocker_overlaps(occupied: Array, col: int, cells: int) -> bool:
	for i in range(col, col + cells):
		if bool(occupied[i]):
			return true
	return false


func _open_cell_count_after(occupied: Array, col: int, cells: int) -> int:
	var open_count := 0
	for i in range(COLS):
		var would_block := i >= col and i < col + cells
		if not bool(occupied[i]) and not would_block:
			open_count += 1
	return open_count


func _choose_row_type(row: int) -> String:
	if row <= 1:
		return ROW_SAFE
	if row % 9 == 0:
		return ROW_SAFE

	var previous_type := _row_type(row - 1)
	var hazard_streak := _hazard_streak_before(row)
	var same_streak := _same_streak_before(row, previous_type)
	var rng := _rng_for_row(row, 91)

	if hazard_streak >= 5:
		return ROW_SAFE
	if previous_type == ROW_SAFE:
		return ROW_ROAD if rng.randf() < 0.56 else ROW_RIVER
	if same_streak >= 3:
		if rng.randf() < 0.72:
			return ROW_RIVER if previous_type == ROW_ROAD else ROW_ROAD
		return ROW_SAFE

	var roll := rng.randf()
	if roll < 0.16:
		return ROW_SAFE
	if roll < 0.60:
		return previous_type
	return ROW_RIVER if previous_type == ROW_ROAD else ROW_ROAD


func _hazard_streak_before(row: int) -> int:
	var count := 0
	for i in range(row - 1, -1, -1):
		if _row_type(i) == ROW_SAFE:
			break
		count += 1
	return count


func _same_streak_before(row: int, row_type: String) -> int:
	var count := 0
	for i in range(row - 1, -1, -1):
		if _row_type(i) != row_type:
			break
		count += 1
	return count


func _rng_for_row(row: int, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(row * 928371 + salt * 7919 + 17)
	return rng


func _ensure_world_for_player() -> void:
	viewport_bottom_row = max(0, player_row - PLAYER_LOCK_SLOT)
	var min_row: int = max(0, viewport_bottom_row - 2)
	var max_row := viewport_bottom_row + VISIBLE_ROWS + BUFFER_ROWS
	_generate_rows_until(max_row)

	for row in range(min_row, max_row + 1):
		if not row_nodes.has(row):
			_create_row(row)

	_sync_world_positions()
	_cleanup_generated_content(min_row, max_row)


func _create_row(row: int) -> void:
	if row_nodes.has(row) or row_root == null:
		return

	var row_type := _row_type(row)
	var row_node := Node2D.new()
	row_node.name = "Row_%03d_%s" % [row, row_type]
	row_node.position.y = _row_y(row)
	row_root.add_child(row_node)
	row_nodes[row] = row_node

	var texture_path := ENV_ROOT + "Floor.png"
	if row_type == ROW_ROAD:
		texture_path = ENV_ROOT + "Street.png"
	elif row_type == ROW_RIVER:
		texture_path = ENV_ROOT + "Water.png"

	_add_stretched_sprite(row_node, texture_path, Vector2(360.0, 0.0), Vector2(720.0, CELL), 0)
	_decorate_row(row_node, row, row_type)

	if row_type == ROW_ROAD:
		_spawn_road_obstacles(row)
	elif row_type == ROW_RIVER:
		_spawn_river_platforms(row)


func _decorate_row(row_node: Node2D, row: int, row_type: String) -> void:
	var rng := _rng_for_row(row, 173)
	if row_type == ROW_SAFE:
		if row == 0:
			_add_sprite(row_node, ENV_ROOT + "Bush.png", Vector2(92.0, 0.0), Vector2(86.0, 70.0), 1)
			_add_sprite(row_node, ENV_ROOT + "Fence.png", Vector2(628.0, 0.0), Vector2(110.0, 54.0), 1)
			return

		var config: Dictionary = row_configs.get(row, {})
		var blockers: Array = config.get("blockers", [])
		for blocker_value in blockers:
			var blocker: Dictionary = blocker_value
			var col := int(blocker.get("col", 0))
			var cells := int(blocker.get("cells", 1))
			var blocker_center := Vector2(_blocker_center_x(col, cells), float(blocker.get("y", 0.0)))
			_add_sprite(row_node, String(blocker.get("path", "")), blocker_center, blocker.get("size", Vector2(80.0, 80.0)), 3)

		var decor_paths: Array = [
			ENV_ROOT + "accs02.png",
			ENV_ROOT + "accs03.png",
			ENV_ROOT + "accs04.png",
		]
		var decor_count := rng.randi_range(1, 3)
		for i in range(decor_count):
			var path := String(decor_paths[rng.randi_range(0, decor_paths.size() - 1)])
			var decor_col := _random_open_col(row, rng)
			var x := _cell_x(decor_col) + rng.randf_range(-12.0, 12.0)
			var y := rng.randf_range(-12.0, 12.0)
			var size := rng.randf_range(42.0, 78.0)
			_add_sprite(row_node, path, Vector2(x, y), Vector2(size, size), 1)
	elif row_type == ROW_RIVER:
		if rng.randf() < 0.6:
			_add_sprite(row_node, ENV_ROOT + "accs05.png", Vector2(360.0, -34.0), Vector2(620.0, 26.0), 1)


func _spawn_road_obstacles(row: int) -> void:
	if obstacle_root == null:
		return
	var config: Dictionary = row_configs.get(row, {})
	var direction := int(config.get("direction", 1))
	var car_type := int(config.get("car_type", 1))
	var count := int(config.get("count", 2))
	var speed := float(config.get("speed", 80.0))
	var phase_offset := float(config.get("offset", 0.0))
	var car_paths := _sequence_paths(CAR_ROOT + "Car%02d/" % car_type, "CarMoving", 20)
	var spacing := (SCREEN_SIZE.x + 360.0) / float(count)

	for i in range(count):
		var car := MovingObstacle.new()
		obstacle_root.add_child(car)
		car.setup(car_paths, 15.0, Vector2(122.0, 74.0), speed, direction, "car", row, -180.0, SCREEN_SIZE.x + 180.0)
		var phase := fmod(phase_offset + float(i) * spacing, SCREEN_SIZE.x + 320.0)
		var x := -160.0 + phase if direction > 0 else SCREEN_SIZE.x + 160.0 - phase
		car.position = Vector2(x, _row_y(row))
		cars.append(car)


func _spawn_river_platforms(row: int) -> void:
	if obstacle_root == null:
		return
	var config: Dictionary = row_configs.get(row, {})
	var direction := int(config.get("direction", 1))
	var count := int(config.get("count", 3))
	var speed := float(config.get("speed", 45.0))
	var phase_offset := float(config.get("offset", 0.0))
	var platform := int(config.get("platform", 0))
	var platform_path := ENV_ROOT + "Wood%02d.png" % clamp(platform + 1, 1, 3)
	var target_size := Vector2(188.0, 68.0)

	if platform == 3:
		platform_path = ENV_ROOT + "accs01.png"
		target_size = Vector2(132.0, 66.0)
		count = max(count, 4)

	var spacing := (SCREEN_SIZE.x + 410.0) / float(count)
	for i in range(count):
		var log_node := MovingObstacle.new()
		obstacle_root.add_child(log_node)
		log_node.setup([platform_path], 1.0, target_size, speed, direction, "log", row, -220.0, SCREEN_SIZE.x + 220.0)
		var phase := fmod(phase_offset + float(i) * spacing, SCREEN_SIZE.x + 390.0)
		var x := -190.0 + phase if direction > 0 else SCREEN_SIZE.x + 190.0 - phase
		log_node.position = Vector2(x, _row_y(row))
		logs.append(log_node)


func _cleanup_generated_content(min_row: int, max_row: int) -> void:
	for key in row_nodes.keys():
		var row := int(key)
		if row < min_row or row > max_row:
			var node: Node = row_nodes[row]
			if is_instance_valid(node):
				node.queue_free()
			row_nodes.erase(row)

	cars = _cleanup_obstacles(cars, min_row, max_row)
	logs = _cleanup_obstacles(logs, min_row, max_row)


func _cleanup_obstacles(items: Array, min_row: int, max_row: int) -> Array:
	var kept: Array = []
	for item in items:
		if not is_instance_valid(item):
			continue
		if item.lane_row < min_row or item.lane_row > max_row:
			item.queue_free()
		else:
			kept.append(item)
	return kept


func _sync_world_positions() -> void:
	for key in row_nodes.keys():
		var row := int(key)
		var node: Node2D = row_nodes[row]
		if is_instance_valid(node):
			node.position.y = _row_y(row)

	for car in cars:
		if is_instance_valid(car):
			car.position.y = _row_y(car.lane_row)
	for log_node in logs:
		if is_instance_valid(log_node):
			log_node.position.y = _row_y(log_node.lane_row)
	if player_node != null:
		player_node.position.y = _row_y(player_row)


func _stage_for_row(row: int) -> int:
	return max(1, int(row / 12) + 1)


func _row_type(row: int) -> String:
	return String(row_types.get(row, ROW_SAFE))


func _blocker_center_x(col: int, cells: int) -> float:
	return BOARD_LEFT + float(col) * CELL + float(cells) * CELL * 0.5


func _col_from_x(x_pos: float) -> int:
	return int(round((x_pos - CELL * 0.5) / CELL))


func _is_blocked_cell(row: int, col: int) -> bool:
	if _row_type(row) != ROW_SAFE:
		return false
	var config: Dictionary = row_configs.get(row, {})
	var blockers: Array = config.get("blockers", [])
	for blocker_value in blockers:
		var blocker: Dictionary = blocker_value
		var start_col := int(blocker.get("col", 0))
		var cells := int(blocker.get("cells", 1))
		if col >= start_col and col < start_col + cells:
			return true
	return false


func _random_open_col(row: int, rng: RandomNumberGenerator) -> int:
	for i in range(16):
		var col := rng.randi_range(0, COLS - 1)
		if not _is_blocked_cell(row, col):
			return col
	return 4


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

	if target_row < 0:
		return
	if target_x < BOARD_LEFT + CELL * 0.45 or target_x > BOARD_LEFT + float(COLS) * CELL - CELL * 0.45:
		return

	_generate_rows_until(target_row + BUFFER_ROWS)
	var target_col := _col_from_x(target_x)
	if _is_blocked_cell(target_row, target_col):
		if status_label != null:
			status_label.text = "被障碍挡住"
		return

	is_jumping = true
	_play_jump_animation(target_row)

	var target_position := Vector2(target_x, _row_y(target_row))
	var tween := create_tween()
	tween.tween_property(player_node, "position", target_position, JUMP_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tween.finished

	player_row = target_row
	if target_row > player_max_row:
		score += _score_for_row(target_row)
		player_max_row = target_row
		level = _stage_for_row(player_max_row)

	_ensure_world_for_player()
	is_jumping = false
	_set_frog_idle()
	_after_landing()


func _score_for_row(row: int) -> int:
	var row_type := _row_type(row)
	if row_type == ROW_ROAD or row_type == ROW_RIVER:
		return 15
	return 10


func _after_landing() -> void:
	if game_state != "playing" or death_lock:
		return

	if _is_river_row(player_row) and _platform_under_player() == null:
		_lose_life("water")
		return

	if _is_safe_row(player_row):
		checkpoint_row = player_row
		checkpoint_x = clamp(player_node.position.x, BOARD_LEFT + CELL * 0.5, BOARD_LEFT + float(COLS) * CELL - CELL * 0.5)
		if status_label != null and player_row > 0:
			status_label.text = "安全带已记录"

	_check_car_collision()


func _lose_life(reason: String) -> void:
	if game_state != "playing" or death_lock:
		return
	death_lock = true
	lives -= 1
	if status_label != null:
		match reason:
			"car":
				status_label.text = "被车撞到"
			"water":
				status_label.text = "落水"
			"edge":
				status_label.text = "被水流带出边界"
			_:
				status_label.text = "生命 -1"
	_update_hud()

	if lives <= 0:
		_show_game_over()
		return

	await get_tree().create_timer(0.25).timeout
	_reset_player_to_checkpoint()
	_update_hud()


func _reset_player_to_checkpoint() -> void:
	player_row = checkpoint_row
	viewport_bottom_row = max(0, player_row - PLAYER_LOCK_SLOT)
	_ensure_world_for_player()
	if player_node != null:
		player_node.position = Vector2(checkpoint_x, _row_y(player_row))
	is_jumping = false
	death_lock = false
	_set_frog_idle()
	if status_label != null:
		status_label.text = "从最近安全带继续"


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


func _is_safe_row(row: int) -> bool:
	return _row_type(row) == ROW_SAFE


func _is_river_row(row: int) -> bool:
	return _row_type(row) == ROW_RIVER


func _is_road_row(row: int) -> bool:
	return _row_type(row) == ROW_ROAD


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
	if _is_river_row(player_row) or _row_type(target_row) == ROW_RIVER:
		frog_sprite.animation = "sv_idle_to_jump"
	else:
		frog_sprite.animation = "idle_to_jump_front"
	frog_sprite.play()


func _update_hud() -> void:
	if score_label != null:
		score_label.text = "%s 分" % score
	if level_label != null:
		level_label.text = "阶段 %s" % level
	if distance_label != null:
		distance_label.text = "%s 行" % player_max_row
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
		"distance": final_distance if final_distance > 0 else player_max_row,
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
	var screen_row := row - viewport_bottom_row
	return BOARD_TOP + float(VISIBLE_ROWS - 1 - screen_row) * CELL + CELL * 0.5


func _cell_x(col: int) -> float:
	return BOARD_LEFT + CELL * 0.5 + float(col) * CELL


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
