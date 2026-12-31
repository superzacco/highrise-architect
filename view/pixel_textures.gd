class_name PixelTextures
extends RefCounted
## Tiny grayscale textures made in code, sampled with nearest filtering for a PS1 look.
## Vertex and albedo colors tint them.

const SIZE := 32


static func noise(seed_value: int, low: float, high: float) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y: int in SIZE:
		for x: int in SIZE:
			var v := rng.randf_range(low, high)
			image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Four square tiles per texture, with darker grout.
static func tiles(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var half := SIZE / 2
	for y: int in SIZE:
		for x: int in SIZE:
			var v := rng.randf_range(0.9, 1.0)
			if (x / half + y / half) % 2 == 1:
				v -= 0.08
			if x % half == 0 or y % half == 0:
				v = 0.68
			image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Courses of bricks with darker mortar.
static func bricks(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var shades: Array[float] = []
	for i: int in 16:
		shades.append(rng.randf_range(0.82, 1.0))
	for y: int in SIZE:
		var row := y / 8
		for x: int in SIZE:
			var along := (x + (row % 2) * 8) % SIZE
			var v := shades[(row * 2 + along / 16) % 16] - rng.randf_range(0.0, 0.05)
			if y % 8 == 0 or along % 16 == 0:
				v = 0.56
			image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Upright wooden boards.
static func planks(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var shade := 1.0
	for x: int in SIZE:
		if x % 8 == 0:
			shade = rng.randf_range(0.8, 1.0)
		for y: int in SIZE:
			var v := 0.5 if x % 8 == 0 else shade - rng.randf_range(0.0, 0.08)
			image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Sheet panels with seams and rivets.
static func panels(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y: int in SIZE:
		for x: int in SIZE:
			var v := rng.randf_range(0.9, 0.95)
			if x % 16 == 0 or y == 0:
				v = 0.55
			elif x % 16 == 1:
				v = 1.0
			elif (x % 16 == 3 or x % 16 == 13) and y % 8 == 4:
				v = 0.6
			image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Floor boards, four to a cell, with staggered ends.
static func floor_boards(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for board: int in 4:
		var shade := rng.randf_range(0.82, 1.0)
		var end := rng.randi_range(2, SIZE - 3)
		for y: int in range(board * 8, board * 8 + 8):
			for x: int in SIZE:
				var v := 0.6 if y % 8 == 0 or x == end else shade - rng.randf_range(0.0, 0.07)
				image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Plain poured floor with a joint along two sides.
static func slab_joints(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y: int in SIZE:
		for x: int in SIZE:
			var v := rng.randf_range(0.88, 1.0)
			if x == 0 or y == 0:
				v = 0.75
			image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Two light and two dark squares to a cell.
static func checker() -> ImageTexture:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y: int in SIZE:
		for x: int in SIZE:
			var v := 0.22 if (x / (SIZE / 2) + y / (SIZE / 2)) % 2 == 1 else 1.0
			image.set_pixel(x, y, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Lit material with a pixel texture. Triplanar, so boxes of any size get the same texel density.
static func material(texture: Texture2D, color: Color = Color.WHITE, triplanar: bool = true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.albedo_color = color
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mat.roughness = 1.0
	mat.metallic_specular = 0.1
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	if triplanar:
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3(0.5, 0.5, 0.5)
	return mat
