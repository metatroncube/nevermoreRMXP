extends Node2D
"""A chapter-wide RMXP migration slice. Game objects are resolved through NevermoreDataRepository by legacy ID."""

const SessionScript = preload("res://scripts/runtime/rmxp_game_session.gd")
const BattleUnitScript = preload("res://scripts/battle/battle_unit.gd")
const PROFILE_PATH := "res://data/chapter1_demo_profile.json"
const TILE_SIZE := 32
const QUADRANT_SIZE := 16
const FRAME_WIDTH := 96
const FRAME_SECONDS := 0.18
const PANEL_COLOR := Color("182d2b")
const TEXT_COLOR := Color("e0ead7")
const GOLD_COLOR := Color("e7c977")

var session
var repository
var profile: Dictionary = {}
var visual_maps: Dictionary = {}
var shapes: Array = []
var player_asset := ""
var texture_cache: Dictionary = {}
var current_map_id := 7
var current_map_visual: Dictionary = {}
var current_map_runtime: Dictionary = {}
var current_events: Array = []
var blocked: Dictionary = {}
var enemy_hp_by_key: Dictionary = {}
var defeated_events: Dictionary = {}
var explored_maps: Dictionary = {}
var autorun_checked_map_id := -1
var player_unit: BattleUnit
var player_actor_id := 1
var player_cell := Vector2i(12, 6)
var player_direction := 0
var player_frame := 0
var animation_clock := 0.0
var animation_frame := 0
var debug_no_clip := false
var dialogue_lines: Array = []
var choice_options: Array = []
var text_input_mode := ""
var text_input_value := ""
var status_text := ""
var last_event_source: Dictionary = {}

var map_label: Label
var stats_label: Label
var target_label: Label
var status_label: Label
var dialogue_label: Label
var dialogue_panel: Panel
var controls_label: Label


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not _load_profile():
		return
	session = SessionScript.new()
	add_child(session)
	var start_id := int(profile.get("start_map_id", 7))
	var spawn: Array = profile.get("start_cell", [12, 6])
	var start_cell := Vector2i(int(spawn[0]), int(spawn[1]))
	var init_result: Dictionary = session.initialize(start_id, start_cell)
	if not bool(init_result.get("ok", false)):
		push_error("Chapter data repository failed to initialize: %s" % str(init_result))
		return
	repository = session.repository
	for map_id: int in session.repository.maps_by_id.keys():
		var visual_map: Dictionary = repository.get_visual_map(map_id)
		if not visual_map.is_empty():
			visual_maps[map_id] = visual_map
	shapes = repository.get_autotile_shape_regions()
	if visual_maps.size() != repository.maps_by_id.size():
		push_error("Chapter visual-map data does not match the runtime map index.")
		return
	player_actor_id = int(profile.get("actor_id", 1))
	_setup_player_from_database()
	_load_player_appearance()
	_connect_session()
	_build_hud()
	_on_map_loaded(start_id, session.get_map(start_id))
	_set_status("第一章地图数据已加载。方向键/WASD移动，E互动/攻击，L切换穿墙调试，R重置。")
	_start_map_autorun_if_needed()
	queue_redraw()


func _load_profile() -> bool:
	var profile_file := FileAccess.open(PROFILE_PATH, FileAccess.READ)
	if profile_file == null:
		push_error("Missing chapter runtime profile.")
		return false
	var profile_json: Variant = JSON.parse_string(profile_file.get_as_text())
	if not profile_json is Dictionary:
		push_error("Chapter runtime profile is not a JSON object.")
		return false
	profile = profile_json
	return true


func _setup_player_from_database() -> void:
	var actor_record: Dictionary = repository.get_actor(player_actor_id)
	var fields: Dictionary = actor_record.get("fields", {})
	var actor_name := str(fields.get("@name", "Actor %d" % player_actor_id))
	var start_state: Dictionary = profile.get("runtime_start_state", {})
	player_unit = BattleUnitScript.new()
	player_unit.configure({
		"legacy_id": player_actor_id,
		"name": actor_name,
		"hp": int(start_state.get("hp", 100)),
		"attack": int(start_state.get("attack", 1)),
		"defense": int(start_state.get("defense", 0)),
	})
	player_unit.display_name = actor_name
	session.game_state.party_actor_ids.clear()
	session.game_state.party_actor_ids.append(player_actor_id)
	session.game_state.gold = int(start_state.get("gold", 0))


func _load_player_appearance() -> void:
	var actor: Dictionary = repository.get_actor_asset_reference(player_actor_id)
	if int(actor.get("legacy_actor_id", -1)) == player_actor_id:
		player_asset = str(actor.get("asset_path", ""))


func _connect_session() -> void:
	session.dialogue_requested.connect(_on_dialogue_requested)
	session.choice_requested.connect(_on_choice_requested)
	session.number_input_requested.connect(_on_number_input_requested)
	session.name_input_requested.connect(_on_name_input_requested)
	session.map_transfer_requested.connect(_on_transfer_requested)
	session.map_loaded.connect(_on_map_loaded)
	session.event_result.connect(_on_event_result)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := Panel.new()
	panel.position = Vector2(704, 72)
	panel.size = Vector2(544, 660)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(PANEL_COLOR, 0.97)
	style.border_color = Color("6f9667")
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)
	map_label = _make_label(layer, Vector2(730, 94), Vector2(490, 54), 23, GOLD_COLOR)
	stats_label = _make_label(layer, Vector2(730, 162), Vector2(490, 144), 17, TEXT_COLOR)
	target_label = _make_label(layer, Vector2(730, 322), Vector2(490, 148), 15, Color("c8d8bd"))
	status_label = _make_label(layer, Vector2(730, 492), Vector2(490, 102), 17, TEXT_COLOR)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_label = _make_label(layer, Vector2(730, 616), Vector2(490, 88), 15, Color("b2c4b5"))
	dialogue_panel = Panel.new()
	dialogue_panel.position = Vector2(32, 624)
	dialogue_panel.size = Vector2(640, 112)
	dialogue_panel.visible = false
	layer.add_child(dialogue_panel)
	dialogue_label = _make_label(dialogue_panel, Vector2(14, 12), Vector2(610, 88), 17, Color.WHITE)
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_update_hud()


func _make_label(parent: Node, position: Vector2, size: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = position
	label.size = size
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _process(delta: float) -> void:
	animation_clock += delta
	if animation_clock >= FRAME_SECONDS:
		animation_clock = fmod(animation_clock, FRAME_SECONDS)
		animation_frame += 1
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_R:
		get_tree().reload_current_scene()
		return
	if not choice_options.is_empty():
		if key.keycode >= KEY_1 and key.keycode <= KEY_9:
			var choice := int(key.keycode - KEY_1)
			if choice < choice_options.size():
				choice_options.clear()
				_hide_dialogue()
				_apply_result(session.submit_choice(choice))
		return
	if not dialogue_lines.is_empty():
		if key.keycode in [KEY_E, KEY_SPACE, KEY_ENTER]:
			if dialogue_lines.size() > 1:
				dialogue_lines.pop_front()
				_show_dialogue_lines()
			else:
				dialogue_lines.clear()
				_hide_dialogue()
				_apply_result(session.continue_dialogue())
		return
	if text_input_mode != "":
		_handle_text_input(key)
		return
	if key.keycode == KEY_L:
		debug_no_clip = not debug_no_clip
		_set_status("穿墙调试模式：%s。" % ("开启" if debug_no_clip else "关闭"))
		_update_hud()
		return
	var direction := Vector2i.ZERO
	match key.keycode:
		KEY_UP, KEY_W:
			direction = Vector2i.UP
			player_direction = 3
		KEY_DOWN, KEY_S:
			direction = Vector2i.DOWN
			player_direction = 0
		KEY_LEFT, KEY_A:
			direction = Vector2i.LEFT
			player_direction = 1
		KEY_RIGHT, KEY_D:
			direction = Vector2i.RIGHT
			player_direction = 2
		KEY_E, KEY_SPACE:
			_interact()
			return
	if direction != Vector2i.ZERO:
		_move_player(direction)


func _handle_text_input(key: InputEventKey) -> void:
	if key.keycode == KEY_BACKSPACE:
		text_input_value = text_input_value.left(maxi(0, text_input_value.length() - 1))
	elif key.keycode == KEY_ENTER:
		var result: Dictionary
		if text_input_mode == "number":
			result = session.submit_number_input(int(text_input_value) if text_input_value.is_valid_int() else 0)
		else:
			result = session.submit_name_input(text_input_value)
		text_input_mode = ""
		text_input_value = ""
		_hide_dialogue()
		_apply_result(result)
	elif key.unicode >= 32 and key.unicode <= 126:
		text_input_value += String.chr(key.unicode)
	_show_dialogue_text("输入：%s\nEnter确认，Backspace删除。" % text_input_value)


func _move_player(direction: Vector2i) -> void:
	var destination := player_cell + direction
	var dimensions: Array = current_map_visual.get("size_cells", [20, 15])
	if destination.x < 0 or destination.y < 0 or destination.x >= int(dimensions[0]) or destination.y >= int(dimensions[1]):
		return
	if not debug_no_clip:
		var obstacle := _enemy_at(destination)
		if not obstacle.is_empty():
			_attack_enemy(obstacle)
			return
		if blocked.has(destination):
			if not _auto_interact_at_cell(destination):
				_set_status("此方向不通行。")
			return
		if not _tile_passable(player_cell, direction) or not _tile_passable(destination, -direction):
			if not _auto_interact_at_cell(destination):
				_set_status("此方向不通行。")
			return
	player_cell = destination
	session.game_state.player_cell = player_cell
	player_frame = (player_frame + 1) % 4
	var enter_result: Dictionary = session.on_player_enter_cell(player_cell)
	_apply_result(enter_result)
	if str(enter_result.get("status", "")) == "no_player_touch_event":
		_auto_interact_at_cell(player_cell)
	_update_hud()
	queue_redraw()


func _auto_interact_at_cell(cell: Vector2i) -> bool:
	if session == null:
		return false
	var result: Dictionary = session.interact_at_cell(cell)
	if str(result.get("status", "")) == "no_interactable_event":
		return false
	_apply_result(result)
	return true


func _interact() -> void:
	var enemy := _nearest_enemy()
	if not enemy.is_empty():
		_attack_enemy(enemy)
		return
	_apply_result(session.interact_adjacent())


func _attack_enemy(entity: Dictionary) -> void:
	var enemy_id := int(entity.get("enemy_id", 0))
	var battle_definition: Dictionary = repository.get_enemy_battle_definition(enemy_id)
	if battle_definition.is_empty():
		_set_status("数据库中没有敌人 ID %d。" % enemy_id)
		return
	var key := _event_key(int(entity.get("event_id", 0)))
	var definition: Dictionary = battle_definition.duplicate(true)
	definition["current_hp"] = int(enemy_hp_by_key.get(key, int(definition.get("attributes", {}).get("hp", 1))))
	var enemy := BattleUnitScript.new()
	enemy.configure(definition)
	var damage := maxi(1, player_unit.attack - enemy.defense)
	var dealt := enemy.apply_damage(damage)
	enemy_hp_by_key[key] = enemy.hp
	if enemy.is_defeated():
		defeated_events[key] = true
		enemy_hp_by_key.erase(key)
		_set_status("数据库敌人 %s（ID %d）被击败，造成 %d 伤害。" % [enemy.display_name, enemy_id, dealt])
	else:
		var counter := maxi(1, enemy.attack - player_unit.defense)
		player_unit.apply_damage(counter)
		_set_status("攻击 %s（ID %d），造成 %d；敌人反击 %d。" % [enemy.display_name, enemy_id, dealt, counter])
		if player_unit.is_defeated():
			_set_status("你被击倒了，按 R 重新开始。")
	_update_hud()
	queue_redraw()


func _enemy_at(cell: Vector2i) -> Dictionary:
	for event: Dictionary in current_events:
		if _enemy_id_from_event(event) <= 0:
			continue
		var pos: Array = event.get("position", [])
		if pos.size() < 2 or Vector2i(int(pos[0]), int(pos[1])) != cell:
			continue
		var key := _event_key(int(event.get("event_id", 0)))
		if defeated_events.has(key):
			continue
		return event
	return {}


func _tile_passable(cell: Vector2i, direction: Vector2i) -> bool:
	var layers: Array = current_map_visual.get("layers", [])
	var properties: Dictionary = current_map_visual.get("tile_properties", {})
	var flag := 1
	if direction == Vector2i.LEFT:
		flag = 2
	elif direction == Vector2i.RIGHT:
		flag = 4
	elif direction == Vector2i.UP:
		flag = 8
	for layer_index in range(layers.size() - 1, -1, -1):
		var layer: Array = layers[layer_index]
		if cell.y < 0 or cell.y >= layer.size():
			return false
		var row: Array = layer[cell.y]
		if cell.x < 0 or cell.x >= row.size():
			return false
		var tile_id := int(row[cell.x])
		if tile_id == 0:
			continue
		var tile_property: Dictionary = properties.get(str(tile_id), {})
		var passage := int(tile_property.get("passage", 0))
		if (passage & 15) == 15 or (passage & flag) != 0:
			return false
		if int(tile_property.get("priority", 0)) == 0:
			return true
	return true


func _nearest_enemy() -> Dictionary:
	var best: Dictionary = {}
	var best_distance := 999
	for event: Dictionary in current_events:
		if _enemy_id_from_event(event) <= 0:
			continue
		var pos: Array = event.get("position", [])
		if pos.size() < 2:
			continue
		var distance := absi(int(pos[0]) - player_cell.x) + absi(int(pos[1]) - player_cell.y)
		if distance <= 1 and distance < best_distance:
			var hp_key := _event_key(int(event.get("event_id", 0)))
			if defeated_events.has(hp_key):
				continue
			best = event
			best_distance = distance
	return best


func _enemy_id_from_event(event: Dictionary) -> int:
	var appearance: Dictionary = event.get("appearance", {})
	if int(appearance.get("enemy_id", 0)) > 0:
		return int(appearance["enemy_id"])
	var name := str(event.get("event_name", ""))
	if name.begins_with("怪物"):
		return name.trim_prefix("怪物").to_int()
	return 0


func _enemy_name(event: Dictionary) -> String:
	var record: Dictionary = repository.get_enemy(_enemy_id_from_event(event))
	return str(record.get("name", "Enemy"))


func _event_key(event_id: int) -> String:
	return "%d:%d" % [current_map_id, event_id]


func _on_map_loaded(map_id: int, _map_data: Dictionary) -> void:
	if session == null or session.repository == null:
		return
	current_map_id = map_id
	current_map_runtime = session.get_map(map_id)
	current_map_visual = visual_maps.get(map_id, {})
	current_events = session.repository.get_map_events(map_id)
	player_cell = session.game_state.player_cell
	blocked.clear()
	for cell: Array in current_map_runtime.get("blocked_cells", []):
		blocked[Vector2i(int(cell[0]), int(cell[1]))] = true
	for transfer: Dictionary in current_map_runtime.get("transfers", []):
		var cell: Array = transfer.get("cell", [])
		if cell.size() >= 2:
			blocked.erase(Vector2i(int(cell[0]), int(cell[1])))
	explored_maps[map_id] = true
	_update_hud()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color("14221f"))
	draw_rect(Rect2(Vector2(24, 90), Vector2(656, 512)), Color("263d31"))
	_draw_map()
	_draw_events()
	_draw_player()
	_draw_transfer_markers()


func _draw_map() -> void:
	if current_map_visual.is_empty():
		return
	var origin := _map_origin()
	var layers: Array = current_map_visual.get("layers", [])
	var slots: Array = current_map_visual.get("autotile_slots", [])
	var tileset := _texture(str(current_map_visual.get("tileset_asset", "")))
	for layer_index in range(layers.size()):
		var layer: Array = layers[layer_index]
		for y in range(layer.size()):
			var row: Array = layer[y]
			for x in range(row.size()):
				var tile_id := int(row[x])
				if tile_id == 0:
					continue
				var destination := origin + Vector2(x * TILE_SIZE, y * TILE_SIZE)
				if tile_id >= 384:
					_draw_static_tile(tileset, tile_id, destination)
				elif tile_id >= 48:
					_draw_autotile(slots, tile_id, destination)
				else:
					draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
	var size: Array = current_map_visual.get("size_cells", [20, 15])
	draw_rect(Rect2(origin, Vector2(float(size[0] * TILE_SIZE), float(size[1] * TILE_SIZE))), Color(0.75, 0.85, 0.75, 0.45), false, 1.0)


func _draw_autotile(slots: Array, tile_id: int, destination: Vector2) -> void:
	var index := tile_id - 48
	var slot := floori(float(index) / 48.0)
	var shape := index % 48
	if slot >= slots.size() or shape >= shapes.size():
		draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
		return
	var slot_data: Dictionary = slots[slot]
	var texture := _texture(str(slot_data.get("asset", "")))
	if texture == null:
		draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
		return
	var shape_data: Dictionary = shapes[shape]
	var regions: Array = shape_data.get("regions_px", [])
	var frames := maxi(1, int(slot_data.get("frame_count", 1)))
	var frame_x := (animation_frame % frames) * FRAME_WIDTH
	for quadrant in range(mini(4, regions.size())):
		var region: Array = regions[quadrant]
		var source := Rect2(float(region[0]) + frame_x, float(region[1]), float(region[2]), float(region[3]))
		var target := Rect2(destination + Vector2((quadrant % 2) * QUADRANT_SIZE, floori(float(quadrant) / 2.0) * QUADRANT_SIZE), Vector2.ONE * QUADRANT_SIZE)
		draw_texture_rect_region(texture, target, source)


func _draw_static_tile(tileset: Texture2D, tile_id: int, destination: Vector2) -> void:
	if tileset == null:
		return
	var local_id := tile_id - 384
	var source := Rect2((local_id % 8) * TILE_SIZE, floori(float(local_id) / 8.0) * TILE_SIZE, TILE_SIZE, TILE_SIZE)
	if source.end.x <= tileset.get_width() and source.end.y <= tileset.get_height():
		draw_texture_rect_region(tileset, Rect2(destination, Vector2.ONE * TILE_SIZE), source)


func _draw_events() -> void:
	for event: Dictionary in current_events:
		var pos: Array = event.get("position", [])
		if pos.size() < 2:
			continue
		var event_id := int(event.get("event_id", 0))
		var enemy_id := _enemy_id_from_event(event)
		var center := _cell_center(Vector2i(int(pos[0]), int(pos[1])))
		if enemy_id > 0:
			var key := _event_key(event_id)
			if defeated_events.has(key):
				continue
			var enemy: Dictionary = repository.get_enemy(enemy_id)
			var appearance: Dictionary = event.get("appearance", {})
			var enemy_asset := str(appearance.get("asset_path", ""))
			if _texture(enemy_asset) != null:
				_draw_character(enemy_asset, int(appearance.get("row", 0)), center, player_frame)
			else:
				draw_circle(center, 9, Color("ba6256"))
				draw_circle(center, 4, Color("ffe1ac"))
			_draw_text(center + Vector2(-46, -24), str(enemy.get("name", "Enemy #%d" % enemy_id)), 11, Color("fff0cb"), 92)
		elif _event_has_graphic(event):
			var page: Dictionary = session.event_runner.get_active_map_event_page(current_map_id, event_id)
			var graphic: Dictionary = page.get("graphic", {})
			var graphic_name := str(graphic.get("@character_name", ""))
			if not graphic_name.is_empty():
				_draw_character("res://assets/Graphics/Characters/%s.png" % graphic_name, _direction_row(int(graphic.get("@direction", 2))), center, int(graphic.get("@pattern", 0)))
			else:
				draw_circle(center, 5, Color("e8c76c"))


func _event_has_graphic(event: Dictionary) -> bool:
	var page: Dictionary = session.event_runner.get_active_map_event_page(current_map_id, int(event.get("event_id", 0)))
	var graphic: Dictionary = page.get("graphic", {})
	return not str(graphic.get("@character_name", "")).is_empty() or int(graphic.get("@tile_id", 0)) > 0


func _draw_player() -> void:
	_draw_character(player_asset, player_direction, _cell_center(player_cell), player_frame)


func _draw_character(asset: String, row: int, center: Vector2, frame: int = 0) -> void:
	if asset.is_empty():
		return
	var texture := _texture(asset)
	if texture == null:
		return
	var frame_width := int(texture.get_width() / 4)
	var frame_height := int(texture.get_height() / 4)
	var source := Rect2((frame % 4) * frame_width, clampi(row, 0, 3) * frame_height, frame_width, frame_height)
	var dest := Rect2(center.x - 16, center.y - frame_height + 16, 32, frame_height)
	draw_texture_rect_region(texture, dest, source)


func _draw_transfer_markers() -> void:
	for transfer: Dictionary in current_map_runtime.get("transfers", []):
		var cell: Array = transfer.get("cell", [])
		if cell.size() < 2:
			continue
		var center := _cell_center(Vector2i(int(cell[0]), int(cell[1])))
		draw_arc(center, 13, 0, TAU, 20, Color("bcebaa"), 2)


func _update_hud() -> void:
	if not is_instance_valid(map_label) or session == null:
		return
	var map_name := str(current_map_visual.get("name", "RMXP Map %d" % current_map_id))
	map_label.text = "第一章 · %s\nMap ID %d / Actor ID %d" % [map_name, current_map_id, player_actor_id]
	stats_label.text = "%s（Actor %d）  HP %d/%d\nATK %d    DEF %d    金钱 %d\n物品 %s\n章节地图 %d 张 / 已探索 %d 张" % [
		player_unit.display_name, player_actor_id,
		player_unit.hp, player_unit.max_hp, player_unit.attack, player_unit.defense,
		session.game_state.gold, _inventory_summary(), visual_maps.size(), explored_maps.size(),
	]
	var enemy := _nearest_enemy()
	if enemy.is_empty():
		target_label.text = "邻近数据库敌人：无\n\n交互事件按 RMXP 原始地图/事件 ID 执行。"
	else:
		var enemy_id := _enemy_id_from_event(enemy)
		var record: Dictionary = repository.get_enemy_battle_definition(enemy_id)
		var attr: Dictionary = record.get("attributes", {})
		var skill_ids := PackedStringArray()
		for skill: Dictionary in record.get("skills", []):
			var skill_id := int(skill.get("skill_id", 0))
			var skill_record: Dictionary = repository.get_skill(skill_id)
			var skill_fields: Dictionary = skill_record.get("fields", {})
			skill_ids.append("%s#%d" % [str(skill_fields.get("@name", "技能")), skill_id])
		target_label.text = "敌人：%s  (ID %d / Event %d)\nHP %d  ATK %d  DEF %d  SPD %d\n数据库技能：%s" % [
			record.get("name", "Enemy"), enemy_id, enemy.get("event_id", 0),
			attr.get("hp", 0), attr.get("attack", 0), attr.get("defense", 0), attr.get("speed", 0),
			", ".join(skill_ids),
		]
	status_label.text = status_text
	if is_instance_valid(controls_label):
		controls_label.text = "方向键/WASD：移动/碰撞交互    E：交互/攻击\nL：穿墙调试 %s    对话按提示操作    R：重置" % ("开" if debug_no_clip else "关")


func _inventory_summary() -> String:
	var entries := PackedStringArray()
	var item_ids: Array = session.game_state.inventory.keys()
	item_ids.sort()
	for item_id: Variant in item_ids:
		var count := int(session.game_state.inventory[item_id])
		if count <= 0:
			continue
		var item: Dictionary = repository.get_item(int(item_id))
		var fields: Dictionary = item.get("fields", {})
		entries.append("%s×%d" % [str(fields.get("@name", "Item %d" % int(item_id))), count])
	return "、".join(entries) if not entries.is_empty() else "空"


func _on_dialogue_requested(lines: Array, source: Dictionary) -> void:
	dialogue_lines = lines.duplicate()
	last_event_source = source.duplicate(true)
	_show_dialogue_lines()


func _on_choice_requested(options: Array, _cancel_type: int, source: Dictionary) -> void:
	choice_options = options.duplicate()
	last_event_source = source.duplicate(true)
	var lines := PackedStringArray()
	for i in range(options.size()):
		lines.append("%d. %s" % [i + 1, str(options[i])])
	_show_dialogue_text("选择：\n" + "\n".join(lines))


func _on_number_input_requested(variable_id: int, digits: int, source: Dictionary) -> void:
	text_input_mode = "number"
	text_input_value = ""
	last_event_source = source.duplicate(true)
	_show_dialogue_text("请输入 %d 位数值写入变量 %d。" % [digits, variable_id])


func _on_name_input_requested(actor_id: int, max_chars: int, source: Dictionary) -> void:
	text_input_mode = "name"
	text_input_value = ""
	last_event_source = source.duplicate(true)
	_show_dialogue_text("为角色 %d 输入姓名（最多 %d 字符）。" % [actor_id, max_chars])


func _on_transfer_requested(target_map_id: int, _x: int, _y: int, _direction: int, _fade: int, source: Dictionary) -> void:
	last_event_source = source.duplicate(true)
	if not visual_maps.has(target_map_id):
		_set_status("传送目标地图 %d 位于第一章切片范围外；演示停在章节边界。来源：%s" % [target_map_id, _format_source(source)])
		call_deferred("_reject_pending_transfer")
		return
	call_deferred("_resolve_pending_transfer")


func _resolve_pending_transfer() -> void:
	_apply_result(session.resolve_transfer(true))


func _reject_pending_transfer() -> void:
	_apply_result(session.resolve_transfer(false))


func _on_event_result(result: Dictionary) -> void:
	var warnings: Array = result.get("warnings", [])
	if not warnings.is_empty():
		var warning: Dictionary = warnings[0]
		_set_status("事件警告 %s：%s" % [_format_source(warning), str(warning.get("reason", ""))])


func _apply_result(result: Dictionary) -> void:
	if result.is_empty():
		return
	if not result.get("warnings", []).is_empty():
		var warning: Dictionary = result["warnings"][0]
		_set_status("事件警告 %s：%s" % [_format_source(warning), str(warning.get("reason", ""))])
	elif str(result.get("status", "")) not in ["done", "waiting_dialogue", "waiting_choice", "waiting_transfer", "waiting_wait"]:
		_set_status("事件状态：%s" % str(result.get("status", "")))
	_update_hud()
	queue_redraw()
	if str(result.get("status", "")) in ["done", "no_autorun_event"]:
		_start_map_autorun_if_needed()


func _start_map_autorun_if_needed() -> void:
	if session == null or autorun_checked_map_id == current_map_id:
		return
	autorun_checked_map_id = current_map_id
	var autorun_result: Dictionary = session.run_autorun_event()
	if str(autorun_result.get("status", "")) != "no_autorun_event":
		_apply_result(autorun_result)


func _show_dialogue_lines() -> void:
	if dialogue_lines.is_empty():
		_hide_dialogue()
		return
	_show_dialogue_text("%s\n\nE/Enter继续" % str(dialogue_lines[0]))


func _show_dialogue_text(text: String) -> void:
	if is_instance_valid(dialogue_panel):
		dialogue_panel.visible = true
		dialogue_label.text = text


func _hide_dialogue() -> void:
	if is_instance_valid(dialogue_panel):
		dialogue_panel.visible = false


func _set_status(value: String) -> void:
	status_text = value
	if is_instance_valid(status_label):
		status_label.text = value


func _format_source(source: Dictionary) -> String:
	return "Map%s/Event%s/Page%s/Command%s" % [
		str(source.get("map_id", "?")), str(source.get("event_id", "?")),
		str(source.get("page", "?")), str(source.get("source_index", "?")),
	]


func _texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if not texture_cache.has(path):
		texture_cache[path] = load(path) as Texture2D
	return texture_cache[path] as Texture2D


func _map_origin() -> Vector2:
	var p: Array = profile.get("map_origin_px", [32, 112])
	var area_origin := Vector2(float(p[0]), float(p[1]))
	var viewport_size := Vector2(640, 480)
	var dimensions: Array = current_map_visual.get("size_cells", [20, 15])
	var map_size := Vector2(float(dimensions[0] * TILE_SIZE), float(dimensions[1] * TILE_SIZE))
	var result := area_origin
	if map_size.x <= viewport_size.x:
		result.x += (viewport_size.x - map_size.x) * 0.5
	else:
		result.x = clampf(area_origin.x + viewport_size.x * 0.5 - (player_cell.x + 0.5) * TILE_SIZE, area_origin.x + viewport_size.x - map_size.x, area_origin.x)
	if map_size.y <= viewport_size.y:
		result.y += (viewport_size.y - map_size.y) * 0.5
	else:
		result.y = clampf(area_origin.y + viewport_size.y * 0.5 - (player_cell.y + 0.5) * TILE_SIZE, area_origin.y + viewport_size.y - map_size.y, area_origin.y)
	return result


func _cell_center(cell: Vector2i) -> Vector2:
	return _map_origin() + Vector2(cell.x * TILE_SIZE + TILE_SIZE / 2.0, cell.y * TILE_SIZE + TILE_SIZE / 2.0)


func _draw_text(position: Vector2, value: String, size: int, color: Color, width: float) -> void:
	draw_string(ThemeDB.fallback_font, position, value, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _direction_row(direction: int) -> int:
	match direction:
		2: return 0
		4: return 1
		6: return 2
		8: return 3
	return 0
