// Radio gesture: left hand pressed on the vest (chest radio / push-to-talk) while we transmit.
// (Was the hand-to-headset "listening to radio" loop until 0.15.2; owner asked for the vest.)
//
// Uses Arma's own "Kore talking over radio" loop from the Bootcamp campaign
// (Acts_Kore_TalkingOverRadio_loop, a full-body cutscene animation) as a LOOPED gesture masked to
// the left arm only, so the rest of the body keeps doing
// whatever it was doing (weapon up, lowered, holstered...). The left hand lets go of the weapon
// for the whole gesture (lefthandIKCurve 0). fn_gesture plays it on key-down and ends it on
// key-up with DR_GestureRadioStop.
//
// NEVER end it with Arma's GestureEmpty (0.16.4): GestureEmpty inherits disableWeapons = 1 and,
// played like this, stays as the gesture state for good -> the gun can't fire until something else
// replaces it (player report "after I talk in radio gun dont work"; reproduced by the SRFire autotest:
// gestureState stuck on "gestureempty", forceWeaponFire did nothing). DR_GestureRadioStop is built
// like ACE/tsp's stop gestures: Arma's GestureNod (a real, finite animation, so the state returns to
// <none>) with an empty mask, weapons never disabled, left hand eased back onto the weapon.
//
// Registered the way Arma (and ACE) register gestures: an action in CfgMovesBasic, a gesture
// state in CfgGesturesMale. Needs A3_Anims_F_Config_Sdr in requiredAddons (loads after Arma's).
class CfgMovesBasic {
    class ManActions {
        DR_GestureRadio = "";
        DR_GestureRadioStop = "";
    };
    class Actions {
        class NoActions: ManActions {
            DR_GestureRadio[] = {"DR_GestureRadio", "Gesture"};
            DR_GestureRadioStop[] = {"DR_GestureRadioStop", "Gesture"};
        };
    };
};

class CfgGesturesMale {
    class Default;
    class States {
        class GestureNod;
        class DR_GestureRadio: Default {
            file = "a3\anims_f_bootcamp\data\anim\sdr\cts\acts_kore_talkingoverradio_loop.rtm";
            looped = 1;
            speed = 0.1339;          // Arma's own speed for this loop (slow, small movements)
            mask = "leftHand";
            weaponIK = 1;
            lefthandIKCurve[] = {0}; // left hand off the weapon while held
            interpolationRestart = 1;
            // Never lock the weapon: players can fire while talking.
            disableWeapons = 0;
            disableWeaponsLong = 0;
            canPullTrigger = 1;
            enableOptics = 1;
        };
        class DR_GestureRadioStop: GestureNod {
            mask = "empty";
            interpolationSpeed = 5;
            leftHandIKCurve[] = {0, 0, 0.5, 1};  // hand eases back onto the weapon
            rightHandIKCurve[] = {1};
            disableWeapons = 0;
            disableWeaponsLong = 0;
            canPullTrigger = 1;
            enableOptics = 1;
            enableMissile = 1;
            enableBinocular = 1;
        };
    };
};
