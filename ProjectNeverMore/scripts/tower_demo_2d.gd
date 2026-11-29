extends Node2D

## A small 2D, grid-based magic-tower room used as the project's first playable slice.

const GRID_SIZE := 9
const MIN_CELL := 1
const MAX_CELL := 7
const TILE_SIZE := 72.0
const BOARD_ORIGIN := Vector2(72.0, 78.0)

const COLOR_BACKGROUND := Color("0b1420")
const COLOR_FLOOR_A := Color("182638")
const COLOR_FLOOR_B := Color("203247")
const COLOR_WALL := Color("344454")
const COLOR_WALL_DARK := Color("101b29")
const COLOR_GOLD := Color("d7a94e")
const COLOR_PLAYER := Color("53d9d0")
const COLOR_ENEMY := Color("ce5867")
const COLOR_GLOW := Color("5de6f3")

var player_cell := Vector2i(1, 1)
var enemy_cell := Vector2i(5, 4)
var chest_cell := Vector2i(2, 6)
var stairs_cell := Vector2i(7, 7)
var blocked_cells: Array[Vector2i] = [Vector2i(3, 3), Vector2i(4, 3), Vector2i(5, 6)]

var player_hp := 100
var player_max_hp := 100
var player_attack := 28
var player_defense := 9
var enemy_hp := 82
var enemy_max_hp := 82
var enemy_attack := 17
var enemy_defense := 8
var turn_count := 0
var chest_opened := false
var enemy_defeated := false
var game_won := false

var player_sprite: AnimatedSprite2D
var enemy_sprite: AnimatedSprite2D
var stats_label: Label
var message_label: Label


func _ready() -> void:
	_make_hud()
	_make_character_sprites()
	_update_hud()
	message_label.text = "找到通往下一层的阶梯。击败守关石像人后即可离开。"
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if game_won or player_hp <= 0:
		if key_event.keycode == KEY_R:
			get_tree().reload_current_scene()
		return

	var direction := Vector2i.ZERO
	match key_event.keycode:
		KEY_UP, KEY_W:
			direction = Vector2i(0, -1)
		KEY_DOWN, KEY_S:
			direction = Vector2i(0, 1)
		KEY_LEFT, KEY_A:
			direction = Vector2i(-1, 0)
		KEY_RIGHT, KEY_D:
			direction = Vector2i(1, 0)
		KEY_E, KEY_SPACE:
			_interact()
			return
		KEY_ESCAPE:
			get_tree().quit()
			return

	if direction != Vector2i.ZERO:
		_move_player(direction)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), COLOR_BACKGROUND)
	_draw_room()
	_draw_stairs()
	if not chest_opened:
		_draw_chest()
	if not enemy_defeated:
		_draw_enemy()
	_draw_player()


func _draw_room() -> void:
	for y in range(GRID_SIZE):
		for x in range(GRID_SIZE):
			var cell := Vector2i(x, y)
			var rect := Rect2(BOARD_ORIGIN + Vector2(x, y) * TILE_SIZE, Vector2.ONE * TILE_SIZE)
			var tile_color := COLOR_FLOOR_A if (x + y) % 2 == 0 else COLOR_FLOOR_B
			if x == 0 or y == 0 or x == GRID_SIZE - 1 or y == GRID_SIZE - 1:
				tile_color = COLOR_WALL
			draw_rect(rect, tile_color)
			draw_rect(rect, Color(COLOR_GOLD, 0.15), false, 1.0)
			if blocked_cells.has(cell):
				_draw_pillar(rect)

	# Inner gold inlay frames the walkable area.
	var inset := BOARD_ORIGIN + Vector2(MIN_CELL, MIN_CELL) * TILE_SIZE
	var board_size := Vector2(MAX_CELL - MIN_CELL + 1, MAX_CELL - MIN_CELL + 1) * TILE_SIZE
	draw_rect(Rect2(inset + Vector2(5, 5), board_size - Vector2(10, 10)), Color(COLOR_GOLD, 0.28), false, 2.0, true)
	draw_line(inset + Vector2(0, 8), inset + Vector2(board_size.x, 8), Color(COLOR_GOLD, 0.55), 2.0)
	draw_line(inset + Vector2(0, board_size.y - 8), inset + Vector2(board_size.x, board_size.y - 8), Color(COLOR_GOLD, 0.55), 2.0)


func _draw_pillar(rect: Rect2) -> void:
	draw_rect(Rect2(rect.position + Vector2(8, 8), rect.size - Vector2(16, 16)), COLOR_GOLD)
	draw_rect(Rect2(rect.position + Vector2(14, 10), rect.size - Vector2(28, 20)), COLOR_WALL_DARK)
	draw_rect(Rect2(rect.position + Vector2(18, 15), rect.size - Vector2(36, 30)), Color("263547"))
	draw_line(rect.position + Vector2(17, 19), rect.position + Vector2(rect.size.x - 17, 19), Color("53657a"), 2.0)


func _draw_player() -> void:
	var center := _cell_center(player_cell)
	if is_instance_valid(player_sprite):
		center = player_sprite.position
	draw_string(ThemeDB.fallback_font, center + Vector2(-34, -34), "贾斯汀", HORIZONTAL_ALIGNMENT_CENTER, 68, 14, Color("b5fff3"))


func _draw_enemy() -> void:
	var center := _cell_center(enemy_cell)
	draw_string(ThemeDB.fallback_font, center + Vector2(-45, -48), "守关石像人", HORIZONTAL_ALIGNMENT_CENTER, 90, 14, Color("ffccd2"))

	var bar_rect := Rect2(center + Vector2(-31, -38), Vector2(62, 8))
	draw_rect(bar_rect, COLOR_WALL_DARK)
	var health_ratio := clampf(float(enemy_hp) / float(enemy_max_hp), 0.0, 1.0)
	draw_rect(Rect2(bar_rect.position, Vector2(bar_rect.size.x * health_ratio, bar_rect.size.y)), Color("e76572"))
	draw_rect(bar_rect, Color("f1c4c7"), false, 1.0)


func _draw_chest() -> void:
	var center := _cell_center(chest_cell)
	draw_circle(center + Vector2(0, 18), 20, Color(0.0, 0.0, 0.0, 0.25))
	draw_rect(Rect2(center + Vector2(-23, -1), Vector2(46, 28)), Color("754c32"))
	draw_rect(Rect2(center + Vector2(-25, -9), Vector2(50, 14)), COLOR_GOLD)
	draw_rect(Rect2(center + Vector2(-4, -4), Vector2(8, 14)), Color("fff0b5"))
	draw_string(ThemeDB.fallback_font, center + Vector2(-31, -30), "補給箱", HORIZONTAL_ALIGNMENT_CENTER, 62, 14, Color("ffe2a3"))


func _draw_stairs() -> void:
	var center := _cell_center(stairs_cell)
	var sigil_color := COLOR_GLOW if enemy_defeated else COLOR_WALL_DARK
	for step in range(4):
		var width := 48.0 - step * 6.0
		draw_rect(Rect2(center + Vector2(-width * 0.5, 17.0 - step * 10.0), Vector2(width, 9)), COLOR_WALL)
	draw_rect(Rect2(center + Vector2(-19, -22), Vector2(38, 5)), sigil_color)
	draw_rect(Rect2(center + Vector2(-30, -28), Vector2(60, 60)), Color(COLOR_GLOW, 0.0), false, 2.0)
	draw_string(ThemeDB.fallback_font, center + Vector2(-31, -39), "升層階梯", HORIZONTAL_ALIGNMENT_CENTER, 62, 14, Color("a8eefa"))


func _make_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)

	var title := Label.new()
	title.position = Vector2(770, 72)
	title.size = Vector2(460, 52)
	title.text = "永不复还  /  第一层 · 试炼厅"
	title.add_theme_font_size_override("font_size", 27)
	title.add_theme_color_override("font_color", Color("f2d79d"))
	layer.add_child(title)

	stats_label = Label.new()
	stats_label.position = Vector2(770, 145)
	stats_label.size = Vector2(460, 130)
	stats_label.add_theme_font_size_override("font_size", 19)
	stats_label.add_theme_color_override("font_color", Color("d7e4f1"))
	layer.add_child(stats_label)

	var objective := Label.new()
	objective.position = Vector2(770, 305)
	objective.size = Vector2(450, 120)
	objective.text = "目标\n击败守关石像人，解除阶梯封印。\n靠近补给箱可恢复生命。"
	objective.add_theme_font_size_override("font_size", 18)
	objective.add_theme_color_override("font_color", Color("b9c9db"))
	layer.add_child(objective)

	var controls := Label.new()
	controls.position = Vector2(770, 570)
	controls.size = Vector2(470, 140)
	controls.text = "操作\nWASD / 方向键：移动\nE / 空格：攻击或交互\nR：结束后重新开始"
	controls.add_theme_font_size_override("font_size", 18)
	controls.add_theme_color_override("font_color", Color("c5d3e1"))
	layer.add_child(controls)

	message_label = Label.new()
	message_label.position = Vector2(770, 450)
	message_label.size = Vector2(460, 90)
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.add_theme_font_size_override("font_size", 18)
	message_label.add_theme_color_override("font_color", Color("e8edf5"))
	layer.add_child(message_label)


func _make_character_sprites() -> void:
	player_sprite = _make_walking_sprite(
		"Player_Justin", "res://assets/characters/justin_front_walk.png", Vector2i(48, 48)
	)
	player_sprite.position = _cell_center(player_cell)
	add_child(player_sprite)

	enemy_sprite = _make_walking_sprite(
		"Enemy_StoneGuardian", "res://assets/characters/guardian_front_walk.png", Vector2i(48, 72)
	)
	enemy_sprite.position = _cell_center(enemy_cell) + Vector2(0.0, 8.0)
	add_child(enemy_sprite)


func _make_walking_sprite(node_name: String, texture_path: String, frame_size: Vector2i) -> AnimatedSprite2D:
	var texture := load(texture_path) as Texture2D
	var sprite_frames := SpriteFrames.new()
	sprite_frames.remove_animation("default")
	sprite_frames.add_animation("idle")
	sprite_frames.set_animation_speed("idle", 1.0)
	sprite_frames.set_animation_loop("idle", true)
	sprite_frames.add_animation("walk")
	sprite_frames.set_animation_speed("walk", 10.0)
	sprite_frames.set_animation_loop("walk", true)
	for frame_index in range(4):
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(frame_index * frame_size.x, 0, frame_size.x, frame_size.y)
		sprite_frames.add_frame("walk", atlas)
		if frame_index == 0:
			sprite_frames.add_frame("idle", atlas)
	var sprite := AnimatedSprite2D.new()
	sprite.name = node_name
	sprite.sprite_frames = sprite_frames
	sprite.play("idle")
	return sprite


func _cell_center(cell: Vector2i) -> Vector2:
	return BOARD_ORIGIN + (Vector2(cell) + Vector2(0.5, 0.5)) * TILE_SIZE


func _move_player(direction: Vector2i) -> void:
	var destination := player_cell + direction
	if destination.x < MIN_CELL or destination.x > MAX_CELL or destination.y < MIN_CELL or destination.y > MAX_CELL:
		message_label.text = "石墙挡住了去路。"
		return
	if blocked_cells.has(destination) or (destination == enemy_cell and not enemy_defeated) or (destination == chest_cell and not chest_opened):
		message_label.text = "前方被障碍挡住了。靠近目标后按 E 互动。"
		return

	player_cell = destination
	var tween := create_tween()
	player_sprite.play("walk")
	tween.tween_method(_set_player_position, player_sprite.position, _cell_center(player_cell), 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.finished.connect(_finish_player_move)
	if player_cell == stairs_cell:
		if enemy_defeated:
			_win_game()
		else:
			message_label.text = "阶梯封印尚未解除。先击败守关石像人。"


func _interact() -> void:
	if _distance(player_cell, enemy_cell) == 1 and not enemy_defeated:
		_attack_enemy()
		return
	if not chest_opened and _distance(player_cell, chest_cell) <= 1:
		chest_opened = true
		var restored := mini(24, player_max_hp - player_hp)
		player_hp += restored
		message_label.text = "打开补给箱，恢复 %d 点生命。" % restored
		_update_hud()
		queue_redraw()
		return
	if _distance(player_cell, stairs_cell) <= 1:
		if enemy_defeated:
			_win_game()
		else:
			message_label.text = "阶梯被封印了。击败守关石像人才能继续。"
		return
	message_label.text = "附近没有可交互的目标。"


func _attack_enemy() -> void:
	if enemy_defeated:
		message_label.text = "守关石像人已经倒下，阶梯封印解除了。"
		return
	turn_count += 1
	var dealt := maxi(1, player_attack - enemy_defense)
	enemy_hp = maxi(0, enemy_hp - dealt)
	if enemy_hp == 0:
		enemy_defeated = true
		enemy_sprite.visible = false
		message_label.text = "第 %d 回合：你造成 %d 点伤害，击败守关石像人！阶梯已解锁。" % [turn_count, dealt]
	else:
		var taken := maxi(1, enemy_attack - player_defense)
		player_hp = maxi(0, player_hp - taken)
		if player_hp == 0:
			message_label.text = "第 %d 回合：你造成 %d 点伤害，但被石像人击倒。按 R 重开。" % [turn_count, dealt]
		else:
			message_label.text = "第 %d 回合：你造成 %d 点伤害，石像人反击造成 %d 点伤害。" % [turn_count, dealt, taken]
	_update_hud()
	queue_redraw()


func _distance(first: Vector2i, second: Vector2i) -> int:
	return absi(first.x - second.x) + absi(first.y - second.y)


func _finish_player_move() -> void:
	if is_instance_valid(player_sprite):
		player_sprite.play("idle")
	queue_redraw()


func _set_player_position(value: Vector2) -> void:
	player_sprite.position = value
	queue_redraw()


func _update_hud() -> void:
	if not is_instance_valid(stats_label):
		return
	var enemy_status := "已击败" if enemy_defeated else "%d / %d 生命" % [enemy_hp, enemy_max_hp]
	stats_label.text = "生命  %d / %d\n攻击  %d     防御  %d\n守关石像人  %s\n战斗回合  %d" % [
		player_hp, player_max_hp, player_attack, player_defense, enemy_status, turn_count
	]


func _win_game() -> void:
	game_won = true
	message_label.text = "试炼通过！你踏上通往下一层的阶梯。按 R 再玩一次。"
