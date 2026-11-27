/*
    Voice runs on this server: the extension opens a UDP relay (DR_set_voicePort, default 2310) that
    players' games send their voice to. Each player gets a private pass (DR_fnc_voicePass) and the
    relay only forwards voice to the players DR_fnc_route allows. On a dedicated server the relay
    stays open between missions (the extension stays loaded).
*/
if (isServer) then {
    private _port = round DR_set_voicePort;
    ("arma3radio" callExtension ["relay_start", [_port]]) params ["_result", "_code"];
    if (_code == 0) then {
        diag_log format ["[Arma 3 Radio] voice relay listening on UDP %1", _port];
    } else {
        diag_log ("[Arma 3 Radio] voice relay did not start: " + _result);
        DR_voiceNetWarn = "Radio voice could not start on this server: " + _result;
        publicVariable "DR_voiceNetWarn";
    };
    "DR_voiceAsk" addPublicVariableEventHandler { [_this select 1] call DR_fnc_voicePass };
    // Can players outside this network reach voice? (public address found, or the router forwarded the port)
    [] spawn {
        private _report = "";
        private _t = diag_tickTime;
        waitUntil { sleep 1; _report = "arma3radio" callExtension "relay_report"; _report != "" || {diag_tickTime - _t > 30} };
        // With an address set by the admin, the server's own search (public address on this PC / UPnP) doesn't
        // matter: it can't see a port forward made by hand on the router, so don't claim players can't connect.
        if (DR_set_voiceHost != "") then {
            diag_log format ["[Arma 3 Radio] players are sent to the voice address set by the admin: %1, UDP %2 (plus this server's local addresses). The server can't check the router's port forward itself: players whose voice can't connect get a message saying so.", DR_set_voiceHost, round DR_set_voicePort];
        } else {
            diag_log ("[Arma 3 Radio] " + _report);
        };
        if ((_report find "NO public address") == 0 && {DR_set_voiceHost == ""} && {isMultiplayer}) then {
            DR_voiceNetWarn = "Players outside your network may not reach voice: forward UDP port " +
                str (round DR_set_voicePort) + " on the router to this server, and set 'Voice server address'.";
            publicVariable "DR_voiceNetWarn";
        };
    };
    addMissionEventHandler ["PlayerDisconnected", { "arma3radio" callExtension ["relay_unregister", [str (_this select 4)]]; }];
    call DR_fnc_route;  // per-frame handler, 4x a second
};

// Warn Zeus and admins about players who aren't on radio voice (fn_voiceWatch).
if (isServer) then { [] spawn DR_fnc_voiceWatch; };
// Players ask for a handheld radio number with a public variable (see fn_allocRadio)
if (isServer) then { "DR_allocAsk" addPublicVariableEventHandler { [_this select 1] call DR_fnc_allocRadio }; };

// Zeus modules (fn_zeus, ZEN only): unit actions run where the unit is local, jammers/relays on the server.
["DR_zeusUnit", { _this call DR_fnc_zeusAct }] call CBA_fnc_addEventHandler;
if (isServer) then { ["DR_zeusSignal", { _this call DR_fnc_zeusSignal }] call CBA_fnc_addEventHandler; };
// Mission-maker events + Radio Activity Areas (server).
if (isServer) then { call DR_fnc_events; };

if (!hasInterface) exitWith {};

call DR_fnc_zeus;
["init"] call DR_fnc_df;
// Direction finder from the inventory (CBA item menu: right-click / double-click the item).
if (!isNil "CBA_fnc_addItemContextMenuOption") then {
    ["DR_DirectionFinder", "CONTAINER", "Direction finder on / off", nil, nil, [{ true }, { true }], { ["toggle"] call DR_fnc_df; false }, false] call CBA_fnc_addItemContextMenuOption;
};

// A CBA per-frame handler, not a spawned script (busy missions can starve the scheduler).
call DR_fnc_client;

// ---- ACE self-interaction (Ctrl+Win): a "Radio" entry. Only when ACE's interaction menu is loaded. ----
if (isClass (configFile >> "CfgPatches" >> "ace_interact_menu")) then {
    private _icon = "\a3\ui_f\data\igui\cfg\simpleTasks\types\radio_ca.paa";
    private _add = {
        params ["_parent", "_action"];
        ["CAManBase", 1, _parent, _action, true] call ace_interact_menu_fnc_addActionToClass;
    };
    private _root = ["ACE_SelfActions", "DR_Radio"];

    // Shown as soon as the radio client starts.
    [["ACE_SelfActions"], ["DR_Radio", "Radio", _icon, {}, { !isNil "DR_clientStarted" }] call ace_interact_menu_fnc_createAction] call _add;

    {
        _x params ["_radio", "_name"];
        [_root, [format ["DR_Pwr_%1", _radio], format ["%1 power: switch", _name], "",
            { ["power", _this select 2] call DR_fnc_ptt },
            { (_this select 2) in ([player, true] call DR_fnc_radios) }, {}, _radio,
            [0, 0, 0], 4, [false, false, false, false, false],
            { params ["", "", "_r", "_action"]; _action set [1, format ["%1 power: %2 (switch)", ["Long-range", "Handheld"] select (_r == "hh"), ["LOW", "HIGH"] select (["power", _r] call DR_fnc_store)]]; }
        ] call ace_interact_menu_fnc_createAction] call _add;
        [_root, [format ["DR_Scan_%1", _radio], format ["%1: channel scan on / off", _name], "",
            { ["scan", _this select 2] call DR_fnc_ptt },
            { (_this select 2) in (player call DR_fnc_radios) }, {}, _radio] call ace_interact_menu_fnc_createAction] call _add;
    } forEach [["hh", "Handheld"], ["mp", "Long-range"]];
    [_root, ["DR_DfToggle", "Direction finder on / off", _icon, { ["toggle"] call DR_fnc_df }, { "DR_DirectionFinder" in items player }] call ace_interact_menu_fnc_createAction] call _add;
    [_root, ["DR_DfMark", "Mark direction finder bearing", _icon, { ["mark"] call DR_fnc_df }, { missionNamespace getVariable ["DR_dfOn", false] }] call ace_interact_menu_fnc_createAction] call _add;

    [_root, ["DR_OpenMenu", "Open radio menu", _icon, { ["open"] call DR_fnc_radioMenu }, { !isNil "DR_ready" }] call ace_interact_menu_fnc_createAction] call _add;

    {
        _x params ["_level", "_name"];
        [_root, [format ["DR_Voice%1", _level], format ["Voice: %1", _name], "",
            { ["voiceSet", _this select 2] call DR_fnc_radioMenu },
            { DR_voiceLevel != (_this select 2) }, {}, _level] call ace_interact_menu_fnc_createAction] call _add;
    } forEach [[0, "whisper"], [1, "normal"], [2, "yell"]];

    {
        _x params ["_radio", "_name"];
        [_root, [format ["DR_Swap_%1", _radio], format ["Swap %1 channels", _name], "",
            { ["swap", _this select 2] call DR_fnc_ptt },
            { (_this select 2) in (player call DR_fnc_radios) && {((["get", _this select 2] call DR_fnc_store) select 1) > 0} },
            {}, _radio] call ace_interact_menu_fnc_createAction] call _add;
    } forEach [["hh", "handheld"], ["mp", "manpack"]];
};
