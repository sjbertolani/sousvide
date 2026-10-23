import Foundation
import JouleCore
import JouleBluetooth

// This executable exposes status only. There is no start/update/stop CLI route.
@main struct JouleProbe {
    @MainActor static func main() async {
        let args = CommandLine.arguments
        func option(_ name: String) -> String? {
            guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
            return args[index + 1]
        }
        guard let rawID = option("--device"), let identifier = UUID(uuidString: rawID),
              let path = option("--key-file") else {
            print("Usage: joule-probe --device <UUID> --key-file <private research key JSON>\nStatus-only native Swift Bluetooth validation; never sends heating commands.")
            return
        }
        do {
            let object = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as? [String: Any]
            guard let storedID = object?["device_identifier"] as? String, UUID(uuidString: storedID) == identifier,
                  let hex = object?["secret_key_hex"] as? String, !hex.isEmpty, hex.count % 2 == 0 else {
                throw ConnectionError.unavailable("Invalid key file or device mismatch.")
            }
            var key = Data()
            var index = hex.startIndex
            while index < hex.endIndex {
                let next = hex.index(index, offsetBy: 2)
                guard let byte = UInt8(hex[index..<next], radix: 16) else { throw ConnectionError.unavailable("Invalid key encoding.") }
                key.append(byte); index = next
            }
            let store = MemoryKeyStore(keys: [identifier: key])
            let defaults = UserDefaults(suiteName: "OfflineJoule.NativeProbe")!
            let controller = JouleController(store: store, defaults: defaults, restoreOnLaunch: false)
            var connected = false
            let deadline = Date().addingTimeInterval(40)
            while Date() < deadline {
                if !connected, controller.phase == .disconnected {
                    connected = true; controller.connect(identifier)
                }
                if controller.phase == .ready, controller.fresh, let sample = controller.telemetry {
                    print("Native Swift/Core Bluetooth status succeeded.")
                    print("Host firmware: \(controller.identity?.hostFirmware ?? "unknown")")
                    print("Bath: \(sample.bathCelsius.map { String(format: "%.2f C", $0) } ?? "unknown")")
                    print("State: \(sample.stateLabel); motor: \(sample.motorRPM.map(String.init) ?? "unknown") RPM; heater: \(sample.heaterPWM.map { String($0) } ?? "unknown")")
                    print("Authenticated: \(controller.isAuthenticated). No heating commands sent.")
                    controller.disconnect()
                    return
                }
                if let error = controller.errorMessage { throw ConnectionError.unavailable(error) }
                try await Task.sleep(nanoseconds: 200_000_000)
            }
            controller.disconnect()
            throw ConnectionError.timeout
        } catch {
            fputs("Native probe failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
