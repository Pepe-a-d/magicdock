import SwiftUI

struct TasksSection: View {
    @ObservedObject var state: IslandState
    @ObservedObject var tasks: TaskStore
    @State private var added = 0
    @FocusState private var focused: Bool
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SectionTitle(text: tr("Tareas"))
                if tasks.pendingCount > 0 {
                    Text("\(tasks.pendingCount)")
                        .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 16, minHeight: 15)
                        .background(Capsule().fill(taskAccent))
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer()
                if tasks.hasDone {
                    Button(tr("Borrar hechas")) {
                        withAnimation(Motion.row) { tasks.clearDone() }
                    }
                    .buttonStyle(SquishButtonStyle(scale: 0.92))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .transition(.opacity)
                }
            }
            .frame(height: 16)

            HStack(spacing: 7) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(taskAccent)
                    .symbolEffect(.bounce, value: added)
                    .rotationEffect(.degrees(Double(added) * 90))
                if !editing {
                    // Hasta que haces clic es un texto normal: un campo de verdad obliga
                    // a macOS a repintarlo entero en cada fotograma de la animación.
                    Text(state.draft.isEmpty ? tr("Nueva tarea…") : state.draft)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(state.draft.isEmpty ? Color(nsColor: .placeholderTextColor) : .white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                TextField(tr("Nueva tarea…"), text: $state.draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .rounded))
                    .focused($focused)
                    .onSubmit {
                        guard !state.draft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        withAnimation(Motion.row) {
                            tasks.add(state.draft)
                            added += 1
                        }
                        state.draft = ""
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(focused ? 0.13 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(taskAccent.opacity(focused ? 0.7 : 0), lineWidth: 1)
            )
            .animation(Motion.quick, value: focused)
            .contentShape(Rectangle())
            .onTapGesture {
                guard !editing else { return }
                editing = true
                state.requestKey()
                DispatchQueue.main.async { focused = true }
            }
            .onChange(of: focused) { _, now in
                if !now, state.draft.isEmpty { editing = false }
            }

            if tasks.items.isEmpty {
                EmptyNote(symbol: "checklist", text: tr("Sin tareas. Escribe una y pulsa Intro."))
                    .transition(.opacity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(tasks.sorted) { task in
                            TaskRow(task: task,
                                    toggle: { withAnimation(Motion.row) { tasks.toggle(task.id) } },
                                    delete: { withAnimation(Motion.row) { tasks.delete(task.id) } })
                                .transition(.asymmetric(
                                    insertion: .scale(scale: 0.85, anchor: .top).combined(with: .opacity),
                                    removal: .move(edge: .trailing).combined(with: .opacity)))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Motion.row, value: tasks.pendingCount)
        .animation(Motion.row, value: tasks.hasDone)
    }
}

private struct TaskRow: View {
    let task: TaskItem
    let toggle: () -> Void
    let delete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: task.done)
                        .foregroundStyle(task.done ? taskAccent : .white.opacity(hovering ? 0.8 : 0.5))
                    Text(task.title)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.white.opacity(task.done ? 0.38 : 0.92))
                        .lineLimit(1)
                        // La raya de tachado se dibuja de izquierda a derecha.
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(.white.opacity(0.5))
                                .frame(height: 1.2)
                                .scaleEffect(x: task.done ? 1 : 0, anchor: .leading)
                        }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(SquishButtonStyle(scale: 0.97))

            Button(action: delete) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(hovering ? 0.75 : 0.28))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(.white.opacity(hovering ? 0.1 : 0)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(SquishButtonStyle())
            .help(tr("Borrar"))
        }
        .padding(.leading, 7)
        .padding(.trailing, 3)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.white.opacity(hovering ? 0.07 : 0))
        )
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}
