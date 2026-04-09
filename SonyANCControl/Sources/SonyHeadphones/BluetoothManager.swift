import Foundation
import IOBluetooth

// MARK: - Device Model

public struct HeadphonesDevice {
    public let name: String
    public let address: String
    public let device: IOBluetoothDevice

    public init(name: String, address: String, device: IOBluetoothDevice) {
        self.name    = name
        self.address = address
        self.device  = device
    }
}

// MARK: - Device Discovery

public final class SonyBluetoothManager: NSObject {
    public override init() { super.init() }

    public func findSonyHeadphones(connectedOnly: Bool = false) -> [HeadphonesDevice] {
        guard let pairedDevices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
            return []
        }
        return pairedDevices.compactMap { device in
            guard let name = device.name else { return nil }
            if connectedOnly && !device.isConnected() { return nil }
            let isSony = name.lowercased().contains("wh-") ||
                         name.lowercased().contains("wf-") ||
                         name.lowercased().contains("sony") ||
                         name.lowercased().contains("linkbuds")
            guard isSony else { return nil }
            return HeadphonesDevice(name: name, address: device.addressString ?? "unknown", device: device)
        }
    }
}

// MARK: - Persistent Controller

/// Holds a long-lived RFCOMM connection. Reconnects automatically if the channel drops.
/// Use this from the Mac app — it gives ~100ms command latency vs ~520ms for connect-on-demand.
public final class SonyHeadphonesController {
    private let device: IOBluetoothDevice
    private var connection: SonyRFCOMMConnection?
    public var verbose: Bool = false

    public init(device: HeadphonesDevice) {
        self.device = device.device
    }

    /// Connect and keep the channel open. Safe to call multiple times.
    public func connect() throws {
        guard connection?.isConnected != true else { return }
        let conn = SonyRFCOMMConnection()
        conn.verbose = verbose
        conn.onDisconnect = { [weak self] in self?.connection = nil }
        try conn.connect(to: device)
        connection = conn
    }

    public func disconnect() {
        connection?.disconnect()
        connection = nil
    }

    public var isConnected: Bool { connection?.isConnected == true }

    /// Set audio mode, reconnecting first if needed.
    public func setAudioMode(_ mode: AudioMode) throws {
        if connection?.isConnected != true { try connect() }
        try connection!.setAudioMode(mode)
    }
}

// MARK: - RFCOMM Connection

public final class SonyRFCOMMConnection: NSObject, IOBluetoothRFCOMMChannelDelegate {
    private var rfcommChannel: IOBluetoothRFCOMMChannel?
    private var seqNumber: UInt8 = 0

    public var verbose: Bool = false
    /// Called when the remote closes the channel — used by SonyHeadphonesController to clear itself.
    var onDisconnect: (() -> Void)?

    private var ackReceived = false
    private var rxBuffer: [UInt8] = []

    public override init() { super.init() }

    // MARK: Connect / Disconnect

    public func connect(to device: IOBluetoothDevice) throws {
        let sonyUUIDBytes: [UInt8] = [
            0x96, 0xcc, 0x20, 0x3e, 0x50, 0x68, 0x46, 0xad,
            0xb3, 0x2d, 0xe3, 0x16, 0xf5, 0xe0, 0x69, 0xba
        ]
        var channelID: BluetoothRFCOMMChannelID = 0
        let sonyUUID = IOBluetoothSDPUUID(bytes: sonyUUIDBytes, length: 16)
        if let record = device.getServiceRecord(for: sonyUUID) {
            record.getRFCOMMChannelID(&channelID)
        }
        if channelID == 0 {
            let sppUUID = IOBluetoothSDPUUID(uuid32: 0x1101)
            if let record = device.getServiceRecord(for: sppUUID) {
                record.getRFCOMMChannelID(&channelID)
            }
        }
        if channelID == 0 { channelID = 9 }

        var channel: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelSync(&channel, withChannelID: channelID, delegate: self)
        guard status == kIOReturnSuccess, let ch = channel else {
            throw SonyError.bluetoothError("openRFCOMMChannelSync failed (status: \(status))")
        }
        self.rfcommChannel = ch
    }

    public func disconnect() {
        rfcommChannel?.close()
        rfcommChannel = nil
        seqNumber = 0
    }

    public var isConnected: Bool { rfcommChannel?.isOpen() == true }

    // MARK: Public Commands

    public func sendInitSequence() throws {
        try send(payload: SonyCommandSerializer.buildInitCommand())
        try send(payload: SonyCommandSerializer.buildCapabilityQueryCommand())
    }

    public func setAudioMode(_ mode: AudioMode) throws {
        try send(payload: SonyCommandSerializer.buildAudioModeCommand(mode))
    }

    // MARK: Private — Send + ACK

    private func send(payload: [UInt8], dataType: DataType = .dataMDR) throws {
        let packet = SonyPacketBuilder.packageForBT(payload: payload, dataType: dataType, seqNumber: seqNumber)
        try sendRaw(packet)
        try waitForAck()
    }

    private func sendRaw(_ bytes: [UInt8]) throws {
        guard let channel = rfcommChannel, channel.isOpen() else { throw SonyError.notConnected }
        if verbose { fputs("[tx] \(bytes.map { String(format: "%02x", $0) }.joined(separator: " "))\n", stderr) }
        var mutable = bytes
        let status = channel.writeSync(&mutable, length: UInt16(mutable.count))
        guard status == kIOReturnSuccess else {
            throw SonyError.bluetoothError("Write failed (status: \(status))")
        }
    }

    private func waitForAck(timeout: TimeInterval = 5.0) throws {
        ackReceived = false
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !ackReceived {
            guard Date() < deadline else { throw SonyError.timeout }
            CFRunLoopRunInMode(.defaultMode, 0.1, false)
        }
        seqNumber ^= 0x01
    }

    // MARK: IOBluetoothRFCOMMChannelDelegate

    public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel,
                                  data dataPointer: UnsafeMutableRawPointer,
                                  length dataLength: Int) {
        let bytes = Array(UnsafeBufferPointer(
            start: dataPointer.assumingMemoryBound(to: UInt8.self),
            count: dataLength
        ))
        if verbose { fputs("[rx] \(bytes.map { String(format: "%02x", $0) }.joined(separator: " "))\n", stderr) }
        rxBuffer.append(contentsOf: bytes)
        processIncoming()
    }

    private func processIncoming() {
        guard let startIdx = rxBuffer.firstIndex(of: 0x3E) else { return }
        let afterStart = rxBuffer.index(after: startIdx)
        guard afterStart < rxBuffer.endIndex,
              let endIdx = rxBuffer[afterStart...].firstIndex(of: 0x3C),
              endIdx > startIdx else { return }

        let inner = Array(rxBuffer[afterStart..<endIdx])
        rxBuffer = Array(rxBuffer[rxBuffer.index(after: endIdx)...])

        do {
            let msg = try SonyPacketBuilder.unpack(inner)
            if msg.dataType == DataType.ack.rawValue {
                ackReceived = true
            } else {
                let ack = SonyPacketBuilder.packageForBT(
                    payload: [],
                    dataType: .ack,
                    seqNumber: msg.seqNumber ^ 0x01
                )
                try? sendRaw(ack)
            }
        } catch {
            // Non-fatal malformed packet
        }
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel) {
        self.rfcommChannel = nil
        seqNumber = 0
        onDisconnect?()
    }
}
