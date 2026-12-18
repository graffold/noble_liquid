// Storybook-gouache look for the 3D brewery (characters + equipment + room).
// Each light paints the surface in three flat toon bands (cool shadow / mid / warm light)
// with brush-noise edges, plus a warm rim. Matches the Blender renders in
// art work/characters 3d/gouache/render_gouache.py.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_tex = false;
uniform vec4 albedo_col : source_color = vec4(1.0);
// worksuit: split the baked texture into flat denim / tee colours by brightness
uniform bool two_tone = false;
uniform vec4 tone_dark : source_color = vec4(0.12, 0.16, 0.30, 1.0);
uniform vec4 tone_light : source_color = vec4(0.55, 0.14, 0.11, 1.0);
// hair cards: flat painted colour, texture alpha only gives the cut-out
uniform bool flat_color = false;
uniform bool alpha_cut = false;
uniform bool metal = false;
uniform vec3 band_shadow = vec3(0.46, 0.44, 0.62);
uniform vec3 band_mid = vec3(0.84, 0.80, 0.78);
uniform vec3 band_light = vec3(1.08, 1.02, 0.92);
uniform vec3 rim_col = vec3(0.22, 0.14, 0.06);
uniform float brush = 0.10;
uniform float brush_scale = 34.0;

varying vec3 obj_pos;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
	           mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	obj_pos = VERTEX;
}

void fragment() {
	vec4 t = has_tex ? texture(albedo_tex, UV) : vec4(1.0);
	vec3 base = flat_color ? albedo_col.rgb : t.rgb * albedo_col.rgb;
	if (two_tone) {
		float l = dot(t.rgb, vec3(0.299, 0.587, 0.114));
		base = l > 0.62 ? tone_light.rgb : tone_dark.rgb;
	}
	ALBEDO = base;
	if (alpha_cut) {
		ALPHA = t.a;
		ALPHA_SCISSOR_THRESHOLD = 0.45;
	}
	// warm lamp rim on the silhouette
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	EMISSION = rim_col * step(0.55, 1.0 - facing) * 0.8;
}

void light() {
	float nl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
	nl += (vnoise(obj_pos * brush_scale) - 0.5) * brush;
	vec3 band = nl < 0.42 ? band_shadow : (nl < 0.72 ? band_mid : band_light);
	if (metal && nl > 0.9) {
		band = vec3(1.5, 1.45, 1.35);
	}
	DIFFUSE_LIGHT += band * LIGHT_COLOR / PI * ATTENUATION;
}
