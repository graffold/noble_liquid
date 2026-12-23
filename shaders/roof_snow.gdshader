// roof_snow.gdshader — snow lying on the brewery's buildings (BreweryExterior): an overlay
// that whitens whatever faces up and leaves the walls alone.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

varying vec3 up_normal;

void vertex() {
	up_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	ALBEDO = vec3(0.93, 0.95, 0.98);
	ROUGHNESS = 0.9;
	ALPHA = 0.88 * smoothstep(0.35, 0.6, normalize(up_normal).y);
}
