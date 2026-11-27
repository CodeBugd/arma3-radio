/*
    DR_fnc_ptt
    ["tx", radio, true|false, slot]   transmit key down/up (slot 0 = main channel, 1 = second)
    ["channel", radio, 1|-1, slot]    next/previous channel (the second channel also has "off")
    ["swap", radio]                   swap main and second channel, each keeping its ear
    ["speaker", radio]                loudspeaker on/off (published as DR_spk = [[radio, main, second], ...])
    ["power", radio]                  transmit power high / low (low: shorter range, much harder to direction-find)
    ["scan", radio]                   channel scan on/off: stops on the first channel with traffic (fn_update)
    ["check"]                         stop if the radio/channel is gone; follow channel changes
    []                                re-evaluate the mic gate (direct talk key changed)
    radio = "hh" (handheld band) | "mp" (long range: manpack or vehicle radio)

    Channels live on the radio itself (DR_fnc_store): a numbered handheld, the manpack backpack,
    or the vehicle (shared by its crew). Ears and volume are the player's own (CBA settings).
    Published to other players as  player getVariable "DR_tx" = [radio, channel, zeus, key, power] or [],
    so listeners don't care which of our slots it was. zeus = true lifts range and terrain limits.
    key = the radio's encryption key (DR_fnc_store "key", DR_fnc_keyMatch); also in DR_rx / DR_spk entries.
    The mic is open (push-to-talk mode) while a transmit key or the direct talk key is held.
*/
params [["_action", "", [""]], ["_radio", "", [""]], ["_value", 0, [true, 0]], ["_slot", 0, [0]]];

private _nameOf = {
    if (_this == "hh") exitWith { "Handheld" };
    if ((["source", "mp"] call DR_fnc_store) select 0 == "vehicle") then { "Vehicle radio" } else { "Manpack" }
};
private _txCh = { (["get", DR_txRadio] call DR_fnc_store) select DR_txSlot };
// Range factor of a radio's transmit power: 1 high, the "Low power range" setting when low.
private _pwrOf = { [missionNamespace getVariable ["DR_set_lowPower", 0.4], 1] select (["power", _this] call DR_fnc_store) };
private _publish = {
    private _zeus = DR_set_zeusHearAll && {!isNull findDisplay 312};
    player setVariable ["DR_tx", [[], [DR_txRadio, call _txCh, _zeus, ["key", DR_txRadio] call DR_fnc_store, DR_txRadio call _pwrOf]] select (DR_txRadio != ""), true];
};
private _stop = {
    private _was = DR_txRadio;
    DR_txRadio = "";
    call _publish;
    ["tx_off", _was] call DR_fnc_radioSound;
};

switch (_action) do {
    case "tx": {
        if (_value) then {
            if ([DR_txRadio, DR_txSlot] isEqualTo [_radio, _slot]) exitWith {};  // key repeat
            if (_radio in ([player, true] call DR_fnc_radios) && {_radio in (player getVariable ["DR_broken", []])}) exitWith {
                [format ["Your %1 isn't working.", toLower (_radio call _nameOf)], "warn"] call DR_fnc_notify;
            };
            if !(_radio in (player call DR_fnc_radios)) exitWith {
                [["You need a handheld radio in your radio slot.", "You need a manpack radio, or a crew seat in a vehicle with a radio."] select (_radio == "mp"), "warn"] call DR_fnc_notify;
            };
            private _block = player call DR_fnc_radioBlock;  // unconscious, restrained, hands up
            if (_block != "") exitWith { [_block, "warn"] call DR_fnc_notify; };
            if (_slot == 1 && {((["get", _radio] call DR_fnc_store) select 1) == 0}) exitWith {
                [format ["Your %1 has no second channel set. Open the radio menu (Ctrl+P) to set one.", toLower (_radio call _nameOf)], "warn"] call DR_fnc_notify;
            };
            private _switching = DR_txRadio != "";  // already talking on another radio/channel
            DR_txRadio = _radio;
            DR_txSlot = _slot;
            call _publish;
            if (!_switching) then { ["tx_on", _radio] call DR_fnc_radioSound; };
        } else {
            if !([DR_txRadio, DR_txSlot] isEqualTo [_radio, _slot]) exitWith {};  // not the key that's talking
            call _stop;
        };
    };

    case "channel": {
        if !(_radio in (player call DR_fnc_radios)) exitWith {
            [format ["No %1.", ["long-range radio", "handheld radio"] select (_radio == "hh")], "warn"] call DR_fnc_notify;
        };
        private _n = round DR_set_channels max 1;
        (["get", _radio] call DR_fnc_store) params ["_main", "_second"];
        if (_slot == 0) then {
            _main = (_main - 1 + _value + _n) % _n + 1;
            [format ["%1 main channel: %2", _radio call _nameOf, [_radio, _main] call DR_fnc_chName]] call DR_fnc_notify;
        } else {
            _second = (_second + _value + _n + 1) % (_n + 1);  // 0 = off, then 1..n
            [format ["%1 second channel: %2", _radio call _nameOf, [_radio, _second] call DR_fnc_chName]] call DR_fnc_notify;
        };
        ["set", _radio, [_main, _second]] call DR_fnc_store;
        ["click", _radio] call DR_fnc_radioSound;
        if (DR_txRadio == _radio) then {
            if ((call _txCh) == 0) then { call _stop; } else { call _publish; };
        };
    };

    case "swap": {
        ["key", _radio] call DR_fnc_radioSound;
        private _ch = ["get", _radio] call DR_fnc_store;
        if (!(_radio in (player call DR_fnc_radios)) || {(_ch select 1) == 0}) exitWith {
            [format ["Set a second channel on your %1 first (Ctrl+P).", toLower (_radio call _nameOf)], "warn"] call DR_fnc_notify;
        };
        ["set", _radio, [_ch select 1, _ch select 0]] call DR_fnc_store;
        // Each net keeps its ear: swap the two ear settings too.
        private _earA = missionNamespace getVariable [format ["DR_set_%1Ear", _radio], 0];
        private _earB = missionNamespace getVariable [format ["DR_set_%1Ear2", _radio], 1];
        [format ["DR_set_%1Ear", _radio], _earB, 0, "client", true] call CBA_settings_fnc_set;
        [format ["DR_set_%1Ear2", _radio], _earA, 0, "client", true] call CBA_settings_fnc_set;
        if (DR_txRadio == _radio) then { call _publish; };
        [format ["%1: main %2, second %3", _radio call _nameOf, [_radio, _ch select 1] call DR_fnc_chName, [_radio, _ch select 0] call DR_fnc_chName]] call DR_fnc_notify;
    };

    case "speaker": {
        ["key", _radio] call DR_fnc_radioSound;
        // Loudspeaker: players near us hear this radio's incoming traffic too (fn_update).
        if !(_radio in (player call DR_fnc_radios)) exitWith {
            [format ["No %1.", ["long-range radio", "handheld radio"] select (_radio == "hh")], "warn"] call DR_fnc_notify;
        };
        private _on = !(DR_speaker getOrDefault [_radio, false]);
        DR_speaker set [_radio, _on];
        [format ["%1 speaker: %2", _radio call _nameOf, ["off (earpiece only)", "on (people near you hear it)"] select _on]] call DR_fnc_notify;
    };

    case "power": {
        if !(_radio in ([player, true] call DR_fnc_radios)) exitWith {
            [format ["No %1.", ["long-range radio", "handheld radio"] select (_radio == "hh")], "warn"] call DR_fnc_notify;
        };
        ["key", _radio] call DR_fnc_radioSound;
        private _high = !(["power", _radio] call DR_fnc_store);
        ["setPower", _radio, [_high]] call DR_fnc_store;
        [format ["%1: %2", _radio call _nameOf, ["LOW power (shorter range, hard to direction-find)", "HIGH power (full range)"] select _high]] call DR_fnc_notify;
        if (DR_txRadio == _radio) then { call _publish; };
    };

    case "scan": {
        if !(_radio in (player call DR_fnc_radios)) exitWith {
            [format ["No working %1.", ["long-range radio", "handheld radio"] select (_radio == "hh")], "warn"] call DR_fnc_notify;
        };
        if (isNil "DR_scan") then { DR_scan = createHashMap; };
        private _on = !(DR_scan getOrDefault [_radio, false]);
        DR_scan set [_radio, _on];
        ["key", _radio] call DR_fnc_radioSound;
        [format ["%1 scan %2", _radio call _nameOf, ["off.", "on: stops on the first channel with traffic."] select _on]] call DR_fnc_notify;
    };

    case "check": {
        if (DR_txRadio != "") then {
            // Dropped, swapped or lost the radio mid-transmission, or knocked out / restrained.
            if (!(DR_txRadio in (player call DR_fnc_radios)) || {(player call DR_fnc_radioBlock) != ""} || {(call _txCh) == 0}) exitWith { call _stop; };
            // A crewmate changed the vehicle radio's channel, or we opened/closed Zeus: re-publish.
            private _now = [DR_txRadio, call _txCh, DR_set_zeusHearAll && {!isNull findDisplay 312}, ["key", DR_txRadio] call DR_fnc_store, DR_txRadio call _pwrOf];
            if !((player getVariable ["DR_tx", []]) isEqualTo _now) then { call _publish; };
        };
        // Which of our radios are on loudspeaker, and their channels, for players near us.
        private _have = player call DR_fnc_radios;
        private _spk = (["hh", "mp"] select { DR_speaker getOrDefault [_x, false] && {_x in _have} }) apply {
            [_x] + (["get", _x] call DR_fnc_store) + [["key", _x] call DR_fnc_store]
        };
        if !((player getVariable ["DR_spk", []]) isEqualTo _spk) then { player setVariable ["DR_spk", _spk, true]; };
        // Every radio we carry and what it's tuned to, so the server sends us only those channels (fn_route).
        private _rx = _have apply { [_x] + (["get", _x] call DR_fnc_store) + [["key", _x] call DR_fnc_store] };
        if !((player getVariable ["DR_rx", []]) isEqualTo _rx) then { player setVariable ["DR_rx", _rx, true]; };
    };
};

private _open = DR_txRadio != "" || {DR_talkDirect};
if (_open isNotEqualTo DR_micOpen) then {
    DR_micOpen = _open;
    "arma3radio" callExtension ["ptt", [[0, 1] select _open]];
};
// Keep an open menu in step with key presses (not on the 10x-a-second "check", which would
// fight a volume slider being dragged).
if (_action in ["channel", "swap", "speaker", "power", "scan"]) then { ["refresh"] call DR_fnc_radioMenu; };
