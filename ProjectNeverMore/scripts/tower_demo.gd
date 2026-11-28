extends Node3D

## A small, self-contained 3D magic-tower room used as the project's first playable slice.

const GRID_SIZE := 9
const MIN_CELL := 1
const MAX_CELL := 7
const TILE_SIZE := 1.0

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

var player_visual: Node3D
var enemy_visual: Node3D
var chest_visual: Node3D
var stairs_glow: MeshInstance3D
var stats_label: Label
var message_label: Label

var mat_floor_a: StandardMaterial3D
var mat_floor_b: StandardMaterial3D
var mat_stone: StandardMaterial3D
var mat_dark_stone: StandardMaterial3D
var mat_gold: StandardMaterial3D
var mat_player: StandardMaterial3D
var mat_enemy: StandardMaterial3D
var mat_glow: StandardMaterial3D


func _ready() -> void:
	_make_materials()
	_make_lighting()
	_make_room()
	_make_player()
	_make_enemy()
	_make_chest()
	_make_stairs()
	_make_hud()
	_update_hud()
	message_label.text = "找到通往下一层的阶梯。击败守关魔像后即可离开。"

	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 12.6
		camera.look_at(Vector3(4.0, 0.0, 4.0), Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if game_won:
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


func _make_materials() -> void:
	mat_floor_a = _material(Color("182638"), 0.12, 0.82)
	mat_floor_b = _material(Color("203247"), 0.12, 0.78)
	mat_stone = _material(Color("344454"), 0.18, 0.72)
	mat_dark_stone = _material(Color("101b29"), 0.24, 0.68)
	mat_gold = _material(Color("d7a94e"), 0.62, 0.32)
	mat_player = _material(Color("53d9d0"), 0.24, 0.28, Color("22b7b1"))
	mat_enemy = _material(Color("ce5867"), 0.26, 0.34, Color("a52c45"))
	mat_glow = _material(Color("5de6f3"), 0.18, 0.24, Color("38d7e9"))


func _material(color: Color, metallic: float, roughness: float, emission := Color.BLACK) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.metallic = metallic
	result.roughness = roughness
	if emission != Color.BLACK:
		result.emission_enabled = true
		result.emission = emission
		result.emission_energy_multiplier = 0.7
	return result


func _make_lighting() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("0b1420")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("8298b2")
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = environment
	add_child(world)

	var key_light := DirectionalLight3D.new()
	key_light.name = "MoonlitKeyLight"
	key_light.rotation_degrees = Vector3(-52.0, -34.0, 0.0)
	key_light.light_color = Color("c5d6ee")
	key_light.light_energy = 1.15
	key_light.shadow_enabled = true
	add_child(key_light)

	var warm_light := OmniLight3D.new()
	warm_light.name = "TorchLight"
	warm_light.position = Vector3(1.0, 2.2, 1.0)
	warm_light.light_color = Color("ffbd71")
	warm_light.light_energy = 1.4
	warm_light.omni_range = 7.0
	warm_light.shadow_enabled = false
	add_child(warm_light)


func _make_room() -> void:
	var floor_root := Node3D.new()
	floor_root.name = "Room"
	add_child(floor_root)

	for z in range(GRID_SIZE):
		for x in range(GRID_SIZE):
			var tile_material := mat_floor_a if (x + z) % 2 == 0 else mat_floor_b
			_add_box(floor_root, "Floor_%d_%d" % [x, z], Vector3(0.98, 0.18, 0.98), Vector3(x, -0.12, z), tile_material)

	# Low perimeter blocks frame the board without hiding the player's destination cells.
	for i in range(GRID_SIZE):
		_add_box(floor_root, "NorthWall_%d" % i, Vector3(1.0, 0.82, 0.55), Vector3(i, 0.38, 0.0), mat_stone)
		_add_box(floor_root, "SouthWall_%d" % i, Vector3(1.0, 0.82, 0.55), Vector3(i, 0.38, 8.0), mat_stone)
		if i > 0 and i < GRID_SIZE - 1:
			_add_box(floor_root, "WestWall_%d" % i, Vector3(0.55, 0.82, 1.0), Vector3(0.0, 0.38, i), mat_stone)
			_add_box(floor_root, "EastWall_%d" % i, Vector3(0.55, 0.82, 1.0), Vector3(8.0, 0.38, i), mat_stone)

	for cell in blocked_cells:
		_add_pillar(floor_root, cell)

	# Gold inlay lines make the room read like a deliberate tower chamber.
	_add_box(floor_root, "Inlay_North", Vector3(5.0, 0.025, 0.035), Vector3(4.0, 0.0, 1.0), mat_gold)
	_add_box(floor_root, "Inlay_South", Vector3(5.0, 0.025, 0.035), Vector3(4.0, 0.0, 7.0), mat_gold)
	_add_box(floor_root, "Inlay_West", Vector3(0.035, 0.025, 5.0), Vector3(1.0, 0.0, 4.0), mat_gold)
	_add_box(floor_root, "Inlay_East", Vector3(0.035, 0.025, 5.0), Vector3(7.0, 0.0, 4.0), mat_gold)


func _add_pillar(parent: Node3D, cell: Vector2i) -> void:
	var base := Vector3(cell.x, 0.17, cell.y)
	_add_box(parent, "PillarBase", Vector3(0.82, 0.28, 0.82), base, mat_gold)
	_add_box(parent, "Pillar", Vector3(0.58, 1.1, 0.58), base + Vector3(0.0, 0.67, 0.0), mat_dark_stone)
	_add_box(parent, "PillarCap", Vector3(0.78, 0.2, 0.78), base + Vector3(0.0, 1.32, 0.0), mat_stone)


func _make_player() -> void:
	player_visual = Node3D.new()
	player_visual.name = "Player"
	player_visual.position = _cell_position(player_cell)
	add_child(player_visual)

	_add_capsule(player_visual, "AdventurerBody", 0.24, 0.82, Vector3(0.0, 0.55, 0.0), mat_player)
	_add_sphere(player_visual, "AdventurerHead", 0.19, Vector3(0.0, 1.08, 0.0), _material(Color("d9e9e8"), 0.06, 0.5))
	_add_box(player_visual, "Cloak", Vector3(0.43, 0.48, 0.13), Vector3(0.0, 0.56, 0.21), _material(Color("287a83"), 0.16, 0.55))
	_add_box(player_visual, "Sword", Vector3(0.09, 0.58, 0.09), Vector3(0.35, 0.57, -0.04), mat_gold)
	_add_label3d(player_visual, "HeroName", "贾斯汀", Vector3(0.0, 1.58, 0.0), Color("b5fff3"))


func _make_enemy() -> void:
	enemy_visual = Node3D.new()
	enemy_visual.name = "Enemy_Guardian"
	enemy_visual.position = _cell_position(enemy_cell)
	add_child(enemy_visual)

	_add_capsule(enemy_visual, "GuardianBody", 0.34, 0.95, Vector3(0.0, 0.58, 0.0), mat_enemy)
	_add_sphere(enemy_visual, "GuardianHead", 0.29, Vector3(0.0, 1.22, 0.0), _material(Color("8f344c"), 0.28, 0.35, Color("74243a")))
	_add_box(enemy_visual, "GuardianShoulderL", Vector3(0.28, 0.24, 0.34), Vector3(-0.42, 0.86, 0.0), mat_gold)
	_add_box(enemy_visual, "GuardianShoulderR", Vector3(0.28, 0.24, 0.34), Vector3(0.42, 0.86, 0.0), mat_gold)
	_add_sphere(enemy_visual, "GuardianEyeL", 0.055, Vector3(-0.11, 1.25, -0.24), mat_glow)
	_add_sphere(enemy_visual, "GuardianEyeR", 0.055, Vector3(0.11, 1.25, -0.24), mat_glow)
	_add_label3d(enemy_visual, "EnemyName", "守关魔像", Vector3(0.0, 1.78, 0.0), Color("ffccd2"))
	_make_health_bar(enemy_visual)


func _make_chest() -> void:
	chest_visual = Node3D.new()
	chest_visual.name = "Chest"
	chest_visual.position = _cell_position(chest_cell)
	add_child(chest_visual)
	_add_box(chest_visual, "ChestBase", Vector3(0.58, 0.38, 0.48), Vector3(0.0, 0.25, 0.0), _material(Color("754c32"), 0.18, 0.6))
	_add_box(chest_visual, "ChestLid", Vector3(0.62, 0.16, 0.52), Vector3(0.0, 0.51, 0.0), mat_gold)
	_add_box(chest_visual, "ChestLock", Vector3(0.12, 0.16, 0.06), Vector3(0.0, 0.36, -0.26), mat_glow)
	_add_label3d(chest_visual, "ChestName", "补给箱", Vector3(0.0, 0.85, 0.0), Color("ffe2a3"))


func _make_stairs() -> void:
	var stairs := Node3D.new()
	stairs.name = "ExitStairs"
	stairs.position = _cell_position(stairs_cell)
	add_child(stairs)
	for i in range(4):
		_add_box(stairs, "Step_%d" % i, Vector3(0.78, 0.16, 0.32), Vector3(0.0, 0.08 + i * 0.16, 0.38 - i * 0.18), mat_stone)
	stairs_glow = _add_box(stairs, "ExitSigil", Vector3(0.62, 0.035, 0.08), Vector3(0.0, 0.77, -0.08), mat_dark_stone)
	_add_label3d(stairs, "ExitName", "升层阶梯", Vector3(0.0, 1.1, 0.0), Color("a8eefa"))
	_set_exit_unlocked(false)


func _make_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)

	var top_panel := _make_panel(Vector2(24.0, 22.0), Vector2(410.0, 174.0), layer)
	var top_stack := VBoxContainer.new()
	top_stack.add_theme_constant_override("separation", 8)
	top_panel.add_child(top_stack)

	var title := Label.new()
	title.text = "永不复还  /  第一层 · 试炼厅"
	title.add_theme_font_size_override("font_size", 25)
	title.add_theme_color_override("font_color", Color("f2d79d"))
	top_stack.add_child(title)

	stats_label = Label.new()
	stats_label.add_theme_font_size_override("font_size", 17)
	stats_label.add_theme_color_override("font_color", Color("d7e4f1"))
	top_stack.add_child(stats_label)

	var control_panel := _make_panel(Vector2(24.0, 0.0), Vector2(510.0, 88.0), layer)
	control_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	control_panel.position = Vector2(24.0, -112.0)
	var controls := Label.new()
	controls.text = "WASD / 方向键 移动     E / 空格 交互或攻击\n击败魔像解锁阶梯；通关后按 R 重新开始"
	controls.add_theme_font_size_override("font_size", 16)
	controls.add_theme_color_override("font_color", Color("c5d3e1"))
	control_panel.add_child(controls)

	var message_panel := _make_panel(Vector2(0.0, 24.0), Vector2(430.0, 92.0), layer)
	message_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	message_panel.position = Vector2(-454.0, 24.0)
	message_label = Label.new()
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.add_theme_font_size_override("font_size", 16)
	message_label.add_theme_color_override("font_color", Color("e8edf5"))
	message_panel.add_child(message_label)


func _make_panel(position: Vector2, panel_size: Vector2, parent: Node) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = position
	panel.size = panel_size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.065, 0.1, 0.91)
	style.border_color = Color("b88d4a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 16.0
	style.content_margin_top = 12.0
	style.content_margin_right = 16.0
	style.content_margin_bottom = 12.0
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


func _make_health_bar(parent: Node3D) -> void:
	var background := _add_box(parent, "HealthBarBack", Vector3(0.92, 0.075, 0.055), Vector3(0.0, 1.56, 0.0), mat_dark_stone)
	background.position.z = 0.0
	var fill_material := _material(Color("e76572"), 0.0, 0.35, Color("a83045"))
	var fill := _add_box(parent, "HealthBarFill", Vector3(0.88, 0.042, 0.07), Vector3(0.0, 1.56, -0.025), fill_material)
	fill.name = "HealthBarFill"
	fill.set_meta("base_width", 0.88)
	fill.set_meta("base_x", 0.0)
	_update_enemy_bar()


func _add_box(parent: Node3D, node_name: String, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	mesh.mesh = box
	mesh.position = at
	mesh.material_override = material
	parent.add_child(mesh)
	return mesh


func _add_capsule(parent: Node3D, node_name: String, radius: float, height: float, at: Vector3, material: Material) -> MeshInstance3D:
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = height
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	mesh.mesh = capsule
	mesh.position = at
	mesh.material_override = material
	parent.add_child(mesh)
	return mesh


func _add_sphere(parent: Node3D, node_name: String, radius: float, at: Vector3, material: Material) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	mesh.mesh = sphere
	mesh.position = at
	mesh.material_override = material
	parent.add_child(mesh)
	return mesh


func _add_label3d(parent: Node3D, node_name: String, text_value: String, at: Vector3, color: Color) -> void:
	var label := Label3D.new()
	label.name = node_name
	label.text = text_value
	label.position = at
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 32
	label.outline_size = 5
	label.modulate = color
	label.no_depth_test = true
	parent.add_child(label)


func _cell_position(cell: Vector2i) -> Vector3:
	return Vector3(float(cell.x), 0.0, float(cell.y))


func _move_player(direction: Vector2i) -> void:
	if game_won:
		return
	var destination := player_cell + direction
	if destination.x < MIN_CELL or destination.x > MAX_CELL or destination.y < MIN_CELL or destination.y > MAX_CELL:
		message_label.text = "石墙挡住了去路。"
		return
	if blocked_cells.has(destination) or destination == enemy_cell and not enemy_defeated or destination == chest_cell and not chest_opened:
		message_label.text = "前方被障碍挡住了。靠近目标后按 E 互动。"
		return
	player_cell = destination
	var tween := create_tween()
	tween.tween_property(player_visual, "position", _cell_position(player_cell), 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if player_cell == stairs_cell:
		if enemy_defeated:
			_win_game()
		else:
			message_label.text = "阶梯封印尚未解除。先击败守关魔像。"


func _interact() -> void:
	if _distance(player_cell, enemy_cell) == 1 and not enemy_defeated:
		_attack_enemy()
		return
	if not chest_opened and _distance(player_cell, chest_cell) <= 1:
		chest_opened = true
		chest_visual.visible = false
		var restored := mini(24, player_max_hp - player_hp)
		player_hp += restored
		message_label.text = "打开补给箱，恢复 %d 点生命。" % restored
		_update_hud()
		return
	if _distance(player_cell, stairs_cell) <= 1:
		if enemy_defeated:
			_win_game()
		else:
			message_label.text = "阶梯被封印了。击败守关魔像才能继续。"
		return
	message_label.text = "附近没有可交互的目标。"


func _attack_enemy() -> void:
	if enemy_defeated:
		message_label.text = "守关魔像已经倒下，阶梯封印解除了。"
		return
	turn_count += 1
	var dealt := maxi(1, player_attack - enemy_defense)
	enemy_hp = maxi(0, enemy_hp - dealt)
	if enemy_hp == 0:
		enemy_defeated = true
		enemy_visual.visible = false
		_set_exit_unlocked(true)
		message_label.text = "第 %d 回合：你造成 %d 点伤害，击败守关魔像！阶梯已解锁。" % [turn_count, dealt]
	else:
		var taken := maxi(1, enemy_attack - player_defense)
		player_hp = maxi(0, player_hp - taken)
		if player_hp == 0:
			message_label.text = "第 %d 回合：你造成 %d 点伤害，但被魔像击倒。按 R 重开。" % [turn_count, dealt]
		else:
			message_label.text = "第 %d 回合：你造成 %d 点伤害，魔像反击造成 %d 点伤害。" % [turn_count, dealt, taken]
	_update_enemy_bar()
	_update_hud()


func _distance(first: Vector2i, second: Vector2i) -> int:
	return abs(first.x - second.x) + abs(first.y - second.y)


func _set_exit_unlocked(unlocked: bool) -> void:
	if not is_instance_valid(stairs_glow):
		return
	stairs_glow.material_override = mat_glow if unlocked else mat_dark_stone


func _update_enemy_bar() -> void:
	if not is_instance_valid(enemy_visual):
		return
	var fill := enemy_visual.get_node_or_null("HealthBarFill") as MeshInstance3D
	if fill == null:
		return
	var ratio := float(enemy_hp) / float(enemy_max_hp)
	ratio = clampf(ratio, 0.0, 1.0)
	var base_width: float = fill.get_meta("base_width", 0.88)
	var base_x: float = fill.get_meta("base_x", 0.0)
	var mesh := fill.mesh as BoxMesh
	mesh.size.x = base_width * ratio
	fill.position.x = base_x - (base_width - mesh.size.x) * 0.5


func _update_hud() -> void:
	if not is_instance_valid(stats_label):
		return
	var enemy_status := "已击败"
	if not enemy_defeated:
		enemy_status = "%d / %d 生命" % [enemy_hp, enemy_max_hp]
	stats_label.text = "生命  %d / %d     攻击  %d     防御  %d\n守关魔像  %s     回合  %d" % [
		player_hp, player_max_hp, player_attack, player_defense,
		enemy_status, turn_count
	]
	if player_hp <= 0:
		game_won = true


func _win_game() -> void:
	game_won = true
	message_label.text = "试炼通过！你踏上通往下一层的阶梯。按 R 再玩一次。"
