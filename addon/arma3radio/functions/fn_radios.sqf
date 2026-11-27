/*
    DR_fnc_radios
    _unit call DR_fnc_radios -> ["hh", "mp"] (the radio bands that unit can use right now)

    "hh" = a Handheld Radio (or a numbered copy/subclass) in the radio slot, or any item from the
           "Extra handheld radios" setting, in the radio slot or anywhere in the inventory.
    "mp" = long range: a Manpack Radio (or subclass, or an "Extra manpack radios" backpack) worn
           as the backpack, or a crew seat in a vehicle with a radio.
    Zeus (in the Zeus interface, with "Zeus hears all radio traffic" on) has both.
    Bands Zeus broke (DR_broken, Break / Fix Radio module) are left out unless _raw is true:
    [unit, true] call DR_fnc_radios -> what the unit carries, working or not.
*/
params [["_unit", player, [objNull]], ["_raw", false, [false]]];
if (_unit == player && {DR_set_zeusHearAll} && {!isNull findDisplay 312}) exitWith { ["hh", "mp"] };

private _extraHH = missionNamespace getVariable ["DR_extraHH", []];
private _extraMP = missionNamespace getVariable ["DR_extraMP", []];

private _have = [];
private _assigned = assignedItems _unit;
if (
    _assigned findIf { _x isKindOf ["DR_Radio_Handheld", configFile >> "CfgWeapons"] } >= 0
    || {_extraHH isNotEqualTo [] && {(_assigned + items _unit) findIf { toLower _x in _extraHH } >= 0}}
) then {
    _have pushBack "hh";
};
private _bag = backpack _unit;
if (
    (_bag != "" && {_bag isKindOf ["DR_Radio_Manpack", configFile >> "CfgVehicles"] || {toLower _bag in _extraMP}})
    || {!isNull (["radioVehicle", _unit] call DR_fnc_vehicle)}
) then {
    _have pushBack "mp";
};
if (_raw) exitWith { _have };
_have - (_unit getVariable ["DR_broken", []])
