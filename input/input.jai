// called right after the mouse cursor position is updated.
post_update_mouse_callback: ();

refresh_gamepads_timestamp: float;
refresh_gamepads_interval := 1.0;

mouse: Vector2i;
prev_mouse: Vector2i;

window_mouse: Vector2i;
prev_window_mouse: Vector2i;

LEFT_GAMEPAD_STICK_AXIS_CODE :: Gamepad_Code.LEFT_STICK_UP;
RIGHT_GAMEPAD_STICK_AXIS_CODE :: Gamepad_Code.RIGHT_STICK_UP;

#load "input_binding.jai";
#load "input_update.jai";
