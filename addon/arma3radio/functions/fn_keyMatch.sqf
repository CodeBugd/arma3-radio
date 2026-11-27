/*
    DR_fnc_keyMatch: side encryption. Can a radio with key B understand a transmission sent with key A?
    [keyA, keyB] call DR_fnc_keyMatch -> true / false

    A key is the side a radio belongs to ("WEST", "EAST", "GUER", "CIV"): the side of the first player who
    used it (DR_fnc_store "key"), so a captured radio keeps its old side's key. Used by the server (who
    receives voice at all, DR_fnc_routeOf) and by each player's game (a radio that can't read a
    transmission plays scrambled noise instead, DR_fnc_update).

    Setting "Radio encryption" (DR_set_encryption): 0 off (every radio hears every channel), 1 by side,
    2 by side, but allied sides (friendly to each other in the mission) share.
    "" (unknown) always matches.
*/
params [["_a", "", [""]], ["_b", "", [""]]];
private _mode = missionNamespace getVariable ["DR_set_encryption", 1];
if (_mode == 0 || {_a == _b} || {_a == ""} || {_b == ""}) exitWith { true };
if (_mode == 2) exitWith {
    private _sides = createHashMapFromArray [["WEST", west], ["EAST", east], ["GUER", independent], ["CIV", civilian]];
    private _sa = _sides getOrDefault [_a, sideUnknown];
    private _sb = _sides getOrDefault [_b, sideUnknown];
    _sa != sideUnknown && {_sb != sideUnknown} && {(_sa getFriend _sb) >= 0.6} && {(_sb getFriend _sa) >= 0.6}
};
false
