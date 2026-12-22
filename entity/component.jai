Component :: struct {
    id: CID;
    parent: CID;
}

Spatial_Component :: struct {
    using #as component_base: Component;
    using transform: Transform_No_Scale;
}

Scalable_Spatial_Component :: struct {
    using #as component_base: Component;
    using transform: Transform;
}

Transform :: struct {
    position: Vector3;
    orientation: Quaternion;
    scale := Vector3.{1,1,1};
}

Transform_No_Scale :: struct {
    position: Vector3;
    orientation: Quaternion;
}

get_parent :: inline (component: *$C/Component) -> *Entity {
    if is_null(component.parent) {
        return null;
    }
    return cast(*Entity) get_component_opaque(component.parent);
}

// try to cast component to type C. null if failure. if 'exact_match', then
// the component must be of type C. if not, then C can be a superclass of the component's type.
cast_component :: inline (component: *Component, $C: Type, $exact_match := false) -> *C {
    #assert(is_subtype_of(C, Component));
    if component == null {
        return null;
    }
    component_tinfo := engine.components[component.id.type_handle].tinfo;
    if component_tinfo == type_info(C) {
        return xx component;
    }
    #if !exact_match {
        if is_subtype_of(component_tinfo, type_info(C)) {
            return xx component;
        }
    }
    return null;
}

// same as cast_component, but the cast must succeed.
cast_component_checked :: inline (component: *Component, $C: Type, $exact_match := false) -> *C {
    ptr := cast_component(component, C, exact_match);
    engine_check(ptr != null);
    return ptr;
}

component_has_position_and_orientation :: (C: Type) -> bool {
    return is_subtype_of(C, Spatial_Component) || is_subtype_of(C, Scalable_Spatial_Component);
}

component_has_scale :: (C: Type) -> bool {
    return is_subtype_of(C, Scalable_Spatial_Component);
}

get_transform_matrices :: (inst: *Mesh_Instance, transform: *Matrix4, inverse_transpose_transform: *Matrix4) {
    if inst.is_static && inst.static_transform_calculated {
        transform.* = inst.cached_transform_mat;
    } else {
        t: Transform = ---;
        get_transform(inst, *t);
        transform.* = make_transform_matrix(t.position, t.orientation, t.scale);
    }
    inverse_transpose_transform.* = inline make_normal_matrix(transform.*);
}

get_transform :: (component: *$C/Component, tform: *Transform) {
    IS_SPATIAL :: #run is_subtype_of(C, Spatial_Component);
    IS_SCALABLE_SPATIAL :: #run is_subtype_of(C, Scalable_Spatial_Component);

    #if C == Mesh_Instance || C == Skeletal_Mesh_Instance {
        if component.static_transform_calculated {
            tform.* = component.cached_transform;
            return;
        }
    }

    parent := get_parent(component);

    if parent != null {
        get_transform(parent, tform);

        #if IS_SPATIAL {
            tform.position += rotate(component.position, tform.orientation);
            tform.orientation *= component.orientation;
        } else #if IS_SCALABLE_SPATIAL {
            tform.position += rotate(component.position, tform.orientation);
            tform.orientation *= component.orientation;
            tform.scale *= component.scale;
        }
    } else {
        #if IS_SPATIAL {
            tform.position = component.position;
            tform.orientation = component.orientation;
            tform.scale = {1,1,1};
        } else #if IS_SCALABLE_SPATIAL {
            tform.position = component.position;
            tform.orientation = component.orientation;
            tform.scale = component.scale;
        } else {
            tform.* = {};
        }
    }

    #if C == Mesh_Instance || C == Skeletal_Mesh_Instance {
        if component.is_static {
            component.cached_transform = tform.*;
            {
                using component.cached_transform;
                component.cached_transform_mat = make_transform_matrix(position, orientation, scale);
            }
            component.static_transform_calculated = true;
        }
    }
}

get_transform_no_scale :: (component: *$C/Component, tform: *Transform_No_Scale) {
    IS_ANY_SPATIAL :: #run component_has_position_and_orientation(C);
    parent := get_parent(component);

    if parent != null {
        get_transform_no_scale(parent, tform);

        #if IS_ANY_SPATIAL {
            tform.position += rotate(component.position, tform.orientation);
            tform.orientation *= component.orientation;
        }
    } else {
        #if IS_ANY_SPATIAL {
            tform.position = component.position;
            tform.orientation = component.orientation;
        } else {
            tform.* = {};
        }
    }
}

get_position :: (component: *$C/Component) -> Vector3 
#modify {
    // physics bodies have their own (interpolated) get_position
    return C != Physics_Body && C != Physics_Body_Internal;
} {
    tform: Transform_No_Scale = ---;
    get_transform_no_scale(component, *tform);
    return tform.position;
}

get_orientation :: (component: *$C/Component) -> Quaternion {
    IS_ANY_SPATIAL :: #run component_has_position_and_orientation(C);

    orientation: Quaternion = ---;
    parent := get_parent(component);

    if parent != null {
        orientation = get_orientation(parent);

        #if IS_ANY_SPATIAL {
            orientation *= component.orientation;
        }
    } else {
        #if IS_ANY_SPATIAL {
            orientation = component.orientation;
        } else {
            orientation = {};
        }
    }

    return orientation;
}

get_scale :: (component: *$C/Component) -> Vector3 {
    HAS_SCALE :: #run component_has_scale(C);

    scale: Vector3 = ---;
    parent := get_parent(component);

    if parent != null {
        scale = get_scale(parent);

        #if HAS_SCALE {
            scale *= component.scale;
        }
    } else {
        #if HAS_SCALE {
            scale = component.scale;
        } else {
            scale = {1,1,1};
        }
    }

    return scale;
}

get_axes :: inline (component: *$C/Component) -> x: Vector3, y: Vector3, z: Vector3 {
    x, y, z: Vector3 = ---;
    calculate_axes(get_orientation(component), *x, *y, *z);
    return x, y, z;
}

// set a spatial component's transform such that it ends up at the given world position and
// orientation, accounting for its parent's transform.
set_position_and_orientation :: (component: *$C/Component, position: Vector3, orientation: Quaternion) {
    #assert(#run component_has_position_and_orientation(C));

    parent := get_parent(component);
    if parent == null {
        component.position = position;
        component.orientation = orientation;
        return;
    }

    parent_transform: Transform = ---;
    get_transform(parent, *parent_transform);
    component.position = rotate(position - parent_transform.position, conjugate(parent_transform.orientation));
    component.orientation = rotation_from_a_to_b(parent_transform.orientation, orientation);
}

set_orientation :: (component: *$C/Component, orientation: Quaternion) {
    #assert(#run component_has_position_and_orientation(C));

    parent := get_parent(component);
    if parent == null {
        component.orientation = orientation;
        return;
    }

    parent_orientation := get_orientation(parent);
    component.orientation = rotation_from_a_to_b(parent_orientation, orientation);
}
