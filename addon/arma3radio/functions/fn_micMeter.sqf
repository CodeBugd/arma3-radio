/*
    DR_fnc_micMeter
    Hint showing the local mic peak level, with the voice-activity threshold
    marked when sensitivity is manual.
*/
private _db = parseNumber ("arma3radio" callExtension "miclevel");
private _floor = -80;
private _width = 30;
private _toCells = { round (linearConversion [_floor, 0, _this, 0, _width, true]) };
private _filled = _db call _toCells;
private _mark = if (DR_set_vadAuto || {DR_set_voiceMode == "ptt"}) then { -1 } else { DR_set_vadThreshold call _toCells };

private _bar = "";
for "_i" from 0 to (_width - 1) do {
    _bar = _bar + (switch (true) do {
        case (_i == _mark): { "|" };
        case (_i < _filled): { "#" };
        default { "." };
    });
};

private _state = switch (true) do {
    case (DR_set_voiceMode == "ptt"): { ["mic closed", "TRANSMITTING"] select DR_micOpen };
    case (DR_set_vadAuto): { "voice activity (auto)" };
    default { format ["voice activity, threshold %1 dB", round DR_set_vadThreshold] };
};
hintSilent parseText format [
    "<t size='0.9'>Arma 3 Radio mic</t><br/><t font='EtelkaMonospacePro' size='0.8'>%1</t><br/><t size='0.8'>%2 dB - %3</t>",
    _bar, [round _db, "-inf"] select (_db <= -100), _state
];
