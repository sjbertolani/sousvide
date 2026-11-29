import Foundation
import Combine
import CoreBluetooth
import JouleCore
#if os(iOS)
import UIKit
#endif

public enum ConnectionPhase: String {
    case starting = "Starting Bluetooth"
    case bluetoothOff = "Bluetooth unavailable", disconnected = "Disconnected"
    case scanning = "Looking for your Joule", connecting = "Connecting"
    case discovering = "Checking cooker", authenticating = "Authorizing locally"
    case needsPairing = "Ready to link", pairing = "Press the top button once"
    case synchronizing = "Reading status", ready = "Connected"
}

public struct NearbyJoule: Identifiable {
    public let id: UUID
    public let name: String
    public let rssi: Int
}

public enum ConnectionError: Error, LocalizedError {
    case unavailable(String), disconnected, timeout, tooLarge, busy, stale, stopUnconfirmed
    public var errorDescription: String? {
        switch self {
        case .unavailable(let message): return message
        case .disconnected: return "Bluetooth disconnected. The cooker may still be running."
        case .timeout: return "The cooker did not confirm the request. Refresh its status before retrying."
        case .tooLarge: return "This Bluetooth connection cannot send the required message."
        case .busy: return "Wait for the current request to finish."
        case .stale: return "Fresh cooker status is required. Try refreshing or reconnecting."
        case .stopUnconfirmed: return "Stop is not confirmed. Check the cooker; disconnect power if it must stop now."
        }
    }
}

@MainActor public final class JouleController: NSObject, ObservableObject {
    public static let service = CBUUID(string: "700b4321-9836-4383-a2b2-31a9098d1473")
    private static let writeID = CBUUID(string: "700b4322-9836-4383-a2b2-31a9098d1473")
    private static let readID = CBUUID(string: "700b4323-9836-4383-a2b2-31a9098d1473")
    private static let notifyID = CBUUID(string: "700b4325-9836-4383-a2b2-31a9098d1473")

    @Published public private(set) var phase: ConnectionPhase = .starting
    @Published public private(set) var nearby: [NearbyJoule] = []
    @Published public private(set) var identity: Identity?
    @Published public private(set) var telemetry: Telemetry?
    @Published public private(set) var confirmedTarget: Float?
    @Published public private(set) var maximumTemperature: Float = 90
    @Published public private(set) var recentEvent: RecentEvent?
    @Published public private(set) var isAuthenticated = false
    @Published public private(set) var isBusy = false
    @Published public private(set) var controlUncertain = false
    @Published public private(set) var lastConfirmedStop: Date?
    @Published public private(set) var clock = Date()
    @Published public var errorMessage: String?
    @Published public private(set) var notice: String?

    public var connected: Bool { peripheral?.state == .connected }
    public var deviceID: UUID? { peripheral?.identifier }
    public var fresh: Bool { connected && sampleGeneration == generation && telemetry?.isFresh() == true }
    public var canControl: Bool { phase == .ready && isAuthenticated && fresh && telemetry?.errorCode == 0 && !controlUncertain }
    public var canStop: Bool { connected && isAuthenticated }
    // Cached freshness is not a UI lock: Start obtains and validates its own new sample.
    public var canRequestCook: Bool { connected && isAuthenticated && !isBusy && phase != .synchronizing }
    public var startUnavailableReason: String? {
        if !connected { return "Connect to your Joule to start." }
        if !isAuthenticated { return "Link this phone to your Joule first." }
        if isBusy || phase == .synchronizing { return "Checking the cooker…" }
        return nil
    }

    private let store: PairingKeyStore
    private let defaults: UserDefaults
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var discovered: [UUID: CBPeripheral] = [:]
    private var writeChar: CBCharacteristic?
    private var readChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var readInFlight = false
    private var readAgain = false
    private var timer: Timer?
    private var lastKeepalive = Date.distantPast
    private var connectionDeadline: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?
    private var operationTask: Task<Void, Never>?
    private var operationID: UUID?
    private var generation = UUID()
    private var sampleGeneration: UUID?
    private var latestStreamSample: Telemetry?
    private var reconnectEnabled = true
    private var restoreOnLaunch: Bool
    private var writeQueue: [(handle: UInt32, bytes: Data)] = []
    private var writing: (handle: UInt32, bytes: Data)?
    private var nextHandle = UInt32.random(in: 1 ... UInt32.max - 1)

    private final class Pending {
        let expected: Int
        let continuation: CheckedContinuation<[WireField], Error>
        var acknowledged = false
        var response: [WireField]?
        var timeout: Task<Void, Never>?
        init(expected: Int, continuation: CheckedContinuation<[WireField], Error>) {
            self.expected = expected; self.continuation = continuation
        }
    }
    private var pending: [UInt32: Pending] = [:]

    public init(store: PairingKeyStore? = nil, defaults: UserDefaults = .standard, restoreOnLaunch: Bool = true) {
        self.store = store ?? KeychainKeyStore()
        self.defaults = defaults
        self.restoreOnLaunch = restoreOnLaunch
        super.init()
        var options: [String: Any] = [CBCentralManagerOptionShowPowerAlertKey: true]
        #if os(iOS)
        options[CBCentralManagerOptionRestoreIdentifierKey] = "OfflineJoule.central"
        #endif
        central = CBCentralManager(delegate: self, queue: .main, options: options)
        let pulse = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer = pulse
        RunLoop.main.add(pulse, forMode: .common)
    }

    private func tick() {
        clock = Date()
        guard connected, isAuthenticated else { return }
        requestRead()
        keepConnectionAlive()
    }

    private func keepConnectionAlive() {
        guard connected, isAuthenticated else { return }
        let now = Date()
        if now.timeIntervalSince(lastKeepalive) >= 3 {
            let handle = allocateHandle()
            if let bytes = try? Command.keepAlive.encode(handle: handle), writeQueue.count < 4 {
                lastKeepalive = now
                writeQueue.append((handle, bytes)); drainWrites()
            }
        }
    }

    public func resume() {
        clock = Date()
        guard central.state == .poweredOn else { return }
        if connected, isAuthenticated, !isBusy, setupTask == nil { refresh() }
        else if reconnectEnabled, peripheral == nil || peripheral?.state == .disconnected,
                let saved = defaults.string(forKey: "lastJouleID"), let identifier = UUID(uuidString: saved) {
            connect(identifier)
        }
    }

    public func scan() {
        guard central.state == .poweredOn else { errorMessage = "Enable Bluetooth and allow access in Settings."; return }
        guard peripheral == nil || peripheral?.state == .disconnected else {
            errorMessage = "Disconnect from the current cooker before scanning again."; return
        }
        nearby = []; discovered = [:]; phase = .scanning; errorMessage = nil
        central.scanForPeripherals(withServices: [Self.service], options: nil)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, self.phase == .scanning else { return }
            self.central.stopScan(); self.phase = .disconnected
            if self.nearby.isEmpty { self.notice = "No Joule found. Keep it powered on nearby and close other cooker apps." }
        }
    }

    public func connect(_ identifier: UUID) {
        guard central.state == .poweredOn else { errorMessage = "Bluetooth is not available."; return }
        guard peripheral == nil || peripheral?.state == .disconnected else {
            errorMessage = "Wait for the current connection to close before connecting again."; return
        }
        let candidate = discovered[identifier] ?? central.retrievePeripherals(withIdentifiers: [identifier]).first
        guard let candidate else { errorMessage = "Scan for the cooker again."; return }
        central.stopScan()
        reconnectEnabled = true
        peripheral = candidate; candidate.delegate = self
        generation = UUID(); identity = nil; telemetry = nil; confirmedTarget = nil
        isAuthenticated = false; errorMessage = nil; notice = nil
        phase = .connecting
        defaults.set(identifier.uuidString, forKey: "lastJouleID")
        central.connect(candidate, options: nil)
        let epoch = generation
        connectionDeadline?.cancel()
        connectionDeadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard let self, !Task.isCancelled, self.generation == epoch, self.phase == .connecting else { return }
            self.errorMessage = "Connection timed out. Close Breville+ and try again."
            self.reconnectEnabled = false; self.central.cancelPeripheralConnection(candidate)
        }
    }

    public func disconnect() {
        reconnectEnabled = false; central.stopScan()
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        else { phase = .disconnected }
    }

    public func pair() {
        perform {
            guard let identifier = self.deviceID, self.connected else { throw ConnectionError.disconnected }
            self.phase = .pairing
            do {
                let reply = try await self.send(.pair, timeout: 65)
                try Envelope.requireSuccess(reply, resultField: 2)
                guard let key = try reply.data(1), !key.isEmpty else { throw ProtocolError.malformed("pairing returned no key") }
                try self.store.save(key, for: identifier)
                self.phase = .authenticating
                try Envelope.requireSuccess(try await self.send(.authenticate(key)))
                self.isAuthenticated = true
                try await self.synchronize()
                self.notice = "Linked locally. This phone will remember your cooker."
            } catch {
                if self.connected { _ = try? await self.send(.cancelPair, timeout: 2) }
                self.phase = self.isAuthenticated ? .ready : .needsPairing
                throw error
            }
        }
    }

    public func refresh() {
        perform {
            guard self.isAuthenticated else { throw ConnectionError.disconnected }
            try await self.synchronize()
        }
    }

    public func start(celsius: Float, onConfirmed: (@MainActor () -> Void)? = nil) {
        perform {
            try self.validateTemperature(celsius)
            let sample = try await self.freshSample()
            try sample.requireControllable()
            guard !sample.isActive, sample.outputsAreZero else { throw ConnectionError.unavailable("The cooker is already running. Use Change target instead.") }
            self.controlUncertain = true
            try Envelope.requireSuccess(try await self.send(.start(celsius: celsius, feed: sample.feedID!, sequence: sample.sequence!)))
            try await self.readProgram()
            guard let target = self.confirmedTarget, abs(target - celsius) < 0.01 else { throw ConnectionError.stale }
            self.controlUncertain = false; self.notice = "Heating program confirmed by the cooker."
            onConfirmed?()
        }
    }

    public func startOrUpdate(celsius: Float, onConfirmed: @escaping @MainActor () -> Void) {
        perform {
            try self.validateTemperature(celsius)
            let sample = try await self.freshSample()
            let command = try Command.manualCook(celsius: celsius, sample: sample)
            self.controlUncertain = true
            try Envelope.requireSuccess(try await self.send(command))
            try await self.readProgram()
            guard let target = self.confirmedTarget, abs(target - celsius) < 0.01 else { throw ConnectionError.stale }
            self.controlUncertain = false
            self.notice = "\(sample.isActive ? "Temperature update" : "Heating") confirmed by Joule."
            onConfirmed()
        }
    }

    public func update(celsius: Float) {
        perform {
            try self.validateTemperature(celsius)
            let sample = try await self.freshSample(); try sample.requireControllable()
            guard sample.isActive else { throw ConnectionError.unavailable("Start a heating program first.") }
            self.controlUncertain = true
            try Envelope.requireSuccess(try await self.send(.update(celsius: celsius)))
            try await self.readProgram()
            guard let target = self.confirmedTarget, abs(target - celsius) < 0.01 else { throw ConnectionError.stale }
            self.controlUncertain = false; self.notice = "New target confirmed by the cooker."
        }
    }

    public func stop() {
        perform(priority: true) {
            guard self.canStop else { throw ConnectionError.stopUnconfirmed }
            self.controlUncertain = true
            let before = Date()
            do {
                let reply = try await self.send(.stop(feed: self.telemetry?.feedID, sequence: self.telemetry?.sequence))
                try Envelope.requireSuccess(reply)
            } catch ProtocolError.deviceResult(let result) where result == 8 {
                // INVALID_STATE is the measured idle-stop behavior, not proof of stopping.
            }
            let sample = try await self.freshSample(after: before)
            guard sample.outputsAreZero, !sample.isActive else { throw ConnectionError.stopUnconfirmed }
            self.confirmedTarget = nil; self.controlUncertain = false
            self.lastConfirmedStop = Date(); self.notice = "Stopped. Heater and motor outputs are zero."
        }
    }

    private func validateTemperature(_ celsius: Float) throws {
        guard celsius.isFinite, celsius >= 20, celsius <= min(99, maximumTemperature) else { throw ProtocolError.invalidTemperature }
    }

    private func perform(priority: Bool = false, _ operation: @escaping @MainActor () async throws -> Void) {
        if isBusy && !priority { return }
        if priority { operationTask?.cancel() }
        let identifier = UUID(); operationID = identifier
        isBusy = true; errorMessage = nil; notice = nil
        operationTask = Task { [weak self] in
            guard let self else { return }
            #if os(iOS)
            let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Confirm Joule command") { [weak self] in
                guard let self, self.operationID == identifier else { return }
                self.controlUncertain = true
                self.errorMessage = "The request was interrupted. Reopen the app to check Joule; it may still be heating."
                self.operationTask?.cancel()
            }
            defer { if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask) } }
            #endif
            defer { if self.operationID == identifier { self.isBusy = false; self.operationID = nil } }
            do { try await operation() }
            catch is CancellationError { }
            catch { if self.operationID == identifier { self.errorMessage = error.localizedDescription } }
        }
    }

    private func synchronize() async throws {
        phase = .synchronizing
        defer { if connected && isAuthenticated { phase = .ready } }
        let limit = try await send(.limits)
        try Envelope.requireSuccess(limit)
        guard let maximum = try limit.finiteFloat(2), maximum >= 20, maximum <= 100 else { throw ProtocolError.malformed("invalid temperature limit") }
        maximumTemperature = maximum
        _ = try await freshSample()
        // Historical events are informational; a failed optional query must not lock Start.
        do { recentEvent = try RecentEvent(try await send(.recentEvents)) }
        catch is CancellationError { throw CancellationError() }
        catch { recentEvent = nil }
        try await readProgram()
        controlUncertain = false
    }

    private func freshSample(after date: Date = Date()) async throws -> Telemetry {
        guard connected, isAuthenticated else { throw ConnectionError.disconnected }
        try Envelope.requireSuccess(try await send(.beginFeed))
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            try Task.checkCancellation()
            if let telemetry, telemetry.receivedAt >= date, telemetry.isFresh() { return telemetry }
            requestRead(); try await Task.sleep(nanoseconds: 150_000_000)
        }
        throw ConnectionError.stale
    }

    private func readProgram() async throws {
        guard let sample = telemetry, let feed = sample.feedID else { throw ConnectionError.stale }
        do {
            let program = try ProgramDescription(try await send(.describe(feed: feed)))
            confirmedTarget = program.targetCelsius
        } catch ProtocolError.deviceResult(let code) where code == 8 && sample.outputsAreZero {
            confirmedTarget = nil
        }
    }

    private func prepare() {
        guard setupTask == nil else { return }
        let epoch = generation
        setupTask = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == epoch { self.setupTask = nil } }
            do {
                try await Task.sleep(nanoseconds: 500_000_000)
                self.requestRead()
                self.identity = try Identity(try await self.send(.identify))
                guard let identifier = self.deviceID else { throw ConnectionError.disconnected }
                if let key = try self.store.load(for: identifier) {
                    self.phase = .authenticating
                    do { try Envelope.requireSuccess(try await self.send(.authenticate(key))) }
                    catch ProtocolError.deviceResult {
                        self.phase = .needsPairing
                        self.errorMessage = "The saved key was rejected. Link this phone again with the top button."
                        return
                    }
                    self.isAuthenticated = true
                    try await self.synchronize()
                } else { self.phase = .needsPairing }
            } catch is CancellationError { }
            catch {
                guard self.generation == epoch else { return }
                self.errorMessage = error.localizedDescription
                if self.connected { self.phase = self.isAuthenticated ? .ready : .needsPairing }
            }
        }
    }

    private func allocateHandle() -> UInt32 {
        nextHandle = nextHandle == UInt32.max ? 1 : nextHandle + 1
        return nextHandle
    }

    private func send(_ command: Command, timeout: TimeInterval = 8) async throws -> [WireField] {
        guard connected, writeChar != nil, let expected = command.replyField else { throw ConnectionError.disconnected }
        let handle = allocateHandle()
        let bytes = try command.encode(handle: handle)
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                enqueue(handle: handle, bytes: bytes, expected: expected, timeout: timeout, continuation: continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.fail(handle, CancellationError()) }
        }
    }

    private func enqueue(handle: UInt32, bytes: Data, expected: Int, timeout: TimeInterval,
                         continuation: CheckedContinuation<[WireField], Error>) {
        let item = Pending(expected: expected, continuation: continuation)
        pending[handle] = item
        item.timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.fail(handle, ConnectionError.timeout)
        }
        writeQueue.append((handle, bytes)); drainWrites()
    }

    private func fail(_ handle: UInt32, _ error: Error) {
        guard let item = pending.removeValue(forKey: handle) else { return }
        item.timeout?.cancel(); writeQueue.removeAll { $0.handle == handle }
        item.continuation.resume(throwing: error)
    }

    private func complete(_ handle: UInt32) {
        guard let item = pending[handle], item.acknowledged, let response = item.response else { return }
        pending.removeValue(forKey: handle); item.timeout?.cancel()
        item.continuation.resume(returning: response)
    }

    private func drainWrites() {
        guard writing == nil, let peripheral, peripheral.state == .connected, let writeChar, !writeQueue.isEmpty else { return }
        let item = writeQueue.removeFirst()
        guard item.bytes.count <= peripheral.maximumWriteValueLength(for: .withResponse) else {
            fail(item.handle, ConnectionError.tooLarge); drainWrites(); return
        }
        writing = item
        peripheral.writeValue(item.bytes, for: writeChar, type: .withResponse)
    }

    private func requestRead() {
        guard let peripheral, peripheral.state == .connected, let readChar else { return }
        guard !readInFlight else { readAgain = true; return }
        readInFlight = true; peripheral.readValue(for: readChar)
    }

    private func resetConnection() {
        generation = UUID(); connectionDeadline?.cancel(); setupTask?.cancel(); setupTask = nil
        operationTask?.cancel()
        for handle in Array(pending.keys) { fail(handle, ConnectionError.disconnected) }
        writeQueue = []; writing = nil; readInFlight = false; readAgain = false
        writeChar = nil; readChar = nil; notifyChar = nil; isAuthenticated = false
        lastKeepalive = .distantPast
        sampleGeneration = nil; latestStreamSample = nil
        phase = .disconnected
        // Preserve last measured values, with their old timestamps; never infer stopped.
    }
}

extension JouleController: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            resetConnection(); phase = [.unknown, .resetting].contains(central.state) ? .starting : .bluetoothOff
            if central.state == .unauthorized { errorMessage = "Allow Bluetooth access for Offline Joule in Settings." }
            return
        }
        // Restored connections take priority over the ordinary launch reconnect path.
        if let peripheral, peripheral.state == .connected || peripheral.state == .connecting {
            if peripheral.state == .connecting { phase = .connecting }
            return
        }
        phase = .disconnected
        if restoreOnLaunch || (peripheral != nil && reconnectEnabled),
           let saved = defaults.string(forKey: "lastJouleID"), let identifier = UUID(uuidString: saved) {
            restoreOnLaunch = false; connect(identifier)
        }
    }
    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        discovered[peripheral.identifier] = peripheral
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "Joule"
        nearby.removeAll { $0.id == peripheral.identifier }
        nearby.append(NearbyJoule(id: peripheral.identifier, name: name, rssi: RSSI.intValue))
        nearby.sort { $0.rssi > $1.rssi }
    }
    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral == self.peripheral else { return }
        connectionDeadline?.cancel(); peripheral.delegate = self
        phase = .discovering; peripheral.discoverServices([Self.service])
    }
    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral else { return }
        resetConnection(); errorMessage = error?.localizedDescription ?? "Could not connect to the cooker."
    }
    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral else { return }
        let shouldReconnect = reconnectEnabled
        resetConnection()
        if error != nil { errorMessage = ConnectionError.disconnected.localizedDescription }
        if shouldReconnect, central.state == .poweredOn {
            phase = .connecting; central.connect(peripheral, options: nil)
        }
    }
    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first else { return }
        peripheral = restored; restored.delegate = self
        restoreOnLaunch = false; reconnectEnabled = true
        defaults.set(restored.identifier.uuidString, forKey: "lastJouleID")
        if restored.state == .connected { phase = .discovering; restored.discoverServices([Self.service]) }
        else if restored.state == .connecting { phase = .connecting }
        else if central.state == .poweredOn { connect(restored.identifier) }
    }
}

extension JouleController: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == self.peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            errorMessage = error?.localizedDescription ?? "This device does not expose the supported Joule service."
            reconnectEnabled = false; central.cancelPeripheralConnection(peripheral); return
        }
        peripheral.discoverCharacteristics([Self.writeID, Self.readID, Self.notifyID], for: service)
    }
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral == self.peripheral else { return }
        writeChar = service.characteristics?.first { $0.uuid == Self.writeID && $0.properties.contains(.write) }
        readChar = service.characteristics?.first { $0.uuid == Self.readID && $0.properties.contains(.read) }
        notifyChar = service.characteristics?.first { $0.uuid == Self.notifyID && $0.properties.contains(.notify) }
        guard error == nil, writeChar != nil, readChar != nil, let notifyChar else {
            errorMessage = "The required Bluetooth characteristics are unavailable."
            reconnectEnabled = false; central.cancelPeripheralConnection(peripheral); return
        }
        if notifyChar.isNotifying { prepare() }
        else { peripheral.setNotifyValue(true, for: notifyChar) }
    }
    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral, characteristic.uuid == Self.notifyID else { return }
        guard error == nil, characteristic.isNotifying else { errorMessage = "Unable to subscribe to cooker status."; return }
        prepare()
    }
    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral, characteristic.uuid == Self.writeID, let item = writing else { return }
        writing = nil
        if let error { fail(item.handle, error) }
        else { pending[item.handle]?.acknowledged = true; complete(item.handle) }
        drainWrites()
    }
    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral else { return }
        if characteristic.uuid == Self.notifyID {
            if error == nil { keepConnectionAlive(); requestRead() }
            return
        }
        guard characteristic.uuid == Self.readID else { return }
        readInFlight = false
        // Notifications/read replies wake iOS in the background; do not depend on a timer there.
        keepConnectionAlive()
        defer { if readAgain { readAgain = false; requestRead() } }
        guard error == nil, let bytes = characteristic.value, !bytes.isEmpty else { return }
        do {
            let message = try Envelope(bytes)
            if let fields = try message.payload(90) {
                let sample = try Telemetry(fields)
                if sample.advances(latestStreamSample) {
                    latestStreamSample = sample; telemetry = sample
                    sampleGeneration = generation; clock = Date()
                }
            }
            if let handle = message.handle, let item = pending[handle], let response = try message.payload(item.expected) {
                item.response = response; complete(handle)
            }
        } catch { errorMessage = error.localizedDescription }
    }
}
