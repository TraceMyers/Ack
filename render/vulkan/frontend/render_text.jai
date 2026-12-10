// todo: rethink how data is stored. just storing it for drawing w/ lines rn

Font :: struct {
    path: string;
    code_point_to_glyph: Table(u32, Glyph);
}

Glyph_Point :: struct {
    x: float;
    y: float;
    on_curve: bool;
}

Glyph :: struct {
    contours: []u16;
    points: []Glyph_Point;
    index: u32;
}

load_ttf_font :: (fonts_relative_path: string) -> *Font {
    using engine.renderer;

    push_allocator(text.allocator);

    font_ptr := find_or_add(*text.fonts, fonts_relative_path);

    if font_ptr.* == null {
        font_ptr.* = New(Font);
        if !load_truetype_font_impl(font_ptr.*, fonts_relative_path) {
            // free(font_ptr.*);
            // table_remove(*text.fonts, fonts_relative_path);
            // engine_error("failed to load font %", fonts_relative_path);
            // return null;
        }
    }

    return font_ptr.*;
}

get_glyph :: (font: *Font, code_point: u32) -> Glyph {
    glyph := table_find_pointer(*font.code_point_to_glyph, code_point);
    if glyph == null {
        // code point 0 maps to the special glyph representing a missing character.
        glyph = find_or_add(*font.code_point_to_glyph, 0);
    }
    return glyph.*;
}
