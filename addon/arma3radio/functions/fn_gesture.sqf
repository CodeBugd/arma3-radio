/*
    DR_fnc_gesture: left hand pressed on the vest (chest radio) while transmitting.
    Called from the client loop (10 times a second). On key-down it starts DR_GestureRadio (a
    looped left-arm pose, gesture.hpp) and holds it for the whole transmission; on key-up it ends it
    with DR_GestureRadioStop (never Arma's GestureEmpty: that one locks the gun, see gesture.hpp).
    playActionNow shows on every player's screen.
    If Arma drops the stop (key released during a reload or weapon switch), every tick checks
    gestureState and sends the stop again until the radio pose is really gone.
    Not in vehicles or while unconscious, and only when "Radio gesture" is on (Addon Options > Display).
*/
private _want = DR_set_radioGesture && {DR_txRadio != ""} && {vehicle player == player}
    && {alive player} && {!(player call DR_fnc_isDown)};
if (!_want && {vehicle player == player} && {gestureState player == "DR_GestureRadio"}) exitWith {
    DR_gestureOn = false;
    player playActionNow "DR_GestureRadioStop";
};
if (_want isEqualTo DR_gestureOn) exitWith {};
DR_gestureOn = _want;
player playActionNow (["DR_GestureRadioStop", "DR_GestureRadio"] select _want);
