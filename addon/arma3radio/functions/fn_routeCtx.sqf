/*
    DR_fnc_routeCtx (server): [players] call DR_fnc_routeCtx -> what DR_fnc_routeOf needs about each player,
    gathered once per routing pass: [unit, voiceId, posASL, eyePos, alive, DR_rx, DR_spk].
*/
params ["_players"];
_players apply {
    [_x, _x getVariable ["DR_did", ""], getPosASL _x, eyePos _x, alive _x, _x getVariable ["DR_rx", []], _x getVariable ["DR_spk", []]]
}
