/*
    DR_fnc_allocRadio (runs on the server)
    [clientOwner] call DR_fnc_allocRadio

    Hands out the next free handheld number so every radio in the mission is unique, and sends
    it back to the asking client (DR_fnc_takeRadioId). Numbers wrap after DR_RADIO_INSTANCES
    (the count of DR_Radio_Handheld_<n> classes generated into instances.hpp); by then the
    early radios are long gone.

    Asked and answered with public variables (DR_allocAsk / DR_radioId), not remoteExec: many
    missions only allow listed functions to be remote-executed (CfgRemoteExec), which blocked
    this ("tried to remoteExec a disabled function").
*/
params [["_owner", 0, [0]]];
if (!isServer || {_owner <= 0}) exitWith {};
private _max = getNumber (configFile >> "CfgWeapons" >> "DR_Radio_Handheld" >> "DR_instances");
if (_max < 1) exitWith {};
private _id = missionNamespace getVariable ["DR_nextHandheld", 1];
missionNamespace setVariable ["DR_nextHandheld", (_id % _max) + 1];
// A reused number must not inherit an old radio's channels.
missionNamespace setVariable [format ["DR_hh_%1", _id], nil, true];
missionNamespace setVariable [format ["DR_hk_%1", _id], nil, true];  // ...nor its encryption key
missionNamespace setVariable [format ["DR_hpw_%1", _id], nil, true]; // ...nor its power setting
if (_owner == clientOwner) then {
    [_id] call DR_fnc_takeRadioId;  // a hosted game's own player: no network trip
} else {
    DR_radioId = _id;
    _owner publicVariableClient "DR_radioId";
};
