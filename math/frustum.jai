View_Frustum :: struct {
    Plane :: enum {
        NEAR;
        TOP;
        BOTTOM;
        LEFT;
        RIGHT;
    }
    planes: [5]Vector4;
    far_plane: float;

    orthographic: bool;
    ortho_half_width: float;
    ortho_half_height: float;
}

get_plane :: inline (frustum: *View_Frustum, plane: View_Frustum.Plane) -> *Vector4 {
    return *frustum.planes[plane];
}

make_view_frustum :: (camera: Camera_Basic, camera_center: Vector3, camera_orientation: Quaternion, viewport: Vector2) -> View_Frustum {
    engine_check(is_normalized(camera_orientation), level=.HIGH);

    camera_axis_fore  := rotate(WORLD_AXIS_FORE, camera_orientation);
    camera_axis_right := rotate(WORLD_AXIS_RIGHT, camera_orientation);
    camera_axis_up    := normalize(cross(camera_axis_right, camera_axis_fore));   

    frustum := View_Frustum.{far_plane=camera.far_plane - camera.near_plane};

    // for each plane, get the normal & a point, then project the origin onto it to get w
    near_plane := get_plane(*frustum, .NEAR);

    near_plane.xyz    = camera_axis_fore;
    near_plane_point := camera_center + camera_axis_fore * camera.near_plane;
    near_plane.w      = -signed_point_plane_distance({}, near_plane_point, camera_axis_fore);

    planes      := View_Frustum.Plane.[.TOP, .BOTTOM, .LEFT, .RIGHT];
    directions  := Vector3.[camera_axis_up, -camera_axis_up, -camera_axis_right, camera_axis_right];

    if camera.projection == .PERSPECTIVE {
        vt_fov    := camera.perspective_vertical_fov * (PI / 180.0);
        hz_fov    := get_camera_perspective_horizontal_fov(camera, viewport) * (PI / 180.0);
        half_fovs := float.[vt_fov * 0.5, -vt_fov * 0.5, hz_fov * 0.5, -hz_fov * 0.5];
        
        for 0..3 {
            rot_axis: Vector3;
            if it <= 1 {
                rot_axis = camera_axis_right;
            } else {
                rot_axis = camera_axis_up;
            }

            outward_plane_normal := rotate(directions[it], rot_axis, half_fovs[it]);
            plane := get_plane(*frustum, planes[it]);
            plane.xyz = -outward_plane_normal;
            plane.w = signed_point_plane_distance({}, camera_center, outward_plane_normal);
        }
    } else {
        aspect            := get_camera_aspect_ratio(camera, viewport);
        ortho_half_width  := camera.orthographic_scale * aspect;
        ortho_half_height := camera.orthographic_scale;

        ortho_dists := float.[ortho_half_height, ortho_half_height, ortho_half_width, ortho_half_width];

        for 0..3 {
            plane := get_plane(*frustum, planes[it]);
            plane.xyz = -directions[it];
            point_on_plane := camera_center + directions[it] * ortho_dists[it];
            plane.w = signed_point_plane_distance({}, point_on_plane, directions[it]);
        }

        frustum.orthographic = true;
        frustum.ortho_half_width  = ortho_half_width * 2;
        frustum.ortho_half_height = ortho_half_height * 2;
    }
    
    return frustum;
}

does_frustum_intersect_sphere :: (frustum: *View_Frustum, sphere_center: Vector3, sphere_radius: float) -> bool {
    near_dist := signed_point_plane_distance(sphere_center, get_plane(frustum, .NEAR).*);
    if near_dist < -sphere_radius || near_dist - sphere_radius > frustum.far_plane {
        return false;
    }

    top_dist, bot_dist, left_dist, right_dist: float = ---;

    top       := get_plane(frustum, .TOP).*;
    top_point := top.xyz * top.w;
    top_diff  := sphere_center - top_point;
    top_dist   = dot_product(top.xyz, top_diff);

    left       := get_plane(frustum, .LEFT).*;
    left_point := left.xyz * left.w;
    left_diff  := sphere_center - left_point;
    left_dist   = dot_product(left.xyz, left_diff);

    if frustum.orthographic {
        bot_dist   = 2 * frustum.ortho_half_height - top_dist;
        right_dist = 2 * frustum.ortho_half_width - left_dist;
    } else {
        bot       := get_plane(frustum, .BOTTOM).*;
        bot_point := bot.xyz * bot.w;
        bot_diff  := sphere_center - bot_point;
        bot_dist   = dot_product(bot.xyz, bot_diff);

        right       := get_plane(frustum, .RIGHT).*;
        right_point := right.xyz * right.w;
        right_diff  := sphere_center - right_point;
        right_dist   = dot_product(right.xyz, right_diff);
    }

    return top_dist > -sphere_radius && bot_dist > -sphere_radius && left_dist > -sphere_radius && right_dist > -sphere_radius;
}

