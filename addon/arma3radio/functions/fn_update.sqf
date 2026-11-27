/*
    DR_fnc_update
    For every other player with a voice id, work out how this player should hear them and send
    "id|gain|pan|radio|quality|muffle" entries to the extension (10 times a second).
    Anyone not listed, or with gain 0, is silenced by the extension.

    Direct voice:  distance falloff by voice level (whisper/normal/yell), panned by direction;
                   muffled through closed-vehicle hulls and walls; ACE hearing; unconscious.
    Intercom:      same closed vehicle (crew seats, or everyone, by setting): clear, centred.
    Radio:         a band we carry (handheld / long range), tuned on our main or second channel,
                   in that channel's ear; range shortened behind terrain, lengthened by height.
    Dead players:  hear each other (setting), never the living.
    Zeus:          in the Zeus interface, hears around the camera and every radio channel.
*/
private _me = player;
private _alive = alive _me;
private _zeus = DR_set_zeusHearAll && {!isNull findDisplay 312};
private _myPos = if (_zeus) then { AGLToASL (positionCameraToWorld [0, 0, 0]) } else { eyePos _me };

// Pan relative to where the camera looks, so freelook and headphones line up.
private _camFwd = (positionCameraToWorld [0, 0, 1]) vectorDiff (positionCameraToWorld [0, 0, 0]);
private _heading = (_camFwd select 0) atan2 (_camFwd select 1);

private _myRadios = _me call DR_fnc_radios;
private _myCh = createHashMap;  // band -> [main, second] on the radio we carry
private _myKey = createHashMap;  // band -> encryption key of the radio we carry (side encryption)
{ _myCh set [_x, ["get", _x] call DR_fnc_store]; _myKey set [_x, ["key", _x] call DR_fnc_store]; } forEach _myRadios;
private _coded = [];  // [band, gain, pan, quality]: traffic on our channel our radio can't read (scrambled noise)
private _txAny = [];  // [band, channel, zeus, posASL, power] of everyone transmitting (channel scan)
private _volume = createHashMapFromArray [["hh", DR_set_hhVolume], ["mp", DR_set_mpVolume]];
private _ear = createHashMapFromArray [["hh", [DR_set_hhEar, DR_set_hhEar2]], ["mp", [DR_set_mpEar, DR_set_mpEar2]]];

// Our own state. Unconscious (ACE or vanilla revive): no radio, nearby voices only quietly
// (or not at all, by setting). ACE hearing: gunfire deafness lowers everything; earplugs and
// helmets muffle nearby voices but not the radio, which is in your ear. Without ACE the
// ace_hearing_* variables don't exist and both stay 1.
private _meDown = _me call DR_fnc_isDown;
private _deaf = 1;
private _muffleEars = 1;
if (DR_set_aceHearing) then {
    _deaf = missionNamespace getVariable ["ace_hearing_volume", 1];
    _muffleEars = missionNamespace getVariable ["ace_hearing_volumeAttenuation", 1];
    if !(_deaf isEqualType 0) then { _deaf = 1; };
    if !(_muffleEars isEqualType 0) then { _muffleEars = 1; };
};
private _directFactor = (_deaf min _muffleEars) * ([1, [0, 0.4] select DR_set_unconsciousHear] select _meDown);
private _radioFactor = _deaf;
private _meEnclosed = !_zeus && {["enclosed", _me] call DR_fnc_vehicle};
private _myHeight = (_myPos select 2) - (getTerrainHeightASL _myPos);

// Radio signal quality from a transmitter to a receiver position: 1 = clean, <= 0 = out of range.
// Terrain, height, relays and jammers: DR_fnc_radioQ (the server uses the same rules to route voice).
private _radioQ = { _this call DR_fnc_radioQ };

// Radios on loudspeaker near us: [owner, position, [[band, main, second], ...]] (DR_spk).
private _loudspeakers = [];
if (!_meDown) then {
    {
        private _spk = _x getVariable ["DR_spk", []];
        if (_x != _me && {_spk isNotEqualTo []} && {alive _x} && {!(_x call DR_fnc_isDown)}) then {
            private _pos = eyePos _x;
            if (_pos vectorDistance _myPos < DR_set_speakerRange) then { _loudspeakers pushBack [_x, _pos, _spk]; };
        };
    } forEach allPlayers;
};

private _entries = [];
if (isNil "DR_indoor") then { DR_indoor = createHashMap; };  // voice id -> [checked at, indoors]
private _onRadio = [];  // [voiceId, band, name, channel, quality 0..1] heard on our radios right now
{
    private _did = _x getVariable ["DR_did", ""];
    if (_x != _me && {_did != ""}) then {
        private _gain = 0;
        private _pan = 0;
        private _radio = 0;
        private _quality = 0;
        private _muffle = 0;
        private _theyAlive = alive _x;

        call {
            // Dead players hear each other, with no position and no radio.
            if (!_alive && {!_theyAlive}) exitWith {
                if (DR_set_deadTalk) then { _gain = DR_set_directVolume; };
            };
            // The living (or Zeus) hear living, conscious speakers.
            if (!(_alive || _zeus) || {!_theyAlive} || {_x call DR_fnc_isDown}) exitWith {};

            private _theirPos = eyePos _x;
            private _d = _theirPos vectorDistance _myPos;

            // Intercom: same closed vehicle, clear and centred, however loud the engine.
            if (!_zeus && {["intercom", _me, _x] call DR_fnc_vehicle}) exitWith {
                _gain = DR_set_directVolume * _radioFactor;
            };

            // Direct voice. Range depends on their voice level (0 whisper, 1 normal, 2 yell).
            private _voiceRange = [DR_set_whisperRange, DR_set_directRange, DR_set_yellRange] select ((_x getVariable ["DR_vl", 1]) min 2 max 0);
            if (_d < _voiceRange) then {
                _gain = ((1 - _d / _voiceRange) ^ 2) * DR_set_directVolume * _directFactor;
                private _rel = ((_theirPos select 0) - (_myPos select 0)) atan2 ((_theirPos select 1) - (_myPos select 1));
                _pan = sin (_rel - _heading);
                private _theirVeh = vehicle _x;
                if (DR_set_vehicleMuffle && {_theirVeh != vehicle _me} && {_meEnclosed || {["enclosed", _x] call DR_fnc_vehicle}}) then {
                    // Through a closed vehicle's hull.
                    _muffle = 0.8;
                    _gain = _gain * 0.35;
                } else {
                    if (DR_set_wallMuffle && {!_zeus} && {_d > 1.5}) then {
                        // Through a wall or building between us (not vehicles, people, trees or rocks).
                        private _hit = lineIntersectsSurfaces [_theirPos, _myPos, vehicle _me, _theirVeh, true, 1, "GEOM", "NONE"];
                        if (_hit isNotEqualTo []) then {
                            private _obj = (_hit select 0) select 2;
                            if (!isNull _obj && {_obj isKindOf "Building" || {_obj isKindOf "Wall"}}) then {
                                _muffle = 0.6;
                                _gain = _gain * 0.5;
                            };
                        };
                    };
                };
            };

            // Radio: they're transmitting on a band we carry, on our main or second channel (Zeus:
            // any channel), within range. It plays in the ear we set for that channel.
            // Radio wins unless they're close enough to just hear them.
            private _tx = _x getVariable ["DR_tx", []];
            if (_meDown || {count _tx < 2}) exitWith {};
            _tx params [["_type", "", [""]], ["_ch", 0, [0]], ["_txZeus", false, [false]], ["_txKey", "", [""]], ["_txPwr", 1, [0]]];
            _txAny pushBack [_type, _ch, _txZeus, _theirPos, _txPwr];
            if (_ch < 1) exitWith {};

            // 1) Our own radio, tuned to that channel.
            private _slot = if (_type in _myRadios) then { (_myCh get _type) find _ch } else { -1 };
            if ((_slot >= 0 || {_zeus && {_type in _myRadios}}) && {_d > 5 || {_zeus} || {_txZeus}}) then {
                private _q = if (_zeus || {_txZeus}) then { 1 } else { [_theirPos, _myPos, _type, _txPwr] call _radioQ };
                if (_q > 0) exitWith {
                    // Side encryption: another side's radio on our channel. We get no voice (the server
                    // doesn't send it); the radio plays scrambled data while they talk.
                    if (!_zeus && {!_txZeus} && {!([_txKey, _myKey getOrDefault [_type, ""]] call DR_fnc_keyMatch)}) exitWith {
                        _coded pushBack [_type, (_volume get _type) * _radioFactor * 0.5, (_ear get _type) select (_slot max 0), _q min 1];
                        _onRadio pushBack [_did, _type, "(coded)", _ch, _q min 1];
                    };
                    _radio = 1;
                    _quality = _q;
                    _muffle = 0;
                    _gain = (_volume get _type) * _radioFactor;
                    _pan = if (_slot >= 0) then { (_ear get _type) select _slot } else { 0 };
                    // Zeus transmitting shows as the mission's call sign ("HQ"), not the Zeus player's name.
                    _onRadio pushBack [_did, _type, [name _x, missionNamespace getVariable ["DR_set_zeusName", "HQ"]] select _txZeus, _ch, _q min 1];  // + signal quality for the screen and badge
                };
            };
            if (_radio == 1) exitWith {};

            // 2) Someone near us with their radio on loudspeaker, tuned to that channel: we hear it
            // from where they stand, quieter with distance, if it's louder than their own voice.
            private _who = _x;
            {
                _x params ["_owner", "_ownerPos", "_spk"];
                if (_owner != _who && {_spk findIf { _x select 0 == _type && {_ch in [_x select 1, _x select 2]} && {_txZeus || {[_txKey, _x param [3, ""]] call DR_fnc_keyMatch}} } >= 0}) then {
                    private _q = if (_txZeus) then { 1 } else { [_theirPos, _ownerPos, _type, _txPwr] call _radioQ };
                    if (_q > 0) then {
                        private _dl = _ownerPos vectorDistance _myPos;
                        private _g = ((1 - _dl / DR_set_speakerRange) ^ 2) * DR_set_directVolume * _directFactor;
                        if (_g > _gain) then {
                            private _rel = ((_ownerPos select 0) - (_myPos select 0)) atan2 ((_ownerPos select 1) - (_myPos select 1));
                            _radio = 1;
                            _quality = _q;
                            _muffle = 0;
                            _gain = _g;
                            _pan = sin (_rel - _heading);
                        };
                    };
                };
            } forEach _loudspeakers;
        };

        // Room echo when they talk indoors (direct voice only).
        private _reverb = 0;
        if (DR_set_roomEcho && {_radio == 0} && {_gain > 0}) then {
            private _c = DR_indoor getOrDefault [_did, [-1, false]];
            if (time > (_c select 0) + 1) then {
                private _p = eyePos _x;
                private _hit = lineIntersectsSurfaces [_p, _p vectorAdd [0, 0, 12], _x, objNull, true, 1, "GEOM", "NONE"];
                private _in = _hit isNotEqualTo [] && {private _o = (_hit select 0) select 2; !isNull _o && {_o isKindOf "Building"}};
                _c = [time, _in];
                DR_indoor set [_did, _c];
            };
            if (_c select 1) then { _reverb = 0.6; };
        };
        _entries pushBack format ["%1|%2|%3|%4|%5|%6|%7", _did, _gain, _pan, _radio, _quality, _muffle, _reverb];
    };
} forEach allPlayers;

"arma3radio" callExtension ["speakers", _entries];

// Scrambled radio, per band the loudest one (only sent when it changes).
private _garble = ["hh", "mp"] apply {
    private _band = _x;
    private _c = _coded select { (_x select 0) == _band };
    if (_c isEqualTo []) then { "" } else {
        _c = [_c, [], { _x select 1 }, "DESCEND"] call BIS_fnc_sortBy;
        (_c select 0) params ["", "_g", "_p", "_q"];
        format ["%1|%2|%3", _g toFixed 3, _p toFixed 2, _q toFixed 2]
    }
};
if !(_garble isEqualTo (missionNamespace getVariable ["DR_garblePrev", []])) then {
    "arma3radio" callExtension ["garble", _garble];
    DR_garblePrev = _garble;
};
DR_rxNow = _onRadio;  // for the on-screen indicator

// Channel scan (fn_ptt "scan"): a scanning radio that hears nothing right now jumps to the first channel with
// traffic it can pick up (any side: other sides' traffic comes through as scrambled noise), then stops scanning.
if (!isNil "DR_scan" && {_alive} && {!_meDown}) then {
    {
        private _band = _x;
        if (DR_scan getOrDefault [_band, false]) then {
            if !(_band in _myRadios) exitWith { DR_scan set [_band, false]; };
            if (_onRadio findIf { (_x select 1) == _band } >= 0) exitWith {};
            private _cur = (_myCh get _band) select 0;
            private _hit = _txAny findIf {
                _x params ["_b", "_c", "_z", "_p", "_pw"];
                _b == _band && {_c >= 1} && {_c != _cur} && {_z || {([_p, _myPos, _b, _pw] call DR_fnc_radioQ) > 0}}
            };
            if (_hit >= 0) then {
                private _c = (_txAny select _hit) select 1;
                ["set", _band, [_c, (_myCh get _band) select 1]] call DR_fnc_store;
                DR_scan set [_band, false];
                ["click", _band] call DR_fnc_radioSound;
                [format ["%1 scan stopped on channel %2 (was %3).", ["Long-range", "Handheld"] select (_band == "hh"),
                    [_band, _c] call DR_fnc_chName, [_band, _cur] call DR_fnc_chName]] call DR_fnc_notify;
                ["refresh"] call DR_fnc_radioMenu;
            };
        };
    } forEach ["hh", "mp"];
};

// Squelch sounds: someone started or stopped coming through on one of our radios (keyed up or
// released, came into or left range, or we changed channel). Each radio plays its own sound set,
// at most one of each per radio per update, so several people keying up together don't stack.
private _pairs = _onRadio apply { [_x select 0, _x select 1] };
if (isNil "DR_rxPrev") then { DR_rxPrev = []; };
{
    private _type = _x;
    if (_pairs findIf { _x select 1 == _type && {!(_x in DR_rxPrev)} } >= 0) then { ["rx_on", _type] call DR_fnc_radioSound; };
    if (DR_rxPrev findIf { _x select 1 == _type && {!(_x in _pairs)} } >= 0) then { ["rx_off", _type] call DR_fnc_radioSound; };
} forEach ["hh", "mp"];
DR_rxPrev = _pairs;
