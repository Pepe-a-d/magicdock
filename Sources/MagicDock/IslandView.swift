import SwiftUI
import UniformTypeIdentifiers

struct IslandView: View {
    let hub: Hub
    @ObservedObject private var settings: Settings
    @ObservedObject private var state: IslandState
    @ObservedObject private var tasks: TaskStore
    @ObservedObject private var music: MusicMonitor
    @ObservedObject private var notices: NoticeCenter
    @ObservedObject private var power: PowerMonitor
    @ObservedObject private var timer: TimerStore
    @ObservedObject private var privacy: PrivacyMonitor
    @ObservedObject private var downloads: DownloadsMonitor
    @ObservedObject private var shelf: ShelfStore
    @ObservedObject private var disks: DiskMonitor

    init(hub: Hub) {
        self.hub = hub
        _settings = ObservedObject(wrappedValue: hub.settings)
        _state = ObservedObject(wrappedValue: hub.state)
        _tasks = ObservedObject(wrappedValue: hub.tasks)
        _music = ObservedObject(wrappedValue: hub.music)
        _notices = ObservedObject(wrappedValue: hub.notices)
        _power = ObservedObject(wrappedValue: hub.power)
        _timer = ObservedObject(wrappedValue: hub.timer)
        _privacy = ObservedObject(wrappedValue: hub.privacy)
        _downloads = ObservedObject(wrappedValue: hub.downloads)
        _shelf = ObservedObject(wrappedValue: hub.shelf)
        _disks = ObservedObject(wrappedValue: hub.disks)
    }

    var body: some View {
        let _ = Perf.body()
        let geo = state.geometry
        let rest = hub.restLayout()
        let layout = hub.layout()
        let notice = notices.current
        // Si el aviso ya se fue pero la isla aún no se ha recogido, se dibuja el reposo.
        let mode: IslandState.Mode = state.mode == .peek && notice == nil ? .collapsed : state.mode
        let noticeSize = notice.map { settings.size($0.feature) } ?? .normal
        let wingsOnly = mode == .collapsed || (mode == .peek && noticeSize == .small)
        let size: CGSize = {
            switch mode {
            case .collapsed: return geo.collapsedSize(wing: rest.wing)
            case .peek: return geo.noticeSize(noticeSize)
            case .expanded: return layout.size
            }
        }()
        let ear: CGFloat = wingsOnly ? 5 : (mode == .peek ? 8 : 12)
        let corner: CGFloat = wingsOnly ? 10 : (mode == .peek ? (noticeSize == .large ? 28 : 22) : 32)
        let shape = NotchShape(topRadius: ear, bottomRadius: corner)

        ZStack(alignment: .top) {
            Color.clear
            ZStack(alignment: .top) {
                shape.fill(.black)
                glow(geo, mode: mode, notice: notice, wingsOnly: wingsOnly)
                switch mode {
                case .collapsed:
                    CollapsedView(hub: hub, geometry: geo, rest: rest)
                        .frame(width: size.width, height: size.height)
                        .transition(.blurFade.animation(.easeOut(duration: 0.14)))
                case .peek:
                    if let notice {
                        NoticeView(notice: notice, size: noticeSize, geometry: geo)
                            .frame(width: size.width, height: size.height)
                            .id(notice.id)
                            .transition(.blurFade.animation(.easeOut(duration: 0.2)))
                    }
                case .expanded:
                    ExpandedView(hub: hub, layout: layout)
                        .padding(.top, geo.topInset)
                        .frame(width: IslandGeometry.expandedWidth, height: size.height, alignment: .top)
                        .transition(.blurFade.animation(.easeOut(duration: 0.14)))
                }
            }
            .frame(width: size.width + ear * 2, height: size.height)
            .clipShape(shape)
            .overlay {
                // Con archivos encima, el borde se enciende para invitar a soltarlos.
                shape.stroke(taskAccent, lineWidth: 2)
                    .opacity(shelf.targeted && mode == .expanded ? 0.9 : 0)
                    .animation(Motion.quick, value: shelf.targeted)
            }
            // La sombra se calcula solo a partir de la silueta negra, no de todo el
            // contenido: se ve igual y cuesta mucho menos en cada fotograma.
            .background {
                shape.fill(.black)
                    .shadow(color: .black.opacity(wingsOnly ? 0 : 0.4), radius: 16, y: 8)
            }
            .onDrop(of: [.fileURL, .image, .movie, .pdf], isTargeted: $shelf.targeted) { providers in
                guard settings.isOn(.shelf) else { return false }
                for provider in providers { hub.shelf.receive(provider) }
                return true
            }
        }
        .frame(width: geo.panelSize.width, height: geo.panelSize.height, alignment: .top)
        .animation(Motion.open, value: rest)
        .animation(Motion.open, value: layout)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        // Al cambiar el color en Ajustes se redibuja todo con el nuevo.
        .id(settings.v.accentHex + (settings.v.tintFromArtwork ? "1" : "0") + Lang.resolve(settings.v.language))
    }

    /// Resplandor de color. Se corta arriba para que la franja del notch siga
    /// siendo negro puro y la isla no se despegue de él.
    private func glow(_ geo: IslandGeometry, mode: IslandState.Mode, notice: Notice?, wingsOnly: Bool) -> some View {
        let color = mode == .peek ? (notice?.tint ?? music.tint) : music.tint
        let visible = !wingsOnly && (mode == .peek || (music.artwork != nil && settings.isOn(.music)))
        return RadialGradient(colors: [color.opacity(0.42), color.opacity(0.1), .clear],
                              center: UnitPoint(x: 0.1, y: 0.28), startRadius: 0, endRadius: 380)
            .opacity(visible ? (mode == .peek ? 0.7 : 1) : 0)
            // Sobre fondo negro, tapar con negro da lo mismo que recortar con una
            // máscara, sin obligar a pintar el resplandor aparte en cada fotograma.
            .overlay(alignment: .top) {
                VStack(spacing: 0) {
                    Color.black.frame(height: geo.topInset)
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 26)
                }
            }
            .animation(.easeInOut(duration: 0.6), value: music.tint)
            .animation(.easeOut(duration: visible ? 0.5 : 0.15), value: visible)
            .allowsHitTesting(false)
    }
}

// MARK: - En reposo

private struct CollapsedView: View {
    let hub: Hub
    let geometry: IslandGeometry
    let rest: RestLayout

    var body: some View {
        // Las dos alas ocupan siempre su sitio aunque estén vacías: si una
        // desapareciera, la otra se correría y quedaría debajo del notch.
        HStack(spacing: 0) {
            Color.clear.overlay { row(rest.left) }
            if geometry.hasNotch {
                Color.clear.frame(width: geometry.notchWidth)
            }
            Color.clear.overlay { row(rest.right) }
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .foregroundStyle(.white.opacity(0.85))
    }

    private func row(_ items: [RestItem]) -> some View {
        HStack(spacing: RestLayout.spacing) {
            ForEach(items) { item in
                RestItemView(hub: hub, item: item)
                    .frame(width: item.width)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .fixedSize()
    }
}

private struct RestItemView: View {
    let hub: Hub
    let item: RestItem

    var body: some View {
        switch item {
        case .tasks(let n):
            counter("checklist", n)
        case .shelf(let n):
            counter("tray.full.fill", n)
        case .timer:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(formatTime(hub.timer.remaining(at: context.date).rounded(.up)))
                    .monospacedDigit()
                    .foregroundStyle(taskAccent.opacity(hub.timer.paused ? 0.5 : 1))
            }
        case .privacy(let mic, let camera):
            let d: CGFloat = { switch hub.settings.size(.privacy) { case .small: return 5; case .normal: return 7; case .large: return 9 } }()
            HStack(spacing: 4) {
                if mic { Circle().fill(Color(red: 1, green: 0.62, blue: 0.1)).frame(width: d, height: d) }
                if camera { Circle().fill(Color(red: 0.25, green: 0.85, blue: 0.4)).frame(width: d, height: d) }
            }
        case .download(let fraction):
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 2)
                Circle().trim(from: 0, to: max(fraction ?? 0.25, 0.06))
                    .stroke(taskAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.5), value: fraction)
                if fraction == nil {
                    Image(systemName: "arrow.down").font(.system(size: 6.5, weight: .black))
                }
            }
            .frame(width: 13, height: 13)
        case .charging:
            Image(systemName: "bolt.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color(red: 0.35, green: 0.85, blue: 0.45))
        case .music:
            if hub.music.artwork != nil {
                ArtworkView(image: hub.music.artwork, tint: hub.music.tint, size: 18)
            } else {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: true)
                    .foregroundStyle(hub.music.tint)
            }
        }
    }

    private func counter(_ symbol: String, _ n: Int) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text("\(n)").monospacedDigit().contentTransition(.numericText())
        }
        .fixedSize()
    }
}

// MARK: - Aviso

/// Un aviso en sus tres tamaños. Pequeño: icono en un ala y dato corto en la otra.
/// Normal y grande: pastilla bajo el notch con título, detalle y, si lo hay, botón.
private struct NoticeView: View {
    let notice: Notice
    let size: IslandSize
    let geometry: IslandGeometry
    @State private var shown = false
    @State private var flipped = false

    private var symbol: String { flipped ? (notice.symbolAfter ?? notice.symbol) : notice.symbol }

    var body: some View {
        Group {
            if size == .small { small } else { big }
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.08)) { shown = true }
            if notice.symbolAfter != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { withAnimation(Motion.quick) { flipped = true } }
            }
        }
    }

    private var small: some View {
        HStack(spacing: 0) {
            Color.clear.overlay {
                leading(18, iconSize: 13, plain: true)
                    .scaleEffect(shown ? 1 : 0.4)
                    .opacity(shown ? 1 : 0)
            }
            if geometry.hasNotch { Color.clear.frame(width: geometry.notchWidth) }
            Color.clear.overlay {
                Group {
                    if let progress = notice.progress {
                        bar(progress, width: 66, height: 5)
                    } else {
                        Text(notice.short.isEmpty ? notice.title : notice.short)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 8)
                    }
                }
                .opacity(shown ? 1 : 0)
                .offset(x: shown ? 0 : -8)
            }
        }
    }

    private var big: some View {
        let large = size == .large
        return HStack(spacing: large ? 14 : 11) {
            leading(large ? 52 : 34, iconSize: large ? 24 : 16, plain: false)
                .scaleEffect(shown ? 1 : 0.5)
            VStack(alignment: .leading, spacing: large ? 3 : 1) {
                Text(notice.title)
                    .font(.system(size: large ? 16 : 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !notice.subtitle.isEmpty {
                    Text(notice.subtitle)
                        .font(.system(size: large ? 13 : 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .offset(x: shown ? 0 : -10)
            .opacity(shown ? 1 : 0)
            Spacer(minLength: 4)
            trailing(large: large)
                .scaleEffect(shown ? 1 : 0.6)
                .opacity(shown ? 1 : 0)
        }
        .padding(.horizontal, large ? 22 : 16)
        .padding(.bottom, large ? 8 : 4)
        .padding(.top, geometry.topInset)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func leading(_ side: CGFloat, iconSize: CGFloat, plain: Bool) -> some View {
        if let image = notice.image {
            let thumb = Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous))
                .shadow(color: notice.tint.opacity(plain ? 0 : 0.5), radius: 8)
            if let url = notice.dragURL {
                thumb.onDrag { NSItemProvider(object: url as NSURL) }
            } else {
                thumb
            }
        } else {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(notice.tint)
                .frame(width: side, height: side)
                .background(Circle().fill(notice.tint.opacity(plain ? 0 : 0.16)))
        }
    }

    @ViewBuilder
    private func trailing(large: Bool) -> some View {
        if let progress = notice.progress {
            HStack(spacing: 8) {
                bar(progress, width: large ? 150 : 96, height: large ? 7 : 5)
                Text(notice.short)
                    .font(.system(size: large ? 13 : 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: large ? 44 : 38, alignment: .trailing)
            }
        } else if let label = notice.actionLabel {
            Button {
                notice.action?()
                NoticeCenter.shared.dismiss()
            } label: {
                Text(label)
                    .font(.system(size: large ? 13 : 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, large ? 14 : 11)
                    .frame(height: large ? 30 : 24)
                    .background(Capsule().fill(.white))
            }
            .buttonStyle(SquishButtonStyle())
        } else if let accessory = notice.accessory {
            Image(systemName: accessory)
                .font(.system(size: large ? 20 : 15, weight: .semibold))
                .symbolEffect(.variableColor.iterative, isActive: true)
                .foregroundStyle(notice.tint)
        }
    }

    private func bar(_ value: Double, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.18))
            Capsule().fill(notice.tint).frame(width: max(height, width * min(max(value, 0), 1)))
        }
        .frame(width: width, height: height)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: value)
    }
}

// MARK: - Desplegada

struct ExpandedView: View {
    let hub: Hub
    let layout: IslandLayout
    @State private var shown = false

    var body: some View {
        VStack(spacing: 12) {
            if layout.music > 0 {
                MusicSection(state: hub.state, music: hub.music, size: layout.musicSize)
                    .frame(height: layout.music)
                    .padding(.trailing, 26)
                    .stagger(0, shown: shown)
            }
            if layout.strip > 0 {
                StripView(hub: hub)
                    .frame(height: layout.strip)
                    .padding(.trailing, layout.music > 0 ? 0 : 26)
                    .stagger(layout.music > 0 ? 1 : 0, shown: shown)
            }
            if layout.divider {
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
                    .stagger(1, shown: shown)
            }
            if !layout.columns.isEmpty {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(layout.columns.enumerated()), id: \.element) { index, feature in
                        if index > 0 {
                            Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
                                .stagger(1 + index, shown: shown)
                        }
                        column(feature)
                            .frame(width: layout.widths[index])
                            .stagger(1 + index, shown: shown)
                    }
                }
                .frame(height: IslandGeometry.columnsHeight)
            }
            if layout.empty {
                Text(tr("Todo está apagado. Enciende algo en Ajustes."))
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 40)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .foregroundStyle(.white)
        .overlay(alignment: .topTrailing) {
            optionsMenu
                .padding(.trailing, 12)
                .padding(.top, 8 + min(max((firstBlock - 28) / 2, 0), 26))
                .stagger(0, shown: shown)
        }
        .onAppear { shown = true }
    }

    private var firstBlock: CGFloat {
        layout.music > 0 ? min(layout.music, 78) : layout.strip > 0 ? layout.strip : 28
    }

    @ViewBuilder
    private func column(_ feature: Feature) -> some View {
        switch feature {
        case .tasks: TasksSection(state: hub.state, tasks: hub.tasks)
        case .clipboard: ClipboardSection(clipboard: hub.clipboard)
        default: ShelfSection(shelf: hub.shelf)
        }
    }

    private var optionsMenu: some View {
        Menu {
            Button(tr("Ajustes…")) { hub.openSettings() }
            Button(tr("Vaciar el historial del portapapeles")) { hub.clipboard.clear() }
            Divider()
            Button(tr("Salir de MagicDock")) { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 24, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
