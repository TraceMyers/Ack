// Slug: renders glyphs straight from their quadratic bezier outlines, with no atlas.
//
// based on "GPU-Centered Font Rendering Directly from Bézier Curves" (Eric Lengyel, JCGT 2017)
// and the later changes described in "A Decade of Slug" (terathon.com/blog/decade-slug.html):
//   - each band has one curve list (the paper's band split optimization is gone)
//   - no adaptive supersampling
//   - glyph polygons are dilated by half a pixel in the vertex shader, every draw
// the coverage code is a port of the reference shaders at github.com/EricLengyel/Slug
// (MIT OR Apache-2.0, Copyright 2017 Eric Lengyel). the Slug patent was dedicated to the
// public domain on 2026-03-17.
//
// every glyph is a bounding box in em space plus two sets of bands. horizontal bands split the
// box along y, and each one lists the curves that a horizontal ray inside it could cross, sorted
// so the shader can stop at the first curve entirely left of the pixel. vertical bands do the
// same along x. coverage is computed once per pixel from one horizontal and one vertical ray.
//
// em space here is the font loader's: x right, y down, baseline at y = 0.

// a font's glyph outlines on the cpu. the loader fills these, and load_font uploads them into the
// font's gpu buffer and frees them.
Glyph_Outlines :: struct {
    outlines:     [..]Glyph_Outline;
    bands:        [..]Glyph_Band;
    // per band, the curves it lists, as each curve's first point index in curve_points
    curve_refs:   [..]u32;
    // curve k of a contour is points i, i+1, i+2 (start, control, end), and its end is the next
    // curve's start. lines are start, end, end.
    curve_points: [..]Vector2;
}

// mirrored on the gpu
Glyph_Outline :: struct {
    // bounding box in em space, before dilation
    em_min:      Vector2;
    em_max:      Vector2;
    // band index = em * band_scale + band_offset, clamped to [0, band_max]
    band_scale:  Vector2;
    band_offset: Vector2;
    // index of the last vertical band (x) and the last horizontal band (y)
    band_max_x:  s32;
    band_max_y:  s32;
    // index of horizontal band 0 in bands. vertical band 0 follows the last horizontal band.
    bands_begin: u32;
}

// mirrored on the gpu. the band's curves are curve_refs[curves_begin..curves_begin+curve_count-1].
Glyph_Band :: struct {
    curve_count:  u32;
    curves_begin: u32;
}

// a curve can be listed in the bands next to the ones it overlaps, by up to this many ems, so
// rounding never drops a curve from the band a sample lands in.
SLUG_BAND_EPSILON :: 1.0 / 1024.0;
SLUG_MAX_BANDS    :: 16;

// adds one glyph's outline, from its truetype contours (each one's last point index) and points.
// returns the outline's index, or -1 if there's nothing to draw.
// all_curves, if given, gets every curve's first point index, for testing. it mustn't use temp.
add_glyph_outline :: (outlines: *Glyph_Outlines, contours: []u16, points: []Glyph_Point, all_curves: *[..]u32 = null) -> s32 {
    auto_release_temp();

    curves: [..]Outline_Curve;
    curves.allocator = temp;

    contour_begin := 0;
    for contour_end : contours {
        if contour_end < contour_begin || contour_end >= points.count {
            render_error("glyph contour ends at point %, outside points % to %", contour_end, contour_begin, points.count - 1);
            break;
        }
        add_contour_curves(*outlines.curve_points, array_view(points, contour_begin, contour_end - contour_begin + 1), *curves);
        contour_begin = contour_end + 1;
    }

    if curves.count == 0 {
        return -1;
    }

    if all_curves then for curves {
        array_add(all_curves, it.first_point);
    }

    outline: Glyph_Outline;
    outline.em_min = curves[0].min;
    outline.em_max = curves[0].max;
    for curves {
        outline.em_min.x = min(outline.em_min.x, it.min.x);
        outline.em_min.y = min(outline.em_min.y, it.min.y);
        outline.em_max.x = max(outline.em_max.x, it.max.x);
        outline.em_max.y = max(outline.em_max.y, it.max.y);
    }

    h_count := choose_band_count(curves, outline.em_min.y, outline.em_max.y, axis=1);
    v_count := choose_band_count(curves, outline.em_min.x, outline.em_max.x, axis=0);

    outline.band_max_x = v_count - 1;
    outline.band_max_y = h_count - 1;
    outline.band_scale.x, outline.band_offset.x = band_transform(outline.em_min.x, outline.em_max.x, v_count);
    outline.band_scale.y, outline.band_offset.y = band_transform(outline.em_min.y, outline.em_max.y, h_count);
    outline.bands_begin = xx outlines.bands.count;

    add_bands(outlines, curves, outline.em_min.y, outline.em_max.y, h_count, axis=1);
    add_bands(outlines, curves, outline.em_min.x, outline.em_max.x, v_count, axis=0);

    array_add(*outlines.outlines, outline);
    return xx (outlines.outlines.count - 1);
}

free_glyph_outlines :: (outlines: *Glyph_Outlines) {
    array_reset(*outlines.outlines);
    array_reset(*outlines.bands);
    array_reset(*outlines.curve_refs);
    array_reset(*outlines.curve_points);
}

// coverage of the pixel centered at em, in [0, 1]. ems_per_pixel is what the pixel shader gets
// from fwidth(em). a cpu port of SlugRender from the reference pixel shader, mirrored by slug.frag.
// the tests check this one, so keep the two in step.
slug_coverage :: (outlines: *Glyph_Outlines, outline: Glyph_Outline, em: Vector2, ems_per_pixel: Vector2) -> float {
    band_x := clamp(cast(s32) (em.x * outline.band_scale.x + outline.band_offset.x), 0, outline.band_max_x);
    band_y := clamp(cast(s32) (em.y * outline.band_scale.y + outline.band_offset.y), 0, outline.band_max_y);

    h_band := outlines.bands[outline.bands_begin + xx band_y];
    v_band := outlines.bands[outline.bands_begin + xx outline.band_max_y + 1 + xx band_x];

    h_curves := array_view(outlines.curve_refs, h_band.curves_begin, h_band.curve_count);
    v_curves := array_view(outlines.curve_refs, v_band.curves_begin, v_band.curve_count);

    x_cov, x_wgt := slug_ray_coverage(outlines.curve_points, h_curves, em, 1 / ems_per_pixel.x, vertical=false, sorted=true);
    y_cov, y_wgt := slug_ray_coverage(outlines.curve_points, v_curves, em, 1 / ems_per_pixel.y, vertical=true,  sorted=true);

    return slug_combine_coverage(x_cov, y_cov, x_wgt, y_wgt);
}

// --------------------------------------------------------------------------------- gpu

// one glyph to draw this frame. mirrored on the gpu.
Glyph_Instance :: struct {
    origin:        Vector2; // where em (0, 0) lands, in window pixels
    pixels_per_em: float;
    color:         Color4f;
    outline:       s32;     // index into the font's outlines
    code_point:    u32;  // useless on gpu but useful while printing cpu-side
}

// at the start of each font's gpu buffer. the sections it points to follow it in the same buffer.
Glyph_Font_Header :: struct {
    outlines:     VkDeviceAddress; // []Glyph_Outline
    bands:        VkDeviceAddress; // []Glyph_Band
    curve_refs:   VkDeviceAddress; // []u32
    curve_points: VkDeviceAddress; // []Vector2
}

// at the start of each frame's glyph buffer, followed by the frame's glyph instances
Glyph_Frame_Header :: struct {
    object_to_clip: [4]Vector4; // rows. glyph instances are in window pixels.
    viewport:       Vector2;    // render target size in pixels, for dilating by half a pixel
}

// draws a glyph with its em box scaled to pixels_per_em, its origin at origin (window pixels)
draw_glyph :: (font: *Font, glyph: Glyph, origin: Vector2, pixels_per_em: float, color: Color4f, code_point: u32 = 0, buffer := false) {
    using engine.renderer;

    if glyph.outline < 0 {
        return;
    }

    render_check(font.gpu_buffer.allocator.proc != null, "font % isn't on the gpu. load it with load_font.", font.path);

    if buffer {
        array_add(*draws.buffered_glyphs, {origin, pixels_per_em, color, glyph.outline, code_point});
    } else {
        set_quad_draw_mode(.FONT, gpu_address(font.gpu_buffer));
        array_add(*draws.glyphs, {origin, pixels_per_em, color, glyph.outline, code_point});
    }

    return;
}

// copies outlines into one new device local buffer for the font: a Glyph_Font_Header, then each
// section
upload_font_outlines :: (font: *Font, outlines: Glyph_Outlines) {
    using engine.renderer;
    auto_release_temp();
    render_check(font.gpu_buffer.allocator.proc == null, "font % is already on the gpu", font.path);

    data: [..]u8;
    data.allocator = temp;
    array_resize(*data, size_of(Glyph_Font_Header));

    // returns the section's offset in data
    add_section :: (data: *[..]u8, section: []$T) -> int {
        offset := ceil_to_power_of_two_multiple(data.count, 16);
        array_resize(data, offset + section.count * size_of(T));
        memcpy(data.data + offset, section.data, section.count * size_of(T));
        return offset;
    }

    outlines_offset := add_section(*data, outlines.outlines);
    bands_offset    := add_section(*data, outlines.bands);
    refs_offset     := add_section(*data, outlines.curve_refs);
    points_offset   := add_section(*data, outlines.curve_points);

    buffer  := create_gpu_buffer(general_allocator, .DEVICE_LOCAL_BUFFER, data.count, .STORAGE_BUFFER_BIT | .TRANSFER_DST_BIT);
    address := gpu_address(buffer);
    (cast(*Glyph_Font_Header) data.data).* = {
        outlines     = address + xx outlines_offset,
        bands        = address + xx bands_offset,
        curve_refs   = address + xx refs_offset,
        curve_points = address + xx points_offset,
    };

    // batched with the caller's uploads if it's already uploading
    own_upload := !uploads.recording;
    if own_upload then begin_upload();
    upload_buffer(buffer, data);
    if own_upload then end_upload();

    font.gpu_buffer = buffer;
}

// the buffer is destroyed once frames that might still draw the font are done
release_font_outlines :: (font: *Font) {
    if font.gpu_buffer.allocator.proc != null {
        defer_destroy({type = .BUFFER, buffer = font.gpu_buffer});
        font.gpu_buffer = {};
    }
}

// writes this frame's glyph instances to a buffer the frame owns. viewport is the render target's
// size in pixels. the swapchain is sized to the window, so that's the window's size too.
prepare_glyph_draws :: (frame: *GPU_Frame, viewport: Vector2) -> GPU_Buffer {
    using engine.renderer;
    if draws.glyphs.count == 0 {
        return {};
    }

    size := size_of(Glyph_Frame_Header) + draws.glyphs.count * size_of(Glyph_Instance);
    buffer := create_gpu_buffer(frame.temp_allocator, .HOST_VISIBLE_BUFFER, size, .STORAGE_BUFFER_BIT);

    header := cast(*Glyph_Frame_Header) gpu_mapped(buffer);
    header.* = .{
        // window pixels (y down) to vulkan clip space (y down)
        object_to_clip = [
            {2 / viewport.x, 0,              0, -1},
            {0,              2 / viewport.y, 0, -1},
            {0,              0,              0,  0},
            {0,              0,              0,  1},
        ],
        viewport = viewport,
    };
    memcpy(header + 1, draws.glyphs.data, draws.glyphs.count * size_of(Glyph_Instance));

    return buffer;
}

#scope_file

// a curve while its outline is being built
Outline_Curve :: struct {
    first_point: u32; // index of the curve's first point in curve_points
    min: Vector2;     // tight bounding box
    max: Vector2;
}

// truetype contours are lists of on-curve and off-curve points. two on-curve points in a row are a
// line. an off-curve point between two on-curve points is a quadratic's control point. two
// off-curve points in a row have an implied on-curve point halfway between them.
add_contour_curves :: (curve_points: *[..]Vector2, contour: []Glyph_Point, curves: *[..]Outline_Curve) {
    n := contour.count;
    if n < 2 {
        return;
    }

    // start on an on-curve point. if there isn't one, start at the implied point between the
    // last and first points, and visit every point after it.
    start_index := -1;
    for contour {
        if it.on_curve {
            start_index = it_index;
            break;
        }
    }

    start: Vector2;
    first_visit, visit_count: int;
    if start_index == -1 {
        start       = (contour[n-1].position + contour[0].position) * 0.5;
        first_visit = 0;
        visit_count = n;
    } else {
        start       = contour[start_index].position;
        first_visit = start_index + 1;
        visit_count = n - 1;
    }

    first_point := curve_points.count;
    curves_before := curves.count;
    array_add(curve_points, start);

    // each curve starts at the last point added
    add_curve :: (control: Vector2, end: Vector2) #expand {
        begin := `curve_points.data[`curve_points.count - 1];
        if begin == control && control == end {
            return;
        }
        curve := Outline_Curve.{first_point = xx (`curve_points.count - 1)};
        curve.min.x, curve.max.x = quadratic_extent(begin.x, control.x, end.x);
        curve.min.y, curve.max.y = quadratic_extent(begin.y, control.y, end.y);
        array_add(`curve_points, control);
        array_add(`curve_points, end);
        array_add(`curves, curve);
    }

    control: Vector2;
    has_control := false;

    for i : 0..visit_count-1 {
        p := contour[(first_visit + i) % n];
        if p.on_curve {
            add_curve(ifx has_control then control else p.position, p.position);
            has_control = false;
        } else {
            if has_control {
                add_curve(control, (control + p.position) * 0.5);
            }
            control     = p.position;
            has_control = true;
        }
    }
    add_curve(ifx has_control then control else start, start);

    // a contour whose curves were all degenerate leaves nothing behind
    if curves.count == curves_before {
        curve_points.count = first_point;
    }
}

// tight range of one coordinate of a quadratic bezier
quadratic_extent :: (a: float, b: float, c: float) -> min: float, max: float {
    lo := min(a, c);
    hi := max(a, c);
    if b < lo || b > hi {
        // the derivative is zero inside (0, 1), so the curve turns around there
        t := (a - b) / (a - 2 * b + c);
        turn := quadratic_bezier_interpolate(a, b, c, t);
        lo = min(lo, turn);
        hi = max(hi, turn);
    }
    return lo, hi;
}

// the first and last bands (out of count, spanning lo..hi) that the curve overlaps along axis.
// a curve flat along the axis is in no band: it never crosses a ray running along that axis. this
// also keeps lines (stored with their end as the control point) out of the shader's linear-solve
// branch, which a line can only reach by being flat.
band_range :: (curve: Outline_Curve, lo: float, hi: float, count: s32, $axis: int) -> first: s32, last: s32 {
    curve_min := curve.min.component[axis];
    curve_max := curve.max.component[axis];
    if curve_min == curve_max {
        return 0, -1;
    }
    scale := cast(float) count / (hi - lo);
    first := cast(s32) floor((curve_min - SLUG_BAND_EPSILON - lo) * scale);
    last  := cast(s32) floor((curve_max + SLUG_BAND_EPSILON - lo) * scale);
    return clamp(first, 0, count - 1), clamp(last, 0, count - 1);
}

band_transform :: (lo: float, hi: float, count: s32) -> scale: float, offset: float {
    if hi <= lo {
        return 0, 0;
    }
    scale := cast(float) count / (hi - lo);
    return scale, -lo * scale;
}

// the band count from 1 to SLUG_MAX_BANDS whose fullest band has the fewest curves. the fewest
// bands wins a tie. the fullest band bounds the shader's work per pixel.
choose_band_count :: (curves: []Outline_Curve, lo: float, hi: float, $axis: int) -> s32 {
    // every curve is flat along this axis, so no band will have any
    if hi <= lo {
        return 1;
    }

    best_count: s32 = 1;
    best_fullest := S32_MAX;

    for count : 1..cast(s32) SLUG_MAX_BANDS {
        band_curve_counts: [SLUG_MAX_BANDS]s32;
        for curve : curves {
            first, last := band_range(curve, lo, hi, count, axis);
            for first..last band_curve_counts[it] += 1;
        }

        fullest: s32;
        for 0..count-1 fullest = max(fullest, band_curve_counts[it]);

        if fullest < best_fullest {
            best_fullest = fullest;
            best_count   = count;
        }
    }

    return best_count;
}

// appends count bands along axis. horizontal bands (axis 1) sort their curves by descending max
// x, vertical bands (axis 0) by descending max y: the direction each band's ray points.
// a band with the same curves as the one before it shares its list.
add_bands :: (outlines: *Glyph_Outlines, curves: []Outline_Curve, lo: float, hi: float, count: s32, $axis: int) {
    band_curves: [SLUG_MAX_BANDS][..]Outline_Curve;
    for * band_curves it.allocator = temp;
    for curve : curves {
        first, last := band_range(curve, lo, hi, count, axis);
        for first..last array_add(*band_curves[it], curve);
    }

    // the ray runs along the other axis
    #if axis == 1 {
        descending_max_along_ray :: (a: Outline_Curve, b: Outline_Curve) -> s64 { return compare_descending(a.max.x, b.max.x); }
    } else {
        descending_max_along_ray :: (a: Outline_Curve, b: Outline_Curve) -> s64 { return compare_descending(a.max.y, b.max.y); }
    }

    previous: Glyph_Band;
    for band : array_view(band_curves, 0, count) {
        quick_sort(band, descending_max_along_ray);

        same_as_previous := it_index > 0 && band.count == previous.curve_count;
        if same_as_previous {
            for band {
                if it.first_point != outlines.curve_refs[previous.curves_begin + xx it_index] {
                    same_as_previous = false;
                    break;
                }
            }
        }

        if !same_as_previous {
            previous = .{curve_count = xx band.count, curves_begin = xx outlines.curve_refs.count};
            for band array_add(*outlines.curve_refs, it.first_point);
        }
        array_add(*outlines.bands, previous);
    }
}

compare_descending :: (a: float, b: float) -> s64 {
    if a > b return -1;
    if a < b return 1;
    return 0;
}

// --------------------------------------------------- coverage (mirrors the pixel shader)

// one ray's signed coverage and weight. the horizontal ray points +x. the vertical ray points +y,
// and is the horizontal ray with x and y swapped.
// sorted means curves are in descending order of their max along the ray, so the loop can stop
// at the first one that's more than half a pixel behind the sample.
// a port of the two loops in the reference shader's SlugRender.
slug_ray_coverage :: (points: []Vector2, curve_refs: []u32, em: Vector2, pixels_per_em: float, $vertical: bool, $sorted: bool) -> coverage: float, weight: float {
    coverage, weight: float;

    for first : curve_refs {
        p1 := points[first]     - em;
        p2 := points[first + 1] - em;
        p3 := points[first + 2] - em;
        #if vertical {
            p1 = {p1.y, p1.x};
            p2 = {p2.y, p2.x};
            p3 = {p3.y, p3.x};
        }

        #if sorted {
            if max(max(p1.x, p2.x), p3.x) * pixels_per_em < -0.5 break;
        }

        code := slug_root_code(p1.y, p2.y, p3.y);
        if code == 0 continue;

        r1, r2 := slug_solve(p1, p2, p3);
        r1 *= pixels_per_em;
        r2 *= pixels_per_em;

        if code & 1 {
            coverage += saturate(r1 + 0.5);
            weight = max(weight, saturate(1.0 - abs(r1) * 2.0));
        }
        if code > 1 {
            coverage -= saturate(r2 + 0.5);
            weight = max(weight, saturate(1.0 - abs(r2) * 2.0));
        }
    }

    // swapping x and y mirrors the outline, which flips the winding number's sign
    #if vertical coverage = -coverage;
    return coverage, weight;
}

// which of the two roots of a curve are crossings, from the signs of its three coordinates
// relative to the ray. bit 0 = root 1, bit 8 = root 2. a sign bit of 1 counts as negative,
// including -0.0. a port of CalcRootCode.
slug_root_code :: inline (y1: float32, y2: float32, y3: float32) -> u32 {
    i1 := float_bits(y1) >> 31; // sign in bit 0
    i2 := float_bits(y2) >> 30; // sign in bit 1
    i3 := float_bits(y3) >> 29; // sign in bit 2
    shift := (i3 & 4) | (i2 & 2) | i1;
    return ((cast(u32) 0x2E74) >> shift) & 0x0101;
}

// x where the curve crosses y = 0, for both roots. a port of SolveHorizPoly.
slug_solve :: inline (p1: Vector2, p2: Vector2, p3: Vector2) -> float, float {
    a := p1 - p2 * 2.0 + p3;
    b := p1 - p2;
    ra := 1.0 / a.y;
    rb := 0.5 / b.y;

    d  := sqrt(max(b.y * b.y - a.y * p1.y, 0.0));
    t1 := (b.y - d) * ra;
    t2 := (b.y + d) * ra;

    if abs(a.y) < 1.0 / 65536.0 {
        t1 = p1.y * rb;
        t2 = t1;
    }

    return (a.x * t1 - b.x * 2.0) * t1 + p1.x, (a.x * t2 - b.x * 2.0) * t2 + p1.x;
}

// blends the two rays by how close each came to a crossing, with the smaller of the two as a
// floor. a port of CalcCoverage, nonzero fill rule.
slug_combine_coverage :: (x_cov: float, y_cov: float, x_wgt: float, y_wgt: float) -> float {
    coverage := max(abs(x_cov * x_wgt + y_cov * y_wgt) / max(x_wgt + y_wgt, 1.0 / 65536.0), min(abs(x_cov), abs(y_cov)));
    return saturate(coverage);
}

float_bits :: inline (f: float32) -> u32 {
    return (cast(*u32) *f).*;
}

saturate :: inline (x: float) -> float {
    return clamp(x, 0.0, 1.0);
}

// ------------------------------------------------------------------------------- tests

#scope_export

slug_test :: () -> bool {
    // --- root eligibility. signs of y1, y2, y3 relative to the ray -> which roots cross.
    {
        P :: 1.0;
        N :: -1.0;
        test_condition(slug_root_code(P, P, P) == 0x0000);
        test_condition(slug_root_code(N, N, N) == 0x0000);
        test_condition(slug_root_code(P, P, N) == 0x0001); // ends below: root 1
        test_condition(slug_root_code(P, N, N) == 0x0001);
        test_condition(slug_root_code(N, P, P) == 0x0100); // starts below: root 2
        test_condition(slug_root_code(N, N, P) == 0x0100);
        test_condition(slug_root_code(P, N, P) == 0x0101); // dips below and back: both
        test_condition(slug_root_code(N, P, N) == 0x0101);
    }

    // --- synthetic shapes, in em space (y down). each area is worked out independently of the
    // outline building.
    {
        on  :: (x: float, y: float) -> Glyph_Point { return .{.{x, y}, true}; }
        off :: (x: float, y: float) -> Glyph_Point { return .{.{x, y}, false}; }

        Shape :: struct {
            contours: [..]u16;
            points:   [..]Glyph_Point;
        }
        add_contour :: (shape: *Shape, points: ..Glyph_Point) {
            for points array_add(*shape.points, it);
            array_add(*shape.contours, cast(u16) (shape.points.count - 1));
        }

        // squares made of lines. flat curves are left out of their own bands.
        {
            shape: Shape;
            add_contour(*shape, on(0.1, 0.1), on(0.9, 0.1), on(0.9, 0.9), on(0.1, 0.9));
            if !check_shape(*shape, "square", 0.64) return false;
        }

        // a hole: the inner square winds the other way
        {
            shape: Shape;
            add_contour(*shape, on(0.05, 0.05), on(0.95, 0.05), on(0.95, 0.95), on(0.05, 0.95));
            add_contour(*shape, on(0.3, 0.3), on(0.3, 0.7), on(0.7, 0.7), on(0.7, 0.3));
            if !check_shape(*shape, "square with hole", 0.81 - 0.16) return false;
        }

        // two squares winding the same way overlap with winding number 2, still covered once
        {
            shape: Shape;
            add_contour(*shape, on(0.1, 0.1), on(0.6, 0.1), on(0.6, 0.6), on(0.1, 0.6));
            add_contour(*shape, on(0.4, 0.4), on(0.9, 0.4), on(0.9, 0.9), on(0.4, 0.9));
            // the curves enclose the overlap twice
            if !check_shape(*shape, "overlapping squares", 0.25 + 0.25 - 0.04, enclosed_area = 0.25 + 0.25) return false;
        }

        // a circle-ish shape with only off-curve points, so every on-curve point is implied
        {
            shape: Shape;
            offs: [8]Glyph_Point;
            for * offs {
                angle := it_index * TAU / 8;
                it.* = off(0.5 + 0.42 * cos(angle), 0.5 + 0.42 * sin(angle));
            }
            add_contour(*shape, ..offs);

            // implied points are midpoints. each curve is midpoint, off point, next midpoint.
            area: float64;
            for 0..7 {
                prev := offs[(it + 7) % 8].position;
                cur  := offs[it].position;
                next := offs[(it + 1) % 8].position;
                area += quadratic_signed_area((prev + cur) * 0.5, cur, (cur + next) * 0.5);
            }
            if !check_shape(*shape, "all off-curve", abs(area)) return false;
        }

        // starts off-curve, has two off-curve points in a row, and wraps around to close
        {
            shape: Shape;
            add_contour(*shape, off(0.5, 0.05), on(0.9, 0.5), off(0.9, 0.9), off(0.5, 0.95), on(0.1, 0.5));
            // by hand: (.9,.5) (.9,.9) (.7,.925) | (.7,.925) (.5,.95) (.1,.5) | (.1,.5) (.5,.05) (.9,.5)
            area := quadratic_signed_area(.{0.9, 0.5}, .{0.9, 0.9}, .{0.7, 0.925})
                  + quadratic_signed_area(.{0.7, 0.925}, .{0.5, 0.95}, .{0.1, 0.5})
                  + quadratic_signed_area(.{0.1, 0.5}, .{0.5, 0.05}, .{0.9, 0.5});
            if !check_shape(*shape, "mixed", abs(area)) return false;
        }

        // diagonal lines
        {
            shape: Shape;
            add_contour(*shape, on(0.5, 0.1), on(0.9, 0.9), on(0.1, 0.9));
            if !check_shape(*shape, "triangle", 0.5 * 0.8 * 0.8) return false;
        }
    }

    // --- a real font: the one the engine ships
    {
        fonts_folder, found := build_path_string(ack_engine_path(), "additional_materials/fonts");
        if !found {
            log("slug_test: didn't find the engine's font folder");
            return false;
        }

        saved_fonts_path := engine.project_info.fonts_path;
        engine.project_info.fonts_path = fonts_folder;
        defer engine.project_info.fonts_path = saved_fonts_path;

        FILE_NAME :: "galafera-med-font/GalaferaMedium-V4xze.ttf";
        font: Font;
        defer deinit_font(*font);
        outlines: Glyph_Outlines;
        defer free_glyph_outlines(*outlines);
        if !load_truetype_font_impl(*font, FILE_NAME, *outlines) {
            log("slug_test: failed to load %", FILE_NAME);
            return false;
        }

        for code_point : "g&@" {
            name := tprint("% '%'", FILE_NAME, string.{1, *code_point});
            glyph := get_glyph(*font, cast(u32) code_point);
            if glyph.outline < 0 {
                log("slug_test: % has no outline", name);
                return false;
            }
            outline := outlines.outlines[glyph.outline];

            // every curve is in a horizontal band, a vertical band or both, so the bands together
            // list every curve
            all_curves: [..]u32;
            all_curves.allocator = temp;
            band_count := outline.band_max_x + outline.band_max_y + 2;
            for band : array_view(outlines.bands, outline.bands_begin, band_count) {
                for array_view(outlines.curve_refs, band.curves_begin, band.curve_count) {
                    array_add_if_unique(*all_curves, it);
                }
            }

            // unless some curve is missing from every band, each contour still closes: every
            // curve's end is some curve's start
            for all_curves {
                end := outlines.curve_points[it + 2];
                closes := false;
                for start : all_curves {
                    point := outlines.curve_points[start];
                    if point.x == end.x && point.y == end.y {
                        closes = true;
                        break;
                    }
                }
                if !closes {
                    log("slug_test: % has a curve ending at %, where no curve starts", name, end);
                    return false;
                }
            }

            area: float64;
            for all_curves {
                p := array_view(outlines.curve_points, it, 3);
                area += quadratic_signed_area(p[0], p[1], p[2]);
            }

            if !check_outline_coverage(*outlines, glyph.outline, all_curves, 19.3, .{0.21, 0.58}, abs(area), name) {
                return false;
            }
        }
    }

    return true;
}

#scope_file

// builds the shape as a glyph outline and checks it. area is what's covered. enclosed_area, the
// curves' signed area, counts overlaps more than once. frees the shape.
check_shape :: (shape: *$Shape, name: string, area: float64, enclosed_area: float64 = -1.0) -> bool {
    if enclosed_area < 0 then enclosed_area = area;

    outlines: Glyph_Outlines;
    defer free_glyph_outlines(*outlines);
    defer array_reset(*shape.contours);
    defer array_reset(*shape.points);

    // not temp: add_glyph_outline releases temp memory it allocates, and it fills this
    all_curves: [..]u32;
    defer array_reset(*all_curves);
    outline_index := add_glyph_outline(*outlines, shape.contours, shape.points, *all_curves);
    if outline_index != 0 {
        log("slug_test: % built no outline", name);
        return false;
    }

    // the curves enclose the expected area
    built_area: float64;
    for all_curves {
        p := array_view(outlines.curve_points, it, 3);
        built_area += quadratic_signed_area(p[0], p[1], p[2]);
    }
    if abs(abs(built_area) - enclosed_area) > 0.00001 {
        log("slug_test: % curves enclose area %, expected %", name, abs(built_area), enclosed_area);
        return false;
    }

    // small and pixel aligned, then bigger and off the pixel grid
    if !check_outline_coverage(*outlines, outline_index, all_curves, 7.3,  .{0, 0},       area, name) return false;
    if !check_outline_coverage(*outlines, outline_index, all_curves, 24.0, .{0.37, 0.71}, area, name) return false;
    return true;
}

// signed area between a quadratic and the origin: its chord's shoelace term plus two thirds of the
// triangle its control point makes with the chord
quadratic_signed_area :: (p1: Vector2, p2: Vector2, p3: Vector2) -> float64 {
    cross :: (a: Vector2, b: Vector2) -> float64 { return cast(float64) a.x * b.y - cast(float64) a.y * b.x; }
    chord   := cross(p1, p3) * 0.5;
    control := (cross(p1, p2) + cross(p2, p3)) * 0.5;
    return chord + (control - chord) * (2.0 / 3.0);
}

// renders an outline at pixels_per_em, with the pen offset by a fraction of a pixel, and checks:
//   1. the bands give exactly what testing every curve gives, and both rays agree on the sign
//   2. pixels fully inside or outside come out covered or empty, and every pixel is near the
//      coverage that supersampling gives
//   3. the coverage adds up to the outline's area
check_outline_coverage :: (outlines: *Glyph_Outlines, outline_index: s32, all_curves: []u32, pixels_per_em: float, offset: Vector2, area: float64, name: string) -> bool {
    outline := outlines.outlines[outline_index];
    ems_per_pixel := Vector2.{1 / pixels_per_em, 1 / pixels_per_em};
    points := outlines.curve_points;

    left   := cast(int) floor(offset.x + outline.em_min.x * pixels_per_em) - 2;
    right  := cast(int) ceil (offset.x + outline.em_max.x * pixels_per_em) + 2;
    top    := cast(int) floor(offset.y + outline.em_min.y * pixels_per_em) - 2;
    bottom := cast(int) ceil (offset.y + outline.em_max.y * pixels_per_em) + 2;

    SUBSAMPLES :: 4;
    coverage_sum: float64;
    misses: int;

    // slug's coverage comes from one ray per axis, so it isn't the pixel's exact area. at a
    // square corner covering 0.6 x 0.6 of a pixel, both rays see 0.6, while the area is 0.36.
    // the engine's test shapes and fonts stay under 0.3.
    MAX_ERROR :: 0.35;

    // subsample rows: SUBSAMPLES at subpixel centers, for the coverage fraction, and SUBSAMPLES+1
    // spanning the pixel's edges, for whether the whole pixel is in or out. each row's crossings
    // are found once and shared by every pixel in the row.
    center_rows: [SUBSAMPLES][..]Crossing;
    edge_rows:   [SUBSAMPLES + 1][..]Crossing;
    for * center_rows it.allocator = temp;
    for * edge_rows   it.allocator = temp;

    // nudged off the regular grid so samples don't land exactly on outline points
    NUDGE_X :: 0.000137;
    NUDGE_Y :: 0.000291;
    center_offset :: (i: int) -> float { return (cast(float) i + 0.5) / SUBSAMPLES; }
    edge_offset   :: (i: int) -> float { return lerp(-0.001, 1.001, cast(float) i / SUBSAMPLES); }
    to_em :: (pixels: float, pen: float) -> float #expand { return (pixels - pen) * (1.0 / `pixels_per_em); }

    for y : top..bottom-1 {
        for sy : 0..SUBSAMPLES-1 {
            find_crossings(*center_rows[sy], points, all_curves, to_em(y + center_offset(sy) + NUDGE_Y, offset.y));
        }
        for sy : 0..SUBSAMPLES {
            find_crossings(*edge_rows[sy], points, all_curves, to_em(y + edge_offset(sy) + NUDGE_Y, offset.y));
        }

        for x : left..right-1 {
            em := (Vector2.{cast(float) x + 0.5, cast(float) y + 0.5} - offset) * (1.0 / pixels_per_em);

            banded := slug_coverage(outlines, outline, em, ems_per_pixel);
            coverage_sum += banded;

            x_cov, x_wgt := slug_ray_coverage(points, all_curves, em, pixels_per_em, vertical=false, sorted=false);
            y_cov, y_wgt := slug_ray_coverage(points, all_curves, em, pixels_per_em, vertical=true,  sorted=false);
            unbanded := slug_combine_coverage(x_cov, y_cov, x_wgt, y_wgt);

            if abs(banded - unbanded) > 0.00001 {
                log("slug_test: % at % ppem, pixel %,%: bands give coverage %, all curves give %", name, pixels_per_em, x, y, banded, unbanded);
                return false;
            }

            // each ray's coverage is the winding number averaged over a pixel-wide stretch of the
            // ray. the winding number never takes both signs in these outlines (nor in truetype
            // fonts generally), so neither can the rays.
            if x_cov * y_cov < -0.000001 {
                log("slug_test: % at % ppem, pixel %,%: the horizontal ray gives % and the vertical ray gives %", name, pixels_per_em, x, y, x_cov, y_cov);
                return false;
            }

            inside_count := 0;
            for row : center_rows {
                for sx : 0..SUBSAMPLES-1 {
                    if winding_number(row, to_em(x + center_offset(sx) + NUDGE_X, offset.x)) != 0 {
                        inside_count += 1;
                    }
                }
            }
            fraction := cast(float) inside_count / (SUBSAMPLES * SUBSAMPLES);
            if abs(banded - fraction) > MAX_ERROR {
                misses += 1;
                log("slug_test: % at % ppem, pixel %,% has coverage %, supersampling gives %", name, pixels_per_em, x, y, banded, fraction);
            }

            edge_inside_count := 0;
            for row : edge_rows {
                for sx : 0..SUBSAMPLES {
                    if winding_number(row, to_em(x + edge_offset(sx) + NUDGE_X, offset.x)) != 0 {
                        edge_inside_count += 1;
                    }
                }
            }

            if edge_inside_count == (SUBSAMPLES + 1) * (SUBSAMPLES + 1) && banded < 0.98 {
                misses += 1;
                log("slug_test: % at % ppem, pixel %,% is inside, but has coverage %", name, pixels_per_em, x, y, banded);
            } else if edge_inside_count == 0 && banded > 0.02 {
                misses += 1;
                log("slug_test: % at % ppem, pixel %,% is outside, but has coverage %", name, pixels_per_em, x, y, banded);
            }
        }
    }

    if misses > 0 {
        return false;
    }

    expected := area * pixels_per_em * pixels_per_em;
    // coverage is a per-pixel approximation, so the sum drifts a little
    tolerance := 0.02 * expected + 1.0;
    if abs(coverage_sum - expected) > tolerance {
        log("slug_test: % at % ppem: coverage adds up to %, expected % (tolerance %)", name, pixels_per_em, coverage_sum, expected, tolerance);
        return false;
    }

    return true;
}

// where a horizontal line crosses the outline, and which way the outline was heading in y.
// doesn't use anything slug-specific, so it can check slug's coverage.
Crossing :: struct {
    x: float64;
    direction: int; // +1 or -1
}

find_crossings :: (crossings: *[..]Crossing, points: []Vector2, curve_refs: []u32, y: float) {
    array_reset_keeping_memory(crossings);

    for first : curve_refs {
        y1 := cast(float64) points[first].y     - y;
        y2 := cast(float64) points[first + 1].y - y;
        y3 := cast(float64) points[first + 2].y - y;

        // y(t) = a t^2 + b t + c
        a := y1 - 2 * y2 + y3;
        b := 2 * (y2 - y1);
        c := y1;

        roots: [2]float64;
        root_count := 0;
        if abs(a) < 0.000000000001 {
            if abs(b) > 0.000000000001 {
                roots[0] = -c / b;
                root_count = 1;
            }
        } else {
            discriminant := b * b - 4 * a * c;
            if discriminant >= 0 {
                s := sqrt(discriminant);
                roots[0] = (-b - s) / (2 * a);
                roots[1] = (-b + s) / (2 * a);
                root_count = 2;
            }
        }

        for 0..root_count-1 {
            t := roots[it];
            // half open, so a point shared by two curves is counted once
            if t < 0 || t >= 1 continue;
            dy := 2 * a * t + b;
            if dy == 0 continue;
            x1 := cast(float64) points[first].x;
            x2 := cast(float64) points[first + 1].x;
            x3 := cast(float64) points[first + 2].x;
            x := (1 - t) * (1 - t) * x1 + 2 * (1 - t) * t * x2 + t * t * x3;
            array_add(crossings, .{x, ifx dy > 0 then 1 else -1});
        }
    }
}

// nonzero winding number at x on a row, by casting a ray toward +x
winding_number :: (crossings: []Crossing, x: float) -> int {
    winding := 0;
    for crossings {
        if it.x > x then winding += it.direction;
    }
    return winding;
}
