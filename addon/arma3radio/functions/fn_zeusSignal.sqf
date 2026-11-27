/*
    DR_fnc_zeusSignal (server; CBA server event "DR_zeusSignal" from the Zeus modules in DR_fnc_zeus)
    [mode, posASL, object, a, b, bands, putProp, zeusUnit]

    "jammer": a = radius, b = strength      "relay": a = range factor
        On an object: the jammer/relay follows it. On the ground: with putProp a box / antenna is put
        down there (added to every Zeus so it can be moved or deleted), otherwise it stays at that spot.
    "remove": everything on that object, or the nearest one within 100 m of the spot (its box/antenna,
        if a module put one down, is deleted too). Entries whose object is gone are cleared as well.
*/
params ["_mode", "_pos", ["_obj", objNull], ["_a", 0], ["_b", 0], ["_bands", []], ["_prop", false], ["_zeus", objNull]];
if (!isServer) exitWith {};

private _reply = { if (!isNull _zeus) then { ["DR_zeusNote", [_this], _zeus] call CBA_fnc_targetEvent; }; };

if (_mode in ["jammer", "relay"]) exitWith {
    private _src = _obj;
    if (isNull _src) then {
        _src = ASLToAGL _pos;
        if (_prop) then {
            private _classes = [
                ["Land_DataTerminal_01_F", "Land_Laptop_device_F", "Land_PortableGenerator_01_F"],
                ["SatelliteAntenna_01_Olive_F", "Land_SatelliteAntenna_01_F", "Land_TTowerSmall_1_F"]
            ] select (_mode == "relay");
            _classes = _classes select { isClass (configFile >> "CfgVehicles" >> _x) };
            if (_classes isNotEqualTo []) then {
                private _thing = createVehicle [_classes select 0, ASLToAGL _pos, [], 0, "CAN_COLLIDE"];
                _thing setPosASL _pos;
                _thing setVariable ["DR_zeusProp", true, true];
                { _x addCuratorEditableObjects [[_thing], false]; } forEach allCurators;
                _src = _thing;
            };
        };
    };
    if (_bands isEqualTo []) then { _bands = ["hh", "mp"]; };
    if (_mode == "jammer") then {
        ["addJammer", _src, _a, _b, _bands] call DR_fnc_signal;
        (format ["Jammer placed: %1 m, strength %2.", round _a, _b toFixed 2]) call _reply;
    } else {
        ["addRelay", _src, _a, _bands] call DR_fnc_signal;
        (format ["Relay placed: range x%1.", _a toFixed 1]) call _reply;
    };
};

if (_mode == "remove") exitWith {
    private _all = (missionNamespace getVariable ["DR_jammers", []]) + (missionNamespace getVariable ["DR_relays", []]);
    // Objects that were deleted: nothing to keep.
    private _gone = _all select { (_x select 1) isEqualType objNull && {isNull (_x select 1)} };
    private _hit = [];
    if (!isNull _obj) then {
        _hit = _all select { (_x select 1) isEqualTo _obj };
    } else {
        private _best = 100;
        {
            private _src = _x select 1;
            private _p = if (_src isEqualType objNull) then { getPosASL _src } else { AGLToASL ([_src select 0, _src select 1, 0]) };
            if (!(_src isEqualType objNull) || {!isNull _src}) then {
                private _d = _p distance2D _pos;
                if (_d < _best) then { _best = _d; _hit = [_x]; };
            };
        } forEach _all;
    };
    { ["remove", _x select 0] call DR_fnc_signal; } forEach (_hit + _gone);
    {
        private _src = _x select 1;
        if (_src isEqualType objNull && {!isNull _src} && {_src getVariable ["DR_zeusProp", false]}) then { deleteVehicle _src; };
    } forEach _hit;
    ([format ["Removed %1 jammer/relay(s).", count _hit], "No jammer or relay on that object or within 100 m."] select (_hit isEqualTo [])) call _reply;
};
