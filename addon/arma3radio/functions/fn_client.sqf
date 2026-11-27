/*
    DR_fnc_client (players only, called once from XEH_postInit)
    Opens the microphone and speakers through the extension, gets a voice pass from the server
    (DR_fnc_voicePass), connects to the server's voice relay, then pushes per-speaker
    gain/pan/radio settings ten times a second.

    Runs on a CBA per-frame handler (every 0.1 s), NOT as a spawned script: missions with lots of
    scripts (ALiVE...) can keep Arma's script scheduler so busy that a spawned loop never gets its
    turn - the radio then never started (seen on Stone Watch, 2026-11-19). The handler runs every
    time whatever the scheduler is doing. Stages: 0 wait for the player, 1 wait for the voice pass,
    2 running. Settings and keybinds are CBA (see XEH_preInit.sqf).
*/
#define EXT "arma3radio"
#define TAG "[Arma 3 Radio] "

// Our voice state for the server's "not on voice" warning (DR_fnc_voiceWatch), published as DR_vs.
DR_fnc_publishVoiceState = {
    private _state = switch (true) do {
        case (_this == "in_call"): { "ok" };
        case ((_this select [0, 6]) == "error:"): { "error: " + (_this select [6, 60]) };
        case (_this == "no extension"): { "no extension" };
        default { "connecting" };
    };
    if ((player getVariable ["DR_vs", ""]) != _state) then { player setVariable ["DR_vs", _state, true]; };
};
// Ask the server for our voice pass. A hosted game is its own server.
DR_fnc_askVoicePass = {
    if (isServer) then { [clientOwner] call DR_fnc_voicePass; } else { DR_voiceAsk = clientOwner; publicVariableServer "DR_voiceAsk"; };
};

DR_cs = createHashMapFromArray [
    ["stage", 0], ["asked", -10], ["joinedPass", []], ["reasked", -100], ["reported", ""],
    ["errorSince", -1], ["errorShown", false], ["meterShown", false], ["allocAsked", 0]
];

[{
    params ["", "_handle"];
    private _st = DR_cs;
    private _stage = _st get "stage";

    // ---- 0: the player is in the mission: open audio ----
    if (_stage == 0) exitWith {
        if (isNull player || {isNull (findDisplay 46)}) exitWith {};
        private _version = EXT callExtension "version";
        if (_version == "") exitWith {
            [_handle] call CBA_fnc_removePerFrameHandler;
            "no extension" call DR_fnc_publishVoiceState;
            ["arma3radio_x64.dll did not load (missing from the mod folder, or blocked by BattlEye).", "warn"] call DR_fnc_notify;
        };
        "connecting" call DR_fnc_publishVoiceState;
        systemChat (TAG + _version);
        diag_log (TAG + _version + " starting");

        // Channels live on the radios themselves (DR_fnc_store).
        DR_txRadio = "";  // "" | "hh" | "mp": which radio we're transmitting on
        DR_txSlot = 0;    // 0 = its main channel, 1 = its second channel
        DR_voiceLevel = 1;  // 0 whisper, 1 normal, 2 yell (published as DR_vl)
        DR_speaker = createHashMap;  // band -> true when that radio is on loudspeaker
        DR_gestureOn = false;        // radio gesture currently held (fn_gesture)
        DR_menuRadio = "";           // which radio face is open ("hh" | "mp"), "" = none
        DR_talkDirect = false;
        DR_micOpen = false;
        DR_myId = "";
        DR_rxNow = [];
        DR_allocPending = false;
        EXT callExtension ["ptt", [0]];

        (EXT callExtension ["init", []]) params ["_initResult", "_initCode"];
        if (_initCode != 0) exitWith {
            [_handle] call CBA_fnc_removePerFrameHandler;
            systemChat (TAG + _initResult);
            [_initResult, "warn"] call DR_fnc_notify;
            _initResult call DR_fnc_publishVoiceState;
        };
        DR_clientStarted = true;
        DR_voicePass = nil;
        _st set ["stage", 1];
    };

    // ---- 1: waiting for our voice pass (asked again every 5 s until it arrives) ----
    if (_stage == 1) exitWith {
        if (!isServer && {!isNil "DR_voicePassMsg"}) then { DR_voicePass = DR_voicePassMsg; };
        if (isNil "DR_voicePass") exitWith {
            if (diag_tickTime > (_st get "asked") + 5) then { _st set ["asked", diag_tickTime]; call DR_fnc_askVoicePass; };
        };
        player setVariable ["DR_tx", [], true];
        player setVariable ["DR_vl", DR_voiceLevel, true];
        DR_ready = true;  // keybinds are live from here
        // Mission over: stop sending and hearing (the next mission connects again with a fresh pass).
        addMissionEventHandler ["Ended", { "arma3radio" callExtension ["standby", []]; }];
        (findDisplay 46) displayAddEventHandler ["Unload", { "arma3radio" callExtension ["standby", []]; }];
        // Answers from the server come as public variables (not remoteExec, which missions can block): our
        // radio's number (fn_allocRadio) and warnings for Zeus/admins (fn_voiceWatch).
        "DR_radioId" addPublicVariableEventHandler { [_this select 1] call DR_fnc_takeRadioId };
        "DR_notice" addPublicVariableEventHandler { (_this select 1) call DR_fnc_notify };
        _st set ["stage", 2];
    };

    // ---- 2: running ----
    if (isNull (findDisplay 46)) exitWith {
        [_handle] call CBA_fnc_removePerFrameHandler;
        ("DR_hudLayer" call BIS_fnc_rscLayer) cutText ["", "PLAIN"];
    };
    // A (new) voice pass from the server: connect to its relay with it.
    if (!isServer && {!isNil "DR_voicePassMsg"}) then { DR_voicePass = DR_voicePassMsg; };
    if (!isNil "DR_voicePass" && {!(DR_voicePass isEqualTo (_st get "joinedPass"))}) then {
        private _pass = +DR_voicePass;
        _st set ["joinedPass", _pass];
        _pass params ["_host", "_port", "_id", "_token"];
        (EXT callExtension ["join", [_host, str _port, _id, _token]]) params ["_r", "_c"];
        if (_c != 0) then { systemChat (TAG + _r); diag_log (TAG + _r); };
        DR_myId = _id;
        diag_log format ["%1voice id %2 via %3:%4", TAG, _id, _host, _port];
    };
    EXT callExtension ["echo", [[0, 1] select DR_set_echoTest, [0, 1] select (DR_txRadio != "")]];
    // Respawn gives us a new unit; re-publish our voice id on it.
    if ((player getVariable ["DR_did", ""]) != DR_myId) then {
        player setVariable ["DR_did", DR_myId, true];
        player setVariable ["DR_tx", [], true];
        player setVariable ["DR_vl", DR_voiceLevel, true];
        DR_txRadio = "";
        // The handheld we carried when we died (if any) is watched for in the next 30 s.
        _st set ["respawnAt", time];
        _st set ["lostHH", _st getOrDefault ["lastHH", []]];
        _st set ["giveBacks", 0];
    };
    // Keep the handheld through respawn (0.16.4). While alive, remember the channels of the
    // Handheld Radio we carry. After a respawn, a gear system may hand back our kit without it
    // (ALiVE "Respawn with gear" with full pockets did): from 3 s to 30 s after respawning, if we
    // had one and still don't, give a plain Handheld Radio back with those channels (it gets a
    // number from the server below, carrying DR_hh). At most twice, so a player who drops the
    // radio on purpose right after respawning isn't fought for long.
    private _sinceRespawn = time - (_st getOrDefault ["respawnAt", -1000]);
    private _hasHH = (assignedItems player) findIf { _x isKindOf ["DR_Radio_Handheld", configFile >> "CfgWeapons"] } >= 0;
    if (_sinceRespawn < 30) then {
        private _lost = _st getOrDefault ["lostHH", []];
        if (DR_set_keepRadioOnRespawn && {_sinceRespawn > 3} && {alive player} && {!_hasHH}
            && {_lost isEqualTypeArray [0, 0]} && {!("hh" in (player call DR_fnc_radios))}
            && {!("ItemRadio" in assignedItems player)} && {(_st get "giveBacks") < 2}) then {
            _st set ["giveBacks", (_st get "giveBacks") + 1];
            player setVariable ["DR_hh", _lost];
            player linkItem "DR_Radio_Handheld";
            ["Your handheld radio was given back after respawn."] call DR_fnc_notify;
            diag_log format ["%1handheld given back after respawn (channels %2)", TAG, _lost];
        };
    } else {
        if (alive player) then {
            _st set ["lastHH", [[], ["get", "hh"] call DR_fnc_store] select _hasHH];
        };
    };
    // Arma's own radio becomes a Handheld Radio (exact class only, so ours isn't touched),
    // unless the mission listed ItemRadio as one of its own handhelds.
    // Checked every tick because missions often hand out loadouts after start or on respawn.
    if (DR_set_replaceVanillaRadio && {!("itemradio" in (missionNamespace getVariable ["DR_extraHH", []]))}
        && {"ItemRadio" in assignedItems player}) then {
        player unlinkItem "ItemRadio";
        player linkItem "DR_Radio_Handheld";
    };
    // A plain Handheld Radio in the radio slot gets a number from the server, so it keeps its
    // own channels from then on (DR_fnc_allocRadio / DR_fnc_takeRadioId). Ask again after 5 s
    // if the answer got lost.
    if ("DR_Radio_Handheld" in assignedItems player && {!DR_allocPending || {time > (_st get "allocAsked") + 5}}) then {
        DR_allocPending = true;
        _st set ["allocAsked", time];
        if (isServer) then {
            [clientOwner] call DR_fnc_allocRadio;  // hosted game: we are the server
        } else {
            DR_allocAsk = clientOwner;
            publicVariableServer "DR_allocAsk";
        };
    };
    ["check"] call DR_fnc_ptt;
    private _s = EXT callExtension "status";
    _s call DR_fnc_publishVoiceState;  // only sends when it changes (or after respawn: new unit)
    if (_s != (_st get "reported")) then {
        _st set ["reported", _s];
        if (_s == "in_call") then {
            ["Voice connected. Ctrl+P opens the radio menu."] call DR_fnc_notify;
        };
        // Errors: logged at once, but shown only if they last (see below): a short network
        // hiccup sorts itself out (the extension keeps saying hello to the relay).
        if ((_s select [0, 6]) == "error:") then {
            diag_log (TAG + _s);
            if ((_st get "errorSince") < 0) then { _st set ["errorSince", time]; };
        } else {
            if ((_st get "errorShown") && {_s == "in_call"}) then { ["Voice is back."] call DR_fnc_notify; };
            _st set ["errorSince", -1];
            _st set ["errorShown", false];
        };
    };
    // The server restarted its relay (it doesn't know us any more), or can't be reached on the addresses we
    // have (it may have found its router's public address since): ask for a fresh pass every 10 s.
    if (((_s find "didn't accept") >= 0 || {(_s find "no answer") >= 0} || {(_s find "stopped answering") >= 0})
        && {diag_tickTime > (_st get "reasked") + 10}) then {
        _st set ["reasked", diag_tickTime];
        call DR_fnc_askVoicePass;
    };
    // Admins (and a hosting player) hear about server-side voice problems once.
    if (!isNil "DR_voiceNetWarn" && {isNil "DR_voiceNetWarnShown"} && {isServer || {serverCommandAvailable "#kick"}}) then {
        DR_voiceNetWarnShown = true;
        [DR_voiceNetWarn, "warn"] call DR_fnc_notify;
        systemChat (TAG + DR_voiceNetWarn);
    };
    if ((_st get "errorSince") >= 0 && {!(_st get "errorShown")} && {time - (_st get "errorSince") > 20}) then {
        _st set ["errorShown", true];
        systemChat (TAG + _s);
        [format ["Radio voice: %1", _s select [6]], "warn"] call DR_fnc_notify;
    };
    if (DR_set_showMicMeter) then {
        call DR_fnc_micMeter;
        _st set ["meterShown", true];
    } else {
        if (_st get "meterShown") then { hintSilent ""; _st set ["meterShown", false]; };
    };
    call DR_fnc_update;
    call DR_fnc_lips;
    call DR_fnc_gesture;
    call DR_fnc_hud;
    ["refresh"] call DR_fnc_radioMenu;  // live LCD (TX / RX) while a radio face is open
}, 0.1, []] call CBA_fnc_addPerFrameHandler;
