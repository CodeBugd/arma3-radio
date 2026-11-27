/*
    DR_fnc_voicePass (server)
    Gives one player their voice pass: every address the relay may be reachable on + a voice id and
    secret token from the extension. Their game tries all addresses and keeps the first that answers. Sent only to that player (publicVariableClient), so nobody else learns the token.
    A player asking with someone else's owner id only makes the server send that other player
    their own pass again.

    Params: _owner (the player's network owner id)
*/
params [["_owner", 0, [0]]];
if (!isServer || {_owner < 0}) exitWith {};

("arma3radio" callExtension ["relay_register", [str _owner]]) params ["_pass", "_code"];
if (_code != 0) exitWith { diag_log format ["[Arma 3 Radio] no voice pass for owner %1: %2", _owner, _pass]; };
(_pass splitString "|") params ["_id", "_token"];

// The admin's address first (if set), then what the server found by itself: its public address(es), the
// router's public address (UPnP), its local-network address(es). The host's own game: this PC.
private _host = if (_owner == clientOwner) then { "127.0.0.1" } else {
    ([DR_set_voiceHost, "arma3radio" callExtension "relay_addresses"] select { _x != "" }) joinString ","
};
if (_host == "") exitWith {};  // still looking (first seconds after start): the player asks again in 5 s

private _p = [_host, round DR_set_voicePort, _id, _token];
if (_owner == clientOwner) then {
    DR_voicePass = _p;  // our own player (hosted game, singleplayer/Eden)
} else {
    // A separate name, so a hosting player's own DR_voicePass isn't overwritten with someone else's.
    DR_voicePassMsg = _p;
    _owner publicVariableClient "DR_voicePassMsg";
};
