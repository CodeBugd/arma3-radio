/*
    DR_fnc_events (server, started once from XEH_postInit): radio events for mission makers.

    1) CBA event on the server whenever a player starts or stops transmitting:
         ["DR_radioTransmit", {
             params ["_unit", "_band", "_channel", "_key", "_started"];   // band "hh" / "mp", key = side "WEST"...
         }] call CBA_fnc_addEventHandler;
       (Zeus transmissions are included; _unit is the Zeus player.)

    2) "Radio Activity Area" Eden modules (DR_fnc_moduleArea registers them in DR_areas):
         [logic, mode, band, channel, side, radius, varName, code, repeat, lastFired]
       mode "tx":     a player transmits from inside the area
       mode "listen": a living player inside the area has a radio tuned to that channel (main or second)
       band "" / channel 0 / side "" = any. When it fires: varName (if set) becomes true for everyone, and the
       code runs on the server with _this = [logic, unit, band, channel]. Once, or every 10 s at most with repeat.

    Checked twice a second. A CBA per-frame handler, not a spawned loop (busy missions starve the scheduler).
*/
if (!isServer) exitWith {};
DR_txSeen = [];  // [[unit, [band, channel, key]], ...] currently transmitting

[{
    private _players = (allPlayers + [player]) select { !isNull _x };
    _players = _players arrayIntersect _players;

    // ---- start / stop events ----
    // (unit/value pairs, not a hashmap: objects can't be hashmap keys)
    private _now = [];
    {
        private _tx = _x getVariable ["DR_tx", []];
        if (count _tx >= 2 && {(_tx select 1) >= 1}) then { _now pushBack [_x, [_tx select 0, _tx select 1, _tx param [3, ""]]]; };
    } forEach _players;
    private _valOf = { params ["_list", "_u"]; private _i = _list findIf { (_x select 0) isEqualTo _u }; if (_i < 0) then { [] } else { (_list select _i) select 1 } };
    {
        _x params ["_u", "_v"];
        private _was = [DR_txSeen, _u] call _valOf;
        if !(_was isEqualTo _v) then {
            if (_was isNotEqualTo []) then { ["DR_radioTransmit", [_u] + _was + [false]] call CBA_fnc_localEvent; };
            ["DR_radioTransmit", [_u] + _v + [true]] call CBA_fnc_localEvent;
        };
    } forEach _now;
    {
        _x params ["_u", "_v"];
        if (([_now, _u] call _valOf) isEqualTo []) then { ["DR_radioTransmit", [_u] + _v + [false]] call CBA_fnc_localEvent; };
    } forEach DR_txSeen;
    DR_txSeen = _now;

    // ---- Radio Activity Areas ----
    private _areas = missionNamespace getVariable ["DR_areas", []];
    if (_areas isEqualTo []) exitWith {};
    {
        _x params ["_logic", "_mode", "_band", "_ch", "_side", "_radius", "_var", "_code", "_repeat", "_last"];
        if (!isNull _logic && {time - _last > 10}) then {
            private _center = getPosATL _logic;
            private _hit = [];
            {
                private _u = _x;
                if (alive _u && {(_u distance2D _center) < _radius} && {_side == "" || {str side group _u == _side}}) then {
                    if (_mode == "tx") then {
                        private _t = [_now, _u] call _valOf;
                        if (_t isNotEqualTo [] && {_band == "" || {(_t select 0) == _band}} && {_ch == 0 || {(_t select 1) == _ch}}) exitWith { _hit = [_u, _t select 0, _t select 1]; };
                    } else {
                        {
                            _x params ["_b", "_m", "_s"];
                            if ((_band == "" || {_b == _band}) && {_ch == 0 || {_ch in [_m, _s]}}) exitWith { _hit = [_u, _b, [_m, _ch] select (_ch > 0)]; };
                        } forEach (_u getVariable ["DR_rx", []]);
                    };
                };
                if (_hit isNotEqualTo []) exitWith {};
            } forEach _players;
            if (_hit isNotEqualTo []) then {
                _x set [9, [1e9, time] select _repeat];  // 1e9 = done (fires once)
                if (_var != "") then { missionNamespace setVariable [_var, true, true]; };
                diag_log format ["[Arma 3 Radio] radio activity area %1 fired: %2", _logic, _hit];
                if (_code != "") then { ([_logic] + _hit) call compile _code; };
            };
        };
    } forEach _areas;
}, 0.5, []] call CBA_fnc_addPerFrameHandler;
