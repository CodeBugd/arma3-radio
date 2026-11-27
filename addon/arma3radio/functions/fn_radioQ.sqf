/*
    DR_fnc_radioQ: radio signal quality between two places - used by every player's game (how it sounds)
    and by the server (who receives it at all, DR_fnc_routeOf), so both agree.

    [fromASL, toASL, band, power = 1] call DR_fnc_radioQ -> 1 = clean ... <= 0 = no signal
    band: "hh" (handheld) | "mp" (long range)

      direct:  1 - distance / band range; hills in between stretch the distance (Terrain blocks radio),
               height above the ground shrinks it (Height improves range, up to 2x at 100 m)
      relays:  (DR_fnc_addRelay) a relay on the band carries the call if both legs reach it; each leg uses
               the relay's range factor. The better of direct and relayed counts.
      jammers: (DR_fnc_addJammer) take away up to `strength` quality near them (linear to the edge of their
               radius), at either end of the call. Strength 1 blocks everything at the centre.
*/
params ["_from", "_to", "_band", ["_pwr", 1]];

// _pwr: transmit power as a range factor (1 = high power; low power = the "Low power range" setting).
private _range = ([DR_set_mpRange, DR_set_hhRange] select (_band == "hh")) * _pwr;
private _leg = {
    params ["_a", "_b", "_scale"];
    private _eff = _a vectorDistance _b;
    if (DR_set_terrain && {terrainIntersectASL [_a, _b]}) then { _eff = _eff * DR_set_terrainLoss; };
    if (DR_set_heightBonus) then {
        private _h = (((_a select 2) - (getTerrainHeightASL _a)) max 0) + (((_b select 2) - (getTerrainHeightASL _b)) max 0);
        _eff = _eff / (1 + ((_h / 2) / 100 min 1));
    };
    1 - _eff / (_range * _scale)
};
// A jammer or relay is [id, source, number, number, bands]; source = object (follows it, gone when it's
// destroyed) or a position.
private _where = {
    if (_this isEqualType objNull) exitWith { if (isNull _this || {!alive _this}) then { [] } else { (getPosASL _this) vectorAdd [0, 0, 2] } };
    if (count _this == 2) exitWith { AGLToASL (_this + [0]) };
    AGLToASL _this
};

private _q = [_from, _to, 1] call _leg;
{
    _x params ["", "_src", "_mult", "", "_bands"];
    if (_band in _bands) then {
        private _r = _src call _where;
        if (_r isNotEqualTo []) then {
            _q = _q max (([_from, _r, _mult] call _leg) min ([_r, _to, _mult] call _leg));
        };
    };
} forEach (missionNamespace getVariable ["DR_relays", []]);

{
    _x params ["", "_src", "_radius", "_strength", "_bands"];
    if (_band in _bands) then {
        private _j = _src call _where;
        if (_j isNotEqualTo []) then {
            private _d = ((_from vectorDistance _j) min (_to vectorDistance _j));
            if (_d < _radius) then { _q = _q - _strength * (1 - _d / _radius); };
        };
    };
} forEach (missionNamespace getVariable ["DR_jammers", []]);
_q
