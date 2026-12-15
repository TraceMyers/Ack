Font :: struct {
    path: string;
    // utf32 code point to Glyph
    code_point_to_glyph: Table(u32, Glyph);
    // map of left glyph index, right glyph index -> kerning value
    kerning: Table(u32, float);
    contours: [..]u16;
    points: [..]Glyph_Point;
    vertical_advance: float;
}

Glyph_Point :: struct {
    using position: Vector2;
    on_curve: bool;
}

Glyph :: struct {
    contours_begin: u32;
    points_begin: u32;
    contours_count: u16;
    points_count: u16;
    advance: float;
    x_min: float;
    y_min: float;
    x_max: float;
    y_max: float;
    index: u16;
}

Text_Justify :: enum { LEFT; CENTER; RIGHT; }

Text_Cursor :: struct {
    font: *Font;
    using position: Vector2;
    home: float;
    leading := 1.0;
    pixels_per_em := 16.0 * (96.0 / 72.0); // 16 pt size if dpi is default 96
    max_width := FLOAT32_MAX;
    justify: Text_Justify;

    buffered_text: string;
    // buffered_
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

buffer_text :: (cursor: *Text_Cursor, text: string) -> dimensions: Vector2 {
    progress := cursor.position.x - cursor.home;

    for text {
        if progress >= max_width {
            if cursor.justify == .CENTER {

            } else if cursor.justify == .RIGHT {

            }

            cursor.position.x  = cursor.home;
            cursor.position.y += (cursor.font.vertical_advance + cursor.leading) * cursor.scale;
        }
    }
}

maybe_vertical_advance :: (using cursor: *Text_Cursor, next_glyph: Glyph) {
    
}

render_buffered_text :: (cursor: *Text_Cursor) {

}

// temp proc. prototyping slug rendering on cpu. does a very silly and slow thing:
// renders a quad per pixel of overlap with glyphs in text.
render_text :: (cursor: *Text_Cursor, text: string) {
    prev_glyph := get_glyph(cursor.font, 0);
    cur_glyph: *Glyph;

    // on -> on        : line segment
    // on -> off -> on : curve with off point as control
    // off -> off      : implied off -> on -> off where 'on' is at midpoint of two 'off's

    all_line_segments := false;
    // curve_resolution  := 10.0;
    rows_per_glyph := 8;

    Curve :: struct {
        p0, p1, p2: Vector2;
    }
    curves := make_static_array([..]Curve, rows_per_glyph,, temp);

    for c, ci : text {
        auto_release_temp();

        for *curves {
            array_reset(it);
        }

        defer prev_glyph = cur_glyph;

        cur_glyph = get_glyph(cursor.font, c);

        cursor.x += get_kerning(cursor.font, prev_glyph.*, cur_glyph.*) * cursor.pixels_per_em;

        // I believe glyphs are typically designed to rest on the baseline
        // flat bottoms starting at a specific pixel rather than halfway along a pixel
        // gives at least hard bottom edges. (need testing)
        origin := Vector2.{cursor.x, floor(cursor.y + 0.5)};

        left   := round(origin.x + floor(cur_glyph.x_min * cursor.pixels_per_em));
        right  := round(origin.x + ceil (cur_glyph.x_max * cursor.pixels_per_em));
        top    := round(origin.y + floor(cur_glyph.y_max * cursor.pixels_per_em));
        bottom := round(origin.y + ceil (cur_glyph.y_min * cursor.pixels_per_em));

        // draw_quad_2d({xx left, xx top}, {xx right, xx bottom}, COLOR4F_WHITE);

        height := bottom - top;
        row_height := cast(float) height / rows_per_glyph;

        contours := get_contours(cursor.font, cur_glyph);
        points   := get_points(cursor.font, cur_glyph);

        prev_maxp := -1;
        for contours {
            minp := prev_maxp + 1;
            maxp := cast(int) it;
            defer prev_maxp = maxp;

            p := minp;
            if !points[minp].on_curve && points[maxp].on_curve {
                p = maxp;
            }
            original_p := p;
            original_pm1 := decrement_wrap(original_p, minp, maxp);

            next_p := original_p + 1;

            visited := make_static_array(bool, maxp - minp + 1,, temp);

            while !visited[p-minp] {
                visited[p-minp] = true;

                next_p := increment_wrap(p, minp, maxp);
                p_after_next := increment_wrap(next_p, minp, maxp);

                defer p = next_p;

                cur  := points[p];
                next := points[next_p];

                cur_pos, next_pos: Vector2;
                is_curve: bool;
                curve_pos: Vector2;

                if all_line_segments || (cur.on_curve && next.on_curve) {
                    cur_pos  = cur.position;
                    next_pos = next.position;
                } else {
                    is_curve = true;
                    if !cur.on_curve {
                        prev := points[decrement_wrap(p, minp, maxp)];
                        cur_pos = (prev.position + cur.position) * 0.5;
                        if next.on_curve {
                            // oox
                            next_pos = next.position;
                        } else {
                            // ooo
                            next_pos = (cur.position + next.position) * 0.5;
                        }
                        curve_pos = cur.position;
                    } else {
                        cur_pos = cur.position;
                        after_next := points[p_after_next];
                        if after_next.on_curve {
                            // xox
                            next_pos = after_next.position;
                        } else {
                            // xoo
                            next_pos = (next.position + after_next.position) * 0.5;
                        }
                        curve_pos = next.position;
                        next_p = p_after_next;
                    }
                }

                cur_pos *= cursor.pixels_per_em;
                next_pos *= cursor.pixels_per_em;
                bbox_min, bbox_max: float;

                if is_curve {
                    curve_pos *= cursor.pixels_per_em;
                    // dist1 := distance(cur_pos, curve_pos);
                    // dist2 := distance(curve_pos, next_pos);
                    // steps := round(max((dist1 + dist2) / 12.0, 1.0));
                    // prev_pos := cur_pos;
                    // for 1..steps {
                    //     t := cast(float) it / steps;
                    //     pos := quadratic_bezier_interpolate(cur_pos, curve_pos, next_pos, t);
                    //     draw_line_2d(origin + prev_pos, origin + pos, COLOR4F_RED, 1);
                    //     prev_pos = pos;
                    // }
                    bbox_min = min(cur_pos.y, next_pos.y);
                    bbox_max = max(cur_pos.y, next_pos.y);
                    if curve_pos.y < bbox_min || curve_pos.y > bbox_max {
                        zero_derivative_point := (cur_pos.y * next_pos.y - square(curve_pos.y)) / (cur_pos.y - 2 * curve_pos.y + next_pos.y);
                        bbox_min = min(bbox_min, zero_derivative_point);
                        bbox_max = max(bbox_max, zero_derivative_point);
                    }

                } else {
                    // draw_line_2d(origin + cur_pos, origin + next_pos, COLOR4F_RED, 1); 
                    bbox_min = min(cur_pos.y, next_pos.y);
                    bbox_max = max(cur_pos.y, next_pos.y);
                    curve_pos = (cur_pos + next_pos) * 0.5;
                }
                bbox_min += origin.y;
                bbox_max += origin.y;

                for 0..curves.count-1 {
                    row_top := top + row_height * it;
                    row_bot := top + row_height * (it+1);
                    if ranges_overlap(bbox_min, bbox_max, row_top, row_bot) {
                        array_add(*curves[it], {origin + cur_pos, origin + curve_pos, origin + next_pos},, temp);
                    }
                }
            }
        }
        
        xs: [..]float;
        xs.allocator = temp;
        array_reserve(*xs, 1000);

        for y : top..bottom {
            defer array_reset_keeping_memory(*xs);

            use_y := y + 0.5;

            left_pos  := Vector2.{0.0,  0.0};
            right_pos := Vector2.{xx (right-left+1), xx (use_y-top)};
            row := clamp(cast(int) floor((use_y - top) / row_height), 0, curves.count - 1);
            row_curves := curves[row];

            for curve, ci : row_curves {
                p0 := curve.p0.y - xx top;
                p1 := curve.p1.y - xx top;
                p2 := curve.p2.y - xx top;

                t1, t2: float;
                success: bool;

                a := p0 - 2 * p1 + p2;
                b := 2 * (p1 - p0);
                c := p0 - (use_y - top);

                if abs(a) < SMALL_NUMBER {
                    t1 = -c/b;
                    t2 = -1;
                    success = true;
                } else {
                    t1, t2, success = solve_quadratic(a, b, c); 
                }

                if success {
                    if t1 >= 0 && t1 < 1 {
                        x := quadratic_bezier_interpolate(curve.p0.x, curve.p1.x, curve.p2.x, t1);
                        array_add(*xs, x);
                    }
                    if t2 >= 0 && t2 < 1 {
                        x := quadratic_bezier_interpolate(curve.p0.x, curve.p1.x, curve.p2.x, t2);
                        array_add(*xs, x);
                    }
                }
            }

            quick_sort(xs, (a, b) => a - b);
            inside := false;

            if xs.count > 0 {
                nci := 0;
                next_crossing := xs[0];

                for x : left..right {
                    use_x := x + 0.5;
                    while cast(float) use_x >= next_crossing {
                        if nci < xs.count-1 {
                            nci += 1;
                            next_crossing = xs[nci];
                        } else {
                            next_crossing = FLOAT32_MAX;
                        }
                        inside = !inside;
                    }
                    if inside {
                        draw_quad_2d({xx x, xx y}, {xx (x+1), xx (y+1)}, COLOR4F_WHITE);
                    }
                }
            }
        }

        cursor.x += cur_glyph.advance * cursor.pixels_per_em;
    }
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
        } else engine_log("loaded font %", fonts_relative_path);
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
