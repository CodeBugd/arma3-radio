/*
    DR_fnc_lips: lip movement. Called from the client loop (10 times a second).

    The extension tells this PC who it is receiving voice from right now; this PC then
    moves those players' mouths (setRandomLip). Every PC does this for itself, so nothing extra
    is sent over the network. Our own mouth (only visible in third person) follows our mic level.
    Dead and unconscious players never move their lips.
*/
private _speaking = ("arma3radio" callExtension "speaking") splitString ",";
private _myLevel = parseNumber ("arma3radio" callExtension "miclevel");
{
    private _did = _x getVariable ["DR_did", ""];
    private _talking = if (_x == player) then {
        // In push-to-talk mode only while a talk key is held (the mic still hears us otherwise).
        _myLevel > -45 && {DR_set_voiceMode == "vad" || {DR_micOpen}}
    } else {
        _did != "" && {_did in _speaking}
    };
    _talking = _talking && {alive _x} && {!(_x call DR_fnc_isDown)};
    if (_talking isNotEqualTo (_x getVariable ["DR_lipOn", false])) then {
        _x setVariable ["DR_lipOn", _talking];  // local only: just remembers what we last set
        _x setRandomLip _talking;
    };
} forEach allPlayers;
