/*
    DR_fnc_preset
    [unit, "hh"|"mp"] call DR_fnc_preset -> [main, second] a radio starts on

    1. Per unit (Eden init field):  this setVariable ["DR_preset", [hhMain, hhSecond, lrMain, lrSecond]];
    2. Per group (setting "Starting channels by group", e.g. "Alpha 1-1=2, Alpha 1-2=3"): the
       group's handheld main channel. Group leaders also get the "Leaders' second channel".
    3. Otherwise main 1, second off.
*/
params ["_unit", "_radio"];
private _hh = _radio == "hh";

private _own = _unit getVariable ["DR_preset", []];
if (_own isEqualTypeArray [0, 0, 0, 0]) exitWith {
    [_own select ([2, 0] select _hh), _own select ([3, 1] select _hh)]
};

if (_hh) then {
    private _main = (missionNamespace getVariable ["DR_groupPresets", createHashMap]) getOrDefault [toLower groupId group _unit, 1];
    private _second = [0, round DR_set_leaderSecond] select (leader group _unit == _unit);
    [_main, _second]
} else {
    [1, 0]
}
