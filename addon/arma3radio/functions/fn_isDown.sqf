/*
    DR_fnc_isDown
    _unit call DR_fnc_isDown -> true if the unit is unconscious (can't speak).
    ACE medical sets ACE_isUnconscious; Arma's own revive uses the INCAPACITATED life state.
*/
params [["_unit", objNull, [objNull]]];
lifeState _unit == "INCAPACITATED" || {_unit getVariable ["ACE_isUnconscious", false]}
