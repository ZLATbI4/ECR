import ServiceManagement
import SwiftUI

struct Preferences: View {
  @Environment(Monitor.self) private var model
  @State private var login = SMAppService.mainApp.status == .enabled
  var body: some View {
    @Bindable var m = model
    VStack(alignment: .leading, spacing: 8) {
      Text("Appearance").font(.headline)
      HStack {
        Text("Tint")
        Spacer()
        ForEach(PanelTint.allCases, id: \.self) { tint in
          let selected = tint == m.options.panelTint
          Button { m.options.panelTint = tint } label: {
            Circle().fill(tint.color.gradient).frame(width: 23, height: 23)
              .overlay {
                if selected { Image(systemName: "checkmark").bold().foregroundStyle(.white) }
              }
          }
          .buttonStyle(.plain).help(tint.rawValue.capitalized)
          .accessibilityLabel(tint.rawValue.capitalized)
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      HStack {
        Text("Transparency")
        Slider(value: $m.options.transparency, in: 0...1, step: 0.05)
          .accessibilityLabel("Transparency")
        Text(m.options.transparency, format: .percent.precision(.fractionLength(0)))
          .monospacedDigit().frame(width: 38, alignment: .trailing)
      }
      Picker("Temperature", selection: $m.options.temperatureUnit) {
        Text("Celsius (°C)").tag(TemperatureUnit.celsius)
        Text("Fahrenheit (°F)").tag(TemperatureUnit.fahrenheit)
      }
      .pickerStyle(.segmented)
      Divider()
      Text("Menu Bar").font(.headline)
      ForEach(Module.allCases) { item in
        HStack {
          Toggle(
            item.rawValue,
            isOn: Binding(
              get: { model.options.enabled.contains(item) },
              set: { on in
                if on {
                  model.options.enabled.insert(item)
                } else if model.options.enabled.count > 1 {
                  model.options.enabled.remove(item)
                }
              })
          ).disabled(model.options.enabled == [item])
          Spacer()
          Button("Open") { model.navigate?(item, false) }.buttonStyle(PanelActionStyle())
        }
      }
      Toggle("Single icon", isOn: $m.options.combined)
      Picker("Update", selection: $m.options.interval) {
        ForEach([1, 2, 5], id: \.self) { Text("\($0) sec").tag($0) }
      }
      Picker("Sensor", selection: Binding(get: { m.selectedSensor }, set: { m.options.sensor = $0 })) {
        ForEach(SensorDisplay.temperatures) { Text($0.metric.title).tag($0.key) }
        Text("Hottest CPU core").tag("hot")
        Text(SensorDisplay.ssd.metric.title).tag(SensorDisplay.ssd.key)
        if m.readings.choices.battery.present { Text(SensorDisplay.battery.metric.title).tag(SensorDisplay.battery.key) }
        ForEach(0..<m.readings.choices.fanCount, id: \.self) { index in
          Text(m.readings.choices.fanName(index)).tag("F\(index)Ac")
        }
      }
      if !m.options.hidden.isEmpty {
        Button("Restore hidden sensors (\(m.options.hidden.count))") { m.options.hidden = [] }
      }
      Picker("Network", selection: $m.options.interface) {
        Text("All physical (en*)").tag("")
        ForEach(
          Set(model.readings.choices.interfaces.keys).union([model.options.interface]).sorted().filter {
            !$0.isEmpty
          }, id: \.self
        ) { Text($0).tag($0) }
      }
      Toggle("Public IP and country via country.is", isOn: $m.options.publicIPEnabled)
      Divider()
      Toggle("Launch at login", isOn: $login).onChange(of: login) {
        do {
          if login {
            try SMAppService.mainApp.register()
          } else {
            try SMAppService.mainApp.unregister()
          }
          if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
          }
        } catch { model.notice = error.localizedDescription }
      }
      if !model.notice.isEmpty { Text(model.notice).font(.caption).foregroundStyle(.orange) }
      Divider()
      UpdatePreferences(updates: model.updates)
      HStack {
        Button("Done") { model.navigate?(model.current ?? .sensors, false) }
          .buttonStyle(PanelActionStyle())
        Spacer()
        Button("Quit Engine Control Room") { NSApp.terminate(nil) }
      }
    }.padding(16)
  }
}
