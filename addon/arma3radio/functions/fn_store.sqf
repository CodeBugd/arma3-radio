/*
    DR_fnc_store: where a radio's channels live, so they stay with the radio, not the player.

    ["get", radio]               -> [main, second]  (second 0 = off)
    ["set", radio, [main, second]]
    ["source", radio]            -> ["item", id] | ["bag", object] | ["vehicle", object] | ["self", player]
    ["key", radio]               -> encryption key (side) of that radio: "WEST" | "EAST" | "GUER" | "CIV"
    ["setKey", radio, [key]]     change that radio's key (Zeus "Set Radio Key")
    ["power", radio]             -> true = high power (default), false = low power
    ["setPower", radio, [high]]
    radio = "hh" (handheld band) | "mp" (long-range band)

    hh: a numbered Handheld Radio (DR_Radio_Handheld_<id>) keeps its channels in DR_hh_<id>
        (public), so they travel with that radio. Anything else (mission-maker items, a fresh
        radio still waiting for its number) uses the player's own store.
    mp: in a crew seat of a vehicle with a radio -> the vehicle's radio (shared by the crew);
        otherwise the manpack backpack itself (the backpack object keeps the variable).
    A radio that has never been set starts from the unit's preset (DR_fnc_preset).
*/
params [["_mode", "get", [""]], ["_radio", "hh", [""]], ["_value", [], [[]]]];

private _source = call {
    if (_radio == "hh") exitWith {
        private _id = -1;
        {
            if ((_x select [0, 18]) == "DR_Radio_Handheld_") exitWith { _id = parseNumber (_x select [18]); };
        } forEach assignedItems player;
        if (_id > 0) then { ["item", _id] } else { ["self", player] }
    };
    private _veh = ["radioVehicle", player] call DR_fnc_vehicle;
    if (!isNull _veh) exitWith { ["vehicle", _veh] };
    private _bag = backpackContainer player;
    if (!isNull _bag) exitWith { ["bag", _bag] };
    ["self", player]
};
if (_mode == "source") exitWith { _source };

// Transmit power, kept on the radio like the channels (numbered handheld: DR_hpw_<id>; manpack / vehicle:
// the object's DR_pwr; otherwise the player's DR_pwr_hh / DR_pwr_mp). true = high.
if (_mode in ["power", "setPower"]) exitWith {
    _source params ["_kind", "_ref"];
    private _set = _mode == "setPower";
    private _v = _value param [0, true];
    switch (_kind) do {
        case "item": { private _n = format ["DR_hpw_%1", _ref]; if (_set) then { missionNamespace setVariable [_n, _v, true]; _v } else { missionNamespace getVariable [_n, true] } };
        case "self": { private _n = format ["DR_pwr_%1", _radio]; if (_set) then { player setVariable [_n, _v]; _v } else { player getVariable [_n, true] } };
        default { if (_set) then { _ref setVariable ["DR_pwr", _v, true]; _v } else { _ref getVariable ["DR_pwr", true] } };
    };
};
if (_mode == "setKey") exitWith {
    _source params ["_kind", "_ref"];
    private _k = _value param [0, ""];
    switch (_kind) do {
        case "item": { missionNamespace setVariable [format ["DR_hk_%1", _ref], _k, true]; };
        case "self": { player setVariable [format ["DR_key_%1", _radio], _k]; };
        default { _ref setVariable ["DR_key", _k, true]; };
    };
    _k
};

// Encryption key (DR_fnc_keyMatch): the side of the first player who used this radio, kept on the radio
// (numbered handheld: DR_hk_<id>; manpack / vehicle: the object's DR_key), so a captured radio keeps it.
// Radios without their own store (mission-maker items, a fresh radio waiting for its number) use our side.
if (_mode == "key") exitWith {
    private _mine = str side group player;
    _source params ["_kind", "_ref"];
    switch (_kind) do {
        case "self": { player getVariable [format ["DR_key_%1", _radio], _mine] };
        case "item": {
            private _var = format ["DR_hk_%1", _ref];
            private _k = missionNamespace getVariable [_var, ""];
            if (_k == "") then { _k = _mine; missionNamespace setVariable [_var, _k, true]; };
            _k
        };
        default {
            private _k = _ref getVariable ["DR_key", ""];
            if (_k == "") then { _k = _mine; _ref setVariable ["DR_key", _k, true]; };
            _k
        };
    };
};

_source params ["_kind", "_ref"];
private _key = ["DR_lr", "DR_hh"] select (_radio == "hh");

if (_mode == "set") exitWith {
    _value params [["_main", 1, [0]], ["_second", 0, [0]]];
    private _v = [_main, _second];
    switch (_kind) do {
        case "item": { missionNamespace setVariable [format ["DR_hh_%1", _ref], _v, true]; };
        case "self": { player setVariable [_key, _v]; };
        default { _ref setVariable [_key, _v, true]; };  // bag or vehicle, shared with everyone
    };
};

// get
private _stored = switch (_kind) do {
    case "item": { missionNamespace getVariable [format ["DR_hh_%1", _ref], []] };
    case "self": { player getVariable [_key, []] };
    default { _ref getVariable [_key, []] };
};
if (_stored isEqualTypeArray [0, 0]) exitWith { _stored };
// Never set: start from the preset and remember it on the radio.
private _preset = [player, _radio] call DR_fnc_preset;
["set", _radio, _preset] call DR_fnc_store;
_preset
