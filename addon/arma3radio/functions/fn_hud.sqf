/*
    DR_fnc_hud: the on-screen radio badge (bottom right, RscTitles DR_Hud in hud.hpp). Called every client
    tick (10x a second).

    Header: status light (red = we're transmitting, green = someone on our radio, dim = quiet), what we
    transmit on (radio + channel name), and our voice level - or INTERCOM when we're on a vehicle intercom.
    Rows above it: up to four people coming through on our radios right now, the clearest at the bottom,
    each with their radio + channel and signal bars (green / amber / red by quality).
*/
private _layer = "DR_hudLayer" call BIS_fnc_rscLayer;
if (!DR_set_showHud || {!alive player && {!DR_set_deadTalk}}) exitWith {
    if (!isNull (uiNamespace getVariable ["DR_hud", displayNull])) then { _layer cutText ["", "PLAIN"]; };
};
private _d = uiNamespace getVariable ["DR_hud", displayNull];
if (isNull _d) then {
    _layer cutRsc ["DR_Hud", "PLAIN", 0, false];
    _d = uiNamespace getVariable ["DR_hud", displayNull];
};
if (isNull _d) exitWith {};

private _short = { ["LR", "HH"] select (_this == "hh") };
private _blink = (diag_tickTime % 0.5) < 0.3;
private _rx = [missionNamespace getVariable ["DR_rxNow", []], [], { -(_x param [4, 0]) }] call BIS_fnc_sortBy;

// ---- Header ----
private _head = call {
    if (DR_txRadio != "") exitWith {
        private _ch = (["get", DR_txRadio] call DR_fnc_store) select DR_txSlot;
        format ["<t color='%1'>TX</t> %2 %3%4", ["#b07a3a", "#ffcf6e"] select _blink, DR_txRadio call _short,
            ([DR_txRadio, _ch] call DR_fnc_chName) select [0, 7], ["", " <t color='#ffd37a'>LO</t>"] select !(["power", DR_txRadio] call DR_fnc_store)]
    };
    if (_rx isNotEqualTo []) exitWith {
        format ["<t color='%1'>RX</t>%2", ["#6f93b3", "#b8e2ff"] select _blink, ["", format ["  x%1", count _rx]] select (count _rx > 1)]
    };
    if (true in values (missionNamespace getVariable ["DR_scan", createHashMap])) exitWith { format ["<t color='#8fb38a'>SCAN</t> %1", ["", "."] select _blink] };
    "<t color='#8fb38a'>RADIO</t>"
};
private _veh = vehicle player;
private _intercom = _veh != player && {(crew _veh) findIf { _x != player && {["intercom", player, _x] call DR_fnc_vehicle} } >= 0};
private _right = if (_intercom) then { "<t color='#ffd37a'>INTERCOM</t>" } else {
    ["WHISPER", "NORMAL", "YELL"] select DR_voiceLevel
};
(_d displayCtrl 74403) ctrlSetStructuredText parseText _head;
(_d displayCtrl 74404) ctrlSetStructuredText parseText _right;
(_d displayCtrl 74402) ctrlSetTextColor (call {
    if (DR_txRadio != "") exitWith { [1, 0.22, 0.12, [0.65, 1] select _blink] };
    if (_rx isNotEqualTo []) exitWith { [0.3, 1, 0.35, 1] };
    [0.18, 0.32, 0.18, 1]
});

// ---- Talker rows ----
for "_r" from 0 to 3 do {
    private _show = _r < count _rx;
    { (_d displayCtrl (_x + _r)) ctrlShow _show; } forEach [74410, 74420, 74430, 74440];
    if (_show) then {
        (_rx select _r) params ["", "_type", "_name", "_ch", ["_q", 1]];
        private _bars = ((ceil (_q * 5)) max 1) min 5;
        (_d displayCtrl (74420 + _r)) ctrlSetStructuredText parseText format ["<t color='#e6f4ff'>%1</t>", _name select [0, 16]];
        (_d displayCtrl (74430 + _r)) ctrlSetStructuredText parseText format ["<t size='0.85'>%1 %2</t>", _type call _short, _ch];
        (_d displayCtrl (74440 + _r)) ctrlSetText format ["\arma3radio\ui\sig_%1_ca.paa", _bars];
        (_d displayCtrl (74440 + _r)) ctrlSetTextColor (call {
            if (_q > 0.6) exitWith { [0.45, 1, 0.45, 1] };
            if (_q > 0.3) exitWith { [1, 0.82, 0.3, 1] };
            [1, 0.38, 0.3, 1]
        });
    };
};
