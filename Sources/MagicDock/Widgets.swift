import SwiftUI

/// Franja fina de la isla desplegada: temporizador, discos conectados y uso del Mac.
struct StripView: View {
    let hub: Hub
    @ObservedObject private var settings: Settings
    @ObservedObject private var disks: DiskMonitor

    init(hub: Hub) {
        self.hub = hub
        _settings = ObservedObject(wrappedValue: hub.settings)
        _disks = ObservedObject(wrappedValue: hub.disks)
    }

    var body: some View {
        HStack(spacing: 12) {
            if settings.isOn(.timer) {
                TimerWidget(timer: hub.timer, size: settings.size(.timer), presets: settings.v.timerPresets)
            }
            Spacer(minLength: 0)
            if settings.isOn(.disks) {
                ForEach(disks.volumes.prefix(2)) { volume in
                    DiskChip(volume: volume) { disks.eject(volume.url) }
                        .transition(.scale.combined(with: .opacity))
                }
            }
            if settings.isOn(.system) {
                SystemWidget(system: hub.system, size: settings.size(.system))
            }
        }
        .animation(Motion.row, value: disks.volumes)
    }
}

private func widgetFont(_ size: IslandSize) -> CGFloat {
    switch size { case .small: return 11; case .normal: return 12.5; case .large: return 16 }
}

// MARK: Temporizador

private struct TimerWidget: View {
    @ObservedObject var timer: TimerStore
    let size: IslandSize
    let presets: [Int]

    var body: some View {
        let font = widgetFont(size)
        HStack(spacing: 7) {
            Image(systemName: "timer")
                .font(.system(size: font + 1, weight: .semibold))
                .foregroundStyle(timer.active ? taskAccent : .white.opacity(0.5))
            if timer.active {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(formatTime(timer.remaining(at: context.date).rounded(.up)))
                        .font(.system(size: font + 4, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(.white.opacity(timer.paused ? 0.5 : 1))
                }
                chip(timer.paused ? "play.fill" : "pause.fill", font) {
                    if timer.paused { timer.resume() } else { timer.pause() }
                }
                chip("xmark", font) { withAnimation(Motion.row) { timer.cancel() } }
            } else {
                ForEach(presets, id: \.self) { minutes in
                    Button {
                        withAnimation(Motion.row) { timer.start(seconds: Double(minutes) * 60) }
                    } label: {
                        Text("\(minutes) min")
                            .font(.system(size: font, weight: .semibold, design: .rounded))
                            .padding(.horizontal, font * 0.75)
                            .frame(height: font * 2)
                            .background(Capsule().fill(.white.opacity(0.1)))
                    }
                    .buttonStyle(SquishButtonStyle())
                }
            }
        }
        .fixedSize()
        .animation(Motion.row, value: timer.active)
    }

    private func chip(_ symbol: String, _ font: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: font * 0.8, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: font * 2, height: font * 2)
                .background(Circle().fill(.white.opacity(0.1)))
        }
        .buttonStyle(SquishButtonStyle())
    }
}

// MARK: Discos

private struct DiskChip: View {
    let volume: DiskMonitor.Volume
    let eject: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "externaldrive.fill").font(.system(size: 10))
            Text(volume.name)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .frame(maxWidth: 90)
                .fixedSize()
            Button(action: eject) {
                Image(systemName: "eject.fill")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(.white.opacity(0.14)))
            }
            .buttonStyle(SquishButtonStyle())
            .help(tr("Expulsar"))
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(height: 24)
        .background(Capsule().fill(.white.opacity(0.08)))
    }
}

// MARK: Uso del Mac

private struct SystemWidget: View {
    @ObservedObject var system: SystemMonitor
    let size: IslandSize

    var body: some View {
        let font = widgetFont(size)
        HStack(spacing: font) {
            stat("cpu", "\(Int((system.cpu * 100).rounded())) %", font, alert: system.cpu > 0.9)
            stat("memorychip", "\(Int((system.memory * 100).rounded())) %", font, alert: system.memory > 0.92)
            stat("internaldrive", SystemMonitor.format(system.freeGB), font, alert: system.lowDisk)
        }
        .fixedSize()
    }

    private func stat(_ symbol: String, _ value: String, _ font: CGFloat, alert: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: font * 0.9))
                .foregroundStyle(.white.opacity(0.4))
            Text(value)
                .font(.system(size: font, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(alert ? Color(red: 1.0, green: 0.45, blue: 0.3) : .white.opacity(0.75))
                .contentTransition(.numericText())
        }
    }
}

// MARK: - Bandeja de archivos

struct ShelfSection: View {
    @ObservedObject var shelf: ShelfStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(text: tr("Bandeja"))
                Spacer()
                if !shelf.items.isEmpty {
                    Button(tr("Vaciar")) { shelf.clear() }
                        .buttonStyle(SquishButtonStyle(scale: 0.92))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(height: 16)

            if shelf.items.isEmpty {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(shelf.targeted ? taskAccent : .white.opacity(0.25))
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "tray.and.arrow.down.fill")
                                .font(.system(size: 20))
                                .symbolEffect(.bounce, value: shelf.targeted)
                            Text(tr("Suelta aquí"))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(shelf.targeted ? taskAccent : .white.opacity(0.4))
                    }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 6)], spacing: 6) {
                        ForEach(shelf.items) { item in
                            ShelfTile(item: item) { shelf.remove(item.id) }
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Motion.quick, value: shelf.targeted)
    }
}

private struct ShelfTile: View {
    let item: ShelfItem
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: FileIcons.icon(for: item.url))
                .resizable()
                .frame(width: 34, height: 34)
            Text(item.url.lastPathComponent)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(4)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(hovering ? 0.12 : 0.05)))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 7, weight: .black))
                        .foregroundStyle(.black)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(.white.opacity(0.85)))
                }
                .buttonStyle(.plain)
                .offset(x: 3, y: -3)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        // Se saca arrastrando a cualquier app; con doble clic se abre.
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .help(item.url.path)
    }
}
