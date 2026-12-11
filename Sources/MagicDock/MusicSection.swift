import SwiftUI

/// Música en la isla desplegada, en tres tamaños:
/// grande (carátula, progreso y volumen), normal (una fila con controles) y pequeño (una línea).
struct MusicSection: View {
    @ObservedObject var state: IslandState
    @ObservedObject var music: MusicMonitor
    /// nil = no hay reproductor abierto.
    var size: IslandSize?

    @State private var nextTaps = 0
    @State private var previousTaps = 0
    @State private var scrub: Double?

    var body: some View {
        Group {
            switch size {
            case .large: full.transition(.blurFade)
            case .normal: compact.transition(.blurFade)
            case .small: mini.transition(.blurFade)
            case nil: empty.transition(.blurFade)
            }
        }
        .animation(Motion.open, value: size)
    }

    private var subtitle: String {
        guard music.hasTrack else { return tr("Abierto, sin canción") }
        if music.artist.isEmpty { return music.album.isEmpty ? (music.player?.displayName ?? "") : music.album }
        return music.album.isEmpty ? music.artist : "\(music.artist) — \(music.album)"
    }

    /// El texto de la canción nueva sube desde abajo y empuja al anterior.
    private func titles(_ titleSize: CGFloat, _ subtitleSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(music.hasTrack ? music.title : music.player?.displayName ?? "")
                .font(.system(size: titleSize, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: subtitleSize, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(music.trackKey)
        .transition(.asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .move(edge: .top).combined(with: .opacity)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: music.trackKey)
    }

    private func controls(side: CGFloat, play: CGFloat) -> some View {
        HStack(spacing: 6) {
            ControlButton(symbol: "backward.fill", size: side, help: tr("Anterior"), bounce: previousTaps) {
                previousTaps += 1
                music.previous()
            }
            PlayButton(playing: music.isPlaying, tint: music.tint, side: play) { music.playPause() }
            ControlButton(symbol: "forward.fill", size: side, help: tr("Siguiente"), bounce: nextTaps) {
                nextTaps += 1
                music.next()
            }
        }
    }

    // MARK: Grande

    private var full: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                ArtworkView(image: music.artwork, tint: music.tint, size: 72)
                    .shadow(color: music.tint.opacity(music.artwork == nil ? 0 : 0.45), radius: 14, y: 6)
                    // Como en Música: la carátula se encoge al pausar.
                    .scaleEffect(music.isPlaying ? 1 : 0.86)
                    .animation(.spring(response: 0.42, dampingFraction: 0.58), value: music.isPlaying)
                titles(16, 12.5)
                controls(side: 36, play: 46)
            }
            .frame(height: 78)

            HStack(spacing: 10) {
                if music.duration > 0 {
                    progress.transition(.opacity)
                } else {
                    Spacer()
                }
                if let volume = music.volume {
                    HStack(spacing: 6) {
                        Image(systemName: volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                              variableValue: volume)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(width: 20)
                            .contentTransition(.symbolEffect(.replace))
                        IslandSlider(value: volume, tint: .white.opacity(0.85), thickness: 4) { value, finished in
                            state.interacting = !finished
                            music.setVolume(value)
                        }
                        .frame(width: 74)
                    }
                    .padding(.leading, 6)
                    .transition(.opacity)
                }
            }
            .frame(height: 22)
            .animation(Motion.row, value: music.duration > 0)
            .animation(Motion.row, value: music.volume != nil)
        }
    }

    /// Tiempo transcurrido, barra arrastrable y tiempo total.
    private var progress: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(music.duration, 1)
            let position = scrub ?? music.position(at: context.date)
            HStack(spacing: 9) {
                Text(formatTime(position))
                    .frame(width: 36, alignment: .trailing)
                IslandSlider(value: position / duration, tint: music.tint) { value, finished in
                    state.interacting = !finished
                    if finished {
                        music.seek(to: value * duration)
                        scrub = nil
                    } else {
                        scrub = value * duration
                    }
                }
                // Entre un tic y el siguiente la barra avanza de forma continua.
                .animation(scrub == nil ? .linear(duration: 0.5) : nil, value: position)
                Text(formatTime(duration))
                    .frame(width: 36, alignment: .leading)
            }
            .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    // MARK: Normal

    private var compact: some View {
        HStack(spacing: 12) {
            ArtworkView(image: music.artwork, tint: music.tint, size: 46)
                .shadow(color: music.tint.opacity(music.artwork == nil ? 0 : 0.4), radius: 9, y: 4)
                .scaleEffect(music.isPlaying ? 1 : 0.88)
                .animation(.spring(response: 0.42, dampingFraction: 0.58), value: music.isPlaying)
            titles(14, 12)
            controls(side: 30, play: 38)
        }
    }

    // MARK: Pequeño

    private var mini: some View {
        HStack(spacing: 10) {
            ArtworkView(image: music.artwork, tint: music.tint, size: 26)
            Text(music.hasTrack ? (music.artist.isEmpty ? music.title : "\(music.title) — \(music.artist)") : (music.player?.displayName ?? ""))
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            ControlButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 26, help: tr("Reproducir o pausar"), bounce: 0) {
                music.playPause()
            }
            ControlButton(symbol: "forward.fill", size: 26, help: tr("Siguiente"), bounce: nextTaps) {
                nextTaps += 1
                music.next()
            }
        }
    }

    // MARK: Sin reproductor

    private var empty: some View {
        HStack(spacing: 12) {
            ArtworkView(image: nil, tint: music.tint, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("Nada sonando"))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                Text(tr("Pon algo en Música o Spotify"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.white.opacity(0.35))
            }
            Spacer()
        }
    }
}

// MARK: Botones de música

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let help: String
    let bounce: Int
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: bounce)
                .frame(width: size, height: size)
                .background(Circle().fill(.white.opacity(hovering ? 0.18 : 0.08)))
                .scaleEffect(hovering ? 1.08 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(SquishButtonStyle())
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help(help)
    }
}

private struct PlayButton: View {
    let playing: Bool
    let tint: Color
    let side: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: side * 0.41, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.black)
                .frame(width: side, height: side)
                .background(Circle().fill(.white))
                .shadow(color: tint.opacity(hovering ? 0.7 : 0.35), radius: hovering ? 12 : 7)
                .scaleEffect(hovering ? 1.08 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(SquishButtonStyle(scale: 0.8))
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help(tr("Reproducir o pausar"))
    }
}
