import SwiftUI

struct ClipboardSection: View {
    @ObservedObject var clipboard: ClipboardMonitor
    @State private var copiedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: tr("Portapapeles"))
                .frame(height: 16)
            if clipboard.items.isEmpty {
                EmptyNote(symbol: "doc.on.clipboard", text: tr("Lo que copies aparecerá aquí. Un clic lo vuelve a copiar."))
                    .transition(.opacity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        ForEach(clipboard.items) { item in
                            ClipRow(item: item, copied: copiedID == item.id) {
                                clipboard.copy(item)
                                withAnimation(Motion.quick) { copiedID = item.id }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                    if copiedID == item.id {
                                        withAnimation(.easeOut(duration: 0.3)) { copiedID = nil }
                                    }
                                }
                            }
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.85, anchor: .top).combined(with: .opacity),
                                removal: .opacity))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let copied: Bool
    let action: () -> Void
    @State private var hovering = false

    private var isLink: Bool {
        let t = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.contains(" ") && (t.hasPrefix("http://") || t.hasPrefix("https://"))
    }

    /// Una sola línea, sin saltos ni espacios repetidos.
    private var preview: String {
        item.text.split(whereSeparator: \.isWhitespace).prefix(40).joined(separator: " ")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isLink ? "link" : "text.alignleft")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(width: 14)
                Text(preview)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(copied ? taskAccent : .white.opacity(hovering ? 0.7 : 0.25))
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(copied ? taskAccent.opacity(0.22) : .white.opacity(hovering ? 0.12 : 0.06))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(SquishButtonStyle(scale: 0.96))
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help(tr("Copiar de nuevo"))
    }
}
