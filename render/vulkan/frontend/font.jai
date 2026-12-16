Font :: struct {
    path: string;
    // utf32 code point to Glyph
    code_point_to_glyph: Table(u32, Glyph);
    // map of left glyph index, right glyph index -> kerning value
    kerning: Table(u32, float);
    vertical_advance: float;
    // the glyph outlines slug draws from. see upload_font_outlines.
    gpu_buffer: GPU_Buffer;
}

Glyph :: struct {
    advance: float;
    index: u16;
    outline: s32 = -1; // index of its outline in the font's gpu buffer. -1 if it draws nothing (e.g. a space).
}

// a truetype outline point. only used while loading.
Glyph_Point :: struct {
    using position: Vector2;
    on_curve: bool;
}

// opentype/truetype fonts only.
load_font :: (fonts_relative_path: string) -> *Font {
    using engine.renderer;

    loaded := table_find_pointer(*fonts, fonts_relative_path);
    if loaded {
        return loaded.*;
    }

    push_allocator(fonts_allocator);
    font := New(Font);
    outlines: Glyph_Outlines;
    defer free_glyph_outlines(*outlines);
    if !load_truetype_font_impl(font, fonts_relative_path, *outlines) {
        deinit_font(font);
        free(font);
        engine_error("failed to load font %", fonts_relative_path);
        return null;
    }
    engine_log("loaded font %", fonts_relative_path);

    upload_font_outlines(font, outlines);
    // keyed by the font's own copy of the path, which lives as long as the entry
    table_add(*fonts, font.path, font);
    return font;
}

unload_font :: (font: *Font) {
    using engine.renderer;

    engine_check(draws.buffered_font != font);

    removed := table_remove(*fonts, font.path);
    engine_check(removed, "font % isn't loaded", font.path);

    push_allocator(fonts_allocator);
    deinit_font(font);
    free(font);
}

// frees everything the font owns, but not the font. the path is freed with the context allocator.
deinit_font :: (font: *Font) {
    release_font_outlines(font);
    free(font.path);
    deinit(*font.code_point_to_glyph);
    deinit(*font.kerning);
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

#scope_module

make_kerning_key :: inline (left: u16, right: u16) -> u32 {
    return ((cast(u32) left) << 16) | cast(u32) right;
}
