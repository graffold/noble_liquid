// tank_paint.gdshader — a fermentor's Blender art, painted + see-through (user 12-13).
//
// TEXTURE      <key>_idle.png    the factory stainless render (also everything unpainted)
// tex_lit      <key>_lit.png     R diffuse (white matte) · G soft sheen · B sharp gloss
// tex_metal    <key>_metal.png   R mirror-metal reflection · G/B camera-space normal
// tex_mask     <key>_mask.png    R body · G dome + weld seams · B pipes + manway
// tex_liquid   <key>_liquid.png  R height inside the beer volume (0 bottom → 1 top) · A inside
//
// Each zone = a colour + a finish. Finish 0 = factory stainless (the render, tinted);
// 1.. = the can finishes (LiveryDesign.FINISH_NAMES order), rebuilt from the light passes.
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

uniform float see = 0.0;
uniform float fill_h = 0.0;
uniform vec3 beer_col = vec3(0.80, 0.58, 0.22);
uniform float krausen = 0.0;

varying vec2 world_pos;
uniform vec2 hole_center = vec2(0.0);
uniform float hole_radius = 0.0;
uniform float hole_soft = 20.0;
uniform float hole_min_alpha = 0.45;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

// The data layers (height, normals) come out of Blender's Standard view as
// sRGB-encoded PNGs: decode them back to the linear values they were rendered as.
float to_lin(float x) {
	return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4);
}

vec3 hue_shift(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

vec3 rainbow(float t) {
	return 0.5 + 0.5 * cos(6.28318 * (t + vec3(0.0, 0.33, 0.67)));
}

float hash1(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

vec3 finish(int f, vec3 c, vec3 base, vec4 lit, vec4 met, vec2 uv, vec2 px) {
	float d = lit.r;
	float ss = lit.g;
	float sh = lit.b;
	float m = met.r;
	vec2 n = vec2(to_lin(met.g), to_lin(met.b)) * 2.0 - 1.0;
	if (f == 0) { return base * c; }                                             // factory stainless
	if (f == 1) { return c * (0.10 + 0.85 * d); }                                // matte
	if (f == 2) { return c * (0.08 + 0.82 * d) + vec3(sh * 0.9); }               // gloss
	if (f == 3) { return c * (0.22 * d + 0.90 * m) + mix(c, vec3(1.0), 0.5) * ss * 0.5; }  // metallic
	if (f == 4) {                                                                  // pearlescent
		vec3 b = c * (0.10 + 0.80 * d) + vec3(ss * 0.45);
		return mix(b, hue_shift(b, n.x * 1.2 + n.y * 0.6), 0.45);
	}
	if (f == 5) { return mix(vec3(1.0), c, 0.55) * m * 1.15 + vec3(sh * 0.75); } // chrome
	if (f == 6) { return c * (0.28 * d + 0.75 * m) + vec3(sh * 0.5); }           // polished steel
	if (f == 7) { return c * (0.08 + 0.85 * d) + vec3(ss * 0.32); }              // satin
	if (f == 8) {                                                                  // brushed aluminum
		float st = (hash1(floor(px.y * 0.5)) - 0.5) * 0.10;
		return c * (0.38 * d + 0.55 * m) + vec3(ss * 0.28 + st);
	}
	if (f == 9) {                                                                  // holographic
		return c * (0.06 + 0.55 * d) + rainbow(n.x * 1.6 + n.y * 1.1 + uv.y * 3.0) * (0.2 + 0.6 * ss) + vec3(sh * 0.4);
	}
	return c * (0.05 + 0.78 * d) + c * 0.06 * (1.0 - d);                         // soft-touch
}

void fragment() {
	vec4 idle = texture(TEXTURE, UV);
	vec3 rgb = idle.rgb;
	float a = idle.a;
	if (has_passes) {
		vec4 mk = texture(tex_mask, UV);
		float s = mk.r + mk.g + mk.b;
		if (s > 0.02) {
			vec4 lit = texture(tex_lit, UV);
			vec4 met = texture(tex_metal, UV);
			vec2 px = UV / TEXTURE_PIXEL_SIZE;
			vec3 p = (mk.r * finish(fin_body, col_body, idle.rgb, lit, met, UV, px)
					+ mk.g * finish(fin_trim, col_trim, idle.rgb, lit, met, UV, px)
					+ mk.b * finish(fin_fit, col_fit, idle.rgb, lit, met, UV, px)) / s;
			rgb = mix(idle.rgb, clamp(p, 0.0, 1.0), clamp(s, 0.0, 1.0));
		}
		if (see > 0.001) {
			vec4 lq = texture(tex_liquid, UV);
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
	COLOR = vec4(rgb, a) * vec4(1.0, 1.0, 1.0, COLOR.a);
	if (hole_radius > 0.0) {
		float dd = distance(world_pos, hole_center);
		float h = smoothstep(hole_radius - hole_soft, hole_radius, dd);
		COLOR.a *= max(h, hole_min_alpha);
		float rim = (1.0 - h) * smoothstep(hole_radius - hole_soft - 3.0, hole_radius - hole_soft, dd);
		COLOR.rgb *= (1.0 - 0.30 * rim);
	}
}
