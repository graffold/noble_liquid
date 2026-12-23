// forest_floor.gdshader — the forest's ground (user 12-02: "each one have a unique floor
// under it, so rocks can have gravel, and instead of a circle make it look more natural").
// One rect over the whole ground grid. type_map holds ForestGround's ground kind per
// 80 px cell (R = 0 litter, 1 meadow, 2 tall, 3 thicket, 4 rock, 5 mud, 6 marsh reeds,
// 255 = drawn by its own node). The lookup point is pushed about by noise at two scales,
// so the borders between kinds wander like real ground instead of following the grid,
// and each kind draws its own Blender-baked floor tile (art work/forest floors 3d).
shader_type canvas_item;

uniform sampler2D type_map : filter_nearest;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform sampler2D f_litter : repeat_enable, filter_linear_mipmap;
uniform sampler2D f_meadow : repeat_enable, filter_linear_mipmap;
uniform sampler2D f_tall : repeat_enable, filter_linear_mipmap;
uniform sampler2D f_thicket : repeat_enable, filter_linear_mipmap;
uniform sampler2D f_rock : repeat_enable, filter_linear_mipmap;
uniform sampler2D f_mud : repeat_enable, filter_linear_mipmap;
// per kind: rgb = multiply, a = saturation (season)
uniform vec4 t_litter = vec4(1.0);
uniform vec4 t_meadow = vec4(1.0);
uniform vec4 t_tall = vec4(1.0);
uniform vec4 t_thicket = vec4(1.0);
uniform vec4 t_rock = vec4(1.0);
uniform vec4 t_mud = vec4(1.0);
uniform float snow = 0.0;     // 1 = snow on the ground today
uniform float frost = 0.0;    // 1 = winter: hoar frost in drifts
uniform vec2 grid = vec2(122.0, 76.0);
uniform float cell = 80.0;
uniform float tile = 256.0;
uniform float warp_big = 44.0;
uniform float warp_mid = 16.0;
uniform float warp_fine = 5.0;

varying vec2 world;

void vertex() {
	world = VERTEX;
}

float nz(vec2 p) {
	return texture(noise_tex, p).r;
}

int kind_at(vec2 w) {
	ivec2 c = ivec2(floor(w / cell));
	c = clamp(c, ivec2(0), ivec2(grid) - ivec2(1));
	return int(texelFetch(type_map, c, 0).r * 255.0 + 0.5);
}

vec3 floor_col(int k, vec2 uv) {
	vec4 s = vec4(1.0);
	vec3 c = vec3(0.0);
	if (k == 0) { c = texture(f_litter, uv).rgb; s = t_litter; }
	else if (k == 1) { c = texture(f_meadow, uv).rgb; s = t_meadow; }
	else if (k == 2 || k == 6) { c = texture(f_tall, uv).rgb; s = t_tall; }
	else if (k == 3) { c = texture(f_thicket, uv).rgb; s = t_thicket; }
	else if (k == 4) { c = texture(f_rock, uv).rgb; s = t_rock; }
	else { c = texture(f_mud, uv).rgb; s = t_mud; }
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, s.a) * s.rgb;
	if (k == 6) { c *= 0.86; }
	return c;
}

// how much snow each kind holds: open grass goes white, brambles and tall grass poke through
float snow_hold(int k) {
	if (k == 1) { return 0.95; }
	if (k == 2 || k == 6) { return 0.78; }
	if (k == 3) { return 0.7; }
	if (k == 4) { return 0.8; }
	return 0.88;
}

void fragment() {
	vec2 w = world;
	vec2 wb = vec2(nz(w / 1100.0), nz(w / 1100.0 + vec2(0.37, 0.71))) - 0.5;
	vec2 wm = vec2(nz(w / 300.0 + vec2(0.13, 0.52)), nz(w / 300.0 + vec2(0.61, 0.29))) - 0.5;
	vec2 wf = vec2(nz(w / 70.0 + vec2(0.83, 0.07)), nz(w / 70.0 + vec2(0.21, 0.93))) - 0.5;
	vec2 ww = w + wb * warp_big * 2.0 + wm * warp_mid * 2.0 + wf * warp_fine * 2.0;
	int k = kind_at(ww);
	if (k == 255) {
		COLOR = vec4(0.0);
	} else {
		vec2 uv = w / tile;
		vec3 c = floor_col(k, uv);
		// where two kinds meet, the lower ground sits in the taller one's shade
		float e = 0.0;
		e += float(kind_at(ww + vec2(7.0, 0.0)) != k);
		e += float(kind_at(ww - vec2(7.0, 0.0)) != k);
		e += float(kind_at(ww + vec2(0.0, 7.0)) != k);
		e += float(kind_at(ww - vec2(0.0, 7.0)) != k);
		c *= 1.0 - e * 0.035;
		c *= 0.93 + nz(w / 1500.0 + vec2(0.5, 0.5)) * 0.14;   // big soft light/dark drifts
		float lum = dot(c, vec3(0.299, 0.587, 0.114));
		float drift = nz(w / 420.0 + vec2(0.19, 0.64));
		c = mix(c, vec3(0.74, 0.80, 0.84), frost * 0.38 * smoothstep(0.42, 0.68, drift));
		vec3 white = mix(vec3(0.74, 0.81, 0.90), vec3(0.93, 0.95, 0.98), smoothstep(0.25, 0.7, drift));
		white *= 0.94 + 0.12 * smoothstep(0.05, 0.4, lum);          // the ground's relief shows through
		c = mix(c, white, snow * snow_hold(k) * smoothstep(0.02, 0.22, lum + drift * 0.25));
		COLOR = vec4(c, 1.0);
	}
}
