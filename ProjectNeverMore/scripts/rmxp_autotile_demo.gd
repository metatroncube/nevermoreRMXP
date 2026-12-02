extends Node2D

const DEMO_DATA_PATH := "res://data/rmxp_xp_autotile_demo.json"
const SPRITE_CATALOG_PATH := "res://data/rmxp_asset_preview_catalog.json"
const SpriteFramesFactory = preload("res://scripts/rmxp_sprite_frames.gd")
const TILE_SIZE := 32
const QUADRANT_SIZE := 16
const AUTOTILE_FRAME_WIDTH := 96
const MAP_ORIGIN := Vector2(32.0, 112.0)
const FRAME_DURATION := 0.18
const MAP_KEYS := {
	KEY_1: 7,
	KEY_2: 9,
	KEY_3: 10,
	KEY_4: 11,
}

var demo_data: Dictionary = {}
var sprite_catalog: Dictionary = {}
var maps_by_id: Dictionary = {}
var shape_regions: Array = []
var texture_cache: Dictionary = {}
var current_map_id := 7
var current_map: Dictionary = {}
var animation_clock := 0.0
var animation_frame := 0
var has_animated_autotiles := false
var preview_sprites: Array[AnimatedSprite2D] = []


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not _load_demo_data():
		return
	_load_sprite_catalog()
	_select_map(current_map_id)
	_build_map_seven_sprite_preview()
	queue_redraw()


func _load_demo_data() -> bool:
	var demo_file := FileAccess.open(DEMO_DATA_PATH, FileAccess.READ)
	if demo_file == null:
		push_error("Cannot open RMXP autotile demo data: " + DEMO_DATA_PATH)
		return false
	var parsed: Variant = JSON.parse_string(demo_file.get_as_text())
	if not parsed is Dictionary:
		push_error("Invalid RMXP autotile demo JSON: " + DEMO_DATA_PATH)
		return false
	demo_data = parsed

	var mapping_path := str(demo_data.get("mapping", ""))
	var mapping_file := FileAccess.open(mapping_path, FileAccess.READ)
	if mapping_file == null:
		push_error("Cannot open RMXP autotile mapping: " + mapping_path)
		return false
	var mapping: Variant = JSON.parse_string(mapping_file.get_as_text())
	if not mapping is Dictionary:
		push_error("Invalid RMXP autotile mapping JSON: " + mapping_path)
		return false
	shape_regions = mapping.get("shape_regions", [])
	if shape_regions.size() != 48:
		push_error("Expected 48 XP autotile shape mappings.")
		return false

	for map_data: Dictionary in demo_data.get("maps", []):
		var map_id := int(map_data.get("legacy_map_id", 0))
		maps_by_id[map_id] = map_data
	return true


func _load_sprite_catalog() -> void:
	var file := FileAccess.open(SPRITE_CATALOG_PATH, FileAccess.READ)
	if file == null:
		push_warning("Cannot open sprite catalog: " + SPRITE_CATALOG_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		sprite_catalog = parsed


func _build_map_seven_sprite_preview() -> void:
	if sprite_catalog.is_empty():
		push_warning("Sprite preview catalog is missing.")
		return

	var player: Dictionary = sprite_catalog.get("player", {})
	_add_preview_sprite(str(player.get("asset_path", "")), Vector2i(int(player["cell"][0]), int(player["cell"][1])), 0, str(player.get("name", "玩家")))
	for enemy: Dictionary in sprite_catalog.get("enemies", []):
		_add_preview_sprite(str(enemy.get("asset_path", "")), Vector2i(int(enemy["cell"][0]), int(enemy["cell"][1])), int(enemy.get("sprite_row", 0)), str(enemy.get("name", "怪物")))


func _add_preview_sprite(asset_path: String, cell: Vector2i, direction_row: int, label: String) -> void:
	var texture := _load_texture(asset_path)
	if texture == null:
		push_warning("Character preview texture missing: " + asset_path)
		return
	var sprite := AnimatedSprite2D.new()
	sprite.name = "SpritePreview_%d" % preview_sprites.size()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.sprite_frames = SpriteFramesFactory.build(texture)
	sprite.animation = ["down", "left", "right", "up"][clampi(direction_row, 0, 3)]
	sprite.position = MAP_ORIGIN + Vector2(cell.x * TILE_SIZE + TILE_SIZE / 2.0, cell.y * TILE_SIZE + 8.0)
	sprite.z_index = 20
	sprite.speed_scale = 0.75
	var sprite_label := Label.new()
	sprite_label.text = label
	sprite_label.position = Vector2(-48.0, -float(texture.get_height() / 4) / 2.0 - 16.0)
	sprite_label.size = Vector2(96.0, 18.0)
	sprite_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sprite_label.add_theme_font_size_override("font_size", 12)
	sprite_label.add_theme_color_override("font_color", Color("fff0cb"))
	sprite_label.add_theme_color_override("font_outline_color", Color("18221c"))
	sprite_label.add_theme_constant_override("outline_size", 3)
	sprite.add_child(sprite_label)
	add_child(sprite)
	sprite.play()
	preview_sprites.append(sprite)


func _select_map(map_id: int) -> void:
	if not maps_by_id.has(map_id):
		push_warning("Map %d is missing from the autotile demo." % map_id)
		return
	current_map_id = map_id
	current_map = maps_by_id[map_id]
	for sprite in preview_sprites:
		sprite.visible = map_id == 7
	animation_frame = 0
	animation_clock = 0.0
	has_animated_autotiles = false
	for slot_data: Dictionary in current_map.get("autotile_slots", []):
		if int(slot_data.get("frame_count", 1)) > 1:
			has_animated_autotiles = true
			break
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if MAP_KEYS.has(key_event.keycode):
		_select_map(int(MAP_KEYS[key_event.keycode]))


func _process(delta: float) -> void:
	if not has_animated_autotiles:
		return
	animation_clock += delta
	if animation_clock >= FRAME_DURATION:
		animation_clock = fmod(animation_clock, FRAME_DURATION)
		animation_frame += 1
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color("17221f"))
	draw_string(
		ThemeDB.fallback_font,
		Vector2(32.0, 46.0),
		"RMXP XP 自动图块还原 · 地图 %d" % current_map_id,
		HORIZONTAL_ALIGNMENT_LEFT,
		680.0,
		25,
		Color("f2d89b")
	)
	if current_map.is_empty():
		draw_string(ThemeDB.fallback_font, Vector2(32.0, 90.0), "没有可显示的地图数据。", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 18, Color.WHITE)
		return
	_draw_map()
	_draw_info()


func _draw_map() -> void:
	var dimensions: Array = current_map.get("size_cells", [0, 0])
	if dimensions.size() < 2:
		return
	var width := int(dimensions[0])
	var height := int(dimensions[1])
	var layers: Array = current_map.get("layers", [])
	var slots: Array = current_map.get("autotile_slots", [])
	var tileset := _load_texture(str(current_map.get("tileset_asset", "")))
	for layer_index in range(layers.size()):
		var layer: Array = layers[layer_index]
		for y in range(mini(height, layer.size())):
			var row: Array = layer[y]
			for x in range(mini(width, row.size())):
				var tile_id := int(row[x])
				if tile_id == 0:
					continue
				var destination := MAP_ORIGIN + Vector2(x * TILE_SIZE, y * TILE_SIZE)
				if tile_id >= 384:
					_draw_tileset_tile(tileset, tile_id, destination)
					continue
				if tile_id < 48:
					draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
					continue
				var slot := floori(float(tile_id - 48) / 48.0)
				var shape := (tile_id - 48) % 48
				if slot >= slots.size() or shape >= shape_regions.size():
					draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
					continue
				var slot_data: Dictionary = slots[slot]
				var texture := _load_texture(str(slot_data.get("asset", "")))
				if texture == null:
					draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
					continue
				var shape_data: Dictionary = shape_regions[shape]
				var regions: Array = shape_data.get("regions_px", [])
				if regions.size() != 4:
					draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
					continue
				var frame_count := maxi(1, int(slot_data.get("frame_count", 1)))
				var frame_x := (animation_frame % frame_count) * AUTOTILE_FRAME_WIDTH
				for quadrant in range(4):
					var region: Array = regions[quadrant]
					var source := Rect2(
						float(region[0]) + frame_x,
						float(region[1]),
						float(region[2]),
						float(region[3])
					)
					var target := Rect2(
						destination + Vector2(
							(quadrant % 2) * QUADRANT_SIZE,
							floori(float(quadrant) / 2.0) * QUADRANT_SIZE
						),
						Vector2.ONE * QUADRANT_SIZE
					)
					draw_texture_rect_region(texture, target, source)
	draw_rect(
		Rect2(MAP_ORIGIN, Vector2(width * TILE_SIZE, height * TILE_SIZE)),
		Color(0.75, 0.85, 0.75, 0.45),
		false,
		1.0
	)


func _draw_tileset_tile(tileset: Texture2D, tile_id: int, destination: Vector2) -> void:
	if tileset == null:
		draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
		return
	var local_id := tile_id - 384
	var source := Rect2((local_id % 8) * TILE_SIZE, floori(float(local_id) / 8.0) * TILE_SIZE, TILE_SIZE, TILE_SIZE)
	if source.end.x > tileset.get_width() or source.end.y > tileset.get_height():
		draw_rect(Rect2(destination, Vector2.ONE * TILE_SIZE), Color("a83242"))
		return
	draw_texture_rect_region(tileset, Rect2(destination, Vector2.ONE * TILE_SIZE), source)


func _draw_info() -> void:
	var panel_origin := Vector2(720.0, 130.0)
	var map_name := str(current_map.get("name", ""))
	var tileset_name := str(current_map.get("tileset_name", ""))
	var stats: Dictionary = current_map.get("statistics", {})
	var lines := [
		"地图 ID：%d" % current_map_id,
		"名称：%s" % map_name,
		"Tileset：%s" % tileset_name,
		"尺寸：%s × %s" % [current_map["size_cells"][0], current_map["size_cells"][1]],
		"非空图块：%d" % int(stats.get("nonzero_tile_cells", 0)),
		"实际使用的槽位/形状组合：%d" % int(stats.get("distinct_slot_shape_pairs", 0)),
		"",
		"1：地图 7    2：地图 9",
		"3：地图 10   4：地图 11",
		"水面动画按 4 张横向帧循环。",
		"地图 7：原始角色素材 + SpriteFrames 动画。",
	]
	for index in range(lines.size()):
		draw_string(
			ThemeDB.fallback_font,
			panel_origin + Vector2(0.0, index * 34.0),
			lines[index],
			HORIZONTAL_ALIGNMENT_LEFT,
			500.0,
			18,
			Color("dce8df")
		)


func _load_texture(asset_path: String) -> Texture2D:
	if asset_path.is_empty():
		return null
	if not texture_cache.has(asset_path):
		texture_cache[asset_path] = load(asset_path) as Texture2D
	return texture_cache[asset_path] as Texture2D
