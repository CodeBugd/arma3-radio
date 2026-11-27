/*
    DR_fnc_takeRadioId (runs on the client that asked, from DR_fnc_allocRadio)
    Swaps the plain Handheld Radio in the radio slot for numbered radio <id>, which keeps its
    own channels from then on. Channels the player had set on the un-numbered radio carry over.
*/
params [["_id", 0, [0]]];
DR_allocPending = false;
if (_id < 1 || {!("DR_Radio_Handheld" in assignedItems player)}) exitWith {};
private _carry = player getVariable ["DR_hh", []];
player unlinkItem "DR_Radio_Handheld";
player linkItem format ["DR_Radio_Handheld_%1", _id];
if (_carry isEqualTypeArray [0, 0]) then { missionNamespace setVariable [format ["DR_hh_%1", _id], _carry, true]; };
player setVariable ["DR_hh", nil];  // so a later fresh radio starts from the preset again
