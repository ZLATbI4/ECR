import SwiftUI

struct NetworkView: View {
  @Environment(Monitor.self) private var model
  @State private var expanded = false
  @State private var feedback: AddressButton.Feedback?
  var body: some View {
    #if DEBUG
      let _ = Sweep.count("NetworkView")
    #endif
    let s = model.readings.snapshot(.network)
    let selected = model.options.interface
    let rate = Snapshot.sum(s.rates, selected)
    let id =
      selected.isEmpty
      ? s.addresses.keys.lazy.filter { $0.hasPrefix("en") }.min() ?? "en0" : selected
    let up = Metric("up" + selected, "Upload", .speed)
    let down = Metric("down" + selected, "Download", .speed)
    SectionTitle("Network")
      .overlay(alignment: .trailing) {
        if let feedback {
          Label(feedback.message,
            systemImage: feedback.success ? "checkmark.circle.fill" : "exclamationmark.circle")
            .font(.callout.weight(.semibold))
            .foregroundStyle(feedback.success ? Color.mint : Color.orange)
            .padding(.trailing, 12)
            .allowsHitTesting(false)
        }
      }
      .task(id: feedback) {
        guard let current = feedback else { return }
        do { try await Task.sleep(until: current.deadline, clock: .continuous) } catch { return }
        if feedback == current { feedback = nil }
      }
    VStack(alignment: .leading, spacing: 3) {
      let info = model.publicIP
      HStack(spacing: 6) {
        Text("Public IP").foregroundStyle(.secondary)
        if model.options.publicIPEnabled {
          if let flag = info?.flag, let country = info?.country {
            let name = Locale.current.localizedString(forRegionCode: country) ?? country
            Text(flag).accessibilityLabel(name).help(name)
          }
          Spacer()
          if info == nil { Text(model.refreshingIP ? "…" : "Unavailable") }
          Button("Refresh public IP", systemImage: "arrow.clockwise") {
            model.refreshPublicIP(force: true)
          }
          .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 26, height: 23)
          .glassEffect(.regular.interactive(), in: .circle)
          .disabled(model.refreshingIP).help("Refresh public IP")
        } else {
          Spacer()
          Button("Show via country.is…") {
            model.options.publicIPEnabled = true
            model.refreshPublicIP()
          }
          .buttonStyle(.plain).foregroundStyle(Color.aqua)
          .help("Request your public IP and country from api.country.is. Disable in Settings.")
        }
      }
      if model.options.publicIPEnabled, let info {
        AddressButton(source: .publicIP, address: info.ip, feedback: $feedback)
      }
    }
    .padding(.horizontal, 12).padding(.bottom, 7)
    Divider()
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Image(systemName: id == "en0" ? "wifi" : "network").foregroundStyle(.blue)
        Text(s.services[id] ?? id).lineLimit(1)
        Spacer()
        Text(s.addresses[id] == nil ? "No IPv4" : "Connected").fixedSize()
      }.fontWeight(.semibold)
      if let address = s.addresses[id] {
        AddressButton(source: .local, address: address, feedback: $feedback)
      } else { Text("–") }
      RatePlot(up: up, down: down)
      HStack(spacing: 6) {
        speed(up, "↑", rate.outgoing)
        speed(down, "↓", rate.incoming)
      }
      DisclosureGroup("Data Transfer", isExpanded: $expanded) {
        if expanded {
          VStack(spacing: 3) {
            total("Session", Snapshot.sum(model.history.session, selected))
            total("Today", model.history.totals(days: 1, id: selected, now: s.date))
            total("7 Days", model.history.totals(days: 7, id: selected, now: s.date))
            total("30 Days", model.history.totals(days: 30, id: selected, now: s.date))
            total("Interface", Snapshot.sum(s.interfaces, selected))
            Button("Reset Session") {
              model.resetSession()
            }
          }.font(.system(size: 10))
        }
      }
    }.padding(.horizontal, 12).padding(.vertical, 7)
    Divider()
    let inactive = s.services.keys.filter { s.addresses[$0] == nil }.sorted()
    if !inactive.isEmpty {
      SectionTitle("Not Connected")
      ForEach(inactive, id: \.self) { name in
        HStack {
          Text(s.services[name] ?? name).lineLimit(1)
          Spacer()
          Image(systemName: "network.slash").foregroundStyle(.secondary)
        }.frame(height: 15).padding(.horizontal, 12)
      }
      Divider().padding(.top, 7)
    }
    TaskList(tasks: model.netProcesses, module: .network)
  }
  private func total(_ title: String, _ p: Pair) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text("↑ " + Format.bytes(p.outgoing))
      Text("↓ " + Format.bytes(p.incoming))
    }
  }
  private func speed(_ metric: Metric, _ label: String, _ rate: Double) -> some View {
    HStack(spacing: 1) {
      Text(label)
      Spacer(minLength: 0)
      Text(Format.bytes(rate, speed: true)).monospacedDigit().fontWeight(.semibold).lineLimit(1)
        .minimumScaleFactor(
          0.75)
    }.frame(maxWidth: .infinity).contentShape(Rectangle()).onHover {
      model.hoverRow(metric, $0, source: .rate)
    }
  }
}

extension EnvironmentValues {
  @Entry var addressPasteboard: NSPasteboard? = nil
}

struct AddressButton: View {
  enum Source { case publicIP, local }

  struct Feedback: Equatable {
    let source: Source
    let success: Bool
    let deadline = ContinuousClock.now.advanced(by: .seconds(1.6))
    var message: String { success ? "Copied to clipboard" : "Couldn’t copy IP address" }
  }

  let source: Source
  let address: String
  @Binding var feedback: Feedback?
  @Environment(\.addressPasteboard) private var pasteboard
  @State private var hovering = false

  var body: some View {
    let copied = feedback?.source == source && feedback?.success == true
    Button {
      let result = Feedback(source: source, success: Self.copy(address, to: pasteboard ?? .general))
      feedback = result
      if pasteboard == nil { AccessibilityNotification.Announcement(result.message).post() }
    } label: {
      Text(verbatim: address)
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.leading)
        .foregroundStyle(copied ? Color.mint : Color.aqua)
        .underline(hovering)
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .help("Copy IP address")
    .accessibilityLabel(source == .publicIP ? "Copy public IP address" : "Copy local IP address")
    .accessibilityValue(address)
    .onChange(of: address) { clearFeedback() }
    .onDisappear(perform: clearFeedback)
  }

  private func clearFeedback() {
    if feedback?.source == source { feedback = nil }
  }

  static func copy(_ address: String, to pasteboard: NSPasteboard) -> Bool {
    pasteboard.clearContents()
    return pasteboard.setString(address, forType: .string)
  }
}
