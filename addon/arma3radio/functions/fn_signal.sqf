/*
    DR_fnc_signal: radio jammers and relays for mission makers (server; Eden modules call it too).

    Jammer: ["addJammer", source, radius = 500, strength = 1, bands = ["hh","mp"]] call DR_fnc_signal -> id
        Near it radio gets noisy, then cuts out. strength 0..1 = quality taken away at the centre
        (1 = nothing gets through at the centre; 0.5 = heavy static). Fades out to the edge of `radius`.
    Relay:  ["addRelay", source, rangeFactor = 3, bands = ["hh","mp"]] call DR_fnc_signal -> id
        A tall antenna: a call goes through if both ends reach the relay, each with the band's range x
        rangeFactor (so a hilltop relay links two valleys).
    source: an object (it moves with the object and stops when the object is destroyed or deleted) or a
            position [x, y] / [x, y, z].
    ["remove", id] call DR_fnc_signal
    ["list"] call DR_fnc_signal -> [jammers, relays]

    Kept in DR_jammers / DR_relays (public), read by DR_fnc_radioQ on every machine.
*/
params [["_mode", "", [""]], ["_source", objNull], ["_a", -1], ["_b", -1], ["_c", []]];

if (_mode == "list") exitWith { [missionNamespace getVariable ["DR_jammers", []], missionNamespace getVariable ["DR_relays", []]] };
if (!isServer) exitWith { diag_log "[Arma 3 Radio] DR_fnc_signal: call it on the server"; -1 };

private _bandsOf = {
    private _b = (_this select { _x in ["hh", "mp"] });
    if (_b isEqualTo []) then { ["hh", "mp"] } else { _b }
};
private _nextId = {
    DR_signalId = (missionNamespace getVariable ["DR_signalId", 0]) + 1;
    DR_signalId
};

switch (_mode) do {
    case "addJammer": {
        private _id = call _nextId;
        private _radius = [_a, 500] select (!(_a isEqualType 0) || {_a <= 0});
        private _strength = [_b, 1] select (!(_b isEqualType 0) || {_b < 0});
        private _bands = (if (_c isEqualType []) then { _c } else { [] }) call _bandsOf;
        DR_jammers = (missionNamespace getVariable ["DR_jammers", []]) + [[_id, _source, _radius, _strength min 1, _bands]];
        publicVariable "DR_jammers";
        diag_log format ["[Arma 3 Radio] jammer %1: %2 m, strength %3, %4", _id, _radius, _strength min 1, _bands];
        _id
    };
    case "addRelay": {
        private _id = call _nextId;
        private _mult = [_a, 3] select (!(_a isEqualType 0) || {_a <= 0});
        private _bands = (if (_b isEqualType []) then { _b } else { [_c, []] select !(_c isEqualType []) }) call _bandsOf;
        DR_relays = (missionNamespace getVariable ["DR_relays", []]) + [[_id, _source, _mult, 0, _bands]];
        publicVariable "DR_relays";
        diag_log format ["[Arma 3 Radio] relay %1: range x%2, %3", _id, _mult, _bands];
        _id
    };
    case "remove": {
        private _id = _source;
        DR_jammers = (missionNamespace getVariable ["DR_jammers", []]) select { (_x select 0) != _id };
        DR_relays = (missionNamespace getVariable ["DR_relays", []]) select { (_x select 0) != _id };
        publicVariable "DR_jammers";
        publicVariable "DR_relays";
        true
    };
    default { diag_log format ["[Arma 3 Radio] DR_fnc_signal: unknown mode %1", _mode]; -1 };
};
