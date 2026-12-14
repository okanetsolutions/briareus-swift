// The iPhone's Spanish hands-free briefing. Closing this screen always ends microphone use.
import SwiftUI

struct WalkEntry: View {
    @State private var presented = false

    var body: some View {
        Section {
            Button("Modo paseo", systemImage: "figure.walk") { presented = true }
                .accessibilityHint("Abre el resumen de sesiones por voz en español")
                .listRowBackground(Theme.row)
        }
        .fullScreenCover(isPresented: $presented) { WalkScreen() }
    }
}

private struct WalkScreen: View {
    @ObservedObject private var model = WalkModel.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    status
                    if !model.announcement.isEmpty && scenePhase == .active {
                        Text(model.announcement).font(.body)
                    }
                    if let error = model.error { ErrorNotice(message: error) }
                }.listRowBackground(Theme.row)
                Section("Entre avisos, puedes decir") {
                    Text("¿Cómo vamos?")
                    Text("¿Quién me necesita?")
                    Text("¿Cómo va facturación?").accessibilityHint("Usa el nombre de una sesión o proyecto")
                    Text("En marcha · ¿Qué falló?")
                    Text("Siguiente · Repite · Terminar paseo")
                }.listRowBackground(Theme.row)
            }
            .scrollContentBackground(.hidden).background(Theme.canvas)
            .navigationTitle("Modo paseo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { model.stop(); dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) { controls }
        }
        .onDisappear { model.stop() }
    }

    @ViewBuilder private var status: some View {
        let phase = model.phase
        if phase == .starting {
            ProgressView(phase.label)
        } else if let symbol = phase.symbol {
            Label(phase.label, systemImage: symbol).foregroundStyle(phase.tone.map { Theme.color($0) } ?? Color.primary)
        } else {
            Text(phase.label)
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if model.phase == .idle {
                Button { model.start() } label: {
                    Label("Iniciar paseo", systemImage: "headphones").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
            } else {
                Button("Escuchar resumen") { model.respond(.overview) }
                    .disabled(model.phase != .listening)
                Button(role: .destructive) { model.stop() } label: {
                    Label("Terminar paseo", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large).padding().background(Theme.canvas)
    }
}
