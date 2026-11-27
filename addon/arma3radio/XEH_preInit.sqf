/*
    CBA settings (Esc > Options > Addon Options > Arma 3 Radio) and keybinds
    (Esc > Options > Controls > Configure Addons > Arma 3 Radio).
*/
#define EXT "arma3radio"
#define CAT "Arma 3 Radio"

// Runs on load and whenever a player changes an audio setting.
DR_fnc_audio = {
    params ["_key", "_value"];
    if (_value isEqualType true) then { _value = ["0", "1"] select _value; };
    (EXT callExtension ["audio", [_key, _value]]) params ["_result", "_code"];
    if (_code != 0) then { diag_log format ["[Arma 3 Radio] audio %1 = %2: %3", _key, _value, _result]; };
};

// ---- Audio devices (per player) ------------------------------------------
// Windows device names, read now so the lists are complete before any menu opens.
private _devices = parseSimpleArray (EXT callExtension "devices");
if !(_devices isEqualTypeArray [[], []]) then { _devices = [[], []]; };
_devices params ["_inputs", "_outputs"];

[
    "DR_set_inputDevice", "LIST",
    ["Microphone", "Input device used for Arma 3 Radio. 'System default' follows Windows."],
    [CAT, "Audio devices"],
    [[""] + _inputs, ["System default"] + _inputs, 0],
    0, { ["input_device", _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_outputDevice", "LIST",
    ["Speakers / headphones", "Output device for everyone you hear. 'System default' follows Windows."],
    [CAT, "Audio devices"],
    [[""] + _outputs, ["System default"] + _outputs, 0],
    0, { ["output_device", _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

// ---- Levels (per player) -------------------------------------------------
[
    "DR_set_inputVolume", "SLIDER", ["Microphone volume", "How loud you are to others (0-100)."],
    [CAT, "Levels"], [0, 100, 100, 0], 0, { ["input_volume", str _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_outputVolume", "SLIDER", ["Overall voice volume", "Master volume for all incoming voice (0-200)."],
    [CAT, "Levels"], [0, 200, 100, 0], 0, { ["output_volume", str _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_directVolume", "SLIDER", ["Direct voice volume", "Loudness of nearby players' voices."],
    [CAT, "Levels"], [0, 2, 1, 0, true], 0
] call CBA_fnc_addSetting;

// ---- Radios (per player): each radio's volume and which ear it plays in ----
private _ears = [[-1, 0, 1], ["Left ear", "Both ears", "Right ear"], 1];
[
    "DR_set_hhVolume", "SLIDER", ["Handheld volume", "Loudness of what you hear on your handheld radio."],
    [CAT, "Radios"], [0, 2, 1, 0, true], 0
] call CBA_fnc_addSetting;
[
    "DR_set_hhEar", "LIST", ["Handheld main channel ear", "Which side you hear the handheld's main channel in."],
    [CAT, "Radios"], _ears, 0
] call CBA_fnc_addSetting;
[
    "DR_set_hhEar2", "LIST", ["Handheld second channel ear", "Which side you hear the handheld's second channel in (set the second channel with Ctrl+P)."],
    [CAT, "Radios"], [_ears select 0, _ears select 1, 2], 0
] call CBA_fnc_addSetting;
[
    "DR_set_mpVolume", "SLIDER", ["Long-range volume", "Loudness of what you hear on your manpack or vehicle radio."],
    [CAT, "Radios"], [0, 2, 1, 0, true], 0
] call CBA_fnc_addSetting;
[
    "DR_set_mpEar", "LIST", ["Long-range main channel ear", "Which side you hear the long-range radio's main channel in."],
    [CAT, "Radios"], _ears, 0
] call CBA_fnc_addSetting;
[
    "DR_set_mpEar2", "LIST", ["Long-range second channel ear", "Which side you hear the long-range radio's second channel in."],
    [CAT, "Radios"], [_ears select 0, _ears select 1, 2], 0
] call CBA_fnc_addSetting;

[
    "DR_set_radioSounds", "CHECKBOX",
    ["Radio clicks", "Chirp when you key up and release the radio, and squelch sounds when someone on your channel starts and stops."],
    [CAT, "Levels"], true, 0
] call CBA_fnc_addSetting;

[
    "DR_set_radioSoundVolume", "SLIDER", ["Radio click volume", "Loudness of the radio chirps and squelch sounds."],
    [CAT, "Levels"], [0, 2, 1, 0, true], 0
] call CBA_fnc_addSetting;

[
    "DR_set_showMicMeter", "CHECKBOX",
    ["Show microphone meter", "Shows your mic level (and the voice-activity threshold) as a hint. Only works while connected to voice."],
    [CAT, "Levels"], false, 0
] call CBA_fnc_addSetting;

// ---- Voice activation (per player) ---------------------------------------
[
    "DR_set_voiceMode", "LIST",
    ["Voice mode", "Push-to-talk: bind 'Talk (direct voice)' under Controls > Configure Addons. The radio key always transmits."],
    [CAT, "Voice activation"],
    [["vad", "ptt"], ["Voice activity", "Push-to-talk"], 0],
    0, { ["voice_mode", _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_vadAuto", "CHECKBOX", ["Automatic sensitivity", "Sends your voice when it sounds like speech (coughs, keyboards and fans don't open it). Turn off to use a loudness threshold instead."],
    [CAT, "Voice activation"], true, 0, { ["vad_auto", _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_vadThreshold", "SLIDER",
    ["Sensitivity threshold (dB)", "Used when automatic sensitivity is off. Lower = picks up quieter sounds."],
    [CAT, "Voice activation"], [-100, 0, -60, 0], 0, { ["vad_threshold", str _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

// ---- Microphone clean-up (per player, micproc.h) -------------------------------------
[
    "DR_set_noiseSuppression", "CHECKBOX", ["Noise suppression", "Removes fans, keyboards, hum and other background noise from your mic before it's sent."],
    [CAT, "Processing"], true, 0, { ["noise_suppression", _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_echoCancellation", "CHECKBOX", ["Echo cancellation (open speakers)", "Turn on if you use speakers instead of a headset, so other players don't hear themselves through your mic."],
    [CAT, "Processing"], false, 0, { ["echo_cancellation", _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_agc", "CHECKBOX", ["Automatic mic volume", "Evens out your mic level so you're neither too quiet nor too loud. Turn off if your mic setup already does this."],
    [CAT, "Processing"], true, 0, { ["agc", _this] call DR_fnc_audio; }
] call CBA_fnc_addSetting;

[
    "DR_set_echoTest", "CHECKBOX", ["Echo test", "Hear your own voice come back from the server: checks your microphone and the connection. Holding a radio key makes it sound like a radio."],
    [CAT, "Levels"], false, 0
] call CBA_fnc_addSetting;

// ---- Server-wide (forced from the server so everyone hears consistently) --
[
    "DR_set_voiceHost", "EDITBOX", ["Voice server address", "Usually leave empty: the server finds its own addresses and asks the router to forward the voice port. Set it only if players can't reach voice: this server's public IP or host name."],
    [CAT, "Server"], "", 1
] call CBA_fnc_addSetting;

[
    "DR_set_voicePort", "SLIDER", ["Voice server UDP port", "UDP port the voice relay listens on. Open/forward it like the game ports. Takes effect at the next mission start."],
    [CAT, "Server"], [1024, 65535, 2310, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_directRange", "SLIDER", ["Normal voice range (m)", "Distance at which a normal speaking voice fades out."],
    [CAT, "Server"], [5, 100, 30, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_whisperRange", "SLIDER", ["Whisper range (m)", "Distance at which a whisper fades out (Ctrl+Tab to change voice level)."],
    [CAT, "Server"], [1, 20, 5, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_yellRange", "SLIDER", ["Yelling range (m)", "Distance at which a yell fades out."],
    [CAT, "Server"], [20, 200, 70, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_hhRange", "SLIDER", ["Handheld range (m)", "Distance at which handheld-to-handheld signal fades to nothing."],
    [CAT, "Server"], [200, 10000, 3000, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_mpRange", "SLIDER", ["Long-range range (m)", "Distance at which manpack and vehicle radio signal fades to nothing (before terrain and height)."],
    [CAT, "Server"], [1000, 50000, 20000, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_encryption", "LIST",
    ["Radio encryption", "By side: a radio only understands radios of its own side; enemy traffic on the same channel is heard as scrambled noise, and the server never sends them the voice. A radio keeps the side of the first player who used it, so a captured radio lets you listen in. Allied sides share: sides that are friendly in the mission understand each other."],
    [CAT, "Server"], [[0, 1, 2], ["Off (everyone hears every channel)", "By side", "By side, allied sides share"], 1], 1
] call CBA_fnc_addSetting;

[
    "DR_set_lowPower", "SLIDER",
    ["Low power range", "Radios switched to low power reach this share of their normal range (0.4 = 40 %). A Direction Finder hears low power over only 60 % of that."],
    [CAT, "Server"], [0.1, 0.9, 0.4, 2], 1
] call CBA_fnc_addSetting;

[
    "DR_set_zeusName", "EDITBOX",
    ["Zeus call sign", "What players' radios show when Zeus talks on the radio."],
    [CAT, "Server"], "HQ", 1
] call CBA_fnc_addSetting;

[
    "DR_set_dfError", "SLIDER",
    ["Direction finder error (degrees)", "How far off a Direction Finder's bearing can be on the weakest signal (either way). Strong, close signals are exact."],
    [CAT, "Server"], [0, 60, 15, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_channels", "SLIDER", ["Radio channels", "Number of channels on each radio."],
    [CAT, "Server"], [1, 20, 9, 0], 1
] call CBA_fnc_addSetting;

// ---- Channels & presets (mission makers: Eden > Settings > Addon Options > Mission) ----
// "key=value" pairs separated by commas, semicolons or line breaks -> hashmap.
DR_fnc_pairList = {
    params ["_text", "_numericKeys"];
    private _map = createHashMap;
    {
        private _kv = _x splitString "=";
        if (count _kv == 2) then {
            private _k = trim (_kv select 0);
            private _v = trim (_kv select 1);
            if (_k != "" && {_v != ""}) then {
                if (_numericKeys) then { _map set [parseNumber _k, _v]; } else { _map set [toLower _k, parseNumber _v]; };
            };
        };
    } forEach (_text splitString (",;" + toString [10, 13]));
    _map
};

[
    "DR_set_hhNames", "EDITBOX",
    ["Handheld channel names", "Shown in the radio menu, notifications and the on-screen indicator. e.g. 1=Command, 2=Alpha, 3=Bravo"],
    [CAT, "Channels & presets"], "", 1, { DR_hhNames = [_this, true] call DR_fnc_pairList; }
] call CBA_fnc_addSetting;

[
    "DR_set_lrNames", "EDITBOX",
    ["Long-range channel names", "Names for manpack and vehicle radio channels. e.g. 1=Platoon, 2=Air, 3=Fires"],
    [CAT, "Channels & presets"], "", 1, { DR_lrNames = [_this, true] call DR_fnc_pairList; }
] call CBA_fnc_addSetting;

[
    "DR_set_groupPresets", "EDITBOX",
    ["Starting channels by group", "Group callsign = handheld main channel a new radio starts on. e.g. Alpha 1-1=2, Alpha 1-2=3. Per unit: put  this setVariable [""DR_preset"", [hhMain, hhSecond, lrMain, lrSecond]];  in its init."],
    [CAT, "Channels & presets"], "", 1, { DR_groupPresets = [_this, false] call DR_fnc_pairList; }
] call CBA_fnc_addSetting;

[
    "DR_set_leaderSecond", "SLIDER",
    ["Leaders' second channel", "Group leaders' handhelds also listen on this channel (e.g. the command net). 0 = none."],
    [CAT, "Channels & presets"], [0, 20, 0, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_speakerRange", "SLIDER",
    ["Radio loudspeaker range (m)", "How far away people hear a radio someone has put on loudspeaker."],
    [CAT, "Server"], [2, 30, 10, 0], 1
] call CBA_fnc_addSetting;

[
    "DR_set_warnNotOnVoice", "CHECKBOX",
    ["Warn Zeus and admins about players not on voice", "A minute after joining, players who still aren't connected to radio voice (no mod, not signed in, or an error) are listed for Zeus players and logged-in admins."],
    [CAT, "Server"], true, 1
] call CBA_fnc_addSetting;

// ---- Vehicles (server-wide) ----
[
    "DR_set_intercom", "LIST",
    ["Vehicle intercom", "People on a closed vehicle's or aircraft's intercom hear each other clearly, whatever the engine noise."],
    [CAT, "Vehicles"], [[0, 1, 2], ["Off", "Crew seats only", "Everyone inside"], 2], 1
] call CBA_fnc_addSetting;

[
    "DR_set_vehicleRadios", "LIST",
    ["Vehicle radios", "Crew seats can use the vehicle's long-range radio (manpack keys). Its channels are shared by the crew."],
    [CAT, "Vehicles"], [[0, 1, 2], ["None", "Closed vehicles and aircraft", "Every vehicle"], 1], 1
] call CBA_fnc_addSetting;

[
    "DR_set_vehicleMuffle", "CHECKBOX",
    ["Closed vehicles muffle voices", "Voices between inside and outside a closed vehicle (not turned out) are muffled and quieter."],
    [CAT, "Vehicles"], true, 1
] call CBA_fnc_addSetting;

// ---- Realism (server-wide) ----
[
    "DR_set_wallMuffle", "CHECKBOX", ["Walls muffle voices", "Nearby voices through walls and buildings are muffled and quieter."],
    [CAT, "Realism"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_roomEcho", "CHECKBOX", ["Room echo indoors", "Voices of players inside buildings have a little room echo."],
    [CAT, "Realism"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_terrain", "CHECKBOX", ["Terrain blocks radio", "Hills between two radios weaken the signal (more static, shorter range)."],
    [CAT, "Realism"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_terrainLoss", "SLIDER", ["Terrain signal loss", "Behind a hill, the radio acts as if the distance were this many times longer."],
    [CAT, "Realism"], [1, 5, 2.5, 1], 1
] call CBA_fnc_addSetting;

[
    "DR_set_heightBonus", "CHECKBOX", ["Height improves range", "Radios high above the ground reach further (up to double range at 100 m and higher)."],
    [CAT, "Realism"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_deadTalk", "CHECKBOX", ["Dead players can talk to each other", "Dead players hear each other (no position, no radio), never the living."],
    [CAT, "Realism"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_zeusHearAll", "CHECKBOX", ["Zeus hears all radio traffic", "While in the Zeus interface: hear every radio channel, hear voices around the camera, and transmit without a radio."],
    [CAT, "Realism"], true, 1
] call CBA_fnc_addSetting;

// ---- Display (per player) ----
[
    "DR_set_showHud", "CHECKBOX", ["On-screen radio badge", "Bottom right: a small radio showing what you're transmitting on (red light), who's coming through on your radios (green light, up to 4, with signal bars) and your voice level."],
    [CAT, "Display"], true, 0
] call CBA_fnc_addSetting;

[
    "DR_set_radioGesture", "CHECKBOX", ["Radio gesture", "Your character presses a hand on their vest radio while you transmit (others see it). Not in vehicles."],
    [CAT, "Display"], true, 0
] call CBA_fnc_addSetting;

// Mission makers' own radio items. Exact class names, separated by commas (quotes and
// brackets are ignored, so a pasted SQF array works too). Set per mission in Eden under
// Settings > Addon Options > Mission, or forced from the server.
// _this = [settingName, configRoot, "handheld"|"manpack"]; returns lower-case names.
DR_fnc_classList = {
    params ["_text", "_root", "_kind"];
    private _separators = ",; ""'[]" + toString [9, 10, 13];  // also tabs and line breaks
    private _names = (_text splitString _separators) apply { toLower _x } select { _x != "" };
    {
        if !(isClass (configFile >> _root >> _x) || {isClass (configFile >> "CfgMagazines" >> _x)}) then {
            diag_log format ["[Arma 3 Radio] extra %1 class '%2' doesn't exist in this game/modset; ignored until it does", _kind, _x];
            if (hasInterface) then { systemChat format ["[Arma 3 Radio] Unknown %1 class: %2", _kind, _x]; };
        };
    } forEach _names;
    _names
};

[
    "DR_set_extraHandhelds", "EDITBOX",
    ["Extra handheld radios", "Class names of other items that work as a Handheld Radio, separated by commas (e.g. ItemRadio, my_mod_radio). They work from the radio slot or anywhere in the inventory."],
    [CAT, "Server"], "", 1,
    { DR_extraHH = [_this, "CfgWeapons", "handheld"] call DR_fnc_classList; }
] call CBA_fnc_addSetting;

[
    "DR_set_extraManpacks", "EDITBOX",
    ["Extra manpack radios", "Class names of backpacks that work as a Manpack Radio, separated by commas (e.g. B_RadioBag_01_mtp_F)."],
    [CAT, "Server"], "", 1,
    { DR_extraMP = [_this, "CfgVehicles", "manpack"] call DR_fnc_classList; }
] call CBA_fnc_addSetting;

// ---- ACE & medical (server-wide). Unconscious also covers Arma's own revive. ----
[
    "DR_set_aceHearing", "CHECKBOX",
    ["Use ACE hearing", "With ACE: gunfire deafness lowers all voices; earplugs and helmets muffle nearby voices but not your radio."],
    [CAT, "ACE & medical"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_unconsciousHear", "CHECKBOX",
    ["Unconscious players hear nearby voices", "Quietly, as if half-aware. Off = they hear nothing. They never hear the radio and can't speak."],
    [CAT, "ACE & medical"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_captiveNoRadio", "CHECKBOX",
    ["Captives can't use radios", "With ACE: players who are handcuffed or have their hands up can't transmit (they can still talk nearby)."],
    [CAT, "ACE & medical"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_replaceVanillaRadio", "CHECKBOX",
    ["Swap Arma's radio for a handheld", "Players carrying Arma's own radio get a Handheld Radio in its place (at start and on respawn)."],
    [CAT, "Server"], true, 1
] call CBA_fnc_addSetting;

[
    "DR_set_keepRadioOnRespawn", "CHECKBOX",
    ["Keep your handheld through respawn", "If you had a Handheld Radio when you died and respawn without one (some respawn-with-gear systems lose it when your pockets are full), you get it back with the same channels."],
    [CAT, "Server"], true, 1
] call CBA_fnc_addSetting;

// ---- Keybinds -------------------------------------------------------------
// [DIK, [shift, ctrl, alt]]; DIK 0 = unbound.
// Action IDs DR_radioTx / DR_channelNext / DR_channelPrev are the handheld's (kept from
// before there were two radios, so players' bindings carry over).
[CAT, "DR_radioTx", ["Handheld: transmit on main channel (hold)", "Talk on your handheld's main channel. Unbind Arma's own Push to Talk from this key."],
    { if (isNil "DR_ready") exitWith { false }; ["tx", "hh", true] call DR_fnc_ptt; true },
    { if (isNil "DR_ready") exitWith { false }; ["tx", "hh", false] call DR_fnc_ptt; true },
    [58, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_mpTx", ["Long-range: transmit on main channel (hold)", "Talk on your manpack's main channel, or the vehicle radio's in a crew seat."],
    { if (isNil "DR_ready") exitWith { false }; ["tx", "mp", true] call DR_fnc_ptt; true },
    { if (isNil "DR_ready") exitWith { false }; ["tx", "mp", false] call DR_fnc_ptt; true },
    [58, [false, true, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_hhTx2", ["Handheld: transmit on second channel (hold)", "Talk on your handheld's second channel (set it with Ctrl+P)."],
    { if (isNil "DR_ready") exitWith { false }; ["tx", "hh", true, 1] call DR_fnc_ptt; true },
    { if (isNil "DR_ready") exitWith { false }; ["tx", "hh", false, 1] call DR_fnc_ptt; true },
    [58, [true, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_mpTx2", ["Long-range: transmit on second channel (hold)", "Talk on your long-range radio's second channel (set it with Ctrl+P)."],
    { if (isNil "DR_ready") exitWith { false }; ["tx", "mp", true, 1] call DR_fnc_ptt; true },
    { if (isNil "DR_ready") exitWith { false }; ["tx", "mp", false, 1] call DR_fnc_ptt; true },
    [58, [true, true, false]]
] call CBA_fnc_addKeybind;

{
    _x params ["_radio", "_name"];
    [CAT, format ["DR_%1Power", _radio], [format ["%1: transmit power high / low", _name], "Low power: shorter range, and much harder for a Direction Finder to find. Unbound by default; also in the ACE self menu."],
        compile format ["if (isNil 'DR_ready') exitWith { false }; ['power', '%1'] call DR_fnc_ptt; true", _radio], {},
        [0, [false, false, false]]
    ] call CBA_fnc_addKeybind;
    [CAT, format ["DR_%1Scan", _radio], [format ["%1: channel scan on / off", _name], "Steps through the channels and stops on the first one with traffic (any side). Unbound by default; also in the ACE self menu."],
        compile format ["if (isNil 'DR_ready') exitWith { false }; ['scan', '%1'] call DR_fnc_ptt; true", _radio], {},
        [0, [false, false, false]]
    ] call CBA_fnc_addKeybind;
} forEach [["hh", "Handheld"], ["mp", "Long-range"]];

[CAT, "DR_dfToggle", ["Direction finder on/off", "Shows where radio transmissions and jammers are coming from. Needs a Direction Finder in your inventory. Unbound by default; also in the ACE self menu and the item's inventory menu."],
    { if (isNil "DR_ready") exitWith { false }; ["toggle"] call DR_fnc_df; true }, {},
    [0, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_dfMark", ["Direction finder: mark bearing on map", "Draws the current bearing as a line on your map (yours only). Two lines from different places cross at the transmitter."],
    { if (isNil "DR_ready") exitWith { false }; ["mark"] call DR_fnc_df; true }, {},
    [0, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_hhSwap", ["Handheld: swap main and second channel", "Each channel keeps its ear. Unbound by default; also a button in the radio menu."],
    { if (isNil "DR_ready") exitWith { false }; ["swap", "hh"] call DR_fnc_ptt; true }, {},
    [0, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_hhSpeaker", ["Handheld: loudspeaker on/off", "People near you hear your handheld's incoming traffic. Unbound by default; also in the radio menu."],
    { if (isNil "DR_ready") exitWith { false }; ["speaker", "hh"] call DR_fnc_ptt; true }, {},
    [0, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_mpSpeaker", ["Long-range: loudspeaker on/off", "People near you hear your long-range radio's incoming traffic. Unbound by default; also in the radio menu."],
    { if (isNil "DR_ready") exitWith { false }; ["speaker", "mp"] call DR_fnc_ptt; true }, {},
    [0, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_mpSwap", ["Long-range: swap main and second channel", "Each channel keeps its ear. Unbound by default; also a button in the radio menu."],
    { if (isNil "DR_ready") exitWith { false }; ["swap", "mp"] call DR_fnc_ptt; true }, {},
    [0, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_directTalk", ["Talk (direct voice)", "Push-to-talk for nearby voice. Only used when Voice mode is Push-to-talk."],
    { if (isNil "DR_ready") exitWith { false }; DR_talkDirect = true; [] call DR_fnc_ptt; true },
    { if (isNil "DR_ready") exitWith { false }; DR_talkDirect = false; [] call DR_fnc_ptt; true },
    [0, [false, false, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_voiceLevel", ["Voice level (whisper / normal / yell)", "Cycles how far your direct voice carries."],
    { if (isNil "DR_ready") exitWith { false }; ["voice", 1] call DR_fnc_radioMenu; true }, {},
    [15, [false, true, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_openMenu", ["Open handheld radio", "The handheld's face: channels, volume, ears, speaker (the long-range one if you have no handheld)."],
    {
        // Not ready yet: say so, and keep the key (else Arma shows its player list on Ctrl+P).
        if (isNil "DR_ready") exitWith { [["Radio voice is still starting. Try again in a moment.", "Radio voice isn't running (no voice pass from the server yet)."] select (!isNil "DR_clientStarted"), "warn"] call DR_fnc_notify; true };
        ["open"] call DR_fnc_radioMenu;
        true
    }, {},
    [25, [false, true, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_openLrMenu", ["Open long-range radio", "The manpack's or vehicle radio's face."],
    { if (isNil "DR_ready") exitWith { [["Radio voice is still starting. Try again in a moment.", "Radio voice isn't running (no voice pass from the server yet)."] select (!isNil "DR_clientStarted"), "warn"] call DR_fnc_notify; true }; ["open", "mp"] call DR_fnc_radioMenu; true }, {},
    [25, [false, false, true]]
] call CBA_fnc_addKeybind;

[CAT, "DR_channelNext", ["Handheld: next main channel", ""],
    { if (isNil "DR_ready") exitWith { false }; ["channel", "hh", 1] call DR_fnc_ptt; true }, {},
    [27, [false, true, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_channelPrev", ["Handheld: previous main channel", ""],
    { if (isNil "DR_ready") exitWith { false }; ["channel", "hh", -1] call DR_fnc_ptt; true }, {},
    [26, [false, true, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_mpChannelNext", ["Long-range: next main channel", ""],
    { if (isNil "DR_ready") exitWith { false }; ["channel", "mp", 1] call DR_fnc_ptt; true }, {},
    [27, [true, true, false]]
] call CBA_fnc_addKeybind;

[CAT, "DR_mpChannelPrev", ["Long-range: previous main channel", ""],
    { if (isNil "DR_ready") exitWith { false }; ["channel", "mp", -1] call DR_fnc_ptt; true }, {},
    [26, [true, true, false]]
] call CBA_fnc_addKeybind;
