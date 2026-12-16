## slug

// glyph coverage from the outline's curves, one horizontal and one vertical ray per pixel.
// mirrors slug_coverage in render/vulkan/frontend/slug.jai, which the engine's tests check.
// a port of the reference pixel shader at github.com/EricLengyel/Slug (MIT License, Copyright
// 2017 Eric Lengyel), reading buffers instead of textures.

layout(location=0) in vec2 in_em;
layout(location=1) in vec4 in_color;
layout(location=2) in flat vec4  in_band_transform;
layout(location=3) in flat ivec3 in_bands;

layout(location=0) out vec4 out_color;

// which of a curve's two roots cross the ray, from the signs of its three coordinates relative to
// the ray. bit 0 = root 1, bit 8 = root 2.
uint slug_root_code(float y1, float y2, float y3) {
    uint i1 = floatBitsToUint(y1) >> 31U;
    uint i2 = floatBitsToUint(y2) >> 30U;
    uint i3 = floatBitsToUint(y3) >> 29U;

    uint shift = (i2 & 2U) | (i1 & ~2U);
    shift = (i3 & 4U) | (shift & ~4U);

    return (0x2E74U >> shift) & 0x0101U;
}

// x where the curve crosses y = 0, for both roots
vec2 slug_solve(vec2 p1, vec2 p2, vec2 p3) {
    vec2 a = p1 - p2 * 2.0 + p3;
    vec2 b = p1 - p2;
    float ra = 1.0 / a.y;
    float rb = 0.5 / b.y;

    float d  = sqrt(max(b.y * b.y - a.y * p1.y, 0.0));
    float t1 = (b.y - d) * ra;
    float t2 = (b.y + d) * ra;

    if (abs(a.y) < 1.0 / 65536.0) t1 = t2 = p1.y * rb;

    return vec2((a.x * t1 - b.x * 2.0) * t1 + p1.x, (a.x * t2 - b.x * 2.0) * t2 + p1.x);
}

// one ray's signed coverage (x) and weight (y). the horizontal ray points +x. the vertical ray
// points +y, and is the horizontal ray with x and y swapped. the band's curves are sorted by
// descending max along the ray.
vec2 slug_ray_coverage(Glyph_Font_Ref font, Glyph_Band band, vec2 em, float pixels_per_em, bool vertical) {
    Curve_Refs_Ref   refs   = font.curve_refs;
    Curve_Points_Ref points = font.curve_points;

    float coverage = 0.0;
    float weight   = 0.0;
    for (uint i = 0U; i < band.curve_count; i++) {
        uint first = refs.r[band.curves_begin + i];
        vec2 p1 = points.p[first]      - em;
        vec2 p2 = points.p[first + 1U] - em;
        vec2 p3 = points.p[first + 2U] - em;
        if (vertical) {
            p1 = p1.yx;
            p2 = p2.yx;
            p3 = p3.yx;
        }

        if (max(max(p1.x, p2.x), p3.x) * pixels_per_em < -0.5) break;

        uint code = slug_root_code(p1.y, p2.y, p3.y);
        if (code == 0U) continue;

        vec2 r = slug_solve(p1, p2, p3) * pixels_per_em;
        if ((code & 1U) != 0U) {
            coverage += clamp(r.x + 0.5, 0.0, 1.0);
            weight = max(weight, clamp(1.0 - abs(r.x) * 2.0, 0.0, 1.0));
        }
        if (code > 1U) {
            coverage -= clamp(r.y + 0.5, 0.0, 1.0);
            weight = max(weight, clamp(1.0 - abs(r.y) * 2.0, 0.0, 1.0));
        }
    }

    // swapping x and y mirrors the outline, which flips the winding number's sign
    return vec2(vertical ? -coverage : coverage, weight);
}

void main() {
    Glyph_Font_Ref font = Glyph_Font_Ref(pc.glyph_font);
    vec2 pixels_per_em = 1.0 / fwidth(in_em);

    ivec2 band_max = in_bands.xy;
    ivec2 band = clamp(ivec2(in_em * in_band_transform.xy + in_band_transform.zw), ivec2(0), band_max);
    uint bands_begin = uint(in_bands.z);

    Glyph_Band h_band = font.bands.b[bands_begin + uint(band.y)];
    Glyph_Band v_band = font.bands.b[bands_begin + uint(band_max.y) + 1U + uint(band.x)];

    vec2 x_ray = slug_ray_coverage(font, h_band, in_em, pixels_per_em.x, false);
    vec2 y_ray = slug_ray_coverage(font, v_band, in_em, pixels_per_em.y, true);

    // blend the rays by how close each came to a crossing, with the smaller as a floor. nonzero fill.
    float coverage = max(abs(x_ray.x * x_ray.y + y_ray.x * y_ray.y) / max(x_ray.y + y_ray.y, 1.0 / 65536.0), min(abs(x_ray.x), abs(y_ray.x)));
    out_color = vec4(in_color.rgb, in_color.a * clamp(coverage, 0.0, 1.0));
}
