import SwiftUI

struct MemoryView: View {
  @Environment(Monitor.self) private var model
  @State private var confirm = false
  var body: some View {
    #if DEBUG
      let _ = Sweep.count("MemoryView")
    #endif
    let s = model.readings.snapshot(.memory)
    let ram = s.memory
    let pressure = Metric("pressure", "Pressure", .percent)
    let active = ram.raw["active"] ?? 0
    SectionTitle("Pressure")
    Strip(
      ram.pressurePercent / 100,
      color: ram.raw["pressure"] == 4 ? .fire : ram.raw["pressure"] == 2 ? .orange : .aqua
    )
    .padding(.horizontal, 12).padding(.bottom, 3).onHover { model.hoverRow(pressure, $0, source: .bar) }
    Line(pressure, Unit.percent.format(ram.pressurePercent)).padding(.bottom, 5).help(ram.pressure)
    Line(Metric("apps", "App Memory", .bytes), Format.gb(ram.apps))
    Line(Metric("wired", "Wired", .bytes), Format.gb(ram.wired))
    Line(Metric("compressed", "Compressed", .bytes), Format.gb(ram.compressed))
    Line(Metric("cached", "Cache", .bytes), Format.gb(ram.cached)).padding(.bottom, 7)
    VStack(spacing: 3) {
      Button(model.cache.running ? "Purging…" : "Purge Cache") { confirm = true }
        .buttonStyle(PanelActionStyle()).disabled(model.cache.running)
        .alert("Purge disk cache?", isPresented: $confirm) {
          Button("Cancel", role: .cancel) {}
          Button("Purge") { model.cache.purge() }
        } message: {
          Text(
            "Runs /usr/sbin/purge with administrator approval. Files may load more slowly while the cache rebuilds. App memory is unaffected."
          )
        }
      if !model.cache.message.isEmpty {
        Text(model.cache.message).font(.system(size: 10)).multilineTextAlignment(.center)
      }
    }.frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.bottom, 5)
    Divider()
    SectionTitle("Memory")
    Strip(values: [
      (ram.wired / ram.total, .aqua), (active / ram.total, .fire),
      (ram.compressed / ram.total, .violet),
    ])
    .padding(.horizontal, 12).padding(.bottom, 5)
    .onHover { model.hoverRow(Metric("used", "Memory Used", .percent), $0, source: .bar) }
    Line(Metric("wired", "Wired", .bytes), Format.gb(ram.wired), dot: .aqua)
    Line(Metric("active", "Active", .bytes), Format.gb(active), dot: .fire)
    Line(Metric("compressed", "Compressed", .bytes), Format.gb(ram.compressed), dot: .violet)
    Line(Metric("free", "Free", .bytes), Format.gb(ram.free), dot: .gray.opacity(0.3)).padding(
      .bottom, 7)
    Divider()
    TaskList(tasks: model.memoryProcesses, module: .memory)
    Divider()
    SectionTitle("Swap Memory")
    let swap = ram.raw["swap"] ?? 0
    let total = ram.raw["swapTotal"] ?? 0
    VStack(alignment: .leading, spacing: 3) {
      Strip(swap / max(1, total))
      Text(Format.bytes(swap) + " of " + Format.bytes(total))
    }.padding(.horizontal, 12).padding(.bottom, 7).contentShape(Rectangle())
      .onHover { model.hoverRow(Metric("swap", "Swap", .bytes), $0, source: .bar) }
    Divider()
    SectionTitle("Pages")
    Line(
      Metric("pageIn", "Page Ins", .speed),
      Format.bytes(s.pages.incoming, speed: true, compact: true))
    Line(
      Metric("pageOut", "Page Outs", .speed),
      Format.bytes(s.pages.outgoing, speed: true, compact: true)
    ).padding(.bottom, 9)
  }
}
