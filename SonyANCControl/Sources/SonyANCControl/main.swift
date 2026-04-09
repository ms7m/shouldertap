import Foundation
import IOBluetooth
import SonyHeadphones

func printUsage() {
    print("""
    Usage:
      SonyANCControl list
      SonyANCControl noise-cancel
      SonyANCControl transparency
      SonyANCControl off
    """)
}

func run() {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let command = args.first else {
        printUsage()
        exit(0)
    }

    let btManager = SonyBluetoothManager()

    if command == "list" {
        let devices = btManager.findSonyHeadphones(connectedOnly: true)
        if devices.isEmpty {
            print("No Sony headphones currently connected.")
        } else {
            for d in devices { print("\(d.name) [\(d.address)]") }
        }
        exit(0)
    }

    let verbose = args.contains("--verbose")

    let mode: AudioMode
    switch command {
    case "noise-cancel": mode = .noiseCancelling
    case "transparency": mode = .transparency(level: 19)
    case "off":          mode = .off
    default:
        fputs("Unknown command: \(command)\n", stderr)
        printUsage()
        exit(1)
    }

    let found = btManager.findSonyHeadphones()
    guard let target = found.first else {
        fputs("No Sony headphones found.\n", stderr)
        exit(1)
    }

    // CLI uses connect-on-demand (~520ms total).
    // For persistent ~100ms switching, use SonyHeadphonesController in the Mac app.
    let connection = SonyRFCOMMConnection()
    connection.verbose = verbose
    do {
        let t0 = Date()
        try connection.connect(to: target.device)
        let t1 = Date()
        try connection.setAudioMode(mode)
        let t2 = Date()
        connection.disconnect()
        if verbose {
            fputs("[time] connect=\(Int(t1.timeIntervalSince(t0)*1000))ms cmd=\(Int(t2.timeIntervalSince(t1)*1000))ms\n", stderr)
        }
        switch mode {
        case .noiseCancelling:        print("Noise cancelling on")
        case .transparency(let lvl):  print("Transparency on (level \(lvl))")
        case .off:                    print("Off")
        }
    } catch {
        fputs("Error: \(error.localizedDescription)\n", stderr)
        connection.disconnect()
        exit(1)
    }
}

run()
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0))
