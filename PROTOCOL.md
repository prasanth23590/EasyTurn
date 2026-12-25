# KTM Gen-3 BCCU protocol: summary

My own summary of the dash protocol as implemented by
[Navigator Gen3 / OpenDash](https://github.com/Pavanayi1/KTM-Nav-GEN3) (MIT, © Arun Jose and
OpenDash contributors), reference commit `f5f5bef`. All facts below were checked against
`BccuProtocol.kt`, `BccuCrypto.kt` and `BccuConnectionService.kt` in that commit. Anything marked
**(unverified)** is an assumption that the iOS port still has to confirm on the bike.

## 1. Transport

* Pure BLE GATT. The phone is the central and the BCCU is the peripheral. No Classic BT and no MFi.
* The advertised name looks like `KTM3638` (`KTM` followed by digits).
* The dash talks to **one phone at a time**. If KTMconnect (or another phone) holds the link,
  the dash may let us connect but will never start the handshake.
* Every write in the reference uses `WRITE_TYPE_DEFAULT` (write **with response**). The iOS port
  does the same: `.withResponse` for every characteristic.
* Android requests MTU 517. On iOS the MTU is negotiated automatically. Our largest write is a framed
  TURN_ROAD (1 + 32 bytes of payload, framed to 64 bytes), so we only need ATT MTU ≥ 67. We still
  check `maximumWriteValueLength(for: .withResponse)` and log it.

## 2. GATT layout

Base UUID: `71ced1ac-XXXX-44f5-9454-806ff70b3e02`

| Service | Char | Name | Direction / use |
|---|---|---|---|
| `0700` main (legacy ETBT) | `0701` | AUTH_REQUEST | bike → phone, **indicate**: m1 and control messages |
| | `0702` | AUTH_REPLY | phone → bike, write: m2 and control replies |
| | `0703` | NAVIGATION_STATE | write (data plane) |
| | `0704` | TURN_ICON | write |
| | `0705` | TURN_DISTANCE | write, max 8 chars |
| | `0706` | TURN_INFO | write, max 16 chars |
| | `0707` | TURN_ROAD | write, max 32 chars. Shown on two lines; a 24-character name without spaces broke after 16. |
| | `0708` | ETA | write, max 8 chars |
| | `0709` | REMAINING_DISTANCE | write, max 8 chars |
| | `070a` | NOTIFICATION | write (bottom banner, max 16 chars, about 13 visible) |
| | `070b` | TBT_NAV_REQUEST | bike → phone, **notify** (dash menu requests) |
| | `070c` | TBT_NAV_RESPONSE | — |
| | `070d` | LAST_DESTINATION | write (list replies) |
| | `070e` | FAVORITE | write (list replies) |
| | `0711` | ACTIVE_WAYPOINT | write (list replies) |
| `0000` base | `0001` / `0002` | GET_VIN_REQUEST / VIN | probe only |
| `0100` RCM | `0103` | REMOTE_CONTROL | bike → phone, **indicate** (handlebar buttons) |
| `0600` PRPC | `0601`–`0603` | telemetry RPC | out of scope for v1 |
| `180a` | SIG Device Information | model / firmware strings | read after auth (optional) |

Service detection (`VehicleProfile`): the dash is supported only if `0700` is present. `0600`,
`0100` and `0000` are capability flags.

## 3. Crypto primitives

* **AES-128-CBC with no padding.** Keys and IVs are 16 bytes.
* **frame(payload)**: produces `16 random bytes ‖ payload ‖ random fill ‖ padLen`, where
  `padLen = 16 − (len(payload) mod 16)` (so 1…16, never 0), the total length is
  `len + 16 + padLen`, and the last byte holds `padLen`. The fill is `padLen − 1` random bytes.
  The result is always a multiple of 16.
* **unframe(data)**: reads `padLen = data.last`, drops the first 16 bytes, then drops `padLen`
  bytes from the end (clamped at 0).
* **Data plane**: `encryptData(p) = AES-CBC(frame(p), activeSessionKey, tempIv)`. The IV is the
  *same* `tempIv` for every write in a session.
* **Control plane** (handshake): a single raw 16-byte AES-CBC block with `key = tempSecret` and
  `iv = tempIv`. No framing.

## 4. Handshake

State held per connection: `tempIv`, `tempSecret`, `sessionKeys[16]` and `activeSessionKey`. Every
step is driven by indications on **AUTH_REQUEST (0701)**. Every reply is written to
**AUTH_REPLY (0702)**.

1. **Connect.** Discover services, then (Android only) request MTU and high connection priority, then
   **enable indications on 0701**. Arm a handshake watchdog the moment the link comes up:
   25 s for a known bike, 75 s for a first pairing.
2. **m1 (bike nonce).** The first indication on 0701 is ≥16 raw bytes. Take `m1 = value[0..16)`.
   Generate a random 16-byte `m2`.
   `computeTempIvAndSecret(m1, m2)`:
   * `tempIv     = m1[8..16) ‖ m2[0..8)`
   * `tempSecret = m2[8..16) ‖ m1[0..8)`

   Write **m2 raw** (not encrypted) to 0702.
3. **Control messages.** Each later indication is decrypted with `decryptControl(value, tempSecret,
   tempIv)`. The command is **byte [2]** of the decrypted block.
4. **cmd 0 = HELLO.**
   * If this bike is **known** (we have authenticated before) **and** we hold a persisted 16-key
     pool **and** this is the first attempt in this connect cycle: preload `sessionKeys = pool`
     and reply **GENERATE_KEYS (1)**. This is the *silent reconnect* path, with no prompt on the dash.
   * Otherwise reply **HELLO (0)**. The dash then decides whether to show the "add device" prompt.
5. **cmd 1 = GENERATE_KEYS** (first pairing or re-pair):
   * `mirrored = buildMirrored(decrypted)`: take `t = decrypted[8..16)`, then
     `out[i] = t[i]` and `out[15−i] = t[i]` for i in 0..<8. This gives a 16-byte palindrome.
   * `deriveSessionKeys(decrypted, mirrored, tempIv, tempSecret)`: `base = [decrypted, mirrored,
     tempIv, tempSecret]`. For each `rot` in 0..<4: `buf = base[(0+rot)%4] ‖ base[(1+rot)%4] ‖
     base[(2+rot)%4] ‖ base[(3+rot)%4]` (64 bytes). `SHA-512(buf)` is split into 4 × 16-byte keys
     and appended. That gives 16 keys in total, in order.
   * Persist the 16 keys as this bike's long-term pool, then reply **cmd 2**.
6. **cmd 16…31 = KEY SELECT.** `keyIndex = cmd & 0x0F`, so `activeSessionKey = sessionKeys[keyIndex]`.
   Reply with **cmd `16 | keyIndex`** (echo / ACK). On the first key-select we are
   **AUTHENTICATED**: cancel the watchdog, mark the bike as "paired before", then:
   * enable **indications on RCM 0103**
   * enable **notifications on TBT_NAV_REQUEST 070b**
   * send **NAVIGATION_STATE(guidanceOn=true, gpsIconOn=true)**
   * (the reference then sends a greeting: TURN_ICON=START, TURN_ROAD="Hi …!", and later clears it)
7. **Control reply format** (`buildControlMessage(cmd)`): 16 random bytes, then `[2] = 0xFF`,
   `[4] = cmd`, `[6] = 0x01`. Encrypt it with `encryptControl(msg, tempSecret, tempIv)`.
   Note: the dash puts the command it sends at byte [2], but our replies carry 0xFF at [2] and the
   command at [4].

### Watchdog / recovery

* If AUTHENTICATED is not reached in time: disconnect, clear all crypto state, wait
  (15 s after the first failure, 45 s after later ones), then reconnect only once the bike
  advertises again. The pairing flag is kept.
* A stall on the silent path (recoveries > 0) makes the next HELLO fall back to echoing HELLO,
  which lets the dash prompt for a genuine re-pair.
* On disconnect: clear `tempIv`, `tempSecret`, `sessionKeys` and `activeSessionKey`, and flush
  the GATT queue.
* "Connected but no m1 / no HELLO" usually means another phone or app owns the dash. Tell the user to
  close KTMconnect and toggle Bluetooth.

### GATT queue

There is one outstanding operation at a time (write, read, or CCCD/descriptor write). The next
operation starts only from the completion callback. Display writes are **coalesced** per
characteristic (a newer queued write to the same UUID replaces an older one still waiting).
Control-plane writes are never coalesced.

## 5. Payloads (plaintext, before frame + encrypt)

Visibility byte: `FULL = 3`, `HALF = 2`, `OFF = 1` (not a boolean).

| Characteristic | Plaintext |
|---|---|
| NAVIGATION_STATE | `[flags][volume]`, where flags bit0 = guidanceOn and bit1 = gpsIconOn, and volume is 0–100 or `0xFF` (unset) |
| TURN_ICON | `[visibility][iconCode]` |
| TURN_DISTANCE / TURN_INFO / TURN_ROAD / ETA / REMAINING_DISTANCE | `[visibility] ‖ UTF-8(elipse(text, max))` |
| NOTIFICATION | `[visibility][notifIcon] ‖ UTF-8(text cut to 16 chars)` (plain cut, no ellipsis) |
| Dash list item (070d/070e/0711) | `u16be responseCode ‖ LStr(phrase,32) ‖ u8 nrItems ‖ u8 itemId ‖ LStr(title,32) ‖ LStr(desc,32)` |

* `elipse(text, max)`: unchanged if `len ≤ max`; otherwise `text[0..max-3] + "..."` (for `max ≤ 3`,
  a hard cut). Lengths are counted in **UTF-16 code units** (Kotlin `String.length`). The Swift port
  uses `utf16.count` to stay byte-exact.
* `LStr(s, max)`: `0xFF` for null; otherwise `[byteCount] ‖ UTF-8(elipse(s, max))`.
* Field notes from the reference: the dash font is ASCII-only, so non-ASCII is stripped or replaced by
  a space before sending. A truly empty string does **not** blank a label, but a single space does.
  To clear the screen, send each label as `""` with visibility OFF and TURN_ICON = UNDEFINED with
  visibility OFF.

### TurnIcon codes

`UNKNOWN 0, UNDEFINED 1, GO_STRAIGHT 2, UTURN_RIGHT 3, UTURN_LEFT 4, KEEP_RIGHT 5, LIGHT_RIGHT 6,
QUITE_RIGHT 7, HEAVY_RIGHT 8, KEEP_MIDDLE 9, KEEP_LEFT 10, LIGHT_LEFT 11, QUITE_LEFT 12,
HEAVY_LEFT 13, ENTER_HIGHWAY_RIGHT_LANE 14, ENTER_HIGHWAY_LEFT_LANE 15, LEAVE_HIGHWAY_RIGHT_LANE 16,
LEAVE_HIGHWAY_LEFT_LANE 17, HIGHWAY_KEEP_RIGHT 18, HIGHWAY_KEEP_LEFT 19, START 20, END 21, FERRY 22,
PASS_STATION 23, HEAD_TO 24, CHANGE_LINE 25, RAB_SECT_1..16_RH = 26..41, RAB_SECT_1..16_LH = 42..57`.

"Plain turn" maps to `QUITE_*`, "slight" to `LIGHT_*`, and "sharp" to `HEAVY_*`.

**Roundabouts (unverified):** the official glyphs are exit *angles*. The reference app's art maps
section `n` to angle step `(n−1)/2` of 45°…360°, so the 16 sections are 22.5° slices of the exit
angle measured around the roundabout. `_RH`/`_LH` is believed to be right-hand vs left-hand traffic
(mirrored glyphs). India drives on the left, so `_LH` is probably correct for India. Phase 2's
test pattern settles this. **Settled:** the rider compared all 56 icons (codes 2 to 57) on a
2026 390 with this app's drawings and all matched, so roundabout section n = 22.5° x n of travel, in both traffic
directions. Supporting evidence: the icon classifier bundled with the reference outputs
only codes 27, 29 … 41 and 43, 45 … 57 for roundabouts, i.e. sections 2, 4 … 16 = 45°, 90° … 360°, in both sets.

### Clearing the banner

Send the icon that is **currently shown** with visibility OFF and empty text. The reference found that
clearing with `UNKNOWN 0` leaves the banner stuck on screen.

### NotificationIcon codes

`UNKNOWN 0, REROUTING 1, WAYPOINT 2, TARGET_REACHED 3, GPS_LOST 4, WARNING 5, INFORMATION 6, SPEED 7`.

### Dash → phone (later phases)

* `070b` requests (`NavRequestType`): START_NAVIGATION 1 (arg = itemId), STOP 2, SKIP_WAYPOINT 4,
  GET_LAST_DESTINATIONS 5, GET_FAVORITES 6, GET_POI_CATEGORIES 7, GET_POIS_BY_CATEGORY 8,
  GET_ACTIVE_WAYPOINT 10, VOLUME_UP 16, VOLUME_DOWN 32, MUTE 64, UNMUTE 128. The frame encoding is not
  settled: the reference tries data decryption, then control decryption, then raw.
* RCM `0103` (decrypted with the data plane): `[16] == 0xFF` means active, and `[17]` is a button
  bitmask (SET bit0, BACK bit1, DOWN bit2, UP bit3).

## 6. iOS mapping decisions

* The key pool is stored in the Keychain, keyed by `CBPeripheral.identifier` (iOS hides the MAC).
  The "paired before" flag is stored alongside it.
* All writes use `.withResponse`. The serial queue advances in `didWriteValueFor`,
  `didUpdateNotificationStateFor` and `didUpdateValueFor` (for reads).
* `CBATTError.insufficientAuthentication` / `.insufficientEncryption`: iOS shows its own pairing
  sheet. We log the error, surface "accept the iOS pairing prompt" in the UI, and retry the op once.
* The handshake watchdog is 75 s whenever the dash may show "add device" (first pairing, no stored pool, or
  a retry after a stalled silent reconnect), 25 s only on the silent path. The reference uses 25 s for every
  known bike, which leaves little time to reach the handlebar when the dash prompts again.
* State restoration (`CBCentralManagerOptionRestoreIdentifierKey`) and a pending `connect()` to the
  known peripheral (iOS connect requests never time out) replace Android's scan-to-reconnect loop.

## Services seen on a 2026 390 (software APP_CV08)

* **The bike model is not reported.** `180a` describes the Bluetooth unit: model `96314086000` (KTM part number of the connectivity unit, also sold for the 200 Duke),
  manufacturer `CCU_JNS_1_1`, software `APP_CV08`. Asking for the frame number (`0001`, 32 bytes encrypted) fails with "invalid length".
* **0600 (PRPC telemetry) is absent**, so RPM, gear, temperatures, fuel level and tyre pressure are not available to an app.
* **0200**: six characteristics 0201 to 0206, all read, write, notify, indicate. **0300**: 2A25 (serial), 0302 (read, write), 0303 (write),
  possibly for updates. The app never writes to either.
  **Checked on the bike:** after subscribing to 0201 to 0206 and reading 0201 to 0206 and 0302 every two seconds, all values stayed zero and
  nothing was sent, with the engine off, idling and revving, and while using brakes, clutch, indicators, buttons and riding mode.
  They carry no live data that an app can just listen to.
* **0103 REMOTE_CONTROL**, decrypted: `[active][mask]`. Bits: 0 SET, 1 BACK, 2 DOWN, 3 UP. **All four confirmed on a 2026 390 Adventure X**.
  `FF` + bit when a button goes down, `FF 00` when it comes up, `00 00` when the mode ends. One value per change, no stream.
  Notifications are enough on iOS. Between events the value reads as 32 zero bytes, which is not a frame, so reading it is of no use.
* After authentication the dash repeats its key-select about once a second for as long as it is connected, and expects each to be acknowledged.
* **Remote Control Mode** (owner's manual 390 Adventure X 2025, 7.18): BACK held for about 3 s with no menu open. The dash shows "RCM ACTIVE" and
  sends its buttons to the phone, until BACK is held again (about 2 s was enough). The BACK that switches the mode is itself reported. Used for shortcuts
  during a ride with version 0.5.2; guidance stays visible in this mode.
* Diagnostic connector (same manual, 16.10): under the seat, with a factory-fitted adapter "for connection to a cross-manufacturer
  diagnostic interface". A possible source of live engine data, separate from the dash.
