import SwiftUI
import JouleCore
import JouleBluetooth

@MainActor struct CookerView: View {
    @ObservedObject var cooker: JouleController
    @ObservedObject var reminder: CookReminder
    @AppStorage("displayFahrenheit") private var fahrenheit = false
    @AppStorage("preferredTargetCelsius") private var preferredTarget = 54.5
    @AppStorage("preferredCookMinutes") private var preferredMinutes = 60
    @State private var showDetails = false
    @Environment(\.colorScheme) private var colorScheme

    private var teal: Color {
        colorScheme == .dark ? Color(red: 0.40, green: 0.80, blue: 0.72) : Color(red: 0.04, green: 0.40, blue: 0.38)
    }
    private var unit: String { fahrenheit ? "°F" : "°C" }
    private var targetCelsius: Double { min(Double(cooker.maximumTemperature), max(20, preferredTarget.isFinite ? preferredTarget : 54.5)) }
    private var minutes: Int { min(10_080, max(1, preferredMinutes)) }
    private func display(_ celsius: Float) -> String {
        String(format: "%.1f", fahrenheit ? Double(celsius) * 9 / 5 + 32 : Double(celsius))
    }
    private func degrees(_ celsius: Double) -> Double { fahrenheit ? celsius * 9 / 5 + 32 : celsius }
    private var temperatureRange: ClosedRange<Int> {
        Int(ceil(degrees(20) * 10))...Int(floor(degrees(min(99, Double(cooker.maximumTemperature))) * 10))
    }
    private var temperatureSelection: Binding<Int> {
        Binding<Int>(get: {
            let value = Int((degrees(targetCelsius) * 10).rounded())
            let bounds = temperatureRange
            return min(bounds.upperBound, max(bounds.lowerBound, value))
        }, set: { value in
            let displayed = Double(value) / 10
            preferredTarget = fahrenheit ? (displayed - 32) * 5 / 9 : displayed
        })
    }
    private var hoursSelection: Binding<Int> {
        Binding(get: { minutes / 60 }, set: { hours in
            preferredMinutes = min(10_080, max(1, hours * 60 + (hours == 168 ? 0 : minutes % 60)))
        })
    }
    private var minutesSelection: Binding<Int> {
        Binding(get: { minutes % 60 }, set: { value in preferredMinutes = max(1, minutes / 60 * 60 + value) })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard
                    connectionCard
                    settingsCard
                    Text("Timer starts with heating. Alerts when time is up; Joule holds temperature until Stop.")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    if let message = reminder.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Offline Joule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showDetails = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Details and temperature units")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
            .sheet(isPresented: $showDetails) { details }
        }.tint(teal)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle().fill(cooker.fresh ? teal : Color.secondary).frame(width: 8, height: 8)
                Text(cooker.isAuthenticated ? (cooker.fresh ? (cooker.telemetry?.stateLabel ?? "Connected") : "Connected · waiting for a reading") : cooker.phase.rawValue)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                if cooker.isBusy { ProgressView() }
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Water").font(.caption).foregroundStyle(.secondary)
                    Text(cooker.telemetry?.bathCelsius.map { "\(display($0)) \(unit)" } ?? "—")
                        .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(cooker.fresh ? Color.primary : Color.secondary)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    if let confirmed = cooker.confirmedTarget {
                        Text("Target \(display(confirmed)) \(unit)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
                if reminder.timer?.deadline != nil, let remaining = reminder.remaining(at: cooker.clock) {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Time left").font(.caption).foregroundStyle(.secondary)
                        Text(remaining).font(.system(.title2, design: .rounded).weight(.medium)).monospacedDigit()
                    }
                }
            }
            if !cooker.fresh, let sample = cooker.telemetry {
                Text("Last reading \(sample.receivedAt.formatted(date: .omitted, time: .shortened)). Joule may still be heating.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.card()
    }

    @ViewBuilder private var connectionCard: some View {
        if cooker.phase == .needsPairing || cooker.phase == .pairing {
            VStack(alignment: .leading, spacing: 12) {
                Text(cooker.phase == .pairing ? "Press Joule’s top button once. Don’t hold it." : "Link this phone with your Joule.")
                Button(cooker.phase == .pairing ? "Waiting for button press…" : "Link with Joule") { cooker.pair() }
                    .buttonStyle(.borderedProminent).disabled(cooker.isBusy)
            }.frame(maxWidth: .infinity, alignment: .leading).card()
        } else if !cooker.isAuthenticated {
            VStack(alignment: .leading, spacing: 12) {
                Text("Keep Joule powered on nearby and close Breville+.").font(.subheadline)
                Button(cooker.phase == .scanning ? "Scanning…" : "Find my Joule") { cooker.scan() }
                    .buttonStyle(.borderedProminent)
                    .disabled(cooker.phase == .scanning || cooker.connected || cooker.phase == .connecting)
                ForEach(cooker.nearby) { device in
                    Button { cooker.connect(device.id) } label: {
                        HStack { Text(device.name); Spacer(); Image(systemName: "chevron.right") }
                    }.disabled(cooker.connected || cooker.phase == .connecting)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }

    private var settingsCard: some View {
        VStack(spacing: 0) {
            Text("Temperature").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            Picker("Target temperature", selection: temperatureSelection) {
                ForEach(temperatureRange, id: \.self) { tick in
                    Text(String(format: "%.1f %@", Double(tick) / 10, unit)).tag(tick)
                }
            }
            .pickerStyle(.wheel).frame(height: 140).clipped()
            .accessibilityLabel("Target temperature")
            Divider().padding(.bottom, 16)
            Text("Duration").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text("Hours").font(.caption).foregroundStyle(.secondary)
                    Picker("Hours", selection: hoursSelection) {
                        ForEach(0...168, id: \.self) { Text("\($0)").tag($0) }
                    }.pickerStyle(.wheel).frame(height: 125).clipped().accessibilityLabel("Duration hours")
                }.frame(maxWidth: .infinity)
                VStack(spacing: 0) {
                    Text("Minutes").font(.caption).foregroundStyle(.secondary)
                    Picker("Minutes", selection: minutesSelection) {
                        ForEach(0...(minutes / 60 == 168 ? 0 : 59), id: \.self) { Text("\($0)").tag($0) }
                    }.pickerStyle(.wheel).frame(height: 125).clipped().accessibilityLabel("Duration minutes")
                }.frame(maxWidth: .infinity)
            }
        }.disabled(cooker.isBusy).card()
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            if let error = cooker.errorMessage {
                Text(error).font(.footnote).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            } else if let reason = cooker.startUnavailableReason {
                Text(reason).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            } else if let notice = cooker.notice {
                Text(notice).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 12) {
                Button {
                    let celsius = Float(targetCelsius)
                    let duration = Double(minutes)
                    cooker.startOrUpdate(celsius: celsius) {
                        reminder.start(celsius: celsius, minutes: duration, when: .immediately)
                    }
                } label: {
                    Label(cooker.isBusy ? "Working…" : "Start", systemImage: "play.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                }.buttonStyle(.borderedProminent).disabled(!cooker.canRequestCook)
                Button { cooker.stop() } label: {
                    Label("Stop", systemImage: "stop.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                }.buttonStyle(.bordered).tint(.red).disabled(!cooker.canStop)
            }
        }.padding(.horizontal, 20).padding(.vertical, 12).background(.regularMaterial)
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
                Section("Connection") {
                    LabeledContent("State", value: cooker.phase.rawValue)
                    LabeledContent("Reading", value: cooker.fresh ? "Live" : "Waiting for fresh status")
                    if let sample = cooker.telemetry {
                        LabeledContent("Last reply", value: sample.receivedAt.formatted(date: .omitted, time: .standard))
                    }
                    Button("Refresh status") { cooker.refresh() }.disabled(!cooker.isAuthenticated || cooker.isBusy)
                    Button("Disconnect") { cooker.disconnect() }.disabled(!cooker.connected)
                    if let error = cooker.errorMessage { Text(error).foregroundStyle(.orange) }
                }
                Section("Your cooker") {
                    LabeledContent("Name", value: cooker.identity?.name ?? "Not connected")
                    LabeledContent("Host firmware", value: cooker.identity?.hostFirmware ?? "—")
                    LabeledContent("ESP firmware", value: cooker.identity?.espFirmware ?? "—")
                }
                Section {
                    Text("Joule keeps heating when you switch apps or lock the phone. The saved timer alerts you when time is up; it never stops heating automatically.")
                    Text("Bluetooth reconnects when possible, and status refreshes when you return. Stop needs a connection to the cooker.")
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
