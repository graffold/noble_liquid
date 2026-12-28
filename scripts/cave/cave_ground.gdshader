// cave_ground.gdshader — the cave's floor and rock, drawn as one picture over the whole
// floor (cave_art.gd). kind_map holds one pixel per 64 px square (CaveArt.K_*); tiles holds
// the Blender-rendered ground, one layer per kind. The squares still decide where you can
// walk: this only rounds them off, so dug tunnels look dug and not like a checkerboard.
//   - rock bulges a few pixels into the open square, unevenly
//   - under rock's south side you see its face (a wall), then its shadow on the floor
//   - two kinds that meet do so along a wandering line
//   - rock gets darker away from anything open
shader_type canvas_item;

uniform sampler2D kind_map : filter_nearest, repeat_disable;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform sampler2DArray tiles : repeat_enable, filter_linear_mipmap;
uniform vec2 map_origin = vec2(0.0);   // the square (u,v) at kind_map's first pixel
uniform vec2 grid_origin = vec2(60.0);
uniform vec4 tint = vec4(1.0);   // the band's colour
uniform float heat = 0.0;              // 1 = the Hot Vents: embers in the cracks

// the rest are for the cave hill outside (cave_hill.gd); the defaults are the cave's
uniform float cell_px = 64.0;
uniform float wall = 0.27;             // height of a wall's face, in squares
uniform float tile_cells = 4.0;       // how many squares one tile covers
uniform float rough = 1.0;             // how far the rock bulges past its squares
uniform int face_kind = -1;            // what the faces are made of (-1 = the rock they belong to)
uniform float sun_from = 1.0;         // the light: 1 = top-left (the cave), -1 = bottom-left (outside)
uniform float face_light = 1.0;       // daylight on the faces
uniform float sink = 0.40;             // how much darker rock gets away from the open
uniform float lift = 1.0;              // brightness of this tier of the hill
uniform bool only_rock = false;        // draw nothing but shadow where it's open
uniform float snow = 0.0;

const int SOLID_ROCK = 3;
const int FIRST_OPEN = 8;              // kinds below this are rock you can't walk through
const int K_WATER = 12;
const int K_CAVERN = 9;

varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

float nz(vec2 p) {
	return texture(noise_tex, p).r;
}

int kind_at(vec2 cell) {
	ivec2 c = ivec2(floor(cell) - map_origin);
	ivec2 s = textureSize(kind_map, 0);
	if (c.x < 0 || c.y < 0 || c.x >= s.x || c.y >= s.y) {
		return SOLID_ROCK;
	}
	return int(texelFetch(kind_map, c, 0).r * 255.0 + 0.5);
}

// How far p is outside the rock (+) or inside it (-), in squares. near = the closest rock.
float rock_dist(vec2 p, out int near) {
	vec2 c = floor(p);
	vec2 f = p - c;
	int here = kind_at(c + 0.5);
	near = here;
	bool inside = here < FIRST_OPEN;
	float best = 9.0;
	float sum = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			if (x == 0 && y == 0) {
				continue;
			}
			int k = kind_at(c + 0.5 + vec2(float(x), float(y)));
			if ((k < FIRST_OPEN) == inside) {
				continue;
			}
			vec2 lo = vec2(float(x), float(y));
			float d = length(max(max(lo - f, f - lo - 1.0), vec2(0.0)));
			sum += exp(-d * 14.0);
			if (d < best) {
				best = d;
				if (!inside) {
					near = k;
				}
			}
		}
	}
	if (sum <= 0.0) {
		return inside ? -1.0 : 1.0;
	}
	return inside ? -best : min(best, -log(sum) / 14.0);   // rounds off the inner corners
}

vec3 tile(int k, vec2 p) {
	return texture(tiles, vec3(p * vec2(1.0, sun_from) / tile_cells, float(k))).rgb;
}

void fragment() {
	vec2 p = (world - grid_origin) / cell_px;
	vec2 wob = vec2(nz(p / 17.0), nz(p / 17.0 + vec2(0.37, 0.71))) - 0.5;
	vec2 fine = vec2(nz(p / 6.0 + vec2(0.13, 0.52)), nz(p / 6.0 + vec2(0.61, 0.29))) - 0.5;
	float lump = (0.075 + wob.x * 0.16 + fine.x * 0.14) * rough;     // how far the rock bulges out here
	vec2 q = p + wob * 1.5 + fine * 0.45;                  // for which kind of ground this is

	int near;
	float d = rock_dist(p, near) - max(lump, 0.012);
	vec3 col;
	float alpha = 1.0;
	float white = 0.0;                                     // how much snow lies here
	if (d < 0.0) {
		white = 0.9;
		// the top of the rock
		int k = kind_at(q);
		if (k >= FIRST_OPEN) {
			k = near;
		}
		col = tile(k, p);
		float seam = 0.0;
		for (int i = 0; i < 4; i++) {
			vec2 o = i == 0 ? vec2(0.05, 0.0) : i == 1 ? vec2(-0.05, 0.0) : i == 2 ? vec2(0.0, 0.05) : vec2(0.0, -0.05);
			int k2 = kind_at(q + o);
			seam += float(k2 != k && k2 < FIRST_OPEN);
		}
		col *= 1.0 - seam * 0.11;
		if (heat > 0.0) {
			float lum = dot(col, vec3(0.299, 0.587, 0.114));
			float where = smoothstep(0.50, 0.68, nz(p / 60.0 + vec2(0.4, 0.1)));
			col += vec3(1.0, 0.34, 0.07) * heat * where * smoothstep(0.075, 0.02, lum) * (0.75 + 0.25 * sin(TIME * 1.3 + p.x + p.y * 1.7));
		}
		col *= mix(1.0, 1.0 - sink, smoothstep(0.10, 0.95, -d));    // away from the tunnels it sinks into the dark
		col *= 1.0 + 0.30 * smoothstep(0.075, 0.0, -d);       // the lip catches the light
	} else {
		int up;
		float face = rock_dist(p - vec2(0.0, wall), up) - max(lump, 0.012);
		if (face < 0.0) {
			// the wall under it, seen from the south
			white = 0.12;
			float h = clamp(d / wall, 0.0, 1.0);               // 0 at the lip, 1 at the floor
			col = tile(face_kind < 0 ? up : face_kind, vec2(p.x + 0.3, p.y * 1.7));
			col *= mix(0.72, 0.34, h) * face_light;
			col *= 1.0 - 0.45 * smoothstep(0.10, 0.0, h);
		} else {
			white = 0.7;
			int k = kind_at(q);
			if (k < FIRST_OPEN) {
				k = kind_at(p);
			}
			if (k < FIRST_OPEN) {
				k = FIRST_OPEN;
			}
			if (k == K_WATER) {
				vec2 flow = vec2(sin(TIME * 0.5 + p.y * 1.6), cos(TIME * 0.4 + p.x * 1.4)) * 0.10;
				col = mix(tile(k, p + flow + vec2(0.0, TIME * 0.10)), tile(k, p.yx * 1.3 - flow), 0.45);
				float foam = 0.0;
				foam = max(foam, float(kind_at(q + vec2(0.045, 0.0)) != k));
				foam = max(foam, float(kind_at(q - vec2(0.045, 0.0)) != k));
				foam = max(foam, float(kind_at(q + vec2(0.0, 0.045)) != k));
				foam = max(foam, float(kind_at(q - vec2(0.0, 0.045)) != k));
				col = mix(col, vec3(0.60, 0.78, 0.86), foam * 0.35);
				float glint = nz(p / 9.0 + vec2(TIME * 0.012, 0.0)) * nz(p / 7.0 - vec2(0.0, TIME * 0.015));
				col += vec3(0.5, 0.6, 0.65) * smoothstep(0.40, 0.52, glint) * 0.5;
			} else {
				col = tile(k, p);
				float edge = 0.0;
				edge += float(kind_at(q + vec2(0.07, 0.0)) != k && kind_at(q + vec2(0.07, 0.0)) >= FIRST_OPEN);
				edge += float(kind_at(q - vec2(0.0, 0.07)) != k && kind_at(q - vec2(0.0, 0.07)) >= FIRST_OPEN);
				col *= 1.0 - edge * 0.07;
			}
			int skip;
			float cast = rock_dist(p - vec2(0.17, 0.17 * sun_from), skip) - lump;   // the wall's shadow
			col *= 1.0 - 0.42 * smoothstep(0.16, -0.06, cast);
			col *= 1.0 - 0.40 * smoothstep(0.16, 0.0, d);                 // the dark line where wall meets floor
			col *= 1.0 - 0.30 * smoothstep(0.14, 0.0, face);
			if (only_rock) {
				alpha = 0.5 * max(smoothstep(0.16, -0.06, cast), smoothstep(0.20, 0.0, d));
				col = vec3(0.0);
				white = 0.0;
			}
		}
	}
	col *= 0.92 + nz(p / 90.0 + vec2(0.5)) * 0.16;    // slow light and dark drifts
	col *= tint.rgb * lift;
	if (snow > 0.0) {
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, mix(vec3(0.68, 0.76, 0.87), vec3(0.95, 0.97, 1.0), smoothstep(0.04, 0.40, lum)), snow * white * smoothstep(0.0, 0.13, lum));
	}
	COLOR = vec4(col, alpha);
}
