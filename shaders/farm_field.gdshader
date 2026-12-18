// farm_field.gdshader — paints every farm tile per pixel (soil + crop), so fields
// look like the ground/water: textured, varied and alive (they sway in the wind).
// Fed by farm_grid.gd: data_tex has one texel per tile (nearest):
//   R = crop ct / 15   (FarmPlot.CropType: 1 barley … 8 sugar beet, 0 none)
//   G = growth 0..1
//   B = flags / 255      (1 tilled, 2 watered, 4 trellis, 8 ready)
//   A = 1 where a tile exists
// Tile-local coords: u → east, v → south (0..1). Plants grow "up" = toward v = 0
// and tall ones spill into the tile behind them, like a real field.
shader_type canvas_item;

uniform sampler2D data_tex : filter_nearest, repeat_disable;
uniform vec2 grid_min = vec2(0.0);      // tile coords of texel (0,0)
uniform vec2 grid_dim = vec2(1.0);
uniform float tile_px = 28.0;
uniform vec2 rect_origin = vec2(0.0);   // FarmGrid-local px of this rect's top-left
uniform vec2 rect_size = vec2(28.0);
uniform vec2 world_offset = vec2(0.0);  // FarmGrid's world position (for noise/sway)

const int BARLEY = 1; const int WHEAT = 2; const int RYE = 3; const int OATS = 4;
const int CORN = 5; const int WINTER_BARLEY = 6; const int HOPS = 7; const int BEET = 8;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float seg_dist(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a, ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
	return length(pa - ba * h);
}
vec4 tile_data(vec2 t) {
	vec2 i = t - grid_min;
	if (i.x < 0.0 || i.y < 0.0 || i.x >= grid_dim.x || i.y >= grid_dim.y) return vec4(0.0);
	return texelFetch(data_tex, ivec2(i), 0);
}
bool flag(vec4 d, float bit) { return mod(floor(d.b * 255.0 + 0.5) / bit, 2.0) >= 1.0; }

// ── soil ────────────────────────────────────────────────────────────────────
vec3 soil(vec2 uv, vec4 d, vec2 w) {
	float n = vnoise(w / 3.0), n2 = vnoise(w / 9.0 + 7.0);
	if (!flag(d, 1.0)) {                                   // untilled: trampled grassy dirt
		vec3 dirt = mix(vec3(0.36, 0.30, 0.20), vec3(0.42, 0.35, 0.23), n2);
		vec3 grass = mix(vec3(0.30, 0.46, 0.20), vec3(0.40, 0.55, 0.24), n);
		return mix(dirt, grass, smoothstep(0.58, 0.74, vnoise(w / 1.8 + 3.0)) * 0.65) * (0.9 + 0.15 * n);
	}
	bool wet = flag(d, 2.0);
	vec3 base = wet ? vec3(0.33, 0.22, 0.13) : vec3(0.45, 0.32, 0.19);
	float ph = fract(uv.y * 3.0 + 0.12);                    // three furrows per tile
	float ridge = sin(ph * 6.2832);                         // + lit ridge, − shaded trough
	vec3 c = base * (0.82 + 0.26 * ridge);
	c *= 0.86 + 0.28 * n;                                   // clods and crumbs
	c = mix(c, c * 0.7, smoothstep(0.75, 0.9, vnoise(w / 1.6)) * 0.6);
	if (wet) c += vec3(0.20, 0.22, 0.24) * smoothstep(0.86, 0.95, vnoise(w / 1.3 + 11.0)) * max(ridge, 0.0);   // wet glints
	return c;
}

// ── plants (each returns rgb + coverage) ──────────────────────────────────────
vec4 seedlings(vec2 uv, vec2 seed) {
	vec4 o = vec4(0.0);
	for (int k = 0; k < 3; k++) {
		for (int i = 0; i < 4; i++) {
			vec2 sd = seed * 5.0 + vec2(float(k) * 7.0, float(i) * 3.0);
			vec2 base = vec2((float(i) + 0.5) / 4.0 + (hash(sd) - 0.5) * 0.1, 0.27 + 0.33 * float(k));
			vec2 p = uv - base;
			for (int s = -1; s <= 1; s += 2) {
				vec2 q = p - vec2(float(s) * 0.035, -0.035);
				q = vec2(q.x * 0.8 + q.y * float(s) * 0.6, q.y * 0.8 - q.x * float(s) * 0.6);
				if (length(q / vec2(0.035, 0.018)) < 1.0) o = vec4(vec3(0.42, 0.72, 0.30) * (0.9 + 0.2 * hash(sd + float(s))), 1.0);
			}
			if (abs(p.x) < 0.007 && p.y < 0.0 && p.y > -0.035) o = vec4(0.34, 0.58, 0.24, 1.0);
		}
	}
	return o;
}

vec4 grains(vec2 uv, float f, int ct, vec2 seed, float tm) {
	vec4 o = vec4(0.0);
	float ripe = smoothstep(0.62, 1.0, f);
	vec3 young = ct == WINTER_BARLEY ? vec3(0.38, 0.56, 0.44) : vec3(0.40, 0.63, 0.27);
	vec3 gold = vec3(0.86, 0.72, 0.34);
	if (ct == WHEAT) gold = vec3(0.90, 0.77, 0.43);
	if (ct == RYE) gold = vec3(0.74, 0.64, 0.42);
	if (ct == OATS) gold = vec3(0.86, 0.82, 0.58);
	if (ct == WINTER_BARLEY) gold = vec3(0.80, 0.77, 0.56);
	float H = (0.22 + 0.62 * f) * (ct == RYE ? 1.18 : 1.0);
	for (int k = 0; k < 3; k++) {
		float base = 0.30 + 0.33 * float(k);
		float y = base - uv.y;
		if (y < -0.02 || y > H + 0.16) continue;
		// leafy canopy at the base of the row, so it reads as a stand of crop, not sticks
		float canopyH = H * 0.62;
		if (y > 0.0 && y < canopyH) {
			float nb = vnoise(vec2(uv.x * 52.0 + seed.x * 3.1, y * 11.0 + seed.y * 5.0 + float(k) * 3.0));
			float edge = smoothstep(canopyH * 0.55, canopyH, y);
			if (nb > 0.30 + edge * 0.55) o = vec4(mix(young, gold * 0.8, ripe * 0.9) * (0.5 + 0.5 * (y / canopyH)) * (0.82 + 0.3 * nb), 1.0);
		}
		for (int i = 0; i < 12; i++) {
			vec2 sd = seed * 7.0 + vec2(float(k) * 13.0, float(i) * 3.0);
			float hh = H * (0.82 + 0.18 * hash(sd + 1.7));
			float x0 = (float(i) + 0.5) / 12.0 + (hash(sd) - 0.5) * 0.06;
			float t = clamp(y / hh, 0.0, 1.0);
			float sway = sin(tm * 1.6 + x0 * 5.0 + seed.x * 0.9 + seed.y * 1.3) * 0.03 * t * t + ripe * 0.035 * t * t;
			float x = x0 + sway + (hash(sd + 4.1) - 0.5) * 0.05 * t;
			float dx = uv.x - x;
			vec3 tint = vec3(0.92 + 0.16 * hash(sd + 2.3));
			// leaf blades low on the stalk
			if (y > 0.0 && y < hh * 0.45) {
				float side = hash(sd + 9.0) < 0.5 ? -1.0 : 1.0;
				float lx = dx - side * (y / (hh * 0.45)) * 0.06;
				if (abs(lx) < 0.006 * (1.0 - y / (hh * 0.45)) + 0.002) o = vec4(mix(young, gold * 0.8, ripe * 0.8) * 0.8 * tint, 1.0);
			}
			// stalk
			if (y > 0.0 && y < hh && abs(dx) < 0.011 * (1.0 - 0.4 * t)) {
				vec3 c = mix(young, gold * 0.86, ripe) * (0.62 + 0.45 * t) * tint;
				o = vec4(c, 1.0);
			}
			if (f < 0.45) continue;
			// head
			float hl = ct == RYE ? 0.2 : (ct == WHEAT ? 0.17 : 0.15);
			float hy = y - (hh - hl);
			vec3 hc = mix(young * 1.12, gold, ripe) * tint;
			if (ct == OATS) {
				for (int s = 0; s < 3; s++) {
					vec2 sp = vec2(x + 0.02 * float(s - 1) + 0.01, hh - 0.03 - 0.035 * float(s));
					if (length((uv - vec2(sp.x, base - sp.y)) / vec2(0.012, 0.02)) < 1.0) o = vec4(hc * (0.9 + 0.2 * float(s % 2)), 1.0);
				}
			} else if (hy > 0.0 && hy < hl) {
				float prof = sqrt(sin(3.1416 * hy / hl));
				float hw = (ct == WHEAT ? 0.03 : (ct == RYE ? 0.014 : 0.022)) * prof;
				if (abs(dx) < hw) {
					float kern = step(0.5, fract(hy * (ct == WHEAT ? 46.0 : 60.0) + (dx > 0.0 ? 0.5 : 0.0)));
					o = vec4(hc * (0.82 + 0.26 * kern) * (0.9 + 0.2 * (dx / max(hw, 1e-4) * -0.5 + 0.5)), 1.0);
				}
			}
			// awns (barley, rye, winter barley)
			if (ct == BARLEY || ct == RYE || ct == WINTER_BARLEY) {
				vec2 p = vec2(uv.x, base - uv.y);
				for (int s = -1; s <= 1; s += 2) {
					vec2 a = vec2(x + float(s) * 0.006, hh - hl * 0.3);
					vec2 b = vec2(x + float(s) * 0.035 + sway * 0.5, hh + 0.10);
					if (seg_dist(p, a, b) < 0.0035) o = vec4(mix(hc, vec3(0.95, 0.9, 0.7), 0.35), 1.0);
				}
			}
		}
	}
	return o;
}

vec4 corn(vec2 uv, float f, vec2 seed, float tm) {
	vec4 o = vec4(0.0);
	float ripe = smoothstep(0.62, 1.0, f);
	vec3 leafc = mix(vec3(0.30, 0.55, 0.24), vec3(0.56, 0.58, 0.32), ripe * 0.7);
	for (int j = 0; j < 2; j++) {
		vec2 sd = seed * 3.0 + vec2(float(j) * 5.0, 1.0);
		float x = 0.28 + 0.44 * float(j) + (hash(sd) - 0.5) * 0.06;
		float baseY = 0.96;
		float H = 0.25 + 1.0 * f;
		float y = baseY - uv.y;
		float t = clamp(y / H, 0.0, 1.0);
		float sw = sin(tm * 1.2 + x * 4.0 + seed.x) * 0.025 * t * t;
		float dx = uv.x - (x + sw);
		// leaves: broad, drooping, alternating sides
		for (int k = 0; k < 7; k++) {
			float at = 0.10 + 0.12 * float(k);
			if (at > 0.95) continue;
			float side = (k + j) % 2 == 0 ? -1.0 : 1.0;
			float L = 0.44 * (1.0 - 0.3 * at) * clamp(f * 1.4, 0.3, 1.0);
			float lt = side * dx / L;
			if (lt > 0.0 && lt < 1.0) {
				float cy = at * H + lt * 0.10 - lt * lt * 0.20;           // rises, then droops
				float wd = 0.048 * sin(3.1416 * lt) + 0.005;
				float d = abs(y - cy);
				if (d < wd) {
					float rib = 1.0 - smoothstep(0.0, wd * 0.35, d);
					o = vec4(leafc * (0.78 + 0.3 * (y / H)) * (1.0 + 0.18 * rib) * (0.92 + 0.16 * hash(sd + float(k))), 1.0);
				}
			}
		}
		// stalk
		if (y > 0.0 && y < H && abs(dx) < 0.022 * (1.0 - 0.4 * t)) o = vec4(leafc * 0.85 * (0.7 + 0.35 * t), 1.0);
		// ear with husk + silk
		if (f > 0.55) {
			vec2 ec = vec2(x + sw * 0.5 + 0.03, H * 0.48);
			vec2 q = (vec2(uv.x, y) - ec) / vec2(0.028, 0.075);
			if (length(q) < 1.0) o = vec4(mix(vec3(0.58, 0.72, 0.36), vec3(0.93, 0.82, 0.38), ripe) * (0.85 + 0.2 * step(0.5, fract(q.y * 4.0))), 1.0);
			if (seg_dist(vec2(uv.x, y), ec + vec2(0.0, 0.07), ec + vec2(0.02, 0.11)) < 0.005) o = vec4(0.72, 0.45, 0.30, 1.0);
		}
		// tassel
		if (f > 0.7) {
			for (int s = -1; s <= 1; s++) {
				if (seg_dist(vec2(uv.x, y), vec2(x + sw, H), vec2(x + sw + float(s) * 0.04, H + 0.07 - abs(float(s)) * 0.02)) < 0.005)
					o = vec4(vec3(0.86, 0.74, 0.44) * (0.9 + 0.1 * float(s)), 1.0);
			}
		}
	}
	return o;
}

vec4 hops(vec2 uv, float f, bool ready, vec2 seed, float tm) {
	vec4 o = vec4(0.0);
	// trellis: posts, top wire, twine
	if (abs(uv.x - 0.08) < 0.035 || abs(uv.x - 0.92) < 0.035) o = vec4(vec3(0.42, 0.32, 0.20) * (0.85 + 0.2 * vnoise(uv * vec2(4.0, 40.0) + seed)), 1.0);
	if (abs(uv.y - 0.03) < 0.012) o = vec4(0.28, 0.28, 0.28, 1.0);
	for (int j = 0; j < 2; j++) {
		float tx = j == 0 ? 0.36 : 0.64;
		float sw = sin(tm * 1.1 + tx * 6.0 + seed.y) * 0.012 * (1.0 - uv.y);
		if (abs(uv.x - tx - sw) < 0.006) o = vec4(0.78, 0.70, 0.52, 1.0);
		if (f <= 0.001) continue;          // empty trellis: posts + twine only
		float top = 0.97 - 0.94 * clamp(f, 0.08, 1.0);
		if (uv.y < top - 0.06) continue;
		for (int k = 0; k < 12; k++) {
			float ly = 0.95 - 0.08 * float(k);
			if (ly < top) break;
			float side = (k + j) % 2 == 0 ? -1.0 : 1.0;
			vec2 lc = vec2(tx + sw + side * 0.07, ly);
			vec2 q = uv - lc;
			// heart-ish leaf: two lobes + a tip
			float d1 = length((q - vec2(-0.03, -0.016)) / vec2(0.048, 0.042));
			float d2 = length((q - vec2(0.03, -0.016)) / vec2(0.048, 0.042));
			float d3 = length((q - vec2(0.0, 0.034)) / vec2(0.036, 0.04));
			if (min(min(d1, d2), d3) < 1.0) {
				float vein = 1.0 - smoothstep(0.0, 0.006, abs(q.x));
				o = vec4(vec3(0.27, 0.54, 0.22) * (0.85 + 0.3 * hash(seed + vec2(float(k), float(j)))) * (1.0 + 0.2 * vein), 1.0);
			}
			// cones hang off the bine once it's ripening
			if (f > 0.55 && k % 2 == 1) {
				vec2 cc = vec2(tx + sw - side * 0.04, ly + 0.035);
				vec2 cq = (uv - cc) / vec2(0.022, 0.034);
				if (length(cq) < 1.0) {
					float scales = step(0.5, fract(cq.y * 2.2 + (cq.x > 0.0 ? 0.25 : 0.0)));
					vec3 cone = ready ? vec3(0.80, 0.88, 0.50) : vec3(0.62, 0.82, 0.40);
					o = vec4(cone * (0.8 + 0.25 * scales), 1.0);
				}
			}
		}
	}
	return o;
}

vec4 beet(vec2 uv, float f, vec2 seed, float tm) {
	vec4 o = vec4(0.0);
	vec2 c = vec2(0.5, 0.60);
	int n = 6 + int(f * 3.0);
	for (int k = 0; k < 9; k++) {
		if (k >= n) break;
		float a = 6.2832 * float(k) / float(n) + hash(seed + float(k)) * 0.5 + sin(tm * 1.3 + float(k)) * 0.04;
		vec2 dir = vec2(cos(a), sin(a) * 0.72);
		float L = 0.17 + 0.20 * f;
		vec2 q = uv - c;
		float along = dot(q, normalize(dir));
		float across = dot(q, vec2(-normalize(dir).y, normalize(dir).x));
		if (along > 0.0 && along < L) {
			float t = along / L;
			float wd = 0.075 * sin(3.1416 * clamp(t * 1.1, 0.0, 1.0)) * (t > 0.25 ? 1.0 : t * 4.0) + 0.006;
			if (abs(across) < wd) {
				vec3 lc = vec3(0.26, 0.52, 0.24) * (0.88 + 0.22 * hash(seed + float(k) * 2.0));
				float vein = 1.0 - smoothstep(0.0, 0.008, abs(across));
				if (t < 0.28) lc = vec3(0.60, 0.20, 0.30);                 // red stem
				o = vec4(lc * (1.0 + 0.25 * vein) * (0.85 + 0.25 * t), 1.0);
			}
		}
	}
	if (f > 0.45) {
		float r = 0.05 + 0.05 * f;
		float d = length((uv - c) / vec2(1.0, 0.85));
		if (d < r) o = vec4(mix(vec3(0.66, 0.26, 0.42), vec3(0.45, 0.13, 0.28), d / r), 1.0);
	}
	return o;
}

vec4 plant(vec2 uv, vec4 d, vec2 tile, float tm) {
	if (d.a < 0.5) return vec4(0.0);
	int ct = int(floor(d.r * 15.0 + 0.5));
	if (ct == 0) return flag(d, 4.0) ? hops(uv, 0.0, false, tile, tm) : vec4(0.0);
	float f = d.g;
	vec2 seed = tile;
	if (ct == HOPS) return hops(uv, f, flag(d, 8.0), seed, tm);
	if (f < 0.22) return seedlings(uv, seed);
	if (ct == CORN) return corn(uv, f, seed, tm);
	if (ct == BEET) return beet(uv, f, seed, tm);
	return grains(uv, f, ct, seed, tm);
}

void fragment() {
	vec2 lp = rect_origin + UV * rect_size;          // FarmGrid-local px
	vec2 w = lp + world_offset;
	vec2 tile = floor(lp / tile_px);
	vec2 uv = lp / tile_px - tile;
	vec4 d = tile_data(tile);
	vec4 col = vec4(0.0);
	if (d.a > 0.5) {
		col = vec4(soil(uv, d, w), 1.0);
		// soft edge between plots
		float e = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
		col.rgb *= 0.86 + 0.14 * smoothstep(0.0, 0.05, e);
		// contact shadow under the crop canopy
		int ty = int(floor(d.r * 15.0 + 0.5));
		if (ty != 0 && d.g >= 0.22) col.rgb *= 0.9;
	}
	float tm = TIME;
	// this tile's plants, then the tile in FRONT (south) — its tall crops overlap ours
	vec4 p0 = plant(uv, d, tile, tm);
	if (p0.a > 0.5) col = vec4(p0.rgb, 1.0);
	vec4 dn = tile_data(tile + vec2(0.0, 1.0));
	vec4 p1 = plant(uv + vec2(0.0, -1.0), dn, tile + vec2(0.0, 1.0), tm);
	if (p1.a > 0.5) col = vec4(p1.rgb, 1.0);
	// ready to harvest: a slow golden shimmer round the plot
	if (d.a > 0.5 && flag(d, 8.0)) {
		float e = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
		float rim = 1.0 - smoothstep(0.0, 0.06, e);
		col.rgb = mix(col.rgb, vec3(1.0, 0.86, 0.38), rim * (0.45 + 0.25 * sin(tm * 2.5 + tile.x + tile.y)));
	}
	COLOR = col;
}
