/*
    DR_fnc_moduleSignal: Eden modules "Radio Jammer" (DR_ModuleJammer) and "Radio Relay" (DR_ModuleRelay).
    Synced to an object (vehicle, tower, crate...): it moves with it and stops when it's destroyed.
    Not synced: works where the module stands. Synced to a trigger: on while the trigger is active.
*/
params [["_logic", objNull, [objNull]], ["_units", [], [[]]], ["_activated", true, [true]]];
if (!isServer || {isNull _logic}) exitWith {};

private _old = _logic getVariable ["DR_signalId", -1];
if (_old >= 0) then {
    ["remove", _old] call DR_fnc_signal;
    _logic setVariable ["DR_signalId", -1];
};
if (!_activated) exitWith {};

private _source = (synchronizedObjects _logic) select { !(_x isKindOf "Logic") && {!(_x isKindOf "EmptyDetector")} };
_source = if (_source isEqualTo []) then { getPosATL _logic } else { _source select 0 };
private _bands = switch (_logic getVariable ["Bands", "both"]) do {
    case "hh": { ["hh"] };
    case "mp": { ["mp"] };
    default { ["hh", "mp"] };
};

private _id = if (_logic isKindOf "DR_ModuleJammer") then {
    ["addJammer", _source, _logic getVariable ["Radius", 500], _logic getVariable ["Strength", 1], _bands] call DR_fnc_signal
} else {
    ["addRelay", _source, _logic getVariable ["RangeFactor", 3], _bands] call DR_fnc_signal
};
_logic setVariable ["DR_signalId", _id];
