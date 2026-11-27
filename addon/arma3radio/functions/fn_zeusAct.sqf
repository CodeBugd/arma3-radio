/*
    DR_fnc_zeusAct: what the Zeus unit modules do, run on the machine that owns the unit
    (CBA event "DR_zeusUnit", sent by DR_fnc_zeus).

    ["give", unit, "hh"|"mp"|"both"|"df"]
    ["take", unit, ["hh"|"mp"|"both", leaveManpackOnGround]]
    ["break", unit, [bands, broken]]                     bands = ["hh"] / ["mp"] / ["hh", "mp"]
    ["channels", unit, [hhMain, hhSecond, lrMain, lrSecond]]   -1 = leave as it is, second 0 = off
    ["rekey", unit, [bands, key]]                         encryption key of the unit's radios

    Broken radios: the unit's public variable DR_broken (bands). DR_fnc_radios leaves those bands out,
    so the player can't send, hear or loudspeaker them, and the server stops routing to them. A new
    unit after respawn starts with working radios.
*/
params [["_action", "", [""]], ["_unit", objNull, [objNull]], ["_arg", ""]];
if (isNull _unit || {!local _unit}) exitWith {};
private _me = hasInterface && {_unit == player};

// Takes the backpack off; with _keep it is left on the ground next to the unit with everything
// that was in it (copied from the loadout: magazines keep their ammo, weapons their attachments).
private _dropBag = {
    params ["_unit", "_keep"];
    private _class = backpack _unit;
    if (_class == "") exitWith {};
    if (_keep) then {
        private _content = ((getUnitLoadout _unit) select 5) param [1, []];
        private _holder = createVehicle ["GroundWeaponHolder", getPosATL _unit, [], 0.5, "CAN_COLLIDE"];
        _holder addBackpackCargoGlobal [_class, 1];
        private _bag = (everyBackpack _holder) param [0, objNull];
        if (!isNull _bag) then {
            clearItemCargoGlobal _bag;
            clearMagazineCargoGlobal _bag;
            clearWeaponCargoGlobal _bag;
            clearBackpackCargoGlobal _bag;
            {
                _x params ["_c", "_n", ["_ammo", -1]];
                call {
                    if (_c isEqualType []) exitWith { _bag addWeaponWithAttachmentsCargoGlobal [_c, _n]; };
                    if (_n isEqualType true) exitWith { _bag addBackpackCargoGlobal [_c, 1]; };
                    if (count _x >= 3) exitWith { _bag addMagazineAmmoCargo [_c, _n, _ammo]; };
                    _bag addItemCargoGlobal [_c, _n];
                };
            } forEach _content;
        };
    };
    removeBackpackGlobal _unit;
};
private _isHH = { _this isKindOf ["DR_Radio_Handheld", configFile >> "CfgWeapons"] };
private _isMP = { _this != "" && {_this isKindOf ["DR_Radio_Manpack", configFile >> "CfgVehicles"]} };
private _bandName = {
    if (_this isEqualTo ["hh"]) exitWith { "handheld radio" };
    if (_this isEqualTo ["mp"]) exitWith { "long-range radio" };
    "radios"
};

switch (_action) do {
    case "give": {
        private _got = [];
        if (_arg in ["hh", "both"] && {((assignedItems _unit) findIf { _x call _isHH }) < 0}) then {
            _unit linkItem "DR_Radio_Handheld";
            _got pushBack "a handheld radio";
        };
        if (_arg in ["mp", "both"] && {!(backpack _unit call _isMP)}) then {
            [_unit, true] call _dropBag;
            _unit addBackpackGlobal "DR_Radio_Manpack";
            _got pushBack "a manpack radio (your old backpack is on the ground)";
        };
        if (_arg == "df" && {!("DR_DirectionFinder" in items _unit)}) then {
            _unit addItem "DR_DirectionFinder";
            if ("DR_DirectionFinder" in items _unit) then { _got pushBack "a Direction Finder"; };
        };
        if (_me && {_got isNotEqualTo []}) then { [format ["Zeus gave you %1.", _got joinString " and "]] call DR_fnc_notify; };
    };

    case "take": {
        _arg params [["_what", "both", [""]], ["_keep", true, [true]]];
        private _lost = [];
        if (_what in ["hh", "both"]) then {
            { if (_x call _isHH) then { _unit unlinkItem _x; _lost pushBack "handheld"; }; } forEach assignedItems _unit;
            // Don't let the respawn safety net (fn_client) hand it straight back.
            if (_me && {!isNil "DR_cs"}) then { DR_cs set ["lostHH", []]; };
        };
        if (_what in ["mp", "both"] && {backpack _unit call _isMP}) then {
            [_unit, _keep] call _dropBag;
            _lost pushBack (["manpack", "manpack (it's on the ground)"] select _keep);
        };
        if (_me && {_lost isNotEqualTo []}) then { [format ["Zeus took your %1 radio.", _lost joinString " and "], "warn"] call DR_fnc_notify; };
    };

    case "break": {
        _arg params [["_bands", [], [[]]], ["_broken", true, [true]]];
        private _now = _unit getVariable ["DR_broken", []];
        _now = if (_broken) then { (_now + _bands) arrayIntersect (_now + _bands) } else { _now - _bands };
        _unit setVariable ["DR_broken", _now, true];
        if (_me) then {
            if (_broken) then {
                [format ["Your %1 stopped working.", _bands call _bandName], "warn"] call DR_fnc_notify;
            } else {
                [format ["Your %1 works again.", _bands call _bandName]] call DR_fnc_notify;
            };
            ["refresh"] call DR_fnc_radioMenu;
        };
    };

    case "rekey": {
        _arg params [["_bands", [], [[]]], ["_key", "", [""]]];
        if (_key == "") exitWith {};
        if (_me) then {
            private _have = [player, true] call DR_fnc_radios;
            private _done = _bands select { _x in _have };
            { ["setKey", _x, [_key]] call DR_fnc_store; } forEach _done;
            if (_done isNotEqualTo []) then {
                [format ["Zeus set your %1 key to %2.", _done call _bandName,
                    createHashMapFromArray [["WEST", "BLUFOR"], ["EAST", "OPFOR"], ["GUER", "Independent"], ["CIV", "Civilian"]] getOrDefault [_key, _key]]] call DR_fnc_notify;
                ["refresh"] call DR_fnc_radioMenu;
            };
        } else {
            // AI: only a manpack keeps a key on itself (handhelds get theirs from the first player to use them).
            if ("mp" in _bands && {backpack _unit call _isMP}) then { (backpackContainer _unit) setVariable ["DR_key", _key, true]; };
        };
    };

    case "channels": {
        // Channels live on the player's own radios (DR_fnc_store works on `player`), so only players.
        if (!_me) exitWith {};
        _arg params [["_hm", -1], ["_hs", -1], ["_lm", -1], ["_ls", -1]];
        private _said = [];
        {
            _x params ["_band", "_main", "_second", "_name"];
            if (_main >= 0 || {_second >= 0}) then {
                (["get", _band] call DR_fnc_store) params ["_m", "_s"];
                if (_main >= 1) then { _m = _main; };
                if (_second >= 0) then { _s = _second; };
                ["set", _band, [_m, _s]] call DR_fnc_store;
                _said pushBack format ["%1 %2 / %3", _name, [_band, _m] call DR_fnc_chName, [_band, _s] call DR_fnc_chName];
            };
        } forEach [["hh", _hm, _hs, "handheld"], ["mp", _lm, _ls, "long-range"]];
        if (_said isNotEqualTo []) then {
            [format ["Zeus set your channels: %1 (main / second).", _said joinString ", "]] call DR_fnc_notify;
            ["refresh"] call DR_fnc_radioMenu;
        };
    };
};
