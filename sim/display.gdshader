shader_type canvas_item;
// シミュレーション画像の表示用。画面の端ほどわずかに RGB をずらす(控えめな色収差)。
// HDR の値(1 を超える明るさ)はそのまま通すので、後段の Glow がかかる。

uniform float aberration : hint_range(0.0, 0.01) = 0.0007;
// 爆発などで画面を揺らすときのずれ(UV 単位)
uniform vec2 shake = vec2(0.0);

// 1セルが画面の何ピクセルになっても、セルの形を崩さずに表示する(sharp bilinear)。
// 整数倍(フルHD で 4 倍)ならちょうど最近傍と同じになり、
// 整数でない倍率(ウィンドウ表示など)ではセルの境目の1ピクセルだけを補間して、粒の大きさのばらつきを消す。
// TextureRect のフィルタは線形(texture_filter = Linear)にしておくこと。
vec2 sharp_uv(vec2 uv, vec2 tex_size, vec2 px_per_texel) {
	vec2 texel = uv * tex_size;
	vec2 i = floor(texel);
	vec2 f = texel - i - 0.5;
	vec2 range = 0.5 - 0.5 / px_per_texel;
	f = (f - clamp(f, -range, range)) * px_per_texel + 0.5;
	return (i + f) / tex_size;
}

void fragment() {
	vec2 tex_size = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 px_per_texel = max(1.0 / max(fwidth(UV * tex_size), vec2(1e-5)), vec2(1.0));
	// ずれは画面の 1 ピクセル単位に丸める(半端なずれはセルの境目をにじませるため)
	vec2 uv_to_px = tex_size * px_per_texel;
	vec2 uv = UV + round(shake * uv_to_px) / uv_to_px;
	vec2 d = uv - 0.5;
	vec2 off = round(d * aberration * length(d) * 2.0 * uv_to_px) / uv_to_px;
	float r = texture(TEXTURE, sharp_uv(uv + off, tex_size, px_per_texel)).r;
	vec4 g = texture(TEXTURE, sharp_uv(uv, tex_size, px_per_texel));
	float b = texture(TEXTURE, sharp_uv(uv - off, tex_size, px_per_texel)).b;
	COLOR = vec4(r, g.g, b, 1.0);
}
