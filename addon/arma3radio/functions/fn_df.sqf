/*
    DR_fnc_df: the Direction Finder (item DR_DirectionFinder).

    ["toggle"]  panel on/off (needs the item in the inventory)
    ["mark"]    draw the current bearing as a line on this player's map (up to 8, gone after 15 min)
    ["init"]    map drawing; run once by postInit

    While on, the panel (RscTitles DR_Df, right side) points at the strongest radio signal it picks up: any
    player transmitting (any side, any channel, handheld or long range) or a jammer. Signal strength uses the
    same model as the radios (DR_fnc_radioQ: range, terrain, height, relays, jammers), so a jammer near you
    blinds it to everything but the jammer. The weaker the signal, the less accurate the bearing (up to the
    "Direction finder error" setting either way). The last bearing stays (dimmed) for 5 s after the
    transmission ends, so a short call can still be marked. Zeus transmissions aren't from a real place
    and aren't shown. Everything here is local to this player.
*/
params [["_mode", "toggle", [""]]];

private _hasDf = { "DR_DirectionFinder" in (items player) };
private _layer = "DR_dfLayer" call BIS_fnc_rscLayer;

switch (_mode) do {
    case "toggle": {
        if (missionNamespace getVariable ["DR_dfOn", false]) exitWith {
            DR_dfOn = false;
            _layer cutText ["", "PLAIN"];
        };
        if !(call _hasDf) exitWith { ["You need a Direction Finder in your inventory.", "warn"] call DR_fnc_notify; };
        DR_dfOn = true;
        DR_dfLast = [];     // [bearing, quality, label, time]
        DR_dfErr = [0, 0, 0];  // [current offset, target offset, next change time]
        _layer cutRsc ["DR_Df", "PLAIN", 0, false];
        [{
            params ["", "_pfh"];
            if (!(missionNamespace getVariable ["DR_dfOn", false]) || {!("DR_DirectionFinder" in (items player))} || {!alive player}) exitWith {
                DR_dfOn = false;
                ("DR_dfLayer" call BIS_fnc_rscLayer) cutText ["", "PLAIN"];
                [_pfh] call CBA_fnc_removePerFrameHandler;
            };
            ["tick"] call DR_fnc_df;
        }, 0.1] call CBA_fnc_addPerFrameHandler;
    };

    case "tick": {
        private _d = uiNamespace getVariable ["DR_df", displayNull];
        if (isNull _d) exitWith { ("DR_dfLayer" call BIS_fnc_rscLayer) cutRsc ["DR_Df", "PLAIN", 0, false]; };
        private _me = eyePos player;
        private _down = player call DR_fnc_isDown;

        // Candidates: [quality, positionASL, label]
        private _best = [0, [], ""];
        if (!_down) then {
            {
                private _tx = _x getVariable ["DR_tx", []];
                if (_x != player && {alive _x} && {count _tx >= 2}) then {
                    _tx params [["_band", "", [""]], ["_ch", 0, [0]], ["_zeus", false, [false]], "", ["_pwr", 1, [0]]];
                    // Low power: the finder hears it over only 60 % of its (already shorter) range.
                    if (_pwr < 1) then { _pwr = _pwr * 0.6; };
                    if (_ch >= 1 && {!_zeus}) then {
                        private _pos = eyePos _x;
                        private _q = [_pos, _me, _band, _pwr] call DR_fnc_radioQ;
                        if (_q > (_best select 0)) then { _best = [_q, _pos, format ["%1 %2", ["LR", "HH"] select (_band == "hh"), _ch]]; };
                    };
                };
            } forEach allPlayers;
            // Jammers are always on the air: heard up to 3x their radius.
            {
                _x params ["", "_src", "_radius"];
                private _pos = if (_src isEqualType objNull) then {
                    if (isNull _src || {!alive _src}) then { [] } else { (getPosASL _src) vectorAdd [0, 0, 2] }
                } else { AGLToASL ([_src select 0, _src select 1, 0]) };
                if (_pos isNotEqualTo []) then {
                    private _q = 1 - (_pos vectorDistance _me) / (_radius * 3);
                    if (_q > (_best select 0)) then { _best = [_q, _pos, "JAMMER"]; };
                };
            } forEach (missionNamespace getVariable ["DR_jammers", []]);
        };

        // Bearing error: a slowly wandering offset, bigger for weak signals.
        DR_dfErr params ["_err", "_target", "_next"];
        _best params ["_q", "_pos", "_label"];
        if (_pos isNotEqualTo []) then {
            if (time > _next) then {
                _target = (random 2 - 1) * DR_set_dfError * (1 - (_q min 1));
                _next = time + 0.8 + random 1.2;
            };
            _err = _err + (_target - _err) * 0.15;
            DR_dfErr = [_err, _target, _next];
            private _bearing = (((_me getDir _pos) + _err) % 360 + 360) % 360;
            DR_dfLast = [_bearing, _q min 1, _label, time];
        };

        private _cam = (positionCameraToWorld [0, 0, 1]) vectorDiff (positionCameraToWorld [0, 0, 0]);
        private _heading = (_cam select 0) atan2 (_cam select 1);
        private _needle = _d displayCtrl 74603;
        private _live = DR_dfLast isNotEqualTo [] && {time - (DR_dfLast select 3) < 0.35};
        private _held = DR_dfLast isNotEqualTo [] && {time - (DR_dfLast select 3) < 5};
        (_d displayCtrl 74604) ctrlSetStructuredText parseText format ["<t color='#8fb38a'>DF</t>  %1",
            if (_held) then { DR_dfLast select 2 } else { "SCANNING" }];
        if (_held) then {
            DR_dfLast params ["_b", "_lq"];
            _needle ctrlShow true;
            _needle ctrlSetAngle [_b - _heading, 0.5, 0.5];
            _needle ctrlSetTextColor ([[0.5, 0.65, 0.5, 0.6], [0.55, 1, 0.55, 1]] select _live);
            (_d displayCtrl 74605) ctrlSetStructuredText parseText format ["<t color='%2'>%1&#176;</t>",
                ([round _b, 3] call CBA_fnc_formatNumber), ["#7f9a7c", "#e6ffe0"] select _live];
            (_d displayCtrl 74606) ctrlShow true;
            (_d displayCtrl 74606) ctrlSetText format ["\arma3radio\ui\sig_%1_ca.paa", ((ceil (_lq * 5)) max 1) min 5];
        } else {
            _needle ctrlShow false;
            (_d displayCtrl 74605) ctrlSetStructuredText parseText "<t color='#7f9a7c'>---</t>";
            (_d displayCtrl 74606) ctrlShow false;
        };
        (_d displayCtrl 74607) ctrlSetStructuredText parseText format ["<t color='#8fb38a'>%1</t>",
            ["mark it: 'Mark bearing' key or ACE", "unconscious"] select _down];
    };

    case "mark": {
        if !(missionNamespace getVariable ["DR_dfOn", false]) exitWith { ["Turn the Direction Finder on first.", "warn"] call DR_fnc_notify; };
        if (DR_dfLast isEqualTo [] || {time - (DR_dfLast select 3) > 5}) exitWith { ["No signal to mark yet.", "warn"] call DR_fnc_notify; };
        DR_dfLast params ["_b", "", "_label"];
        if (isNil "DR_dfLines") then { DR_dfLines = []; };
        DR_dfLines pushBack [getPosASL player, _b, time, _label, ([daytime, "HH:MM"] call BIS_fnc_timeToString)];
        if (count DR_dfLines > 8) then { DR_dfLines deleteAt 0; };
        [format ["Bearing %1 (%2) marked on your map.", [round _b, 3] call CBA_fnc_formatNumber, _label]] call DR_fnc_notify;
        ["key", "hh"] call DR_fnc_radioSound;
    };

    case "init": {
        // Our bearing lines on the main map (and the GPS / minimap would need its own control; not drawn there).
        [{ !isNull findDisplay 12 }, {
            ((findDisplay 12) displayCtrl 51) ctrlAddEventHandler ["Draw", {
                params ["_map"];
                if (isNil "DR_dfLines") exitWith {};
                DR_dfLines = DR_dfLines select { time - (_x select 2) < 900 };
                {
                    _x params ["_from", "_b", "", "_label", "_clock"];
                    private _to = _from vectorAdd [8000 * sin _b, 8000 * cos _b, 0];
                    _map drawLine [_from, _to, [0.85, 0.2, 0.15, 0.9]];
                    _map drawIcon ["\A3\ui_f\data\map\markers\military\dot_CA.paa", [0.85, 0.2, 0.15, 1], _from, 12, 12, 0,
                        format ["%1  %2  %3", [round _b, 3] call CBA_fnc_formatNumber, _label, _clock], 1, 0.06, "PuristaMedium", "right"];
                } forEach DR_dfLines;
            }];
        }] call CBA_fnc_waitUntilAndExecute;
    };
};
