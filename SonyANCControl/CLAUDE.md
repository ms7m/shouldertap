# SonyANCControl

Swift CLI + library for controlling ANC/transparency on Sony WH-1000XM4 over Bluetooth Classic RFCOMM.

## Project Structure

```
Sources/
  SonyHeadphones/       # Public library (import this in the Mac app)
    SonyProtocol.swift  # Protocol constants, packet builder, command serializer
    BluetoothManager.swift  # RFCOMM connection, device discovery
  SonyANCControl/
    main.swift          # CLI entry point
```

## Building

Always use `./build.sh` instead of `swift build` — it builds and re-signs with the Bluetooth entitlement:

```sh
./build.sh
```

Raw `swift build` strips the entitlement and the binary will fail with `kIOReturnNotPermitted (-536870212)`.

## Usage

```sh
SonyANCControl list
SonyANCControl noise-cancel
SonyANCControl transparency
SonyANCControl off
SonyANCControl noise-cancel --verbose   # shows raw BT packets on stderr
```

## Bluetooth Protocol (WH-1000XM4)

**Transport:** BT Classic RFCOMM, channel 9 (resolved via Sony service UUID `96CC203E-5068-46ad-B32D-E316F5E069BA`, falls back to SPP UUID `0x1101`).

**IOBluetooth requirement:** Must use `openRFCOMMChannelSync` from the main thread and spin the main run loop via `CFRunLoopRunInMode` while waiting for ACKs. `openRFCOMMChannelAsync` on a background thread does not deliver delegate callbacks reliably.

**Packet format:**
```
START(0x3E) | escape(DATA_TYPE | SEQ | SIZE_BE4 | PAYLOAD | CHECKSUM) | END(0x3C)
```
Escape: bytes `0x3C→3D2C`, `0x3D→3D2D`, `0x3E→3D2E` inside the escaped section.

**Handshake:** Every non-ACK packet requires an ACK reply. Client sends with seqNumber, headphones ACK with `seqNumber ^ 0x01`, client advances its own seqNumber by XOR-ing with `0x01`.

**Init sequence:** Not required. The XM4 accepts mode commands immediately after RFCOMM connect without any init/capability handshake. Skipping init saves ~200ms.

Typical timing on WH-1000XM4:
- connect: ~320–420ms (RFCOMM negotiation, irreducible without persistent connection)
- cmd: ~100ms (one round trip)
- Total: ~520ms

A persistent connection would save the connect cost but drains headphone battery — not worth it for occasional wake-word triggered switching.

**ANC/Transparency command** (`NCASM_SET_PARAM = 0x68`), 8-byte payload:

| Mode | Bytes (hex) | Notes |
|------|-------------|-------|
| Noise Cancel | `68 02 11 01 02 01 00 00` | dualSingle=DUAL(02), level=0 |
| Transparency level N (1–19) | `68 02 11 01 <ds> 01 00 <N>` | ds=DUAL(02) if N≥2, SINGLE(01) if N=1 |
| Off | `68 02 00 01 00 01 00 00` | effect=OFF(00) |

Field breakdown:
- `[0]` = `0x68` command type
- `[1]` = `0x02` inquiredType (NOISE_CANCELLING_AND_AMBIENT — only type XM4 ACKs)
- `[2]` = effect: `0x11`=ADJUSTMENT_COMPLETION (on), `0x00`=OFF
- `[3]` = `0x01` NC_ASM_SETTING_TYPE=LEVEL_ADJUSTMENT
- `[4]` = dualSingle: `0x02`=DUAL, `0x01`=SINGLE, `0x00`=OFF
- `[5]` = `0x01` ASM_SETTING_TYPE=LEVEL_ADJUSTMENT
- `[6]` = `0x00` ASM_ID=NORMAL
- `[7]` = ambient level (0x00 for NC, 1–19 for transparency)

**Key insight:** NC is not a separate mode on the XM4. It is transparency with `dualSingle=DUAL` and `level=0`, which places the headphones below the ambient sound floor and engages full noise cancelling. `inquiredType=0x01` (NOISE_CANCELLING only) is not supported and the headphones will not ACK it.

**Headphones confirm mode change** with command `0x69` (NCASM_NTFY_PARAM), same byte structure as the SET command.

## Entitlements

`entitlements.plist` contains `com.apple.security.device.bluetooth` required for RFCOMM access. The `build.sh` script re-applies this after every Swift PM build.
