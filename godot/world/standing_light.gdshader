// Standing things (walls, furniture, what stands on it) lit on the graphics card, so a slice of the
// scene is drawn again only when it changes, not each time a candle flickers (Tally's performance
// guardrails, step 2). The vertex colour says how to light a draw (world_view.gd _code):
//   r 0        unlit: the picture as it is (self-lit pixels, pieces that are not lit)
//   r 1        a sprite: times the cell's light, brighter and capped, in 1/16 steps (sprite_factor)
//   r 0.1-0.7  a drawn shape: its colour from the palette texture at UV, times light times k = 2r
//              (Lighting.lit), capped at 1
//   g, b       the cell (x and y over 256); a the alpha
shader_type canvas_item;

#include "res://world/light_common.gdshaderinc"

varying flat vec3 lit;
varying flat float mode;

void vertex() {
	mode = COLOR.r;
	lit = mode < 0.01 ? vec3(1.0) : cell_light(round(COLOR.gb * 256.0));
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float a = COLOR.a;
	if (mode < 0.01) {
		COLOR = vec4(tex.rgb, tex.a * a);
	} else if (mode > 0.95) {
		vec3 f = round(clamp(lit * 1.6, 0.0, 1.15) * 16.0) / 16.0;
		COLOR = vec4(tex.rgb * f, tex.a * a);
	} else {
		COLOR = vec4(min(tex.rgb * lit * mode * 2.0, vec3(1.0)), a);
	}
}
