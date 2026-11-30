namespace ROSurvivors.Windows;

internal static class StaleInputPolicy {
    private static bool IsMovement(int? key)=>key is 0 or 1 or 2 or 13;
    // The host has already rejected the entire stale reply and released keys.
    // WASD is reconciled from reply.keys on the next fresh frame. It does not
    // advance a menu/picker state and must not terminate an otherwise live run.
    // Unknown actions and all UI transitions retain the conservative stop.
    internal static bool RequiresStop(Reply reply)=>reply.keys.Any(key=>!IsMovement(key)) ||
        reply.actions.Any(action=>action.kind switch {
            "release"=>false,
            "keyDown" or "keyUp"=>!IsMovement(action.key),
            _=>true
        });
}
