Font :: struct {
    path: string;
    // utf32 code point to Glyph
    code_point_to_glyph: Table(u32, Glyph);
    // map of left glyph index, right glyph index -> kerning value
    kerning: Table(u32, float);
    contours: [..]u16;
    points: [..]Glyph_Point;
}

Glyph_Point :: struct {
    x: float;
    y: float;
    on_curve: bool;
}

Glyph :: struct {
    contours_begin: u32;
    contours_count: u32;
    points_begin: u32;
    points_count: u32;
    advance: float;
    x_min: float;
    y_min: float;
    x_max: float;
    y_max: float;
    index: u16;
}

// opentype/truetype fonts only.
load_font :: (fonts_relative_path: string) -> *Font {
    using engine.renderer;

    push_allocator(text.allocator);

    font_ptr := find_or_add(*text.fonts, fonts_relative_path);

    if font_ptr.* == null {
        font_ptr.* = New(Font);
        if !load_truetype_font_impl(font_ptr.*, fonts_relative_path) {
            unload_font(font_ptr.*);
            engine_error("failed to load font %", fonts_relative_path);
            return null;
        }
    }

    return font_ptr.*;
}

unload_font :: (font: *Font) {
    using engine.renderer;

    font_ptr := table_find_pointer(*text.fonts, font.path);
    engine_check(font_ptr != null);

    table_reset(*font.code_point_to_glyph);
    table_reset(*font.kerning);
    array_reset(*font.contours);
    array_reset(*font.points);

    table_remove(*text.fonts, font.path);

    free(font.path,, text.allocator);
    free(font,, text.allocator);
}

get_glyph :: (font: *Font, code_point: u32) -> *Glyph {
    glyph := table_find_pointer(*font.code_point_to_glyph, code_point);
    if glyph == null {
        // code point 0 maps to the special glyph representing a missing character.
        glyph = find_or_add(*font.code_point_to_glyph, 0);
    }
    return glyph;
}

get_kerning :: (font: *Font, left_glyph: Glyph, right_glyph: Glyph) -> float {
    key      := make_kerning_key(left_glyph.index, right_glyph.index);
    kern_ptr := table_find_pointer(*font.kerning, key);
    return ifx kern_ptr != null kern_ptr.* else 0;
}

get_contours :: inline (font: *Font, glyph: Glyph) -> []u16 {
    return array_view(font.contours, glyph.contours_begin, glyph.contours_count);
}

get_points :: inline (font: *Font, glyph: Glyph) -> []Glyph_Point {
    return array_view(font.points, glyph.points_begin, glyph.points_count);
}

#scope_module

make_kerning_key :: inline (left: u16, right: u16) -> u32 {
    return ((cast(u32) left) << 16) | cast(u32) right;
}
