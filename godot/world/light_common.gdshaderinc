// The vault's light on the graphics card, shared by floor_light.gdshader and standing_light.gdshader:
// lighting.gd's formulas. base_light holds each cell's base light (its room plus every steady light,
// one pixel per cell); the lights that move and the extra ones (the lantern, Tally's glow) come as
// arrays. world_view.gd sets the same values on both materials.
const int MAX_LIGHTS = 64;
const int MAX_EXTRA = 4;
const vec3 GOLD = vec3(1.0, 0.72, 0.45);

uniform sampler2D base_light : filter_nearest, repeat_disable;
uniform ivec2 grid_size = ivec2(1, 1);
uniform vec3 outside = vec3(0.17, 0.14, 0.3);
uniform float t = 0.0;
uniform float day = 1.0;
uniform int n_lights = 0;
uniform vec4 l_pos[MAX_LIGHTS];   // x, y, radius, strength
uniform vec4 l_rgb[MAX_LIGHTS];   // colour, kind (1 flicker, 2 pulse, 3 strobe, 4 shift, 5 daylight)
uniform vec4 l_rgb2[MAX_LIGHTS];  // second colour, period
uniform vec4 l_par[MAX_LIGHTS];   // depth, every, flash, dark (1: dark_only, fades out by day)
uniform int n_extra = 0;
uniform vec4 e_pos[MAX_EXTRA];    // x, y, radius, strength
uniform vec4 e_rgb[MAX_EXTRA];    // colour, -

float noise(float n, float x, float y) {
	float v = sin(n * 12.9898 + x * 78.233 + y * 37.719) * 43758.5453;
	return v - floor(v);
}

vec3 add_light(vec3 acc, vec2 cell, vec2 at, float radius, float strength, vec3 rgb) {
	vec2 d = at - cell;
	float d2 = dot(d, d);
	if (d2 > radius * radius) {
		return acc;
	}
	return acc + rgb * strength * pow(max(1.0 - sqrt(d2) / radius, 0.0), 1.6);  // at the very edge float error can dip below 0
}

// The light on cell `cell` at time t.
vec3 cell_light(vec2 cell) {
	ivec2 ic = ivec2(cell);
	vec3 light = outside;
	if (ic.x >= 0 && ic.y >= 0 && ic.x < grid_size.x && ic.y < grid_size.y) {
		light = texelFetch(base_light, ic, 0).rgb;
	}
	for (int i = 0; i < n_lights; i++) {
		vec4 p = l_pos[i];
		vec2 d = p.xy - cell;
		if (dot(d, d) > p.z * p.z) {
			continue;
		}
		int kind = int(l_rgb[i].w + 0.5);
		vec3 rgb = l_rgb[i].rgb;
		float k = 1.0;
		float x = p.x;
		float y = p.y;
		if (kind == 1) {
			k = 0.88 + 0.12 * sin(t * 4.5 + x * 3.1) * sin(t * 2.85 + y * 1.7);
		} else if (kind == 2) {
			float swell = 0.5 - 0.5 * cos(TAU * t / l_rgb2[i].w + x * 1.3 + y * 0.7);
			k = 1.0 - l_par[i].x * (1.0 - swell);
		} else if (kind == 3) {
			float every = l_par[i].y;
			float u = t + mod(x * 7.0 + y * 3.0, every);
			float n = floor(u / every);
			float start = n * every + noise(n, x, y) * every * 0.6;
			float dt = u - start;
			k = 1.0 + ((dt >= 0.0 && dt < 0.5) ? l_par[i].z * exp(-dt / 0.08) : 0.0);
		} else if (kind == 4) {
			float m = 0.5 - 0.5 * cos(TAU * t / l_rgb2[i].w + x * 1.3 + y * 0.7);
			rgb = mix(rgb, l_rgb2[i].rgb, m);
		} else if (kind == 5) {
			rgb = day < 0.5 ? mix(l_rgb2[i].rgb, GOLD, day * 2.0) : mix(GOLD, rgb, day * 2.0 - 1.0);
			k = 0.3 + 0.7 * day;
		}
		k *= 1.0 - day * l_par[i].w;  // a dark_only light in a room that follows the day (lighting.gd dark_share)
		light = add_light(light, cell, p.xy, p.z, p.w * k, rgb);
	}
	for (int i = 0; i < n_extra; i++) {
		light = add_light(light, cell, e_pos[i].xy, e_pos[i].z, e_pos[i].w, e_rgb[i].rgb);
	}
	return light;
}
