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
