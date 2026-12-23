# Future Improvements — Background Connection & Watch (`0.14.0`)

Low-priority / non-blocking follow-ups intentionally deferred during Loop v2 review:

1. **Owner-scoped `"scooter/feedback"` channel teardown (`MainActivity.kt`):**
   - If a newer `MainActivity` attaches to the cached `FlutterEngine` before an older `MainActivity` runs `onDestroy()`, the older instance's `feedbackChannel?.setMethodCallHandler(null)` could clear the newer instance's handler on the shared `BinaryMessenger`.
   - Fix idea: track the active `TactileFeedback` owner in `ScooterKeyApp` and clear only if the destroying activity is still the current owner.

2. **`_syncWatch` `while (_startingWatch != null)` & initial pairing arming (`lib/scooter.dart`):**
   - Use `while (_startingWatch != null)` instead of `if` so multiple concurrent waiters handle sequential retries cleanly if the first `startWatch()` fails.
   - If a user enables `autoConnectInBackground` before first-time pairing (`run(setup: ...)`), arm `_armAutoConnectTimer(reset: true)` immediately upon successful pairing instead of waiting for the next `resume()` or unlock.
