/*
    DR_fnc_radioBlock
    _unit call DR_fnc_radioBlock -> "" if the unit can use a radio, otherwise why not.

    Unconscious: ACE medical (ACE_isUnconscious) or Arma's own revive (INCAPACITATED).
    Restrained / hands up: ACE captives, only if the "Captives can't use radios" setting is on.
    The ACE variables simply don't exist without ACE, so this is safe either way.
*/
params [["_unit", player, [objNull]]];
if (_unit call DR_fnc_isDown) exitWith { "You can't use the radio while unconscious." };
if (DR_set_captiveNoRadio) then {
    if (_unit getVariable ["ace_captives_isHandcuffed", false]) exitWith { "You can't use the radio while restrained." };
    if (_unit getVariable ["ace_captives_isSurrendering", false]) exitWith { "You can't use the radio with your hands up." };
    ""
} else { "" }
