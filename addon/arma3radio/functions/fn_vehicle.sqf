/*
    DR_fnc_vehicle: vehicle rules.

    ["enclosed", unit]        -> true if the unit sits inside a closed vehicle (not turned out)
    ["crew", unit]            -> true if the unit is in a crew seat (driver, gunner, commander, turret)
    ["hasRadio", vehicle]     -> true if the vehicle carries a long-range radio (setting DR_set_vehicleRadios)
    ["radioVehicle", unit]    -> the vehicle whose radio the unit can use (crew seat), or objNull
    ["intercom", unitA, unitB]-> true if both are on the same vehicle's intercom

    "Closed" comes from the vehicle's own sound config: Arma muffles outside sound inside a
    vehicle when its attenuationEffectType is set and isn't an "open" one (quad bikes, open
    jeeps and boats have none or an Open... type). Aircraft always count as closed.
*/
params [["_mode", "", [""]], ["_a", objNull, [objNull]], ["_b", objNull, [objNull]]];

private _closedVeh = {
    params ["_veh"];
    if (_veh isKindOf "Air") exitWith { true };
    private _att = getText (configOf _veh >> "attenuationEffectType");
    _att != "" && {((toLower _att) find "open") < 0}
};

switch (_mode) do {
    case "enclosed": {
        private _veh = vehicle _a;
        _veh != _a && {!isTurnedOut _a} && {[_veh] call _closedVeh}
    };
    case "crew": {
        // fullCrew (0.16.4), not assignedVehicleRole: it's the seat actually sat in, the same on every
        // machine for every unit. Crew = driver, commander, gunner and real turrets (co-pilot, door
        // gunners); fire-from-vehicle seats (isPersonTurret) are passengers.
        private _veh = vehicle _a;
        _veh != _a && {
            private _seat = (fullCrew _veh) select { (_x select 0) == _a };
            _seat isNotEqualTo [] && {
                (_seat select 0) params ["", "_role", "", "", ["_ffv", false]];
                (toLower _role) in ["driver", "commander", "gunner"] || {(toLower _role) == "turret" && {!_ffv}}
            }
        }
    };
    case "hasRadio": {
        switch (DR_set_vehicleRadios) do {
            case 0: { false };                 // none
            case 2: { _a isKindOf "AllVehicles" && {!(_a isKindOf "Man")} };  // every vehicle
            default { [_a] call _closedVeh };  // closed vehicles and aircraft
        };
    };
    case "radioVehicle": {
        private _veh = vehicle _a;
        if (_veh != _a && {["crew", _a] call DR_fnc_vehicle} && {["hasRadio", _veh] call DR_fnc_vehicle}) then { _veh } else { objNull }
    };
    case "intercom": {
        private _veh = vehicle _a;
        DR_set_intercom > 0 && {_veh != _a} && {vehicle _b == _veh} && {[_veh] call _closedVeh}
            && {DR_set_intercom == 2 || {(["crew", _a] call DR_fnc_vehicle) && {["crew", _b] call DR_fnc_vehicle}}}
    };
    default { false };
}
