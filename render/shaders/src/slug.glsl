// shared by slug.vert and slug.frag. mirrors structs in render/vulkan/frontend/slug.jai.

// mirrors Glyph_Outline
struct Glyph_Outline {
    vec2 em_min;
    vec2 em_max;
    vec2 band_scale;
    vec2 band_offset;
    int  band_max_x;
    int  band_max_y;
    uint bands_begin;
};

// mirrors Glyph_Band
struct Glyph_Band {
    uint curve_count;
    uint curves_begin;
};

// mirrors Glyph_Instance
struct Glyph_Instance {
    vec2  origin;
    float pixels_per_em;
    vec4  color;
    int   outline;
    int   code_point;
};

layout(buffer_reference, scalar, buffer_reference_align=4) readonly buffer Glyph_Outlines_Ref { Glyph_Outline o[]; };
layout(buffer_reference, scalar, buffer_reference_align=4) readonly buffer Glyph_Bands_Ref    { Glyph_Band    b[]; };
layout(buffer_reference, scalar, buffer_reference_align=4) readonly buffer Curve_Refs_Ref     { uint          r[]; };
layout(buffer_reference, scalar, buffer_reference_align=4) readonly buffer Curve_Points_Ref   { vec2          p[]; };

// mirrors Glyph_Font_Header, at the start of each font's buffer
layout(buffer_reference, scalar, buffer_reference_align=8) readonly buffer Glyph_Font_Ref {
    Glyph_Outlines_Ref outlines;
    Glyph_Bands_Ref    bands;
    Curve_Refs_Ref     curve_refs;
    Curve_Points_Ref   curve_points;
};

// mirrors Glyph_Frame_Header, followed by the frame's glyph instances
layout(buffer_reference, scalar, buffer_reference_align=8) readonly buffer Glyph_Frame_Ref {
    vec4 object_to_clip[4]; // rows
    vec2 viewport;          // render target size in pixels
    Glyph_Instance instances[];
};
