/*
    DR_fnc_zeus: Zeus modules, category "Arma 3 Radio". Only when Zeus Enhanced (ZEN) is loaded;
    without ZEN nothing is added (the Eden Jammer / Relay modules still work).

      Give Radio            handheld / manpack / both to a unit, a vehicle's crew, or their whole group
      Take Radio            take them away (a manpack can be left on the ground with what's inside)
      Break / Fix Radio     a unit's radios stop working (send and receive) until fixed or respawn
      Set Group Channels    handheld / long-range channels for everyone in a group
      Set Radio Key         change the encryption key (side) of a unit's / group's radios
      Zeus Radio (HQ)       pick the channel Zeus talks on (players see the "Zeus call sign", default HQ)
      Radio Jammer          on an object (follows it) or the ground (puts down a box Zeus can move/delete)
      Radio Relay           same, as an antenna
      Remove Jammer / Relay on that object, or the nearest one within 100 m

    A module runs on the Zeus player's machine; the work goes where it belongs with CBA events (not
    remoteExec, which many missions restrict): DR_zeusUnit to the machine that owns each unit
    (DR_fnc_zeusAct), DR_zeusSignal to the server (DR_fnc_zeusSignal). While the Zeus screen is open,
    jammers and relays are shown with an icon and their size.
*/
if (!hasInterface || {!isClass (configFile >> "CfgPatches" >> "zen_custom_modules")}) exitWith {};

#define CAT "Arma 3 Radio"
#define ICON "\a3\ui_f\data\igui\cfg\simpleTasks\types\radio_ca.paa"

DR_fnc_zeusMsg = { [_this] call zen_common_fnc_showMessage; };

// [object, wholeGroup] -> living men: the unit, or a vehicle's crew; plus their groups.
DR_fnc_zeusMen = {
    params [["_obj", objNull], ["_group", false]];
    if (isNull _obj) exitWith { [] };
    private _men = if (_obj isKindOf "CAManBase") then { [_obj] } else { crew _obj };
    if (_group) then {
        private _all = [];
        { _all append units group _x; } forEach _men;
        _men = _all arrayIntersect _all;
    };
    _men select { alive _x && {_x isKindOf "CAManBase"} }
};

// Sends one action to every unit, each to the machine that owns it.
DR_fnc_zeusSend = {
    params ["_action", "_men", "_arg"];
    { ["DR_zeusUnit", [_action, _x, _arg], _x] call CBA_fnc_targetEvent; } forEach _men;
};

DR_zeusNeedUnit = "Place this module on a unit (or a vehicle with crew).";

// ---- Give Radio ------------------------------------------------------------------------------
[CAT, "Give Radio", {
    params ["", "_obj"];
    if (([_obj] call DR_fnc_zeusMen) isEqualTo []) exitWith { DR_zeusNeedUnit call DR_fnc_zeusMsg; };
    ["Give Radio", [
        ["COMBO", ["Radio", "A handheld goes in the radio slot. A manpack replaces the backpack: the old backpack is left on the ground with everything that was in it."],
            [["hh", "mp", "both", "df"], ["Handheld", "Manpack (long range)", "Handheld and manpack", "Direction Finder"], 0]],
        ["CHECKBOX", ["Whole group", "Everyone in this unit's group, not just this unit."], false]
    ], {
        params ["_v", "_obj"];
        _v params ["_what", "_grp"];
        private _men = [_obj, _grp] call DR_fnc_zeusMen;
        ["give", _men, _what] call DR_fnc_zeusSend;
        format ["Radio given to %1 unit(s).", count _men] call DR_fnc_zeusMsg;
    }, {}, _obj] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

// ---- Take Radio ------------------------------------------------------------------------------
[CAT, "Take Radio", {
    params ["", "_obj"];
    if (([_obj] call DR_fnc_zeusMen) isEqualTo []) exitWith { DR_zeusNeedUnit call DR_fnc_zeusMsg; };
    ["Take Radio", [
        ["COMBO", ["Radio", "Which radios to take."],
            [["both", "hh", "mp"], ["Handheld and manpack", "Handheld only", "Manpack only"], 0]],
        ["CHECKBOX", ["Leave manpack on the ground", "On: the manpack (and what was in it) is put on the ground next to them. Off: it is deleted with everything inside."], true],
        ["CHECKBOX", ["Whole group", "Everyone in this unit's group, not just this unit."], false]
    ], {
        params ["_v", "_obj"];
        _v params ["_what", "_keep", "_grp"];
        private _men = [_obj, _grp] call DR_fnc_zeusMen;
        ["take", _men, [_what, _keep]] call DR_fnc_zeusSend;
        format ["Radio taken from %1 unit(s).", count _men] call DR_fnc_zeusMsg;
    }, {}, _obj] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

// ---- Break / Fix Radio -----------------------------------------------------------------------
[CAT, "Break / Fix Radio", {
    params ["", "_obj"];
    if (([_obj] call DR_fnc_zeusMen) isEqualTo []) exitWith { DR_zeusNeedUnit call DR_fnc_zeusMsg; };
    ["Break / Fix Radio", [
        ["TOOLBOX", ["Radio is", "Broken: can't send or hear radio (direct voice still works). Lasts until fixed here or the player respawns."], [0, 1, 2, ["Broken", "Working"]]],
        ["COMBO", ["Radios", "Which of their radios."],
            [["both", "hh", "mp"], ["Handheld and long-range", "Handheld only", "Long-range only (manpack / vehicle)"], 0]],
        ["CHECKBOX", ["Whole group", "Everyone in this unit's group, not just this unit."], false]
    ], {
        params ["_v", "_obj"];
        _v params ["_state", "_what", "_grp"];
        private _men = [_obj, _grp] call DR_fnc_zeusMen;
        private _bands = [["hh", "mp"], [_what]] select (_what != "both");
        ["break", _men, [_bands, _state == 0]] call DR_fnc_zeusSend;
        format ["Radio %1 for %2 unit(s).", ["fixed", "broken"] select (_state == 0), count _men] call DR_fnc_zeusMsg;
    }, {}, _obj] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

// ---- Set Group Channels ----------------------------------------------------------------------
[CAT, "Set Group Channels", {
    params ["", "_obj"];
    if (([_obj] call DR_fnc_zeusMen) isEqualTo []) exitWith { DR_zeusNeedUnit call DR_fnc_zeusMsg; };
    private _n = round DR_set_channels max 1;
    private _list = {
        params ["_band", "_withOff"];
        private _vals = [-1];
        private _names = ["(don't change)"];
        for "_c" from ([1, 0] select _withOff) to _n do {
            _vals pushBack _c;
            _names pushBack ([_band, _c] call DR_fnc_chName);
        };
        [_vals, _names, 0]
    };
    ["Set Group Channels", [
        ["COMBO", ["Handheld main", "Main channel of their handheld radios."], ["hh", false] call _list],
        ["COMBO", ["Handheld second", "Second channel of their handheld radios (off = none)."], ["hh", true] call _list],
        ["COMBO", ["Long-range main", "Main channel of their manpack, or the vehicle radio they crew (shared with the rest of that crew)."], ["mp", false] call _list],
        ["COMBO", ["Long-range second", "Second long-range channel (off = none)."], ["mp", true] call _list],
        ["CHECKBOX", ["Whole group", "Everyone in this unit's group, not just this unit."], true]
    ], {
        params ["_v", "_obj"];
        _v params ["_hm", "_hs", "_lm", "_ls", "_grp"];
        if ([_hm, _hs, _lm, _ls] isEqualTo [-1, -1, -1, -1]) exitWith { "Nothing to change." call DR_fnc_zeusMsg; };
        private _men = [_obj, _grp] call DR_fnc_zeusMen;
        ["channels", _men, [_hm, _hs, _lm, _ls]] call DR_fnc_zeusSend;
        format ["Channels set for %1 player(s).", count (_men select { isPlayer _x })] call DR_fnc_zeusMsg;
    }, {}, _obj] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

// ---- Set Radio Key ---------------------------------------------------------------------------
[CAT, "Set Radio Key", {
    params ["", "_obj"];
    if (([_obj] call DR_fnc_zeusMen) isEqualTo []) exitWith { DR_zeusNeedUnit call DR_fnc_zeusMsg; };
    ["Set Radio Key", [
        ["COMBO", ["Key", "Which side's traffic these radios understand (with Radio encryption on). Give a team the enemy key to listen in, or a new key after a radio was captured."],
            [["WEST", "EAST", "GUER", "CIV"], ["BLUFOR", "OPFOR", "Independent", "Civilian"], 0]],
        ["COMBO", ["Radios", ""], [[["hh", "mp"], ["hh"], ["mp"]], ["Handheld and long-range", "Handheld only", "Long-range only"], 0]],
        ["CHECKBOX", ["Whole group", "Everyone in this unit's group, not just this unit."], true]
    ], {
        params ["_v", "_obj"];
        _v params ["_key", "_bands", "_grp"];
        private _men = [_obj, _grp] call DR_fnc_zeusMen;
        ["rekey", _men, [_bands, _key]] call DR_fnc_zeusSend;
        format ["Radio key set for %1 unit(s).", count _men] call DR_fnc_zeusMsg;
    }, {}, _obj] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

// ---- Zeus Radio (HQ) -------------------------------------------------------------------------
// Zeus talks with the normal radio keys while in the Zeus screen; this picks the channel.
[CAT, "Zeus Radio (HQ)", {
    private _n = round DR_set_channels max 1;
    private _list = {
        private _band = _this;
        private _vals = [];
        private _names = [];
        for "_c" from 1 to _n do { _vals pushBack _c; _names pushBack ([_band, _c] call DR_fnc_chName); };
        [_vals, _names, ((["get", _band] call DR_fnc_store) select 0) - 1 max 0]
    };
    ["Zeus Radio (HQ)", [
        ["COMBO", ["Handheld channel", "Talk on it with the handheld key (CapsLock) while in Zeus. Players see you as the Zeus call sign (server setting, default HQ), at any distance."], "hh" call _list],
        ["COMBO", ["Long-range channel", "Talk on it with the long-range key (Ctrl+CapsLock) while in Zeus."], "mp" call _list]
    ], {
        params ["_v"];
        _v params ["_h", "_m"];
        ["set", "hh", [_h, (["get", "hh"] call DR_fnc_store) select 1]] call DR_fnc_store;
        ["set", "mp", [_m, (["get", "mp"] call DR_fnc_store) select 1]] call DR_fnc_store;
        format ["Zeus talks on handheld %1 and long-range %2.", ["hh", _h] call DR_fnc_chName, ["mp", _m] call DR_fnc_chName] call DR_fnc_zeusMsg;
    }] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

// ---- Radio Jammer / Radio Relay --------------------------------------------------------------
[CAT, "Radio Jammer", {
    params ["_pos", "_obj"];
    private _center = [ASLToAGL _pos, _obj] select !isNull _obj;
    private _rows = [
        ["SLIDER:RADIUS", ["Radius (m)", "How far the jamming reaches. Strongest at the centre, nothing at this distance. A call is jammed if either end is inside."],
            [50, 5000, 500, 0, _center, [1, 0.3, 0.2, 0.8]]],
        ["SLIDER", ["Strength", "1 = nothing gets through near the centre. 0.5 = heavy static. 0.2 = a little noise."], [0.05, 1, 1, 2]],
        ["COMBO", ["Radios affected", ""], [[["hh", "mp"], ["hh"], ["mp"]], ["Handheld and long-range", "Handheld only", "Long-range only"], 0]]
    ];
    if (isNull _obj) then {
        _rows pushBack ["CHECKBOX", ["Put down a jammer box", "On: a box marks the jammer; move it and it moves, delete or destroy it and the jamming stops. Off: invisible (use Remove Jammer / Relay)."], true];
    };
    ["Radio Jammer", _rows, {
        params ["_v", "_args"];
        _args params ["_pos", "_obj"];
        _v params ["_radius", "_strength", "_bands", ["_prop", false]];
        ["DR_zeusSignal", ["jammer", _pos, _obj, _radius, _strength, _bands, _prop, player]] call CBA_fnc_serverEvent;
    }, {}, [_pos, _obj]] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

[CAT, "Radio Relay", {
    params ["_pos", "_obj"];
    private _rows = [
        ["SLIDER", ["Range factor", "A call goes through the relay when both ends reach it with the radio's normal range times this. 3 = three times the range."], [1, 10, 3, 1]],
        ["COMBO", ["Radios relayed", ""], [[["hh", "mp"], ["hh"], ["mp"]], ["Handheld and long-range", "Handheld only", "Long-range only"], 0]]
    ];
    if (isNull _obj) then {
        _rows pushBack ["CHECKBOX", ["Put down an antenna", "On: an antenna marks the relay; move it and it moves, delete or destroy it and the relay stops. Off: invisible (use Remove Jammer / Relay)."], true];
    };
    ["Radio Relay", _rows, {
        params ["_v", "_args"];
        _args params ["_pos", "_obj"];
        _v params ["_factor", "_bands", ["_prop", false]];
        ["DR_zeusSignal", ["relay", _pos, _obj, _factor, 0, _bands, _prop, player]] call CBA_fnc_serverEvent;
    }, {}, [_pos, _obj]] call zen_dialog_fnc_create;
}, ICON] call zen_custom_modules_fnc_register;

[CAT, "Remove Jammer / Relay", {
    params ["_pos", "_obj"];
    ["DR_zeusSignal", ["remove", _pos, _obj, 0, 0, [], false, player]] call CBA_fnc_serverEvent;
}, ICON] call zen_custom_modules_fnc_register;

// Server replies (how many were placed / removed) land here.
["DR_zeusNote", { (_this select 0) call DR_fnc_zeusMsg; }] call CBA_fnc_addEventHandler;

// ---- Show jammers and relays to Zeus ---------------------------------------------------------
addMissionEventHandler ["Draw3D", {
    if (isNull findDisplay 312) exitWith {};
    private _cam = positionCameraToWorld [0, 0, 0];
    private _draw = {
        params ["_entry", "_color", "_text"];
        private _src = _entry select 1;
        private _p = if (_src isEqualType objNull) then {
            if (isNull _src || {!alive _src}) then { [] } else { _src modelToWorldVisual [0, 0, 2] }
        } else { [_src select 0, _src select 1, 2] };
        if (_p isEqualTo [] || {_p distance _cam > 3000}) exitWith {};
        drawIcon3D [ICON, _color, _p, 0.9, 0.9, 0, _text, 2, 0.035, "PuristaMedium"];
    };
    {
        [_x, [1, 0.35, 0.25, 1], format ["Jammer %1 m, %2", round (_x select 2), (_x select 3) toFixed 2]] call _draw;
    } forEach (missionNamespace getVariable ["DR_jammers", []]);
    {
        [_x, [0.35, 1, 0.45, 1], format ["Relay x%1", (_x select 2) toFixed 1]] call _draw;
    } forEach (missionNamespace getVariable ["DR_relays", []]);
}];
