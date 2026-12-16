Text_Justify :: enum { LEFT; CENTER; RIGHT; }

Text_Cursor :: struct {
    font: *Font;
    using pen: Vector2;
    home: float;
    leading: float;
    pixels_per_em := 16.0 * (96.0 / 72.0); // 16 pt size if dpi is default 96
    max_width := FLOAT32_MAX;
    justify: Text_Justify;
    color := COLOR4F_WHITE;

    // cleared at the top of every draw_text()
    using transient: struct {
        draw_count_at_justify: int;
        glyphs_since_space: int;
        prev_kerning: float;
        prev_advance: float;
        advances_since_space: float;
    }
}

// font units / units per em -> ems (normalized coords relative to em box, which is traditionally a box that contains every glyph + some padding, but in digital fonts, glyphs may travel outside of the em.) 
// 1 point = 1/72 inch
// dpi = dots/inch = pixels/inch
// (pixels / inch) / (72 points / 1 in) -> pixels / point
// (pixels / point) * point size = pixels per em
// ems * pixels per em -> pixels
points_to_pixels_per_em :: (point_size: float) -> float {
    px_per_point := window_dpi / 72.0;
    return point_size * px_per_point;
}

draw_text :: (cursor: *Text_Cursor, text: string, go_to_next_line := false) {
    cursor.transient = {};
    cursor.draw_count_at_justify = engine.renderer.draws.glyphs.count;
    draw_text(cursor.font, *cursor.pen, cursor.pixels_per_em, cursor.color, text, wrap, cursor);
    justify_text(cursor);
    if go_to_next_line then next_line(cursor);
}

Pre_Draw_Glyph_Flags :: enum_flags u8 {
    SKIP_GLYPH;
    SKIP_KERNING;
    RESET_KERNING;
}
// todo: these params are in a bad order
Pre_Draw_Glyph_Proc :: #type (cur_code_point: u32, prev: *Glyph, cur: *Glyph, kerning: float, position: *int, user_data: *void) -> Pre_Draw_Glyph_Flags;

draw_text :: (font: *Font, pen: *Vector2, pixels_per_em: float, color: Color4f, text: string, $pre_draw_glyph: Pre_Draw_Glyph_Proc = null, user_data: *void = null) {
    auto_release_temp();

    utf32_text := as_array(encode_text(text, UTF8_TO_UTF32,, temp), u32);
    prev_glyph := get_glyph(font, 0);

    skip_glyph, skip_kern, reset_kerning: bool;
    pos, next_pos: int;

    while pos < utf32_text.count {
        cur_code_point := utf32_text[pos];

        defer pos = next_pos;
        next_pos = pos + 1;

        cur_glyph := get_glyph(font, cur_code_point);
        kerning   := get_kerning(font, prev_glyph.*, cur_glyph.*);

        #if #run pre_draw_glyph != null {
            flags := inline pre_draw_glyph(cur_code_point, prev_glyph, cur_glyph, kerning, *next_pos, user_data);
            skip_glyph    = (flags & .SKIP_GLYPH)    != 0;
            skip_kern     = (flags & .SKIP_KERNING)  != 0;
            reset_kerning = (flags & .RESET_KERNING) != 0;
        }

        if !skip_kern {
            pen.x += kerning * pixels_per_em;
        }

        if !skip_glyph {
            // on origin y snapping: I believe glyphs are typically designed to rest on the baseline
            // flat bottoms starting at a specific pixel rather than halfway along a pixel
            // gives at least hard bottom edges.
            draw_glyph(font, cur_glyph.*, Vector2.{pen.x, floor(pen.y + 0.5)}, pixels_per_em, color, cur_code_point);

            pen.x += cur_glyph.advance * pixels_per_em;
            prev_glyph = cur_glyph;
        }

        if reset_kerning {
            prev_glyph = get_glyph(font, 0);
        }

        skip_glyph    = false;
        skip_kern     = false;
        reset_kerning = false;
    }
}

// convenience wrapper for if you don't want to pass a *Vector2 for 'pen'
draw_text :: inline (font: *Font, pen: Vector2, pixels_per_em: float, color: Color4f, text: string) {
    pen_copy := pen;
    draw_text(font, *pen_copy, pixels_per_em, color, text);
}

justify_text :: (cursor: *Text_Cursor) {
    if cursor.justify != .LEFT {
        draw_count_diff  := engine.renderer.draws.glyphs.count - cursor.draw_count_at_justify;
        if draw_count_diff > 0 {
            x_diff := cursor.pen.x - cursor.home;
            if cursor.justify == .CENTER {
                x_diff *= 0.5;
            }
            for < cursor.draw_count_at_justify..engine.renderer.draws.glyphs.count-1 {
                engine.renderer.draws.glyphs[it].origin.x -= x_diff;
            }
            cursor.draw_count_at_justify = engine.renderer.draws.glyphs.count;
        }
    }
}

next_line :: inline (cursor: *Text_Cursor) {
    cursor.x = cursor.home;
    cursor.y += (cursor.font.vertical_advance + cursor.leading) * cursor.pixels_per_em;
}

#scope_file

wrap :: (cur_code_point: u32, prev: *Glyph, cur: *Glyph, kerning: float, next_position: *int, cursor_ptr: *void) -> Pre_Draw_Glyph_Flags {
    cursor := cast(*Text_Cursor) cursor_ptr;

    cur_x_diff   := cursor.pen.x - cursor.home;
    add_x_diff   := (kerning + cur.advance) * cursor.pixels_per_em;
    total_x_diff := cur_x_diff + add_x_diff;

    cur_glyph_is_space := cur.outline < 0;

    if cur_glyph_is_space {
        cursor.glyphs_since_space = 0;
        cursor.advances_since_space = 0;
    } else {
        // saving pen advances so they can be rewound when a word clips the edge of the desk.
        cursor.glyphs_since_space += 1;
        cursor.advances_since_space += (cursor.prev_kerning + cursor.prev_advance) * cursor.pixels_per_em;
    }

    flags: Pre_Draw_Glyph_Flags;
    
    // if the pen is about to advance off the desk
    if cur_x_diff + add_x_diff > cursor.max_width && cursor.advances_since_space > 0 {
        flags |= .SKIP_GLYPH |.SKIP_KERNING | .RESET_KERNING;

        if !cur_glyph_is_space {
            // rewind so that 1. we're not rendering a space at the end of the line, 2. we're not rendering a space at the beginning of the next, and 3. words are not cut off by the max_width
            engine.renderer.draws.glyphs.count -= cursor.glyphs_since_space - 1;
            next_position.* -= cursor.glyphs_since_space;
            cursor.pen.x -= max(cursor.advances_since_space, 0);
        }

        justify_text(cursor);
        next_line(cursor);

        // glyphs_since_space only has meaning per-line.
        cursor.glyphs_since_space = 0;
        // advances_since_space is set to a very negative number so that a space (" ")
        // will later have to be hit, setting advances_sine_space to zero, before the sum
        // becomes positive.
        cursor.advances_since_space = -FLOAT32_MAX;
    }

    cursor.prev_kerning = kerning;
    cursor.prev_advance = cur.advance;

    return flags;
}
