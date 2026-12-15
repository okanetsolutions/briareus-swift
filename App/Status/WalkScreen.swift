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
    @State private var confirmStart = false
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
                Section("Habla con naturalidad") {
                    Text("¿Cómo vamos?")
                    Text("¿Quién me necesita?")
                    Text("¿Cómo va facturación?").accessibilityHint("Usa el nombre de una sesión o proyecto")
                    Text("¿Y qué necesita de mí?")
                    Text("¿Qué cambió desde que salí?")
                    Text("Terminar paseo")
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
        .alert("¿Iniciar llamada de pago con GPT-Live?", isPresented: $confirmStart) {
            Button("Cancelar", role: .cancel) {}
            Button("Iniciar paseo") { model.start() }
        } message: {
            Text("OpenAI recibirá el audio y datos de tus sesiones. Se facturará el uso a la cuenta del servidor.")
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
                Button { confirmStart = true } label: {
                    Label("Iniciar paseo con GPT-Live", systemImage: "headphones").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
            } else {
                Button("Escuchar resumen") { model.requestOverview() }
                    .disabled(model.phase != .listening)
                Button(role: .destructive) { model.end() } label: {
                    Label("Terminar paseo", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large).padding().background(Theme.canvas)
    }
}
