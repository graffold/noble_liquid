// outside_ground.gdshader — the outside map's ground (on World/Grass).
// Reads the WatershedManager grid (data_tex: R = elevation 0..1, G = water 0..1,
// B = trench) and smooths it bicubically into rolling ground, so the player can
// SEE hills and slopes, not just in the topo overlay:
//   • painterly grass: two scales of colour variation, speckle, short blade streaks
//   • hillshade lit from the south-west, the same sun the buildings use
//   • drier yellow-green on high ground, lusher darker green in the hollows
//   • exposed earth on steep banks, faint contour lines every half tier
//   • puddles: wet mud margin, pale shoreline, depth colour, slow ripples
//   • dug trenches as muddy channels
shader_type canvas_item;

uniform sampler2D data_tex : filter_linear, repeat_disable;
uniform vec2 grid_origin = vec2(60.0, 20.0);
uniform float cell_px = 200.0;
uniform vec2 grid_size = vec2(20.0, 7.0);
uniform vec2 rect_origin = vec2(60.0, -900.0);
uniform vec2 rect_size = vec2(4000.0, 2300.0);
uniform float max_tier = 4.0;
uniform float tier_m = 1.6;          // visual metres per elevation tier
uniform float px_per_m = 54.7;
uniform float snow : hint_range(0.0, 1.0) = 0.0;   // 1 = it is snowing today
// the forest's meadow (WatershedView.season_look): same grass, same season colours
uniform sampler2D meadow_tex : repeat_enable, filter_linear_mipmap;
uniform float meadow : hint_range(0.0, 1.0) = 0.0;
uniform float meadow_tile = 256.0;
uniform vec4 season_tint = vec4(1.0);              // rgb = multiply, a = saturation
uniform float frost : hint_range(0.0, 1.0) = 0.0;  // 1 = winter: hoar frost in drifts
uniform float relief = 4.0;          // hillshade exaggeration so gentle slopes still read

// sin-free hash (Dave Hoskins): stays smooth at large world coords, where the
// classic sin() hash loses precision on some GPUs and shows up as blocky squares.
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
	           mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) {
	float a = 0.5, s = 0.0;
	for (int i = 0; i < 4; i++) { s += a * vnoise(p); p *= 2.03; a *= 0.5; }
	return s;
}

vec4 cubic_w(float v) {
	vec4 n = vec4(1.0, 2.0, 3.0, 4.0) - v;
	vec4 s = n * n * n;
	float x = s.x;
	float y = s.y - 4.0 * s.x;
	float z = s.z - 4.0 * s.y + 6.0 * s.x;
	float w = 6.0 - x - y - z;
	return vec4(x, y, z, w) * (1.0 / 6.0);
}
// Bicubic B-spline sample of the data grid; g in texel units (texel i spans [i, i+1]).
vec4 field(vec2 world) {
	vec2 g = (world - grid_origin) / cell_px - 0.5;
	vec2 inv = 1.0 / grid_size;
	vec2 fxy = fract(g);
	g -= fxy;
	vec4 xc = cubic_w(fxy.x), yc = cubic_w(fxy.y);
	vec4 c = g.xxyy + vec2(-0.5, 1.5).xyxy;
	vec4 s = vec4(xc.xz + xc.yw, yc.xz + yc.yw);
	vec4 off = (c + vec4(xc.yw, yc.yw) / s) * inv.xxyy;
	vec4 s0 = texture(data_tex, off.xz), s1 = texture(data_tex, off.yz);
	vec4 s2 = texture(data_tex, off.xw), s3 = texture(data_tex, off.yw);
	float sx = s.x / (s.x + s.y), sy = s.z / (s.z + s.w);
	return mix(mix(s3, s2, sx), mix(s1, s0, sx), sy);
}
float height_m(vec2 world) { return field(world).r * max_tier * tier_m; }

void fragment() {
	vec2 w = rect_origin + UV * rect_size;          // world px
	vec4 f = field(w);
	float h = f.r * max_tier * tier_m;

	// slope from the smoothed height (metres per metre)
	float e = 36.0;
	float hx = (height_m(w + vec2(e, 0.0)) - height_m(w - vec2(e, 0.0))) / (2.0 * e / px_per_m);
	float hz = (height_m(w + vec2(0.0, e)) - height_m(w - vec2(0.0, e))) / (2.0 * e / px_per_m);
	vec3 n = normalize(vec3(-hx * relief, 1.0, -hz * relief));
	vec3 sun = normalize(vec3(-0.55, 0.75, 0.45));   // from the south-west, like the buildings
	float shade = dot(n, sun) / sun.y;
	float slope = length(vec2(hx, hz)) * relief;

	// grass
	float big = fbm(w / 520.0);
	float mid = fbm(w / 90.0 + 13.0);
	float speck = vnoise(w / 7.0);
	float blades = vnoise(vec2(w.x / 2.2, w.y / 9.0));
	vec3 col = mix(vec3(0.31, 0.50, 0.21), vec3(0.42, 0.60, 0.25), big);
	col = mix(col, vec3(0.50, 0.58, 0.27), smoothstep(0.45, 0.75, mid) * 0.35);         // sun-dried patches
	col = mix(col, vec3(0.56, 0.60, 0.30), clamp(f.r * 0.45 + slope * 0.15, 0.0, 1.0) * 0.45);   // high ground drier
	col = mix(col, vec3(0.20, 0.40, 0.21), (1.0 - f.r) * 0.32);                            // hollows lusher
	col *= 0.94 + 0.08 * speck;
	col *= 0.94 + 0.10 * smoothstep(0.55, 0.9, blades);
	if (meadow > 0.0) {
		vec3 g = texture(meadow_tex, w / meadow_tile).rgb;
		g *= 0.90 + 0.20 * big;
		g = mix(g, g * vec3(1.10, 1.03, 0.86), f.r * 0.5);          // high ground drier here too
		col = mix(col, g, meadow);
		col = mix(vec3(dot(col, vec3(0.299, 0.587, 0.114))), col, season_tint.a) * season_tint.rgb;
		col = mix(col, vec3(0.74, 0.80, 0.84), frost * 0.38 * smoothstep(0.42, 0.68, mid));
	}
	// exposed earth on steep banks
	col = mix(col, vec3(0.47, 0.39, 0.27), smoothstep(0.55, 1.2, slope) * 0.55);

	// faint contour lines every half tier
	float t = h / (tier_m * 0.5);
	float d = abs(fract(t + 0.5) - 0.5);
	float aa = max(fwidth(t), 1e-4);
	float line = 1.0 - smoothstep(aa * 0.6, aa * 1.6, d);
	col = mix(col, col * 0.74, line * 0.42);

	// hillshade
	col *= clamp(0.55 + 0.45 * shade, 0.62, 1.28);

	// a blanket of snow: blue in the hollows and drift shadows, grass tips poking through
	if (snow > 0.0) {
		vec3 white = mix(vec3(0.74, 0.81, 0.90), vec3(0.93, 0.95, 0.98), smoothstep(0.25, 0.7, mid));   // as in forest_floor
		white *= clamp(0.72 + 0.28 * shade, 0.75, 1.03);
		white += (speck - 0.5) * 0.03;
		float tips = smoothstep(0.60, 0.80, mid) * smoothstep(0.55, 0.85, blades);
		col = mix(col, mix(white, vec3(0.52, 0.56, 0.38), tips * 0.75), snow);
	}

	// trenches: muddy channels
	col = mix(col, vec3(0.30, 0.24, 0.15) * clamp(shade, 0.7, 1.1), smoothstep(0.42, 0.6, f.b) * 0.75);

	// water
	// Water settles into the ground's small hollows: a fine "micro-terrain" decides
	// WHERE it pools, the cell's water amount decides how much of it fills. Light
	// water = a few scattered puddles; a soaked low pocket = a pond.
	float wv = f.g;
	float micro = fbm(w / 90.0 + 41.0) * 0.9 + vnoise(w / 40.0) * 0.1;
	micro += (f.r - 0.5) * 0.12;                                   // drains off the higher ground first
	float level = (wv - 0.48) * 1.35;
	float damp = smoothstep(0.15, 0.6, wv) * 0.30;                  // soggy ground overall
	float margin = smoothstep(micro - 0.16, micro, level);           // dark mud round each puddle
	col = mix(col, col * vec3(0.68, 0.64, 0.52), max(damp, margin * 0.75));
	float water = smoothstep(micro, micro + 0.025, level);
	float depth = clamp((level - micro) * 3.2, 0.0, 1.0);
	vec3 wc = mix(vec3(0.47, 0.64, 0.63), vec3(0.15, 0.31, 0.45), depth);
	float rip = vnoise(w / 34.0 + vec2(TIME * 0.35, TIME * 0.21)) * vnoise(w / 19.0 - vec2(TIME * 0.18, TIME * 0.3));
	wc += smoothstep(0.32, 0.55, rip) * 0.10 * depth;
	wc += vec3(0.05) * (shade - 1.0);
	col = mix(col, wc, water * 0.94);
	float shore = water * (1.0 - smoothstep(micro + 0.025, micro + 0.07, level));
	col = mix(col, vec3(0.80, 0.86, 0.82), shore * 0.5);

	COLOR = vec4(col, 1.0);
}
