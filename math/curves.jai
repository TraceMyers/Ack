// p0 and p2 are on-curve. p1 is the control point.
quadratic_bezier_interpolate :: inline (p0: $T, p1: T, p2: T, t: float) -> T {
    return square(1 - t) * p0 + 2 * (1 - t) * t * p1 + square(t) * p2;
}

// solve ax^2 + bx + c = 0 for x
solve_quadratic :: inline (a: float, b: float, c: float) -> float, float, bool {
    discriminant := b * b - 4 * a * c;
    if discriminant <= 0 {
        return 0, 0, false;
    }
    q := -0.5 * (b + ifx b >= 0 then sqrt(discriminant) else -sqrt(discriminant));
    return q / a, c / q, true;
}
