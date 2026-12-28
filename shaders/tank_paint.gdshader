// tank_paint.gdshader — a fermentor's Blender art, painted + see-through (user 12-13).
//
// TEXTURE      <key>_idle.png    the factory stainless render (also everything unpainted)
// tex_lit      <key>_lit.png     R diffuse (white matte) · G soft sheen · B sharp gloss
// tex_metal    <key>_metal.png   R mirror-metal reflection (unused) · G/B camera-space normal
// tex_mask     <key>_mask.png    R body · G dome + weld seams · B pipes + manway
// tex_liquid   <key>_liquid.png  R height inside the beer volume (0 bottom → 1 top) · A inside
//
// Each zone = a colour + a finish. Finish 0 = factory stainless (the render, tinted);
// 1.. = the can finishes (LiveryDesign.FINISH_NAMES order). The shine is a reflection of
// a brewery room (two tall windows, a ceiling light, a dark floor) looked up from the
// normal pass, so it follows the wall, dome, cone and pipes. Sizes are in real metres
// (TankPaint.apply_meta): grain and lights look finer on a big tank than on a small one.
// `see` (0 solid → 1) fades the tank when the player walks behind it and shows the
// beer inside at its real level in its SRM colour. The walk-behind window (hole_*)
// matches VesselSilhouette's.
shader_type canvas_item;

uniform sampler2D tex_lit : filter_linear_mipmap;
uniform sampler2D tex_metal : filter_linear_mipmap;
uniform sampler2D tex_mask : filter_linear_mipmap;
uniform sampler2D tex_liquid : filter_linear_mipmap;
uniform bool has_passes = false;

uniform vec3 col_body = vec3(1.0);
uniform vec3 col_trim = vec3(1.0);
uniform vec3 col_fit = vec3(1.0);
uniform int fin_body = 0;
uniform int fin_trim = 0;
uniform int fin_fit = 0;

// the tank's real shape (TankPaint.apply_meta)
uniform float radius_px = 70.0;     // shell radius, texture px
uniform float shell_top = 0.0;      // shell top / bottom, texture px
uniform float shell_bot = 600.0;
uniform bool lying = false;         // a horizontal tank
uniform float grain = 1.0;          // 0 = no brush lines (a skid of several vessels)

const float PX_PER_M = 109.4;       // art px per metre across the floor
const float PX_PER_M_UP = 70.0;     // ... and up the tank

// Tanks stand in rows, so the shadow on the floor is drawn by itself, under all of them
// (TankFloor.seat_shadow): 0 = the whole picture, 1 = tank only, 2 = floor shadow only.
// 3 = a picture that only holds things beside the tank (the blow-off hose + bucket).
uniform int part = 0;

// How far overhead the tank is seen from (TankView): 1 = as rendered, 0 = straight down.
uniform float lean = 1.0;
uniform vec2 foot = vec2(0.0);      // where its middle meets the floor, texture px
uniform vec2 shape_r = vec2(1.0);   // shell radius, outlet radius
uniform vec4 shape_z = vec4(0.0);   // heights: outlet, shell bottom, shell top, + dome
uniform bool ghost = false;         // a placing ghost: takes the green / red tint
uniform bool dish = false;          // dished bottom (bright tank), not a cone

uniform float see = 0.0;
uniform float fill_h = 0.0;
uniform vec3 beer_col = vec3(0.80, 0.58, 0.22);
uniform float krausen = 0.0;

varying vec2 world_pos;
varying vec4 own;                   // the sprite's own modulate, before any texture
uniform vec2 hole_center = vec2(0.0);
uniform float hole_radius = 0.0;
uniform float hole_soft = 20.0;
uniform float hole_min_alpha = 0.45;

void vertex() {
	own = COLOR;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

// The data layers (height, normals) come out of Blender's Standard view as
// sRGB-encoded PNGs: decode them back to the linear values they were rendered as.
float to_lin(float x) {
	return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4);
}

// The height of the tank's surface seen at p (texture px from `foot`) when height leans
// up the picture by k. -1 = p isn't on the body.
float surface(vec2 p, float k) {
	float R = shape_r.x;
	float c2 = R * R - p.x * p.x;
	if (c2 <= 0.0) { return -1.0; }
	float yc = sqrt(c2);
	float a = p.y + k * shape_z.z;
	float b = k * shape_z.w;
	float m = R * R + b * b;
	float disc = a * a * b * b - m * (a * a - c2);
	if (disc >= 0.0) {                                     // the dome
		float s = (sqrt(disc) - a * b) / m;
		if (s >= 0.0) { return shape_z.z + shape_z.w * s; }
	}
	float z = (yc - p.y) / k;                              // the shell's front
	if (z > shape_z.z) { return -1.0; }
	if (z >= shape_z.y) { return z; }
	float deep = shape_z.y - shape_z.x;
	if (dish) {
		a = p.y + k * shape_z.y;
		b = k * deep;
		m = R * R + b * b;
		disc = a * a * b * b - m * (a * a - c2);
		float w = disc >= 0.0 ? (a * b - sqrt(disc)) / m : -1.0;
		return w >= 0.0 && w <= 1.0 ? shape_z.y - deep * w : -1.0;
	}
	float q = (R - shape_r.y) / deep;                      // the cone's front
	float r0 = shape_r.y - q * shape_z.x;
	float A = q * q - k * k;
	float B = r0 * q - p.y * k;
	float C = r0 * r0 - p.x * p.x - p.y * p.y;
	disc = B * B - A * C;
	if (disc < 0.0) { return -1.0; }
	A = abs(A) < 0.0001 ? 0.0001 : A;
	float z1 = (-B + sqrt(disc)) / A;
	float z2 = (-B - sqrt(disc)) / A;
	float best = -1.0;
	if (z1 >= shape_z.x && z1 <= shape_z.y && p.y + k * z1 >= 0.0) { best = z1; }
	if (z2 >= shape_z.x && z2 <= shape_z.y && p.y + k * z2 >= 0.0) { best = max(best, z2); }
	return best;
}

bool on_render_body(vec2 p) {
	return surface(p, 1.0) >= 0.0 || surface(p - vec2(0.0, 3.0), 1.0) >= 0.0;
}

// Where in the render to look for what is seen at p when tipped. xy = the place (from
// `foot`), z = how much the render is squeezed there, w = 0 when there's nothing.
vec4 tipped(vec2 p) {
	if (part != 3) {
		float z = surface(p, lean);
		if (z >= 0.0) {
			return vec4(p.x, p.y - z * (1.0 - lean), z < shape_z.z ? 1.0 / lean : 1.0, 1.0);
		}
		float ax = abs(p.x);
		if (ax < shape_r.x) {
			if (p.y < -lean * shape_z.z) {                 // lugs round the dome's far rim
				return vec4(p.x, p.y - shape_z.z * (1.0 - lean), 1.0, 1.0);
			}
			float toe = shape_r.x * 0.75 - 34.0;           // the front legs; feet + rail as they are
			vec2 leg = vec2(p.x, p.y < toe ? toe - (toe - p.y) / lean : p.y);
			if ((ax > shape_r.x * 0.45 || p.y > toe) && !on_render_body(leg)) {
				return vec4(leg, p.y < toe ? 1.0 / lean : 1.0, 1.0);
			}
			if (ax > shape_r.x * 0.45) { return vec4(0.0); }
		}
	}
	if (p.y < -lean * shape_z.z) {                         // pipes level with the dome
		return vec4(p.x, p.y - shape_z.z * (1.0 - lean), 1.0, 1.0);
	}
	vec2 side = vec2(p.x, p.y < 0.0 ? p.y / lean : p.y);   // pipes beside it, outlet valve
	if (part != 3 && on_render_body(side)) { return vec4(0.0); }
	return vec4(side, p.y < 0.0 ? 1.0 / lean : 1.0, 1.0);
}

vec3 rainbow(float t) {
	return 0.5 + 0.5 * cos(6.28318 * (t + vec3(0.0, 0.33, 0.67)));
}

float hash1(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

float noise1(float x) {
	float i = floor(x);
	return mix(hash1(i), hash1(i + 1.0), smoothstep(0.0, 1.0, x - i));
}

// Brush lines `per_m` to the metre; they melt away when finer than a screen pixel.
float brush_lines(float m, float per_m) {
	float x = m * per_m;
	return (noise1(x) - 0.5) * (1.0 - smoothstep(0.35, 0.9, fwidth(x)));
}

// Camera-space normal → world (x right, y up, z toward the viewer). The art camera
// looks down 30 degrees.
vec3 world_normal(vec2 n) {
	float l = length(n);
	n /= max(l, 1.0);
	float nz = sqrt(max(0.0, 1.0 - dot(n, n)));
	return vec3(n.x, n.y * 0.866 + nz * 0.5, nz * 0.866 - n.y * 0.5);
}

// The normal at uv, evened out over its neighbours: the pass is 8-bit and a little
// grainy, which would make a mirror edge crawl. Pixels across a crease are left out.
// z = how much of the patch agreed (low on thin edges, where a glint would sparkle).
vec3 smooth_normal(sampler2D tex, vec2 uv, vec2 texel, vec2 gx, vec2 gy) {
	vec2 g = textureGrad(tex, uv, gx, gy).gb;
	vec2 mid = vec2(to_lin(g.x), to_lin(g.y)) * 2.0 - 1.0;
	bool lost = length(mid) > 1.25;                    // a black pixel: borrow from around it
	vec2 sum = lost ? vec2(0.0) : mid;
	float wt = lost ? 0.0 : 1.0;
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			g = textureGrad(tex, uv + vec2(float(x), float(y)) * texel, gx, gy).gb;
			vec2 q = vec2(to_lin(g.x), to_lin(g.y)) * 2.0 - 1.0;
			float w = length(q) > 1.25 ? 0.0 : (lost ? 1.0 : 1.0 - smoothstep(0.15, 0.40, distance(q, mid)));
			sum += q * w;
			wt += w;
		}
	}
	return wt > 0.0 ? vec3(sum / wt, smoothstep(0.35, 0.75, wt / 26.0)) : vec3(0.0, -0.5, 0.0);
}

float light_bar(float x, float centre, float half_w, float soft) {
	return 1.0 - smoothstep(half_w - soft * 0.5, half_w + soft, abs(x - centre));
}

// What the steel mirrors. x = the lights, y = the bright rim, z = the room behind them.
// Lights are placed by the angle round the tank / up its curve that catches them.
vec3 room(vec3 n, float soft) {
	const vec3 v = vec3(0.0, 0.5, 0.866);
	vec3 r = 2.0 * dot(n, v) * n - v;
	float round_a = degrees(atan(n.x, n.z));
	float up_a = degrees(atan(n.y, n.z));
	// the same window covers less of a bigger tank
	float w = clamp(sqrt(0.65 * PX_PER_M / radius_px), 0.65, 1.15);
	float sd = 2.0 + soft * 22.0;
	float gain = 1.0 - soft * 0.45;
	float tall = 1.0 - smoothstep(0.35, 0.85, n.y);
	float win = light_bar(round_a, -32.0, 7.0 * w, sd) + 0.55 * light_bar(round_a, 38.0, 2.6 * w, sd);
	float tube = (0.8 * light_bar(up_a, 70.0, 5.0 * w, sd) + 0.4 * light_bar(up_a, 24.0, 2.5 * w, sd))
			* smoothstep(0.15, 0.5, n.y);
	float rim = smoothstep(68.0, 88.0, abs(round_a)) * (1.0 - smoothstep(0.1, 0.4, abs(n.y)));
	float back = mix(0.36, 0.56, smoothstep(-0.25 - soft * 0.4, 0.15 + soft * 0.4, r.y));
	back += 0.10 * smoothstep(0.2, 1.0, r.y);
	return vec3(min(win * tall + tube, 1.0) * gain, rim * gain, back);
}

vec3 finish(int f, vec3 c, vec3 base, vec4 lit, vec3 nrm, vec2 px) {
	if (f == 0) { return base * c; }                                             // factory stainless
	vec3 n = world_normal(nrm.xy);
	// metres along the tank: up an upright shell (rings bow with its curve), or
	// down the length of a lying one
	float along = lying ? px.x / PX_PER_M : (px.y - radius_px * n.z) / PX_PER_M_UP;
	float wall = lying ? 1.0 - smoothstep(0.2, 0.5, abs(n.x)) : 1.0 - smoothstep(0.08, 0.3, abs(n.y));
	float down = clamp((px.y - shell_top) / max(shell_bot - shell_top, 1.0), 0.0, 1.0);
	vec3 keep = vec3(nrm.z, nrm.z, 1.0);
	// paint: soft roundness + the render's own cast shadows
	float form = 0.76 + 0.26 * dot(n, vec3(-0.45, 0.50, 0.74));
	float paint = form * (0.25 + 0.75 * lit.r);
	// metal: pipes darken the steel behind them, and it dims toward the floor
	float shade = mix(0.62, 1.0, smoothstep(0.0, 0.75, lit.r)) * mix(0.70, 1.0, smoothstep(0.02, 0.18, lit.b));
	shade *= 1.06 - 0.16 * down;
	if (f == 1) { return c * (0.06 + 0.94 * paint); }                            // matte
	if (f == 2) {                                                                  // gloss
		vec3 e = room(n, 0.05) * keep;
		return c * (0.04 + 0.90 * paint) + vec3(e.x * 0.50 + e.y * 0.30) * shade;
	}
	if (f == 3) {                                                                  // metallic
		vec3 e = room(n, 0.18) * keep;
		return c * (0.42 * paint + 0.75 * e.z + 0.55 * e.x) * shade + vec3(e.x * 0.32 + e.y * 0.30) * shade;
	}
	if (f == 4) {                                                                  // pearlescent
		vec3 e = room(n, 0.45) * keep;
		float edge = smoothstep(0.45, 1.0, 1.0 - dot(n, vec3(0.0, 0.5, 0.866)));
		vec3 b = c + vec3(0.10, 0.05, 0.26) * smoothstep(0.05, 0.6, e.x) + vec3(0.26, 0.17, -0.04) * edge;
		return b * (0.06 + 0.88 * paint) + mix(vec3(1.0), b, 0.35) * (e.x * 0.42 + e.y * 0.30) * shade;
	}
	if (f == 5) {                                                                  // chrome
		vec3 e = room(n, 0.0) * keep;
		return (c * (e.z * 0.85 + e.x * 0.75 + e.y * 0.55) + vec3(e.x * 0.28 + e.y * 0.18)) * shade;
	}
	if (f == 6) {                                                                  // polished steel
		vec3 e = room(n, 0.28) * keep;
		return (c * (e.z * 1.05 + e.x * 0.70 + e.y * 0.45) + vec3(e.x * 0.14 + e.y * 0.10)) * shade;
	}
	if (f == 7) {                                                                  // satin
		vec3 e = room(n, 0.75) * keep;
		return c * (0.05 + 0.90 * paint) + vec3(e.x * 0.34 + e.y * 0.12) * shade;
	}
	if (f == 8) {                                                                  // brushed aluminum
		vec3 e = room(n, 0.60) * keep;
		float g = (brush_lines(along, 26.0) + 0.7 * brush_lines(along + 7.3, 61.0)) * wall * grain * (lying ? 0.5 : 1.0);
		return (c * (e.z * 1.25 + e.x * 0.85 + e.y * 0.35) + vec3(e.x * 0.10)) * shade * (1.0 + 0.20 * g);
	}
	if (f == 9) {                                                                  // holographic
		vec3 e = room(n, 0.10) * keep;
		// foil bands ~0.9 m apart, slanting round the shell
		float t = along * 0.55 * grain + n.x * 0.9 + n.y * 0.6;
		vec3 foil = mix(vec3(0.5), rainbow(t), 0.75);
		return (c * (e.z * 0.95 + e.x * 0.45) + foil * (0.20 + 0.30 * e.x + 0.22 * e.y) + vec3(e.x * 0.22)) * shade;
	}
	return c * (0.12 + 0.76 * paint) + c * 0.14 * smoothstep(0.6, 1.0, abs(n.x)); // soft-touch
}

void fragment() {
	vec2 uv = UV;
	vec2 gx = dFdx(UV);
	vec2 gy = dFdy(UV);
	float here = 1.0;
	bool tip = lean < 0.999;
	if (tip && part != 2) {
		vec4 t = tipped(UV / TEXTURE_PIXEL_SIZE - foot);
		uv = (t.xy + foot) * TEXTURE_PIXEL_SIZE;
		gx.y *= t.z;
		gy.y *= t.z;
		here = t.w * step(0.0, uv.y) * step(uv.y, 1.0);
	}
	vec4 idle = textureGrad(TEXTURE, uv, gx, gy);
	idle.a *= here;
	vec3 rgb = idle.rgb;
	float a = idle.a;
	float shadow = 0.0;
	if (has_passes) {
		vec4 mk = textureGrad(tex_mask, uv, gx, gy);
		float s = mk.r + mk.g + mk.b;
		shadow = (1.0 - smoothstep(0.1, 0.3, s)) * (1.0 - smoothstep(0.62, 0.80, a))
				* (1.0 - smoothstep(0.25, 0.40, max(rgb.r, max(rgb.g, rgb.b))));
		if (s > 0.02) {
			vec4 lit = textureGrad(tex_lit, uv, gx, gy);
			vec3 nrm = vec3(0.0);
			if (fin_body + fin_trim + fin_fit > 0) {
				nrm = smooth_normal(tex_metal, uv, TEXTURE_PIXEL_SIZE, gx, gy);
			}
			vec2 px = uv / TEXTURE_PIXEL_SIZE;
			vec3 p = (mk.r * finish(fin_body, col_body, idle.rgb, lit, nrm, px)
					+ mk.g * finish(fin_trim, col_trim, idle.rgb, lit, nrm, px)
					+ mk.b * finish(fin_fit, col_fit, idle.rgb, lit, nrm, px)) / s;
			rgb = mix(idle.rgb, clamp(p, 0.0, 1.0), clamp(s, 0.0, 1.0));
		}
		if (see > 0.001) {
			vec4 lq = textureGrad(tex_liquid, uv, gx, gy) * here;
			lq.r = to_lin(lq.r);
			float ta = a * mix(1.0, 0.22, see);
			float in_beer = lq.a * step(lq.r, fill_h) * step(0.002, fill_h);
			float top = smoothstep(fill_h - 0.012, fill_h, lq.r);
			float foam = krausen > 0.0 ? smoothstep(fill_h - krausen, fill_h - krausen * 0.5, lq.r) : 0.0;
			vec3 b = beer_col * (0.78 + 0.30 * (1.0 - lq.r)) + vec3(0.10 * top);
			b = mix(b, vec3(0.94, 0.89, 0.76), foam);
			float ba = in_beer * see * 0.92;
			float oa = ta + ba * (1.0 - ta);
			if (oa > 0.001) {
				rgb = (rgb * ta + b * ba * (1.0 - ta)) / oa;
			}
			a = oa;
		}
	}
	if (part == 1) { a *= 1.0 - shadow; }
	if (part == 2) {
		// the render cuts long shadows off at the picture's edge: let them fade out instead
		vec2 e = min(UV, 1.0 - UV) / TEXTURE_PIXEL_SIZE;
		a = idle.a * shadow * smoothstep(0.0, 36.0, min(e.x, e.y));
		rgb = idle.rgb;
		if (tip) {
			// a tipped tank throws a short shadow, and shows floor the render had it standing on
			vec2 q = (UV / TEXTURE_PIXEL_SIZE - foot) / shape_r.x - vec2(0.14, 0.10);
			float soft = 0.55 * (1.0 - smoothstep(0.75, 1.25, length(q)));
			a = mix(soft, a * idle.a, smoothstep(0.75, 1.0, lean));
			rgb = mix(vec3(0.02), rgb, smoothstep(0.75, 1.0, lean));
		}
	}
	// COLOR comes in holding the picture's alpha at UV: the wrong place once it's tipped
	COLOR = vec4(rgb, a * (!tip ? COLOR.a : (part == 2 ? own.a : own.a * idle.a)));
	if (ghost) { COLOR.rgb *= own.rgb; }
	if (hole_radius > 0.0) {
		float dd = distance(world_pos, hole_center);
		float h = smoothstep(hole_radius - hole_soft, hole_radius, dd);
		COLOR.a *= max(h, hole_min_alpha);
		float rim = (1.0 - h) * smoothstep(hole_radius - hole_soft - 3.0, hole_radius - hole_soft, dd);
		COLOR.rgb *= (1.0 - 0.30 * rim);
	}
}
