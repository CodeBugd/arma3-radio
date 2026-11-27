/*
    DR_fnc_notify
    [text, kind] call DR_fnc_notify     kind: "info" (default) | "warn"

    Shows a CBA notification (top-right, stacked, fades out) titled "Arma 3 Radio".
    Info messages (channel and voice changes) are skippable, so pressing a key several times
    replaces the queued one instead of piling up. Warnings (can't transmit, sign-in) always show.
*/
params [["_text", "", [""]], ["_kind", "info", [""]]];
private _warn = _kind == "warn";
[
    ["Arma 3 Radio", 0.85, [[0.55, 0.8, 1, 1], [1, 0.72, 0.25, 1]] select _warn],
    [_text],
    !_warn
] call CBA_fnc_notify;
