/*
    DR_fnc_routeOf (server)
    [speaker, players] call DR_fnc_routeOf -> voice ids (DR_did) that may receive this speaker.
    Used by DR_fnc_route 4 times a second, which passes _ctx (everyone's position, radios... gathered once per
    pass) and keeps radio signal results for 1 s (DR_qCache): 40 players took 2.6 ms a pass before (0.19.0). The relay only
    forwards (and encrypts) voice for these listeners, so a player's game never receives voice it
    couldn't hear. Each listener's own game still decides how it sounds (distance, direction, radio
    quality, walls, ears) - the server's checks are just a bit more generous so nobody is cut off early.

    A living speaker reaches:
      - living players within yelling range + 20 m (direct voice, vehicle intercom)
      - while transmitting [band, channel] (DR_tx): living players carrying that band tuned to that
        channel (main or second, from their DR_rx) with a radio that can read it (DR_fnc_keyMatch, side
        encryption; enemy radios get no voice and play scrambled noise themselves) whose signal (DR_fnc_radioQ: range, terrain, height,
        relays, jammers) gets through - or at any distance when Zeus transmits
      - living players within loudspeaker range of someone whose radio is on loudspeaker (DR_spk) on
        that channel, when that loudspeaker is within reach of the transmission
    A dead speaker reaches other dead players (if "dead talk" is on).
    (Zeus players are added by DR_fnc_route.)
*/
params ["_speaker", "_players", ["_ctx", []], ["_live", []]];
// _ctx: one entry per player: [unit, voiceId, posASL, eyePos, alive, DR_rx, DR_spk]
// _live: [living units, their _ctx entries] (DR_fnc_route makes both once per pass)
if (_ctx isEqualTo []) then { _ctx = [_players] call DR_fnc_routeCtx; };
if (_live isEqualTo []) then { private _lc = _ctx select { _x select 4 }; _live = [_lc apply { _x select 0 }, _lc]; };
private _sPos = getPosASL _speaker;
private _out = [];

if (!alive _speaker) exitWith {
    if (DR_set_deadTalk) then { { if (!(_x select 4) && {(_x select 0) != _speaker}) then { _out pushBack (_x select 1); }; } forEach _ctx; };
    _out
};

private _direct = DR_set_yellRange + 20;
// Direct voice: the engine's own area search (much faster than checking everyone in script).
{ if (_x != _speaker) then { _out pushBack (_x getVariable ["DR_did", ""]); }; } forEach ((_live select 0) inAreaArray [ASLToAGL _sPos, _direct, _direct, 0, false, -1]);

private _tx = _speaker getVariable ["DR_tx", []];
if (count _tx >= 2) then {
    _tx params [["_band", "", [""]], ["_ch", 0, [0]], ["_txZeus", false, [false]], ["_key", "", [""]], ["_pwr", 1, [0]]];
    if (_ch >= 1) then {
        private _living = (_live select 1) select { (_x select 0) != _speaker };
        // A little more generous than the listener's own check (-0.05): positions differ slightly between
        // the server and players, and the listener's game fades the edge itself.
        private _txPos = eyePos _speaker;
        private _sId = _speaker getVariable ["DR_did", ""];
        if (isNil "DR_qCache") then { DR_qCache = createHashMap; };
        private _inReach = {
            params ["_lId", "_lPos"];
            if (_txZeus) exitWith { true };
            private _k = format ["%1>%2>%3>%4", _sId, _lId, _band, _pwr];
            private _c = DR_qCache getOrDefault [_k, [-1, 0]];
            if (time - (_c select 0) > 1) then {
                _c = [time, [_txPos, _lPos, _band, _pwr] call DR_fnc_radioQ];
                DR_qCache set [_k, _c];
            };
            (_c select 1) > -0.05
        };
        private _tuned = {
            (_this findIf { (_x select 0) == _band && {_ch in [_x select 1, _x select 2]} && {_txZeus || {[_key, _x param [3, ""]] call DR_fnc_keyMatch}} }) >= 0
        };
        // Their own radio on that channel.
        {
            if ((_x select 5) call _tuned && {[_x select 1, _x select 3] call _inReach}) then { _out pushBackUnique (_x select 1); };
        } forEach _living;
        // Someone's loudspeaker on that channel: everyone around it.
        {
            private _owner = _x;
            if ((_owner select 4) && {(_owner select 0) != _speaker} && {(_owner select 6) call _tuned} && {[_owner select 1, _owner select 3] call _inReach}) then {
                private _oPos = _owner select 2;
                {
                    if ((_x select 2) vectorDistance _oPos < DR_set_speakerRange + 5) then { _out pushBackUnique (_x select 1); };
                } forEach _living;
            };
        } forEach _ctx;
    };
};
_out
