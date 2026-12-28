// forest_water.gdshader — moving water for the forest creeks + the ponds.
// On a Line2D (texture tiled along it): UV.x runs down the creek in widths, UV.y across.
// On a pond's Polygon2D (pond = 1): UV is 0..1 over the pond's box, the water drifts.
// The line is only a ribbon to paint on. Where the water really ends comes from the
// shore maps (shored = 1), shared with forest_bank.gdshader, which also draws the bed we
// see through the shallows. Without them (the beaver's pond) it fills its own shape.
// Frozen → cracked ice, flood → fast brown water.
shader_type canvas_item;

#include "res://scripts/forest/forest_shore.gdshaderinc"

uniform vec4 deep_col : source_color = vec4(0.12, 0.32, 0.5, 1.0);
uniform vec4 shallow_col : source_color = vec4(0.3, 0.55, 0.62, 1.0);
uniform vec4 foam_col : source_color = vec4(0.88, 0.94, 0.95, 1.0);
uniform float width_px = 110.0;     // the line's width (or the pond's size) in px
uniform float flow = 40.0;          // px per second downstream
uniform float foam = 0.3;           // streak amount (brooks + floods more)
uniform float frozen = 0.0;
uniform float pond = 0.0;
uniform vec2 pond_size = vec2(680.0, 440.0);
uniform float shored = 0.0;
uniform float brook = 0.0;          // 1 = gives way to the bigger water it meets
uniform float reach = 40.0;         // px from the edge to full depth
uniform float clear = 0.35;         // how solid the water is at its edge
uniform float murk = 0.93;          // … and at its deepest
uniform vec3 shoals[6];             // xy, radius: the wading places

varying vec2 world;

void vertex() {
	world = VERTEX;
}

void fragment() {
	vec2 p;                                  // px, in the water's own frame
	vec2 drift;
	float across;
	if (pond > 0.5) {
		across = clamp(length((UV - 0.5) * 2.0), 0.0, 1.0);
		p = UV * pond_size;
		drift = vec2(sin(TIME * 0.11), cos(TIME * 0.09)) * 30.0;
	} else {
		across = abs(UV.y * 2.0 - 1.0);
		p = UV * width_px;
		drift = vec2(-TIME * flow, 0.0);
	}
	float inside;                            // px from the edge
	float a = 1.0;
	float shade = 0.0;
	float shoal = 0.0;
	if (shored > 0.5) {
		inside = -(shore(world) + ragged(world));
		a = smoothstep(-0.8, 0.8, inside);
		float big = texture(sd_big, (world - sd_from) / sd_size).r;
		a *= brook > 0.5 ? smoothstep(-34.0, 0.0, big) : 1.0 - smoothstep(4.0, 26.0, big);
		// the near bank's shadow (the sun's low in the south-west)
		shade = clamp(dot(shore_out(world), vec2(-0.6, 0.8)), 0.0, 1.0) * (1.0 - smoothstep(3.0, 13.0, inside));
		for (int i = 0; i < 6; i++) {
			if (shoals[i].z > 0.0) {
				float far = distance(world, shoals[i].xy) + (nz(world / 300.0) - 0.5) * 90.0;
				shoal = max(shoal, 1.0 - smoothstep(shoals[i].z * 0.55, shoals[i].z, far));
			}
		}
	} else {
		inside = (1.0 - across) * reach * 1.4;
	}
	vec2 long = pond > 0.5 ? vec2(0.62, 1.7) : vec2(1.0);     // still water has no streaks to it
	float n1 = nz((p + drift) / (vec2(420.0, 85.0) * long));
	float n2 = nz((p + drift * 1.6) / (vec2(200.0, 45.0) * long) + vec2(0.37, 0.11));
	float n3 = nz((p + drift * 2.2) / (vec2(60.0, 26.0) * long) + vec2(0.71, 0.53));
	float depth = smoothstep(0.0, reach, inside + (n1 - 0.5) * 10.0) * (1.0 - shoal * 0.8);
	vec3 col = mix(shallow_col.rgb, deep_col.rgb, depth);
	if (frozen > 0.5) {
		float crack = 1.0 - smoothstep(0.0, 0.02, abs(nz(p / vec2(300.0, 170.0)) - 0.5));
		vec3 ice = mix(vec3(0.62, 0.75, 0.82), vec3(0.82, 0.90, 0.94), nz(p / vec2(420.0, 260.0)));
		ice = mix(ice, vec3(0.95, 0.98, 1.0), max(crack * 0.7, 1.0 - smoothstep(1.0, 11.0, inside)));
		COLOR = vec4(ice * (1.0 - shade * 0.15), a * 0.97);
	} else {
		col *= 0.94 + (n1 - 0.5) * 0.3;
		float rough = foam + shoal * 0.35;
		// long soft streaks drawn downstream, whiter where it runs shallow
		float streak = smoothstep(0.57, 0.74, n1 * 0.5 + n2 * 0.5);
		col = mix(col, foam_col.rgb, streak * rough * 0.7);
		float fleck = smoothstep(0.66, 0.78, n3) * smoothstep(0.5, 0.62, n2);
		col = mix(col, foam_col.rgb, fleck * rough);
		// a thin broken line of white along the edge
		float lip = smoothstep(0.5, 2.0, inside) * (1.0 - smoothstep(2.5, 5.0, inside)) * smoothstep(0.46, 0.6, n3);
		col = mix(col, foam_col.rgb, lip * (pond > 0.5 ? 0.3 : 0.6));
		// light dancing on the bed
		vec2 q = pond > 0.5 ? p : p + drift * 0.35;
		float net = 1.0 - smoothstep(0.0, 0.07, abs(nz(q / 105.0 + vec2(TIME * 0.012, 0.0)) - nz(q / 88.0 - vec2(0.0, TIME * 0.015))));
		float solid = mix(clear, murk, depth);
		col += net * 0.13 * (1.0 - depth);
		solid = max(solid, max(streak * rough * 0.6, max(fleck * rough, lip * 0.6)));
		// sun glints
		col += smoothstep(0.74, 0.86, n3) * smoothstep(0.52, 0.7, n1) * 0.22 * (1.0 - shade);
		col *= 1.0 - shade * 0.42;
		COLOR = vec4(col, a * max(solid, shade * 0.6));
	}
}
