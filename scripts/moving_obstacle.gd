extends Node2D

var speed := 0.0
var direction := 1
var kind := "car"
var lane_row := 0
var wrap_left := -180.0
var wrap_right := 900.0
var half_size := Vector2(48.0, 24.0)
var last_motion := Vector2.ZERO

var _sprite: AnimatedSprite2D


func setup(frame_paths: Array, fps: float, target_size: Vector2, obstacle_speed: float, move_direction: int, obstacle_kind: String, row: int, left_limit: float, right_limit: float) -> void:
	speed = obstacle_speed
	direction = 1 if move_direction >= 0 else -1
	kind = obstacle_kind
	lane_row = row
	wrap_left = left_limit
	wrap_right = right_limit

	if _sprite == null:
		_sprite = AnimatedSprite2D.new()
		add_child(_sprite)

	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	frames.add_animation("move")
	frames.set_animation_loop("move", true)
	frames.set_animation_speed("move", fps)

	var first_texture: Texture2D = null
	for frame_path in frame_paths:
		var texture := load(String(frame_path)) as Texture2D
		if texture == null:
			continue
		if first_texture == null:
			first_texture = texture
		frames.add_frame("move", texture)

	if first_texture == null:
		return

	_sprite.sprite_frames = frames
	_sprite.animation = "move"
	_sprite.flip_h = kind == "car" and direction < 0
	_sprite.play()

	var scale_factor: float = min(target_size.x / float(first_texture.get_width()), target_size.y / float(first_texture.get_height()))
	_sprite.scale = Vector2(scale_factor, scale_factor)

	if kind == "log":
		half_size = Vector2(target_size.x * 0.48, target_size.y * 0.46)
	else:
		half_size = Vector2(first_texture.get_width(), first_texture.get_height()) * scale_factor * 0.40


func _process(delta: float) -> void:
	last_motion = Vector2(speed * float(direction) * delta, 0.0)
	position += last_motion

	if direction > 0 and position.x > wrap_right:
		position.x = wrap_left
	elif direction < 0 and position.x < wrap_left:
		position.x = wrap_right


func game_rect() -> Rect2:
	return Rect2(global_position - half_size, half_size * 2.0)
