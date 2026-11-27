/*
    DR_fnc_route (server, called once from XEH_postInit)
    Tells the voice relay who may receive each player's voice, 4 times a second (see DR_fnc_routeOf).
    Zeus players are added to every list (they hear around their camera and every channel).
    A CBA per-frame handler, not a spawned loop: on busy servers (ALiVE...) the script scheduler can be
    so full that a spawned loop rarely runs, and then nobody would hear anyone.
*/
[{
    // (+ player: a hosted game's / singleplayer's own unit; objNull on a dedicated server)
    private _players = (allPlayers + [player]) select { !isNull _x && {(_x getVariable ["DR_did", ""]) != ""} };
    _players = _players arrayIntersect _players;
    private _zeus = (_players select { !isNull getAssignedCuratorLogic _x }) apply { _x getVariable "DR_did" };
    private _entries = [];
    private _ctx = [_players] call DR_fnc_routeCtx;
    private _lc = _ctx select { _x select 4 };
    private _live = [_lc apply { _x select 0 }, _lc];
    // Old signal results (DR_fnc_routeOf keeps them 1 s): drop them now and then so the cache can't grow.
    if (!isNil "DR_qCache" && {count DR_qCache > 4000}) then { DR_qCache = createHashMap; };
    {
        private _id = _x getVariable "DR_did";
        private _to = [_x, _players, _ctx, _live] call DR_fnc_routeOf;
        { if (_x != _id) then { _to pushBackUnique _x; }; } forEach _zeus;
        _entries pushBack (_id + "|" + (_to joinString ","));
    } forEach _players;
    "arma3radio" callExtension ["routes", _entries];
}, 0.25, []] call CBA_fnc_addPerFrameHandler;
