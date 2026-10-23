import SwiftUI
import JouleCore
import JouleBluetooth

@MainActor struct CookerView: View {
    @ObservedObject var cooker: JouleController
    @ObservedObject var reminder: CookReminder
    @AppStorage("displayFahrenheit") private var fahrenheit = false
    @AppStorage("preferredTargetCelsius") private var preferredTarget = 54.5
    @State private var target = "54.5"
    @State private var duration = "60"
    @State private var durationInHours = false
    @State private var timedCook = true
    @State private var timerStart: CookTimer.Start = .immediately
    @State private var showStart = false
    @State private var showDetails = false
    @FocusState private var editing: Bool
    @Environment(\.colorScheme) private var colorScheme
    private var teal: Color {
        colorScheme == .dark ? Color(red: 0.40, green: 0.80, blue: 0.72) : Color(red: 0.04, green: 0.40, blue: 0.38)
    }
    private var softTeal: Color {
        colorScheme == .dark ? Color(red: 0.06, green: 0.22, blue: 0.20) : Color(red: 0.88, green: 0.95, blue: 0.92)
    }

    private var unit: String { fahrenheit ? "°F" : "°C" }
    private func display(_ celsius: Float) -> String {
        String(format: "%.1f", fahrenheit ? Double(celsius) * 9 / 5 + 32 : Double(celsius))
    }
    private var requestedCelsius: Float? {
        guard let value = Float(target.replacingOccurrences(of: ",", with: ".")), value.isFinite else { return nil }
        let celsius = fahrenheit ? (value - 32) * 5 / 9 : value
        return celsius >= 20 && celsius <= min(99, cooker.maximumTemperature) ? celsius : nil
    }
    private var durationMinutes: Double? {
        guard let value = Double(duration.replacingOccurrences(of: ",", with: ".")), value.isFinite else { return nil }
        let minutes = value * (durationInHours ? 60 : 1)
        return (1...10_080).contains(minutes) ? minutes : nil
    }
    private var running: Bool { cooker.telemetry?.isActive == true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    temperatureCard
                    connectionCard
                    if cooker.isAuthenticated { controls }
                    if (cooker.isAuthenticated && running) || reminder.timer != nil { reminderCard }
                    if let error = cooker.errorMessage { messageCard(error, icon: "exclamationmark.circle", color: .orange) }
                    if let notice = cooker.notice { messageCard(notice, icon: "checkmark.circle", color: teal) }
                    Text("Direct Bluetooth. No account. No cloud.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.top, 2)
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showDetails = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Cooker details and units")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer(); Button("Done") { editing = false }
                }
            }
            .onAppear { target = display(Float(preferredTarget)) }
            .onChange(of: fahrenheit) { _ in target = display(Float(preferredTarget)) }
            .confirmationDialog("Start heating to \(target) \(unit)?", isPresented: $showStart, titleVisibility: .visible) {
                Button("Start heating") {
                    guard let value = requestedCelsius else { return }
                    let minutes = timedCook ? durationMinutes : nil
                    guard !timedCook || minutes != nil else { return }
                    let start = timerStart
                    preferredTarget = Double(value)
                    cooker.start(celsius: value) {
                        if let minutes { reminder.start(celsius: value, minutes: minutes, when: start) }
                        else { reminder.cancel() }
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Check that Joule is upright in water within its marked limits. \(timedCook ? "The timer will alert you when finished. " : "")Joule will hold temperature until you stop it.")
            }
            .sheet(isPresented: $showDetails) { details }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text("OFFLINE JOULE").font(.caption.weight(.semibold)).tracking(2).foregroundStyle(teal)
                Text("Water, precisely.").font(.system(.largeTitle, design: .rounded).weight(.semibold))
            }
            Spacer(minLength: 0)
        }.padding(.bottom, 4)
    }

    private var temperatureCard: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Label(cooker.identity?.name ?? "Your cooker", systemImage: "water.waves")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Circle().fill(cooker.fresh ? teal : Color.secondary.opacity(0.4)).frame(width: 7, height: 7)
                Text(cooker.fresh ? "Live" : cooker.connected ? "Waiting" : "Offline")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(cooker.telemetry?.bathCelsius.map { display($0) } ?? "—")
                    .font(.system(size: 72, weight: .medium, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(unit).font(.title.weight(.regular)).foregroundStyle(.secondary)
            }
            .foregroundStyle(cooker.fresh ? Color.primary : Color.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water temperature")
            .accessibilityValue(cooker.telemetry?.bathCelsius.map { "\(display($0)) \(unit)\(cooker.fresh ? "" : ", last known reading")" } ?? "No reading")
            Divider()
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("COOKER STATE").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(cooker.fresh ? (cooker.telemetry?.stateLabel ?? "Unknown") : "Not verified")
                        .font(.headline)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Text("CONFIRMED TARGET").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(cooker.confirmedTarget.map { "\(display($0)) \(unit)" } ?? "—").font(.headline).monospacedDigit()
                }
            }
            if let sample = cooker.telemetry, !cooker.fresh {
                Text("Last reading \(sample.receivedAt.formatted(date: .omitted, time: .standard)). The cooker may still be running.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(24).background(softTeal.opacity(0.65), in: RoundedRectangle(cornerRadius: 26))
    }

    @ViewBuilder private var connectionCard: some View {
        if cooker.phase == .needsPairing || cooker.phase == .pairing {
            VStack(alignment: .leading, spacing: 14) {
                Label("Link this phone", systemImage: "hand.tap").font(.headline)
                Text(cooker.phase == .pairing ? "Press the top button on Joule once. Don’t hold it down." : "Link locally with the button on top of your cooker. You only need to do this once for this phone.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button(cooker.phase == .pairing ? "Waiting for button press…" : "Link with Joule") { cooker.pair() }
                    .buttonStyle(.borderedProminent).disabled(cooker.isBusy)
            }.card()
        } else if !cooker.isAuthenticated {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(cooker.phase.rawValue, systemImage: "antenna.radiowaves.left.and.right").font(.headline)
                    Spacer()
                    if [.connecting, .discovering, .authenticating, .synchronizing].contains(cooker.phase) { ProgressView() }
                }
                Text("Keep Joule powered on nearby. Close Breville+ so this phone can connect.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button(cooker.phase == .scanning ? "Scanning…" : "Find my Joule") { cooker.scan() }
                    .buttonStyle(.borderedProminent).disabled(cooker.phase == .scanning)
                ForEach(cooker.nearby) { device in
                    Button { cooker.connect(device.id) } label: {
                        HStack { Image(systemName: "water.waves"); Text(device.name); Spacer(); Image(systemName: "chevron.right") }
                            .padding(.vertical, 8)
                    }
                }
            }.card()
        } else if !cooker.fresh || cooker.controlUncertain {
            VStack(alignment: .leading, spacing: 10) {
                Label(cooker.controlUncertain ? "Check the cooker’s current state" : "Waiting for fresh status", systemImage: "arrow.clockwise")
                    .font(.headline)
                Text("A lost reply doesn’t tell us whether a command was applied. Refresh before starting again.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Refresh status") { cooker.refresh() }.disabled(cooker.isBusy)
            }.card()
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Set the water temperature").font(.headline)
                Spacer()
                if cooker.isBusy { ProgressView() }
            }
            HStack(alignment: .firstTextBaseline) {
                TextField("Temperature", text: $target)
                    .font(.system(size: 38, weight: .medium, design: .rounded)).monospacedDigit()
                    .keyboardType(.decimalPad).focused($editing)
                    .accessibilityLabel("Target temperature")
                Text(unit).font(.title2).foregroundStyle(.secondary)
            }
            Text("Range: \(display(20))–\(display(cooker.maximumTemperature)) \(unit)")
                .font(.caption).foregroundStyle(.secondary)
            if !running {
                Toggle("Cooking timer", isOn: $timedCook)
                if timedCook { durationControls }
            }
            Button {
                editing = false
                guard let value = requestedCelsius else { return }
                if running { preferredTarget = Double(value); cooker.update(celsius: value) }
                else { showStart = true }
            } label: {
                Label(running ? "Change target" : "Start heating", systemImage: running ? "thermometer.medium" : "play.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!cooker.canControl || cooker.isBusy || requestedCelsius == nil || (!running && timedCook && durationMinutes == nil))
            Button { editing = false; cooker.stop() } label: {
                Label("Stop cooker", systemImage: "stop.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
            }
            .buttonStyle(.bordered).tint(.red).disabled(!cooker.canStop)
            Text("Stop is confirmed only after the cooker replies and reports zero heater and motor output.")
                .font(.caption).foregroundStyle(.secondary)
        }.card()
    }

    private var durationControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("For")
                TextField("Duration", text: $duration).keyboardType(.decimalPad).focused($editing)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 95)
                    .accessibilityLabel("Cooking duration")
                Picker("Duration unit", selection: $durationInHours) {
                    Text("Minutes").tag(false)
                    Text("Hours").tag(true)
                }.pickerStyle(.segmented)
            }
            Picker("Start timer", selection: $timerStart) {
                Text("At target temperature").tag(CookTimer.Start.atTemperature)
                Text("When heating starts").tag(CookTimer.Start.immediately)
                Text("When I add food").tag(CookTimer.Start.foodAdded)
            }
            if timerStart == .atTemperature {
                Text("Keep the app open and connected during preheating so it can detect the target. Once counting down, the alert works with the app closed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("When finished: alert and keep holding temperature.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var reminderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Cooking timer", systemImage: "timer").font(.headline)
            if let remaining = reminder.remaining(at: cooker.clock) {
                Text(remaining).font(.system(.title, design: .rounded).monospacedDigit())
                if let timer = reminder.timer {
                    Text("\(display(timer.targetCelsius)) \(unit) · \(timer.duration / 60, specifier: "%.0f") minutes")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if reminder.timer?.start == .foodAdded && reminder.timer?.deadline == nil {
                    Button("Food added — start countdown") { reminder.foodAdded() }
                        .disabled(!running || !cooker.fresh)
                }
                Button("Cancel timer", role: .cancel) { reminder.cancel() }
            } else {
                durationControls
                Button("Set timer for current cook") {
                    editing = false
                    guard let minutes = durationMinutes, let target = cooker.confirmedTarget else { return }
                    reminder.start(celsius: target, minutes: minutes, when: timerStart)
                }.disabled(!running || !cooker.fresh || cooker.confirmedTarget == nil || durationMinutes == nil)
            }
            Text("The timer alerts you; it doesn’t stop heating. Cancel timer leaves the cooker running.")
                .font(.footnote).foregroundStyle(.secondary)
            if let timer = reminder.timer, timer.deadline == nil, timer.start == .atTemperature {
                Text("Waiting to observe the target over Bluetooth. Keep the app open and connected; a missed crossing starts the timer when the target is next observed.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let message = reminder.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
        }.card()
    }

    private func messageCard(_ text: String, icon: String, color: Color) -> some View {
        Label { Text(text).font(.subheadline) } icon: { Image(systemName: icon).foregroundStyle(color) }
            .frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private var details: some View {
        NavigationStack {
            Form {
                Section("Temperature units") {
                    Picker("Display", selection: $fahrenheit) {
                        Text("Celsius · °C").tag(false)
                        Text("Fahrenheit · °F").tag(true)
                    }.pickerStyle(.segmented)
                }
                Section("Your cooker") {
                    LabeledContent("Connection", value: cooker.phase.rawValue)
                    LabeledContent("Name", value: cooker.identity?.name ?? "Not connected")
                    LabeledContent("Hardware", value: cooker.identity?.hardware ?? "—")
                    LabeledContent("Host firmware", value: cooker.identity?.hostFirmware ?? "—")
                    LabeledContent("ESP firmware", value: cooker.identity?.espFirmware ?? "—")
                    if let event = cooker.recentEvent?.label {
                        LabeledContent("Recent event", value: event)
                        Text("This is a recorded event, not necessarily a current fault.").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Refresh status") { cooker.refresh() }.disabled(!cooker.isAuthenticated || cooker.isBusy)
                    Button("Disconnect Bluetooth") { cooker.disconnect(); showDetails = false }.disabled(!cooker.connected)
                }
                Section {
                    Text("Offline Joule talks directly to your cooker over Bluetooth. Pairing stays on this phone. There is no account or server.")
                    Text("Disconnecting the app does not stop the cooker. Use Stop cooker when you want heating to end.")
                }
            }
            .navigationTitle("Details")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showDetails = false } } }
        }
    }
}

private extension View {
    func card() -> some View {
        padding(20).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}
