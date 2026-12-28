// Where the forest's water ends, for the water and its banks alike (so they always meet).
// sd_all / sd_big: px to the nearest water's edge, minus = in the water. ForestGround
// makes them (_shore_maps): sd_big is Mill Creek and the pond, sd_all has the brooks too.
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform sampler2D sd_all : filter_linear;
uniform sampler2D sd_big : filter_linear;
uniform vec2 sd_from = vec2(0.0);      // the world px at the maps' corner
uniform vec2 sd_size = vec2(1.0);

float nz(vec2 p) {
	return texture(noise_tex, p).r;
}

float ragged(vec2 w) {
	return (nz(w / 260.0) - 0.5) * 20.0 + (nz(w / 110.0 + vec2(0.31, 0.77)) - 0.5) * 7.0;
}

float shore(vec2 w) {
	return texture(sd_all, (w - sd_from) / sd_size).r;
}

// away from the water
vec2 shore_out(vec2 w) {
	vec2 g = vec2(shore(w + vec2(9.0, 0.0)) - shore(w - vec2(9.0, 0.0)),
			shore(w + vec2(0.0, 9.0)) - shore(w - vec2(0.0, 9.0)));
	return g / max(length(g), 0.001);
}
