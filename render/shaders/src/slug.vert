## slug

// one quad (6 vertices) per glyph instance, covering the outline's bounding box. each corner is
// pushed out so the box grows by half a pixel on every side, wherever the glyph lands on screen.
// based on the reference vertex shader at github.com/EricLengyel/Slug (MIT OR Apache-2.0,
// Copyright 2017 Eric Lengyel).

layout(location=0) out vec2 out_em;
layout(location=1) out vec4 out_color;
layout(location=2) out flat vec4  out_band_transform; // band_scale.xy, band_offset.xy
layout(location=3) out flat ivec3 out_bands;          // band_max_x, band_max_y, bands_begin

const vec2 CORNERS[6] = vec2[](vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 0), vec2(1, 1), vec2(0, 1));

// moves pos along normal until it has moved half a pixel on screen, and returns how far it moved.
// normal is where the corner lands when both of its sides move out by one unit, so it isn't unit
// length. m0, m1, m3 are rows 0, 1 and 3 of the object to clip matrix. a port of SlugDilate.
vec2 slug_dilate(vec2 pos, vec2 normal, vec4 m0, vec4 m1, vec4 m3, vec2 viewport) {
    vec2  n = normalize(normal);
    float s = dot(m3.xy, pos) + m3.w;
    float t = dot(m3.xy, n);

    float u = (s * dot(m0.xy, n) - t * (dot(m0.xy, pos) + m0.w)) * viewport.x;
    float v = (s * dot(m1.xy, n) - t * (dot(m1.xy, pos) + m1.w)) * viewport.y;

    float s2 = s * s;
    float st = s * t;
    float uv = u * u + v * v;
    return normal * (s2 * (st + sqrt(uv)) / (uv - st * st));
}

void main() {
    Glyph_Frame_Ref glyph_frame = Glyph_Frame_Ref(pc.glyph_frame);
    Glyph_Font_Ref  font        = Glyph_Font_Ref(pc.glyph_font);

    Glyph_Instance glyph   = glyph_frame.instances[gl_VertexIndex / 6];
    Glyph_Outline  outline = font.outlines.o[glyph.outline];
    vec2 corner = CORNERS[gl_VertexIndex % 6];

    vec2 em  = mix(outline.em_min, outline.em_max, corner);
    vec2 pos = glyph.origin + em * glyph.pixels_per_em;

    vec4 m0 = glyph_frame.object_to_clip[0];
    vec4 m1 = glyph_frame.object_to_clip[1];
    vec4 m2 = glyph_frame.object_to_clip[2];
    vec4 m3 = glyph_frame.object_to_clip[3];

    // the box is axis aligned, so moving both sides out by one unit moves the corner diagonally
    vec2 d = slug_dilate(pos, corner * 2.0 - 1.0, m0, m1, m3, glyph_frame.viewport);
    pos += d;
    // the em coordinate moves with the corner, so the outline stays the same size
    em  += d / glyph.pixels_per_em;

    vec4 p = vec4(pos, 0.0, 1.0);
    gl_Position = vec4(dot(m0, p), dot(m1, p), dot(m2, p), dot(m3, p));

    out_em             = em;
    out_color          = glyph.color;
    out_band_transform = vec4(outline.band_scale, outline.band_offset);
    out_bands          = ivec3(outline.band_max_x, outline.band_max_y, int(outline.bands_begin));
}
