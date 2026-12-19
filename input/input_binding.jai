Game_Input :: struct {
    active_controller: int = -1;
    controllers: Pool(Controller);
    event_processor: (Event);
}

Controller :: struct {
    key_was_down_previous_frame: Bit_Array;
    any_input_bindings_at_key_code: Bit_Array;
    input_bindings: Table(u64, Input_Binding);

    left_trigger_deadzone := 0.3;
    right_trigger_deadzone := 0.3;
    left_gamepad_stick_deadzone  := 0.3;
    right_gamepad_stick_deadzone := 0.3;
}

make_controller :: (set_active: bool) -> id: int {
    controller_id := pool_borrow(*engine.input.controllers);
    controller    := *engine.input.controllers[controller_id];
    controller.any_input_bindings_at_key_code = make_bit_array(enum_highest_value(Key_Code) + 1);
    controller.key_was_down_previous_frame    = make_bit_array(enum_highest_value(Key_Code) + 1);
    if set_active {
        engine.input.active_controller = controller_id;
    }
    return controller_id;
}

// if -1 gets active_controller
get_controller :: (id := -1) -> *Controller {
    use_id: int;
    if id == -1 {
        if engine.input.active_controler == -1 {
            return null;
        }
        id = engine.input.active_controller;
    } else {
        use_id = id;
    }
    return *engine.controllers[id];
}

Input_Type :: enum u8 {
    BUTTON_PRESSED;
    BUTTON_RELEASED;
    BUTTON_HELD;
    AXIS_1D;
    AXIS_2D;
}

Key_Modifier :: enum_flags u8 {
    ALT;
    CTRL;
    SHIFT;
}

Key_Event :: struct {
    key: Key_Code;
    type: Input_Type;
    modifiers: Key_Modifier;
}

DEFAULT_CONTROLLER :: 0;

button_input_binding_proc              :: #type (event: Key_Event);
button_input_binding_with_entity_proc  :: #type (event: Key_Event, entity: *Entity);
axis_1d_input_binding_proc             :: #type (x: float32);
axis_1d_input_binding_with_entity_proc :: #type (x: float32, entity: *Entity);
axis_2d_input_binding_proc             :: #type (x: float32, y: float32);
axis_2d_input_binding_with_entity_proc :: #type (x: float32, y: float32, entity: *Entity);

Input_Binding :: struct {
    input_type: Input_Type;
    proc: *void;
    entity_id: CID;
}

to_key_code :: inline (gamepad_code: Gamepad_Code) -> Key_Code {
    return xx gamepad_code + Key_Code.GAMEPAD_0_BEGIN;
}

to_gamepad_code :: inline (key_code: Key_Code) -> gamepad_code: Gamepad_Code, is_gamepad_code: bool {
    if key_code >= Key_Code.GAMEPAD_0_BEGIN && key_code < Key_Code.GAMEPAD_0_END {
        return xx (key_code - Key_Code.GAMEPAD_0_BEGIN), true;
    } else {
        return xx 0, false;
    }
}

set_gamepad_input_binding :: (gamepad_code: Gamepad_Code, input_type: Input_Type, proc: $proc_type, entity_id := CID.{}) {
    set_gamepad_input_binding(gamepad_code, input_type, proc, engine.input.active_controller, entity_id=entity_id);
}

set_gamepad_input_binding :: (gamepad_code: Gamepad_Code, input_type: Input_Type, proc: $proc_type, controller_ids: ..int, entity_id := CID.{}) {
    bind_input(to_key_code(gamepad_code), input_type, proc, controller_ids, entity_id=entity_id);
}

bind_input :: (key_code: Key_Code, input_type: Input_Type, proc: $proc_type, entity_id := CID.{}, modifiers: Key_Modifier = 0) {
    bind_input(key_code, input_type, proc, engine.input.active_controller, entity_id=entity_id, modifiers=modifiers);
}

bind_input :: (key_code: Key_Code, input_type: Input_Type, proc: $proc_type, controller_ids: ..int, entity_id := CID.{}, modifiers: Key_Modifier = 0) {
    Input_Binding_Argtype :: enum u8 {
        KEY_EVENT;
        ENTITY;
        FLOAT;
    }

    if entity_id.index >= 0 {
        tinfo := cast(*Type_Info_Procedure)proc_type;
        INPUT_BINDING_MAX :: 3;
        argtypes := make_local_static_array(Input_Binding_Argtype, INPUT_BINDING_MAX);

        assert(tinfo.argument_types.count <= 3);

        // in order to support binding inputs to any entity type, doing runtime validation here that the procedure's
        // signature makes sense. basically, it expects an entity type at the *Entity param spot.
        for argtype, arg_i : tinfo.argument_types {
            if argtype.type == .POINTER {
                ptr_tinfo := cast(*Type_Info_Pointer) argtype;
                assert(ptr_tinfo.pointer_to.type == .STRUCT);
                arg_tinfo := cast(*Type_Info_Struct) ptr_tinfo.pointer_to;
                is_entity_type := is_subtype_of((cast(*Type) *arg_tinfo).*, Entity);
                assert(is_entity_type);
                static_array_add(*argtypes, .ENTITY, INPUT_BINDING_MAX);
            } else if argtype.type == .STRUCT {
                arg_tinfo := cast(*Type_Info_Struct) argtype;
                if arg_tinfo.name == "Key_Event" {
                    static_array_add(*argtypes, .KEY_EVENT, INPUT_BINDING_MAX);
                } else {
                    assert(false, "invalid enum type parameter in input binding proc");
                }
            } else if argtype.type == .FLOAT {
                assert(argtype.runtime_size == 4);
                static_array_add(*argtypes, .FLOAT, INPUT_BINDING_MAX);
            } else {
                assert(false, "unrecognized argument type for input binding procedure");
            }
        }

        if #complete input_type == {
        case .BUTTON_PRESSED;
            #through;
        case .BUTTON_RELEASED;
            #through;
        case .BUTTON_HELD;
            assert(argtypes.count == 2 && argtypes[0] == .KEY_EVENT && argtypes[2] == .ENTITY, "proc type: %, argtypes: %",  proc_type, argtypes);
            for id : controller_ids {
                set_input_binding_impl(id, key_code, input_type, cast(button_input_binding_with_entity_proc) proc, entity_id, modifiers);
            }
        case .AXIS_1D;
            assert(argtypes.count == 3 && argtypes[0] == .KEY_EVENT && argtypes[1] == .FLOAT && argtypes[2] == .ENTITY);
            for id : controller_ids {
                set_input_binding_impl(id, key_code, input_type, cast(axis_1d_input_binding_with_entity_proc) proc, entity_id, modifiers);
            }
        case .AXIS_2D;           
            assert(argtypes.count == 3 && argtypes[0] == .FLOAT && argtypes[1] == .FLOAT && argtypes[2] == .ENTITY);
            for id : controller_ids {
                set_input_binding_impl(id, key_code, input_type, cast(axis_2d_input_binding_with_entity_proc) proc, entity_id, modifiers);
            }
        }
    } else {
        if proc_type == {
        case button_input_binding_proc;  #through;
        case axis_1d_input_binding_proc; #through;
        case axis_2d_input_binding_proc;
            for id : controller_ids {
                set_input_binding_impl(id, key_code, input_type, proc, entity_id, modifiers);
            }
        case;
            assert(false, "can't bind an input to an entity without passing an entity id");
        }
    }
}

set_input_binding_impl :: (controller_id: int, key_code: Key_Code, input_type: Input_Type, proc: $proc_type, entity_id := CID.{}, modifiers: Key_Modifier = 0) {
    assert(proc != null);

    use_controller_id := controller_id;
    if engine.input.controllers.items.count == 0 {
        engine_check(engine.input.active_controller == -1);
        engine_check(controller_id == -1);
        make_controller(true); // make a default controller at index 0
        use_controller_id = engine.input.active_controller;
    }

    using engine.input.controllers[use_controller_id];

    any_input_bindings_at_key_code[cast(int) key_code] = true;
    input_id := get_input_id(key_code, input_type, modifiers);
    binding  := Input_Binding.{input_type=input_type, proc=xx proc, entity_id=entity_id};

    if entity_id.index >= 0 {
        if input_type == {
        case .BUTTON_PRESSED;  #through;
        case .BUTTON_RELEASED; #through;
        case .BUTTON_HELD;
            assert(proc_type == button_input_binding_with_entity_proc);
        case .AXIS_1D;
            assert(proc_type == axis_1d_input_binding_with_entity_proc);
        case .AXIS_2D;
            assert(proc_type == axis_2d_input_binding_with_entity_proc);
        }
    } else {
        if input_type == {
        case .BUTTON_PRESSED;  #through;
        case .BUTTON_RELEASED; #through;
        case .BUTTON_HELD;
            assert(proc_type == button_input_binding_proc);
        case .AXIS_1D;
            assert(proc_type == axis_1d_input_binding_proc);
        case .AXIS_2D;
            assert(proc_type == axis_2d_input_binding_proc);
        }
    }

    table_set(*input_bindings, input_id, binding);
}

clear_input_binding :: (controller_id: int, key_code: Key_Code, input_type: Input_Type, modifiers: Key_Modifier) {
    using engine.input.controllers[controller_id];

    input_id := get_input_id(key_code, input_type, modifiers);
    table_remove(*input_bindings, input_id);
    unmark_key_code_if_no_bindings(controller_id, key_code, modifiers);
}

call_input_binding :: (controller_id: int, key_code: Key_Code, input_type: Input_Type, modifiers: Key_Modifier = 0, axis_x: float32 = 0, axis_y: float32 = 0) {
    using engine.input.controllers[controller_id];

    if !any_input_bindings_at_key_code[cast(int) key_code] {
        return;
    }

    input_id := get_input_id(key_code, input_type, modifiers);
    binding  := table_find_pointer(*input_bindings, input_id);

    if binding == null {
        return;
    }
    assert(binding.proc != null);

    if binding.entity_id.index >= 0 {
        entity := get_entity(binding.entity_id);
        if entity == null {
            engine_warning("input binding for input % was cleared because entity % was invalid", key_code, binding.entity_id);
            clear_input_binding(controller_id, key_code, input_type, modifiers);
            return;
        }
        if input_type == {
        case .BUTTON_PRESSED;  #through;
        case .BUTTON_RELEASED; #through;
        case .BUTTON_HELD;
            proc := cast(button_input_binding_with_entity_proc) binding.proc;
            proc({key_code, input_type, modifiers}, entity);
        case .AXIS_1D;
            proc := cast(axis_1d_input_binding_with_entity_proc) binding.proc;
            proc(axis_x, entity);
        case .AXIS_2D;
            proc := cast(axis_2d_input_binding_with_entity_proc) binding.proc;
            proc(axis_x, axis_y, entity);
        }
    } else {
        if input_type == {
        case .BUTTON_PRESSED;  #through;
        case .BUTTON_RELEASED; #through;
        case .BUTTON_HELD;
            proc := cast(button_input_binding_proc) binding.proc;
            proc({key_code, input_type, modifiers});
        case .AXIS_1D;
            proc := cast(axis_1d_input_binding_proc) binding.proc;
            proc(axis_x);
        case .AXIS_2D;
            proc := cast(axis_2d_input_binding_proc) binding.proc;
            proc(axis_x, axis_y);
        }
    }
}

get_input_id :: inline (key_code: Key_Code, input_type: Input_Type, modifiers: Key_Modifier) -> u32 {
    return ((cast(u32) key_code) << 16) | ((cast(u32) input_type) << 8) | cast(u32) modifiers;
}

#scope_file

unmark_key_code_if_no_bindings :: (controller_id: int, key_code: Key_Code, modifiers: Key_Modifier) {
    using engine.input.controllers[controller_id];

    for 0..enum_highest_value(Input_Type) {
        input_id := get_input_id(key_code, cast(Input_Type) it, modifiers);
        if table_find_pointer(*input_bindings, input_id) != null {
            return;
        }
    }
    any_input_bindings_at_key_code[cast(int) key_code] = false;
}
