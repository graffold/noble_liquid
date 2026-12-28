// forest_bank.gdshader — the ground at the water's edge and the stream bed under it.
// One rect over the map: bare earth torn into the grass, gravel, the cut face of the far
// bank (we look north, so that's the one we see), and pebbles under the shallows.
shader_type canvas_item;

#include "res://scripts/forest/forest_shore.gdshaderinc"

uniform sampler2D f_mud : repeat_enable, filter_linear_mipmap;
uniform sampler2D f_rock : repeat_enable, filter_linear_mipmap;
uniform float snow = 0.0;
uniform float frost = 0.0;
uniform float brown = 0.0;       // the water's in flood: everything's soaked

varying vec2 world;

void vertex() {
	world = VERTEX;
}

void fragment() {
	vec2 w = world;
	float d = shore(w);
	if (d > 58.0) {
		COLOR = vec4(0.0);
	} else {
		d += ragged(w);
		vec2 out_dir = shore_out(w);
		float far_bank = smoothstep(0.15, 0.85, -out_dir.y);
		float n_mid = nz(w / 190.0 + vec2(0.12, 0.44));
		float n_fine = nz(w / 46.0 + vec2(0.63, 0.18));
		if (d > 0.0) {
			vec3 soil = texture(f_mud, w / 256.0).rgb;
			vec3 gravel = texture(f_rock, w / 200.0).rgb;
			float bar = smoothstep(0.5, 0.62, n_mid);                    // gravel lies here and there
			vec3 c = mix(soil * vec3(1.12, 1.05, 0.95), gravel * vec3(0.98, 0.95, 0.88), bar * 0.85);
			c *= mix(0.62, 1.0, smoothstep(0.0, 13.0, d));               // wet by the water
			float reach = 13.0 + 26.0 * n_mid + 8.0 * bar;
			float a = 1.0 - smoothstep(reach * 0.62, reach, d + (n_fine - 0.5) * 22.0);
			float face = 11.0 * far_bank;                                // the cut bank
			float on_face = far_bank * (1.0 - smoothstep(face - 2.0, face, d));
			vec3 cut = soil * (0.4 + 0.22 * nz(vec2(w.x / 24.0, w.y / 160.0))) * mix(0.75, 1.15, d / 11.0);
			c = mix(c, cut, on_face * (1.0 - bar * 0.7));
			c *= 1.0 + 0.16 * far_bank * smoothstep(face - 1.0, face + 1.0, d) * (1.0 - smoothstep(face + 1.0, face + 5.0, d));
			c *= mix(1.0, 0.78, brown);
			float lie = smoothstep(0.5, 5.0, d) * (1.0 - on_face * 0.85);
			c = mix(c, vec3(0.80, 0.85, 0.91), max(snow * 0.88, frost * 0.4) * lie);
			COLOR = vec4(c, max(a, on_face));
		} else {
			vec2 bend = vec2(nz(w / 90.0 + vec2(TIME * 0.05, 0.0)), nz(w / 90.0 + vec2(0.5, -TIME * 0.05))) - 0.5;
			vec2 uv = (w + bend * 7.0 * smoothstep(0.0, 10.0, -d)) / 170.0;
			vec3 c = texture(f_rock, uv).rgb * vec3(0.92, 0.9, 0.78);
			c = mix(c, texture(f_mud, w / 256.0).rgb, 0.25 + 0.35 * smoothstep(0.42, 0.62, n_mid));
			c *= mix(0.95, 0.6, smoothstep(0.0, 40.0, -d));
			COLOR = vec4(c, 1.0);
		}
	}
}
