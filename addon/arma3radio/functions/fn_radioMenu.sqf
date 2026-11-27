/*
    DR_fnc_radioMenu: the radio faces (Ctrl+P handheld, Alt+P long range; radio_ui.hpp, drawn by
    tools\make_radio_ui.ps1) and the voice level.

    ["open", radio]           open that radio ("hh" | "mp"), or close it if a radio is already open.
                              No radio given: the handheld if carried, else the long range.
    ["load", display, key]    dialog onLoad (key "hh" | "lr")
    ["tab", radio]            switch to the other radio's face
    ["refresh"]               redraw the LCD and keys (called 10x a second from the client loop)
    ["click", control]        a key on the radio face (worked out from its idc)
    ["voice", step]           cycle voice level (Ctrl+Tab): +1 = whisper > normal > yell > whisper
    ["voiceSet", level]       0 whisper, 1 normal, 2 yell

    Keys (idc = idd * 100 + id): 21/22 CH down/up, 23/24 2ND down/up, 25 EAR, 26 EAR 2, 27 SPK,
    28 SWAP, 29/30 VOL -/+. LCD 10. Tabs 41/42. Voice 50 (label), 51-53.
    Volume and ears are the CBA settings DR_set_<radio>Volume / Ear / Ear2 (saved to the profile).
*/
params [["_mode", "", [""]], ["_a", nil], ["_b", nil]];

private _idd = { [746, 745] select (_this == "hh") };
private _levelNames = ["Whispering", "Normal", "Yelling"];
private _earText = { ["L", "B", "R"] select ((round _this) + 1) };  // left / both / right

switch (_mode) do {
    case "open": {
        if (!isNull findDisplay 745 || {!isNull findDisplay 746}) exitWith { closeDialog 0; };
        private _radio = if (isNil "_a") then {
            private _have = player call DR_fnc_radios;
            ["mp", "hh"] select ("hh" in _have || {!("mp" in _have)})
        } else { _a };
        createDialog (["DR_RadioLR", "DR_RadioHH"] select (_radio == "hh"));
    };

    case "load": {
        DR_menuRadio = ["mp", "hh"] select (_b == "hh");
        ["refresh"] call DR_fnc_radioMenu;
    };

    case "tab": {
        if (_a == (missionNamespace getVariable ["DR_menuRadio", ""])) exitWith {};
        closeDialog 0;
        // Open the other face on the next frame, once this one has gone.
        // (next frame, not spawn: a busy script scheduler could delay a spawned script for ages)
        [{ ["open", _this] call DR_fnc_radioMenu; }, _a] call CBA_fnc_execNextFrame;
    };

    case "refresh": {
        private _radio = missionNamespace getVariable ["DR_menuRadio", ""];
        if (_radio == "") exitWith {};
        private _id = _radio call _idd;
        private _d = findDisplay _id;
        if (isNull _d) exitWith {};
        private _base = _id * 100;
        private _on = _radio in (player call DR_fnc_radios);
        (["get", _radio] call DR_fnc_store) params ["_main", "_second"];

        // ---- LCD ----
        private _text = if (!_on) then {
            // Carried but broken by Zeus (DR_broken), or not carried at all.
            if (_radio in ([player, true] call DR_fnc_radios)) then {
                "<t size='1.5'>NO SIGNAL</t><br/><t size='0.85'>This radio isn't working.</t>"
            } else {
                format ["<t size='1.5'>NO RADIO</t><br/><t size='0.85'>%1</t>",
                    ["Wear a manpack, or take a crew seat in a vehicle with a radio.", "Put a Handheld Radio in your radio slot."] select (_radio == "hh")]
            }
        } else {
            private _names = missionNamespace getVariable [["DR_lrNames", "DR_hhNames"] select (_radio == "hh"), createHashMap];
            private _vol = missionNamespace getVariable [format ["DR_set_%1Volume", _radio], 1];
            private _cells = round (_vol * 4);  // 8 cells = 200%
            private _bar = "";
            for "_i" from 1 to 8 do { _bar = _bar + (["-", "|"] select (_i <= _cells)); };
            private _ear1 = (missionNamespace getVariable [format ["DR_set_%1Ear", _radio], 0]) call _earText;
            private _ear2 = (missionNamespace getVariable [format ["DR_set_%1Ear2", _radio], 1]) call _earText;
            private _spk = ["OFF", "ON"] select (DR_speaker getOrDefault [_radio, false]);

            // Status line: transmitting, who we're hearing, or what radio this is.
            // TX / RX blink twice a second while active. RX shows the clearest speaker, their signal
            // (5 bars) and "+N" for anyone else on this radio. Kept to ~18 characters (handheld screen).
            private _blink = (diag_tickTime % 0.5) < 0.3;
            private _status = call {
                if (DR_txRadio == _radio) exitWith {
                    format ["<t color='%2'>TX  %1</t>", [_radio, [_main, _second] select DR_txSlot] call DR_fnc_chName, ["#a8803c", "#ffcf6e"] select _blink]
                };
                private _rx = (missionNamespace getVariable ["DR_rxNow", []]) select { _x select 1 == _radio };
                if (_rx isNotEqualTo []) exitWith {
                    _rx = [_rx, [], { -(_x param [4, 0]) }] call BIS_fnc_sortBy;
                    (_rx select 0) params ["", "", "_who", "", ["_q", 1]];
                    private _bars = "";
                    private _n = ((ceil (_q * 5)) max 1) min 5;
                    for "_i" from 1 to 5 do { _bars = _bars + (["." , "|"] select (_i <= _n)); };
                    private _more = ["", format ["+%1", count _rx - 1]] select (count _rx > 1);
                    format ["<t color='%1'>RX %2 %3%4</t>", ["#6f93b3", "#b8e2ff"] select _blink, _who select [0, [8, 6] select (count _rx > 1)], _bars, _more]
                };
                (["source", _radio] call DR_fnc_store) params ["_kind", "_ref"];
                if (!isNull findDisplay 312 && {DR_set_zeusHearAll}) exitWith { "ZEUS: ALL CHANNELS" };
                if ((missionNamespace getVariable ["DR_scan", createHashMap]) getOrDefault [_radio, false]) exitWith {
                    format ["SCAN %1", 1 + floor ((diag_tickTime * 4) % (round DR_set_channels max 1))]
                };
                if !(["power", _radio] call DR_fnc_store) exitWith { ["MANPACK  LO PWR", "READY  LO PWR"] select (_radio == "hh") };
                // A captured radio (another side's encryption key): say whose traffic it reads.
                private _key = ["key", _radio] call DR_fnc_store;
                if (DR_set_encryption > 0 && {_key != str side group player}) exitWith {
                    format ["KEY: %1", createHashMapFromArray [["WEST", "BLUFOR"], ["EAST", "OPFOR"], ["GUER", "INDEP"], ["CIV", "CIV"]] getOrDefault [_key, _key]]
                };
                if (_kind == "vehicle") exitWith { toUpper format ["VEH: %1", getText (configOf _ref >> "displayName")] };
                ["MANPACK", "READY"] select (_radio == "hh")
            };

            format [
                // Kept short: the handheld's screen fits about 18 characters a line.
                "<t size='1.5'>CH %1</t> <t size='1'>%2</t><br/>2ND %3<br/>VOL %4 %5%6<br/>EAR %7/%8  SPK %9<br/>%10",
                _main, toUpper (_names getOrDefault [_main, ""]),
                [toUpper ([_radio, _second] call DR_fnc_chName), "OFF"] select (_second < 1),
                _bar, round (_vol * 100), "%", _ear1, _ear2, _spk, _status
            ]
        };
        // The handheld's screen is narrower than the long-range one: smaller text there.
        (_d displayCtrl (_base + 10)) ctrlSetStructuredText parseText format ["<t size='%2'>%1</t>", _text, [0.9, 0.78] select (_radio == "hh")];

        // ---- Status light: red sending, green hearing someone, dim when idle, dark without the radio ----
        private _led = call {
            if (!_on) exitWith { [0.12, 0.14, 0.12, 1] };
            if (DR_txRadio == _radio) exitWith { [1, 0.22, 0.12, 1] };
            if (((missionNamespace getVariable ["DR_rxNow", []]) findIf { _x select 1 == _radio }) >= 0) exitWith { [0.3, 1, 0.35, 1] };
            [0.18, 0.32, 0.18, 1]
        };
        (_d displayCtrl (_base + 11)) ctrlSetTextColor _led;

        // ---- Keys: off without the radio; 2nd-channel keys need a second channel ----
        { (_d displayCtrl (_base + _x)) ctrlEnable _on; } forEach [21, 22, 23, 24, 25, 27, 29, 30];
        { (_d displayCtrl (_base + _x)) ctrlEnable (_on && _second > 0); } forEach [26, 28];

        // ---- Tabs and voice strip ----
        (_d displayCtrl (_base + 50)) ctrlEnable false;  // "VOICE" is just a label
        // The selected tab and voice level light up (pill pictures at idc + 20, made by make_radio_ui.ps1).
        (_d displayCtrl (_base + 61)) ctrlSetText (["\arma3radio\ui\pill_tab_ca.paa", "\arma3radio\ui\pill_tab_on_ca.paa"] select (_radio == "hh"));
        (_d displayCtrl (_base + 62)) ctrlSetText (["\arma3radio\ui\pill_tab_ca.paa", "\arma3radio\ui\pill_tab_on_ca.paa"] select (_radio == "mp"));
        for "_i" from 0 to 2 do {
            (_d displayCtrl (_base + 71 + _i)) ctrlSetText (["\arma3radio\ui\pill_voice_ca.paa", "\arma3radio\ui\pill_voice_on_ca.paa"] select (_i == DR_voiceLevel));
        };
    };

    case "click": {
        private _radio = missionNamespace getVariable ["DR_menuRadio", ""];
        if (_radio == "") exitWith {};
        private _key = (ctrlIDC _a) mod 100;
        private _cycleEar = {
            private _setting = format ["DR_set_%1%2", _radio, _this];
            private _now = missionNamespace getVariable [_setting, 0];
            [_setting, ((round _now) + 2) % 3 - 1, 0, "client", true] call CBA_settings_fnc_set;  // L > L+R > R > L
        };
        if (_key in [25, 26]) then { ["key", _radio] call DR_fnc_radioSound; };
        if (_key in [29, 30]) then { ["click", _radio] call DR_fnc_radioSound; };
        switch (_key) do {
            case 21: { ["channel", _radio, -1, 0] call DR_fnc_ptt; };
            case 22: { ["channel", _radio, 1, 0] call DR_fnc_ptt; };
            case 23: { ["channel", _radio, -1, 1] call DR_fnc_ptt; };
            case 24: { ["channel", _radio, 1, 1] call DR_fnc_ptt; };
            case 25: { "Ear" call _cycleEar; };
            case 26: { "Ear2" call _cycleEar; };
            case 27: { ["speaker", _radio] call DR_fnc_ptt; };
            case 28: { ["swap", _radio] call DR_fnc_ptt; };
            case 29;
            case 30: {
                private _setting = format ["DR_set_%1Volume", _radio];
                private _vol = missionNamespace getVariable [_setting, 1];
                private _new = ((round ((_vol + ([-0.1, 0.1] select (_key == 30))) * 10)) / 10) max 0 min 2;
                [_setting, _new, 0, "client", true] call CBA_settings_fnc_set;
            };
        };
        ["refresh"] call DR_fnc_radioMenu;
    };

    case "voice": {
        ["voiceSet", (DR_voiceLevel + _a + 3) % 3] call DR_fnc_radioMenu;
    };

    // Radio check: our own last words, played back on this PC only (radio sound when this radio face is open).
    case "radioCheck": {
        private _r = "arma3radio" callExtension ["radio_check", [1]];
        if ((_r select 0) == "empty") then {
            ["Say something first (just talk, or hold a radio key), then press CHECK.", "warn"] call DR_fnc_notify;
        } else {
            [format ["Radio check: playing your last %1 s back as the radio hears it.", _r select 0]] call DR_fnc_notify;
        };
    };

    case "voiceSet": {
        DR_voiceLevel = (round _a) max 0 min 2;
        player setVariable ["DR_vl", DR_voiceLevel, true];
        private _ranges = [DR_set_whisperRange, DR_set_directRange, DR_set_yellRange];
        [format ["Voice: %1 (%2 m)", _levelNames select DR_voiceLevel, round (_ranges select DR_voiceLevel)]] call DR_fnc_notify;
        ["refresh"] call DR_fnc_radioMenu;
    };
};
