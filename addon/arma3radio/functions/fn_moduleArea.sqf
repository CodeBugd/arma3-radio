/*
    DR_fnc_moduleArea: Eden module "Radio Activity Area" (DR_ModuleRadioArea). Registers the area for
    DR_fnc_events, which watches it on the server. See fn_events for what it does when it fires.
*/
params [["_logic", objNull, [objNull]], ["_units", [], [[]]], ["_activated", true, [true]]];
if (!isServer || {isNull _logic} || {!_activated}) exitWith {};

private _band = _logic getVariable ["Band", ""];
private _side = _logic getVariable ["Side", ""];
private _entry = [
    _logic,
    _logic getVariable ["Mode", "tx"],
    _band,
    round (_logic getVariable ["Channel", 0]),
    _side,
    (_logic getVariable ["Radius", 300]) max 1,
    _logic getVariable ["VarName", ""],
    _logic getVariable ["Code", ""],
    _logic getVariable ["Repeat", false],
    -1e6
];
DR_areas = (missionNamespace getVariable ["DR_areas", []]) + [_entry];
diag_log format ["[Arma 3 Radio] radio activity area: %1", _entry select [1, 6]];
