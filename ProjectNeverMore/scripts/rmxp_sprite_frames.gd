extends RefCounted

const DIRECTION_ROWS := {
	"down": 0,
	"left": 1,
	"right": 2,
	"up": 3,
}
const WALK_PATTERN := [0, 1, 2, 1]


static func build(texture: Texture2D) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.clear_all()
	if texture == null or texture.get_width() % 4 != 0 or texture.get_height() % 4 != 0:
		push_error("RMXP character sheet must be divisible into a 4 x 4 frame grid.")
		return frames
	var frame_size := Vector2i(int(texture.get_width() / 4.0), int(texture.get_height() / 4.0))
	for animation_name: String in DIRECTION_ROWS:
		frames.add_animation(animation_name)
		frames.set_animation_speed(animation_name, 6.0)
		frames.set_animation_loop(animation_name, true)
		for column in WALK_PATTERN:
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = Rect2i(column * frame_size.x, int(DIRECTION_ROWS[animation_name]) * frame_size.y, frame_size.x, frame_size.y)
			frames.add_frame(animation_name, atlas)
	return frames
