import Foundation

// MARK: - Protocol Constants (internal — implementation detail)

enum DataType: UInt8 {
    case data       = 0
    case ack        = 1
    case dataMDR    = 12
    case dataMDRNo2 = 14
}

enum CommandType: UInt8 {
    case ncasmSetParam          = 0x68
    case capabilityQuery        = 0x06
    case capabilityQueryResp    = 0x07
    case multiPointDevicesQuery = 0x36
    case devicesQueryResp       = 0x37
    case devicesStateResp       = 0x39
}

enum NCAsmInquiredType: UInt8 {
    case noUse                          = 0
    case noiseCancelling                = 1
    case noiseCancellingAndAmbientSound = 2
    case ambientSoundMode               = 3
}

enum NCAsmEffect: UInt8 {
    case off                  = 0
    case on                   = 1
    case adjustmentInProgress = 16
    case adjustmentCompletion = 17
}

enum NCAsmSettingType: UInt8 {
    case onOff           = 0
    case levelAdjustment = 1
    case dualSingleOff   = 2
}

enum AsmSettingType: UInt8 {
    case onOff           = 0
    case levelAdjustment = 1
}

enum AsmId: UInt8 {
    case normal = 0
    case voice  = 1
}

enum NcDualSingleValue: UInt8 {
    case off    = 0
    case single = 1
    case dual   = 2
}

// MARK: - Public API

/// The audio mode to set on the headphones.
public enum AudioMode {
    case noiseCancelling
    case transparency(level: Int)  // 1–19; 1 = single mic, 2–19 = dual mic
    case off
}

/// Errors thrown by SonyHeadphones library.
public enum SonyError: Error, LocalizedError {
    case notConnected
    case invalidPacket(String)
    case timeout
    case bluetoothError(String)

    public var errorDescription: String? {
        switch self {
        case .notConnected:            return "Not connected to Sony headphones"
        case .invalidPacket(let msg):  return "Invalid packet: \(msg)"
        case .timeout:                 return "Timed out waiting for ACK"
        case .bluetoothError(let msg): return "Bluetooth error: \(msg)"
        }
    }
}

// MARK: - Packet Builder (internal)

struct SonyPacketBuilder {
    private static let startMarker: UInt8  = 0x3E
    private static let endMarker: UInt8    = 0x3C
    private static let escapeSentry: UInt8 = 0x3D

    private static func escape(_ src: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(src.count)
        for b in src {
            switch b {
            case 0x3C: out.append(escapeSentry); out.append(0x2C)
            case 0x3D: out.append(escapeSentry); out.append(0x2D)
            case 0x3E: out.append(escapeSentry); out.append(0x2E)
            default:   out.append(b)
            }
        }
        return out
    }

    private static func unescape(_ src: [UInt8]) throws -> [UInt8] {
        var out: [UInt8] = []
        var i = 0
        while i < src.count {
            if src[i] == escapeSentry {
                guard i + 1 < src.count else { throw SonyError.invalidPacket("No byte after escape sentry") }
                i += 1
                switch src[i] {
                case 0x2C: out.append(0x3C)
                case 0x2D: out.append(0x3D)
                case 0x2E: out.append(0x3E)
                default: throw SonyError.invalidPacket("Unexpected escaped byte 0x\(String(src[i], radix: 16))")
                }
            } else {
                out.append(src[i])
            }
            i += 1
        }
        return out
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt8 { bytes.reduce(0, &+) }

    /// Wraps a payload into a full BT packet.
    /// Format: START | escape(DATA_TYPE | SEQ | SIZE_BE4 | PAYLOAD | CHECKSUM) | END
    static func packageForBT(payload: [UInt8], dataType: DataType, seqNumber: UInt8) -> [UInt8] {
        var inner: [UInt8] = []
        inner.append(dataType.rawValue)
        inner.append(seqNumber)
        let size = UInt32(payload.count)
        inner.append(UInt8((size >> 24) & 0xFF))
        inner.append(UInt8((size >> 16) & 0xFF))
        inner.append(UInt8((size >> 8)  & 0xFF))
        inner.append(UInt8( size        & 0xFF))
        inner.append(contentsOf: payload)
        inner.append(checksum(inner))
        return [startMarker] + escape(inner) + [endMarker]
    }

    struct UnpackedMessage {
        let dataType: UInt8
        let seqNumber: UInt8
        let payload: [UInt8]
    }

    static func unpack(_ raw: [UInt8]) throws -> UnpackedMessage {
        let unescaped = try unescape(raw)
        guard unescaped.count >= 7 else { throw SonyError.invalidPacket("Too short") }
        let computedCheck = checksum(Array(unescaped.dropLast()))
        guard unescaped.last == computedCheck else { throw SonyError.invalidPacket("Checksum mismatch") }
        let payloadSize = Int(unescaped[5])
        let payloadEnd  = min(6 + payloadSize, unescaped.count - 1)
        return UnpackedMessage(
            dataType: unescaped[0],
            seqNumber: unescaped[1],
            payload: Array(unescaped[6..<payloadEnd])
        )
    }
}

// MARK: - Command Serializer (internal)

struct SonyCommandSerializer {
    private static func dualSingleForLevel(_ level: Int) -> NcDualSingleValue {
        switch level {
        case 0:  return .dual
        case 1:  return .single
        default: return .off
        }
    }

    static func buildAudioModeCommand(_ mode: AudioMode) -> [UInt8] {
        // All commands: inquiredType=0x02, settingType=LEVEL_ADJUSTMENT(0x01)
        // NC:           effect=0x11, dualSingle=DUAL(0x02), level=0x00  ← confirmed working
        // Transparency: effect=0x11, dualSingle per level,  level=1-19  ← confirmed working
        // Off:          effect=0x00, dualSingle=OFF(0x00),  level=0x00
        switch mode {
        case .noiseCancelling:
            return [0x68, 0x02, 0x11, 0x01, 0x02, 0x01, 0x00, 0x00]
        case .transparency(let level):
            let l = UInt8(max(1, min(19, level)))
            return [0x68, 0x02, 0x11, 0x01, dualSingleForLevel(Int(l)).rawValue, 0x01, 0x00, l]
        case .off:
            return [0x68, 0x02, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00]
        }
    }

    static func buildInitCommand() -> [UInt8]            { [0x00, 0x00] }
    static func buildCapabilityQueryCommand() -> [UInt8] { [CommandType.capabilityQuery.rawValue, 0x01] }
}
