/*
    DR_fnc_voiceWatch (server only, spawned from XEH_postInit)
    Every 15 seconds: players who aren't on radio voice a minute after they appeared, and have been
    off it for a full minute without a break (short network hiccups don't count), are
    listed for Zeus and logged-in admins (a CBA notification, repeated every 5 minutes while the
    list stays the same, at once when it changes).

    Each client publishes its state as  player getVariable "DR_vs":
      "ok" (in the voice room) | "signing in" | "connecting" | "error: ..." | "no extension"
    A player with no DR_vs at all doesn't have the mod running.
    Setting: "Warn Zeus and admins about players not on voice" (Server).
*/
if (!isServer) exitWith {};
private _firstSeen = createHashMap;  // player UID -> time first seen
// player UID -> time their state stopped being "ok". the connection hiccups now and then; the
// mod reconnects and rejoins by itself within ~20 s, usually without anyone hearing a gap, so a
// player is only listed after being off voice this long without a break.
private _badSince = createHashMap;
#define OFF_VOICE_GRACE 60
private _lastText = "";
private _lastSent = -1e9;

while { true } do {
    sleep 15;
    if (!DR_set_warnNotOnVoice) then { continue; };

    private _humans = allPlayers select { !(_x isKindOf "HeadlessClient_F") };
    private _missing = [];
    {
        private _uid = getPlayerUID _x;
        if (!(_uid in _firstSeen)) then { _firstSeen set [_uid, time]; };
        private _state = _x getVariable ["DR_vs", ""];
        if (_state == "ok") then {
            _badSince deleteAt _uid;
        } else {
            if (!(_uid in _badSince)) then { _badSince set [_uid, time]; };
            if (time - (_firstSeen get _uid) > 60 && {time - (_badSince get _uid) >= OFF_VOICE_GRACE}) then {
                _missing pushBack format ["%1 (%2)", name _x, ["mod not running", _state] select (_state != "")];
            };
        };
    } forEach _humans;
    // Forget players who left, so they get a fresh minute when they rejoin.
    private _present = _humans apply { getPlayerUID _x };
    { if !(_x in _present) then { _firstSeen deleteAt _x; _badSince deleteAt _x; }; } forEach (keys _firstSeen);

    private _text = if (_missing isEqualTo []) then { "" } else { "Not on radio voice: " + (_missing joinString ", ") };
    if (_text == "") then { _lastText = ""; continue; };
    if (_text == _lastText && {time - _lastSent < 300}) then { continue; };

    // Zeus players and logged-in admins (on a hosted game, the host counts as admin).
    private _targets = _humans select {
        !isNull getAssignedCuratorLogic _x || {admin (owner _x) > 0} || {isServer && {local _x}}
    };
    if (_targets isNotEqualTo []) then {
        // public variable, not remoteExec (missions can block remote functions with CfgRemoteExec)
        DR_notice = [_text, "warn"];
        {
            if (owner _x == clientOwner) then { DR_notice call DR_fnc_notify } else { (owner _x) publicVariableClient "DR_notice" };
        } forEach _targets;
        _lastText = _text;
        _lastSent = time;
    };
};
