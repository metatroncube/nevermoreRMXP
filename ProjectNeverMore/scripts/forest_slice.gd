extends Node2D

const BattleUnitScript = preload("res://scripts/battle/battle_unit.gd")
const EffectRegistryScript = preload("res://scripts/battle/effect_registry.gd")
const BattleEventBusScript = preload("res://scripts/battle/battle_event_bus.gd")
const BattleResolverScript = preload("res://scripts/battle/battle_resolver.gd")
const DATA_PATH := "res://data/forest_slice.json"
const TILE_SIZE := 32
const MAP_ORIGIN := Vector2(32.0, 112.0)
const PLAYER_CELL := Vector2i(12, 6)
const BUSH_REGION := Rect2(0.0, 0.0, 32.0, 32.0)
const LARGE_TREE_REGION := Rect2(0.0, 300.0, 180.0, 145.0)
const GROUND_REGION := Rect2(0.0, 0.0, 32.0, 32.0)
const PATH_REGION := Rect2(32.0, 48.0, 32.0, 32.0)

const COLOR_INK := Color("14221f")
const COLOR_PANEL := Color("182d2b")
const COLOR_TEXT := Color("e0ead7")
const COLOR_GOLD := Color("e7c977")
const COLOR_ACCENT := Color("9bd28b")

var project_data: Dictionary = {}
var maps_by_id: Dictionary = {}
var entities_by_map: Dictionary = {}
var current_map: Dictionary = {}
var current_map_id: int = 7
var player_cell: Vector2i = PLAYER_CELL
var player_direction_row: int = 0
var player_frame: int = 0
var player_unit: BattleUnit
var current_enemy: BattleUnit
var current_enemy_entity: Dictionary = {}
var focus_points: int = 3
var gold: int = 0
var explored_maps: Dictionary = {}
var battle_bus: BattleEventBus
var effect_registry: EffectRegistry
var battle_resolver: BattleResolver
var texture_cache: Dictionary = {}
var blocked_lookup: Dictionary = {}

var stats_label: Label
var map_label: Label
var message_label: Label
var inventory_label: Label
var objective_label: Label


func _ready() -> void:
	_load_project_data()
	_setup_battle_system()
	_setup_player()
	_build_hud()
	_load_map(current_map_id, PLAYER_CELL)
	_set_message("沿林间小路前进。接近怪物或物品后按 E 互动。")
	queue_redraw()


func _load_project_data() -> void:
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("无法读取迁移数据：" + DATA_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		push_error("迁移数据格式错误：" + DATA_PATH)
		return
	project_data = parsed
	for map_data: Dictionary in project_data.get("maps", []):
		var map_id := int(map_data.get("legacy_map_id", 0))
		maps_by_id[map_id] = map_data
		var map_entities: Array = []
		for source_entity: Dictionary in map_data.get("entities", []):
			var entity := source_entity.duplicate(true)
			entity["alive"] = true
			entity["collected"] = false
			entity["current_hp"] = int(entity.get("hp", 1))
			map_entities.append(entity)
		entities_by_map[map_id] = map_entities


func _setup_battle_system() -> void:
	battle_bus = BattleEventBusScript.new()
	effect_registry = EffectRegistryScript.new()
	effect_registry.register("damage", Callable(self, "_effect_damage"))
	effect_registry.register("heal", Callable(self, "_effect_heal"))
	battle_resolver = BattleResolverScript.new(effect_registry, battle_bus)
	player_unit = BattleUnitScript.new()
	player_unit.configure(project_data.get("player", {"name": "贾斯汀", "hp": 100, "attack": 16, "defense": 4}))


func _setup_player() -> void:
	# This event hook is the extension point for passive skills and battle-start effects.
	battle_bus.subscribe("BattleStarted", Callable(self, "_on_battle_started"))
	battle_bus.subscribe("ActionResolved", Callable(self, "_on_action_resolved"))
	battle_bus.subscribe("BattleEnded", Callable(self, "_on_battle_ended"))


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ForestHUD"
	add_child(layer)

	var panel := Panel.new()
	panel.position = Vector2(704.0, 96.0)
	panel.size = Vector2(544.0, 650.0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(COLOR_PANEL, 0.96)
	panel_style.border_color = Color("6f9667")
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", panel_style)
	layer.add_child(panel)

	map_label = _make_label(layer, Vector2(730.0, 119.0), Vector2(490.0, 55.0), 25, COLOR_GOLD)
	stats_label = _make_label(layer, Vector2(730.0, 190.0), Vector2(490.0, 110.0), 19, COLOR_TEXT)
	objective_label = _make_label(layer, Vector2(730.0, 322.0), Vector2(490.0, 96.0), 18, COLOR_ACCENT)
	message_label = _make_label(layer, Vector2(730.0, 446.0), Vector2(490.0, 100.0), 17, COLOR_TEXT)
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inventory_label = _make_label(layer, Vector2(730.0, 566.0), Vector2(490.0, 55.0), 16, Color("d6d8b4"))
	var controls := _make_label(layer, Vector2(730.0, 638.0), Vector2(490.0, 90.0), 16, Color("b2c4b5"))
	controls.text = "方向键 / WASD：移动    E：互动 / 攻击\nQ：林息（3 次）    R：重新开始"
	_update_hud()


func _make_label(parent: Node, position: Vector2, size: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = position
	label.size = size
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_R:
		get_tree().reload_current_scene()
		return
	if player_unit != null and player_unit.is_defeated():
		return
	var direction := Vector2i.ZERO
	match key.keycode:
		KEY_UP, KEY_W:
			direction = Vector2i.UP
			player_direction_row = 3
		KEY_DOWN, KEY_S:
			direction = Vector2i.DOWN
			player_direction_row = 0
		KEY_LEFT, KEY_A:
			direction = Vector2i.LEFT
			player_direction_row = 1
		KEY_RIGHT, KEY_D:
			direction = Vector2i.RIGHT
			player_direction_row = 2
		KEY_E, KEY_SPACE:
			_interact()
			return
		KEY_Q:
			_use_skill()
			return
	if direction != Vector2i.ZERO:
		_move_player(direction)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), COLOR_INK)
	draw_rect(Rect2(MAP_ORIGIN - Vector2(8.0, 8.0), Vector2(656.0, 496.0)), Color("263d31"))
	_draw_map()
	_draw_entities()
	_draw_player()


func _draw_map() -> void:
	if current_map.is_empty():
		return
	var ground := _texture(str(current_map.get("ground_asset", "")))
	var road := _texture(str(current_map.get("path_asset", "")))
	var trees := _texture(str(current_map.get("tree_asset", "")))
	var props := _texture(str(current_map.get("props_asset", "")))
	var width := int(current_map.get("width", 20))
	var height := int(current_map.get("height", 15))
	var terrain: Dictionary = {}
	for tile: Array in current_map.get("terrain_tiles", []):
		terrain[Vector2i(int(tile[0]), int(tile[1]))] = int(tile[2])
	for y in range(height):
		for x in range(width):
			var cell := Vector2i(x, y)
			var rect := Rect2(MAP_ORIGIN + Vector2(x, y) * TILE_SIZE, Vector2(TILE_SIZE, TILE_SIZE))
			var tile_id := int(terrain.get(cell, 96))
			var autotile_slot := int((tile_id - 48) / 48) if tile_id >= 48 and tile_id < 384 else 1
			var base_texture := road if autotile_slot == 2 else ground
			var source_region := PATH_REGION if autotile_slot == 2 else GROUND_REGION
			if base_texture != null:
				draw_texture_rect_region(base_texture, rect, source_region, Color.WHITE, false, true)
			else:
				draw_rect(rect, Color("587448"))
			if autotile_slot == 0:
				draw_rect(rect, Color(0.28, 0.54, 0.68, 0.38))
			draw_rect(rect, Color(0.08, 0.15, 0.08, 0.12), false, 1.0)
	var blocked_cells: Array = current_map.get("blocked_cells", [])
	for index in range(blocked_cells.size()):
		var cell_data: Array = blocked_cells[index]
		var cell := Vector2i(int(cell_data[0]), int(cell_data[1]))
		var tree_rect := Rect2(MAP_ORIGIN + Vector2(cell.x, cell.y) * TILE_SIZE, Vector2(TILE_SIZE, TILE_SIZE))
		if trees != null:
			draw_texture_rect_region(trees, tree_rect, BUSH_REGION, Color.WHITE, false, true)
		else:
			draw_rect(tree_rect, Color("203c2b"))
		if props != null and index % 17 == 0:
			var large_tree_rect := Rect2(tree_rect.position - Vector2(18.0, 25.0), Vector2(68.0, 68.0))
			draw_texture_rect_region(props, large_tree_rect, LARGE_TREE_REGION, Color.WHITE, false, true)
	for exit_data: Dictionary in current_map.get("transfers", []):
		var cell := Vector2i(int(exit_data["cell"][0]), int(exit_data["cell"][1]))
		var center := _cell_center(cell)
		draw_circle(center, 13.0, Color(0.36, 0.76, 0.55, 0.44))
		draw_arc(center, 13.0, 0.0, TAU, 24, Color("bcf0ac"), 2.0)


func _draw_entities() -> void:
	for entity: Dictionary in entities_by_map.get(current_map_id, []):
		var cell := Vector2i(int(entity["cell"][0]), int(entity["cell"][1]))
		var center := _cell_center(cell)
		if entity["kind"] == "enemy" and bool(entity.get("alive", true)):
			_draw_character(str(entity.get("sprite", "")), int(entity.get("sprite_row", 0)), center, Color.WHITE)
			_draw_text(center + Vector2(-44.0, -27.0), str(entity.get("name", "怪物")), 12, Color("fff0cb"), 88.0)
		elif entity["kind"] == "pickup" and not bool(entity.get("collected", false)):
			var pickup_color := Color("edcb67") if str(entity["name"]).contains("宝石") else Color("e89878")
			draw_circle(center, 10.0, Color(pickup_color, 0.28))
			draw_circle(center, 6.0, pickup_color)
			draw_circle(center, 2.0, Color("fff3c5"))
	for exit_data: Dictionary in current_map.get("transfers", []):
		var cell := Vector2i(int(exit_data["cell"][0]), int(exit_data["cell"][1]))
		_draw_text(_cell_center(cell) + Vector2(-42.0, 16.0), "地图 %d" % int(exit_data["target_map_id"]), 12, Color("def6cb"), 84.0)


func _draw_player() -> void:
	var player_definition: Dictionary = project_data.get("player", {})
	_draw_character(str(player_definition.get("sprite", "")), player_direction_row, _cell_center(player_cell), Color.WHITE, player_frame)


func _draw_character(asset_path: String, row: int, center: Vector2, tint: Color, frame: int = 0) -> void:
	if asset_path.is_empty():
		return
	var texture_path := asset_path if asset_path.begins_with("res://") else "res://assets/Graphics/Characters/%s.png" % asset_path
	var texture := _texture(texture_path)
	if texture == null:
		return
	var frame_width := int(texture.get_width() / 4)
	var frame_height := int(texture.get_height() / 4)
	var source := Rect2((frame % 4) * frame_width, clampi(row, 0, 3) * frame_height, frame_width, frame_height)
	var dest := Rect2(center.x - 16.0, center.y - frame_height + 16.0, 32.0, frame_height)
	draw_texture_rect_region(texture, dest, source, tint, false, true)


func _draw_text(position: Vector2, value: String, size: int, color: Color, width: float) -> void:
	draw_string(ThemeDB.fallback_font, position, value, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if not texture_cache.has(path):
		texture_cache[path] = load(path) as Texture2D
	return texture_cache[path] as Texture2D


func _move_player(direction: Vector2i) -> void:
	var destination := player_cell + direction
	var width := int(current_map.get("width", 20))
	var height := int(current_map.get("height", 15))
	if destination.x < 0 or destination.y < 0 or destination.x >= width or destination.y >= height:
		_set_message("林地边缘没有道路。")
		return
	if blocked_lookup.has(destination):
		_set_message("树丛挡住了去路。")
		return
	var occupied_enemy := _entity_at(destination, "enemy")
	if not occupied_enemy.is_empty() and bool(occupied_enemy.get("alive", true)):
		_set_message("怪物挡住了路，靠近后按 E 攻击。")
		return
	player_cell = destination
	player_frame = (player_frame + 1) % 4
	var transfer := _transfer_at(player_cell)
	if not transfer.is_empty():
		_transfer_to(transfer)
		return
	queue_redraw()
	_update_hud()


func _interact() -> void:
	var target := _nearest_interactable()
	if target.is_empty():
		_set_message("附近没有可互动的目标。")
		return
	if target.get("kind") == "enemy":
		_attack_enemy(target, false)
	elif target.get("kind") == "pickup":
		_collect_pickup(target)
	elif target.get("kind") == "transfer":
		_transfer_to(target["data"])


func _nearest_interactable() -> Dictionary:
	var best: Dictionary = {}
	var best_distance := 999
	for entity: Dictionary in entities_by_map.get(current_map_id, []):
		if entity["kind"] == "enemy" and not bool(entity.get("alive", true)):
			continue
		if entity["kind"] == "pickup" and bool(entity.get("collected", false)):
			continue
		var cell := Vector2i(int(entity["cell"][0]), int(entity["cell"][1]))
		var distance := absi(cell.x - player_cell.x) + absi(cell.y - player_cell.y)
		if distance <= 1 and distance < best_distance:
			best = entity
			best_distance = distance
	if not best.is_empty():
		return best
	for transfer: Dictionary in current_map.get("transfers", []):
		var cell := Vector2i(int(transfer["cell"][0]), int(transfer["cell"][1]))
		if absi(cell.x - player_cell.x) + absi(cell.y - player_cell.y) <= 1:
			return {"kind": "transfer", "data": transfer}
	return {}


func _attack_enemy(entity: Dictionary, use_skill: bool) -> void:
	if current_enemy_entity != entity:
		current_enemy_entity = entity
		current_enemy = BattleUnitScript.new()
		current_enemy.configure(entity)
		battle_bus.dispatch_event("BattleStarted", {"source": player_unit, "target": current_enemy, "entity": entity})
	var skill: Dictionary = _skill_by_id("forest_pulse") if use_skill else {
		"id": "basic_attack", "name": "攻击", "focus_cost": 0,
		"effects": [{"type": "damage", "power": 0}],
	}
	var effects: Array = skill.get("effects", [])
	var skill_name := str(skill.get("name", "攻击"))
	if use_skill:
		focus_points -= int(skill.get("focus_cost", 1))
	var log := battle_resolver.resolve_effects(effects, player_unit, current_enemy, {"action": skill_name})
	entity["current_hp"] = current_enemy.hp
	if current_enemy.is_defeated():
		entity["alive"] = false
		battle_bus.dispatch_event("BattleEnded", {"winner": "player", "target": current_enemy, "entity": entity})
		current_enemy_entity = {}
		current_enemy = null
		_set_message("%s：%s 被击败。" % [skill_name, entity["name"]])
	else:
		var counter_log := battle_resolver.resolve_effects([{"type": "damage", "power": 0}], current_enemy, player_unit, {"action": "counter"})
		_set_message("%s。%s" % ["；".join(log), "；".join(counter_log)])
		if player_unit.is_defeated():
			battle_bus.dispatch_event("BattleEnded", {"winner": "enemy", "target": player_unit, "entity": entity})
			_set_message("你被击倒了。按 R 重新开始。")
	_update_hud()
	queue_redraw()


func _use_skill() -> void:
	var target := _nearest_interactable()
	if target.get("kind") != "enemy":
		_set_message("林息需要一个相邻的敌人作为目标。")
		return
	var skill := _skill_by_id("forest_pulse")
	if skill.is_empty():
		_set_message("没有配置可用技能。")
		return
	if focus_points < int(skill.get("focus_cost", 1)):
		_set_message("林息的次数已经用完。")
		return
	_attack_enemy(target, true)


func _skill_by_id(skill_id: String) -> Dictionary:
	for skill: Dictionary in project_data.get("skills", []):
		if str(skill.get("id", "")) == skill_id:
			return skill
	return {}


func _collect_pickup(entity: Dictionary) -> void:
	entity["collected"] = true
	var item_name := str(entity["name"])
	if item_name.begins_with("血瓶"):
		var amount := int(item_name.get_slice(":", 1)) if item_name.contains(":") else 30
		var restored := player_unit.apply_healing(amount)
		_set_message("获得 %s，恢复 %d 点生命。" % [item_name, restored])
	elif item_name.contains("宝石"):
		gold += 10
		_set_message("获得 %s，林间旅费 +10。" % item_name)
	else:
		_set_message("获得：%s。" % item_name)
	_update_hud()
	queue_redraw()


func _transfer_at(cell: Vector2i) -> Dictionary:
	for transfer: Dictionary in current_map.get("transfers", []):
		if Vector2i(int(transfer["cell"][0]), int(transfer["cell"][1])) == cell:
			return transfer
	return {}


func _transfer_to(transfer: Dictionary) -> void:
	var target_map := int(transfer.get("target_map_id", 0))
	var target_cell_data: Array = transfer.get("target_cell", [1, 1])
	var target_cell := Vector2i(int(target_cell_data[0]), int(target_cell_data[1]))
	if not maps_by_id.has(target_map):
		_set_message("地图 %d 尚未包含在本次迁移切片中。" % target_map)
		return
	_load_map(target_map, target_cell)
	_set_message("进入地图 %d：%s。" % [target_map, current_map["name"]])
	if target_map == int(project_data.get("slice_goal", {}).get("map_id", -1)):
		_set_message("到达地图 %d，第一章林地迁移切片目标完成。可以继续探索或沿原路返回。" % target_map)


func _load_map(map_id: int, desired_cell: Vector2i) -> void:
	if not maps_by_id.has(map_id):
		return
	current_map_id = map_id
	current_map = maps_by_id[map_id]
	explored_maps[map_id] = true
	blocked_lookup.clear()
	for cell: Array in current_map.get("blocked_cells", []):
		blocked_lookup[Vector2i(int(cell[0]), int(cell[1]))] = true
	player_cell = _nearest_open_cell(desired_cell)
	_update_hud()
	queue_redraw()


func _nearest_open_cell(origin: Vector2i) -> Vector2i:
	var width := int(current_map.get("width", 20))
	var height := int(current_map.get("height", 15))
	var start := Vector2i(clampi(origin.x, 0, width - 1), clampi(origin.y, 0, height - 1))
	if not blocked_lookup.has(start):
		return start
	var visited: Dictionary = {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		for direction: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var candidate := current + direction
			if candidate.x < 0 or candidate.y < 0 or candidate.x >= width or candidate.y >= height or visited.has(candidate):
				continue
			if not blocked_lookup.has(candidate):
				return candidate
			visited[candidate] = true
			queue.append(candidate)
	return start


func _entity_at(cell: Vector2i, kind: String = "") -> Dictionary:
	for entity: Dictionary in entities_by_map.get(current_map_id, []):
		if kind != "" and entity["kind"] != kind:
			continue
		if Vector2i(int(entity["cell"][0]), int(entity["cell"][1])) == cell:
			return entity
	return {}


func _cell_center(cell: Vector2i) -> Vector2:
	return MAP_ORIGIN + Vector2(cell) * TILE_SIZE + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)


func _set_message(message: String) -> void:
	if is_instance_valid(message_label):
		message_label.text = message


func _update_hud() -> void:
	if not is_instance_valid(stats_label):
		return
	map_label.text = "第一章 · %s  /  RMXP 地图 %d" % [str(current_map.get("name", "寂静之森外围")), current_map_id]
	var enemy_text := "附近敌人：无"
	for entity: Dictionary in entities_by_map.get(current_map_id, []):
		if entity["kind"] == "enemy" and bool(entity.get("alive", true)):
			enemy_text = "附近敌人：%s  %d/%d HP" % [entity["name"], int(entity["current_hp"]), int(entity["hp"])]
			break
	stats_label.text = "生命  %d / %d     攻击 %d     防御 %d\n%s\n已探索地图：%s" % [
		player_unit.hp,
		player_unit.max_hp,
		player_unit.attack,
		player_unit.defense,
		enemy_text,
		" → ".join(_sorted_explored_map_names()),
	]
	objective_label.text = "目标\n沿原始转场路线探索地图 7、9、10、11。\n击败林中怪物，收集沿途补给。"
	inventory_label.text = "林息 %d/3     林间旅费 %d" % [focus_points, gold]


func _sorted_explored_map_names() -> Array[String]:
	var result: Array[String] = []
	for map_id: int in explored_maps.keys():
		result.append(str(map_id))
	result.sort()
	return result


func _effect_damage(effect: Dictionary, context: Dictionary) -> void:
	var source: BattleUnit = context["source"]
	var target: BattleUnit = context["target"]
	var amount := maxi(1, int(effect.get("power", 0)) + source.attack - target.defense)
	var dealt := target.apply_damage(amount)
	context["log"].append("%s 造成 %d 点伤害" % [source.display_name, dealt])
	battle_bus.dispatch_event("DamageApplied", {"source": source, "target": target, "amount": dealt, "effect": effect})


func _effect_heal(effect: Dictionary, context: Dictionary) -> void:
	var target: BattleUnit = context["target"]
	var restored := target.apply_healing(int(effect.get("power", 0)))
	context["log"].append("%s 恢复 %d 点生命" % [target.display_name, restored])
	battle_bus.dispatch_event("HealingApplied", {"target": target, "amount": restored, "effect": effect})


func _on_battle_started(_context: Dictionary) -> void:
	pass


func _on_action_resolved(_context: Dictionary) -> void:
	pass


func _on_battle_ended(_context: Dictionary) -> void:
	pass
