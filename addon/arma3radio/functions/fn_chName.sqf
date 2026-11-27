/*
    DR_fnc_chName
    ["hh"|"mp", channel] call DR_fnc_chName -> "2 (Alpha)" or "2", or "off" for 0
    Names come from the mission's "Handheld / Long-range channel names" settings.
*/
params ["_radio", "_ch"];
if (_ch < 1) exitWith { "off" };
private _names = missionNamespace getVariable [["DR_lrNames", "DR_hhNames"] select (_radio == "hh"), createHashMap];
private _name = _names getOrDefault [_ch, ""];
if (_name == "") then { str _ch } else { format ["%1 (%2)", _ch, _name] }
