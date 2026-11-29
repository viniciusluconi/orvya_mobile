import OrvyaKit
import SwiftUI

// Componentes do grupo Platform (Portal do Cliente, ODSign e Super Admin), sem alterar a base compartilhada.

/// Estado de um `Loader` criado sob demanda (o cliente vem do ambiente): carregando, erro com nova tentativa e conteúdo.
struct PlatformLoadView<Value, Content: View>: View {
    let loader: Loader<Value>?
    var loadingMessage = "Carregando…"
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        // Sem carregador ainda e carregando são o mesmo ramo: criar o carregador não troca o indicador por outro (numa
        // lista, a troca encerrava a tarefa da linha no meio da carga).
        switch loader?.state ?? .idle {
        case .idle, .loading:
            LoadingStateView(message: loadingMessage)
        case let .failed(error):
            ErrorStateView(error: error) { await loader?.load() }
        case let .loaded(value):
            content(value)
        }
    }
}

/// Indicador do topo das telas (contadores e valores do painel).
struct PlatformStatTile: View {
    let title: String
    let value: String
    var tone: StatusTone = .neutral

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(2)
            Text(value).font(.orvya(.title3, weight: .semibold)).foregroundStyle(tone == .neutral ? Color.orvyaInk : tone.color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Grade de indicadores em duas colunas.
struct PlatformStatGrid: View {
    let tiles: [(String, String, StatusTone)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { _, t in
                PlatformStatTile(title: t.0, value: t.1, tone: t.2)
            }
        }
    }
}

/// Linha com valor longo (Pix, linha digitável, identificador) e o botão Copiar.
struct PlatformCopyRow: View {
    let label: String
    let value: String
    var copiedMessage = "Copiado."
    var identifier: String?

    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.orvya(.subheadline)).foregroundStyle(.secondary)
            Text(value).font(.orvya(.footnote).monospaced()).textSelection(.enabled).lineLimit(4)
            Button {
                UIPasteboard.general.string = value
                toasts.success(copiedMessage)
            } label: {
                Label("Copiar", systemImage: OrvyaIcon.copy)
            }
            .buttonStyle(.borderless)
            .font(.orvya(.subheadline))
            .accessibilityIdentifier(identifier ?? "copy.\(label)")
        }
    }
}

/// Seção de motivo para ações que pedem justificativa (anular, cancelar, pausar).
struct PlatformReasonSheet: View {
    let title: String
    var message: String?
    var presets: [String] = []
    var confirmLabel = "Confirmar"
    var destructive = false
    var maxLength = 500
    var required = true
    let onConfirm: (String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var choice = ""
    @State private var other = ""
    @State private var running = false
    @State private var error: String?

    private var reason: String {
        (presets.isEmpty || choice == "__other" ? other : choice).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let message { Section { Text(message).font(.orvya(.subheadline)).foregroundStyle(.secondary) } }
                if !presets.isEmpty {
                    Section("Motivo") {
                        Picker("Motivo", selection: $choice) {
                            ForEach(presets, id: \.self) { Text($0).tag($0) }
                            Text("Outro motivo").tag("__other")
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
                if presets.isEmpty || choice == "__other" {
                    Section {
                        TextField("Descreva o motivo", text: $other, axis: .vertical)
                            .lineLimit(3...6)
                            .accessibilityIdentifier("platform.reason")
                    } footer: {
                        Text("\(other.count)/\(maxLength)")
                    }
                }
                if let error { Section { FieldErrorText(message: error) } }
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(running)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() }.disabled(running) }.orvyaHeaderTint() }
                ToolbarItem(placement: .confirmationAction) { Group {
                    if running {
                        ProgressView()
                    } else {
                        Button(confirmLabel, role: destructive ? .destructive : nil) {
                            if required && reason.isEmpty { error = "Descreva o motivo."; return }
                            if reason.count > maxLength { error = "Use até \(maxLength) caracteres."; return }
                            running = true
                            Task {
                                let ok = await onConfirm(reason)
                                running = false
                                if ok { dismiss() }
                            }
                        }
                        .accessibilityIdentifier("platform.confirmar")
                    }
                }.orvyaHeaderTint() }
            }
            .onAppear { if choice.isEmpty { choice = presets.first ?? "" } }
            // O aviso some quando o motivo muda.
            .onChange(of: choice) { _, _ in error = nil }
            .onChange(of: other) { _, _ in error = nil }
            .interactiveDismissDisabled(running)
        }
        .presentationDetents([.medium, .large])
    }
}

/// Textos em HTML dos andamentos (portal) como texto simples, sem WebKit.
enum PlatformHTML {
    static func plainText(_ html: String) -> String {
        var s = html
        for tag in ["<br>", "<br/>", "<br />", "</p>", "</div>", "</li>", "</h1>", "</h2>", "</h3>", "</tr>"] {
            s = s.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: "<li>", with: "• ", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
                        "&ordm;": "º", "&ordf;": "ª", "&sect;": "§", "&ndash;": "–", "&mdash;": "—"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// URL absoluta do Orvya web para as telas que ficam no navegador (ex.: Conectar com ODSign).
enum PlatformWeb {
    @MainActor static func url(_ path: String) -> URL? {
        URL(string: path, relativeTo: AppEnvironment.shared.baseURL)?.absoluteURL
    }
}

extension View {
    /// Rótulo e identificador de acessibilidade juntos (botões só de ícone).
    func platformIcon(_ label: String, _ identifier: String) -> some View {
        accessibilityLabel(label).accessibilityIdentifier(identifier)
    }
}

/// Selo de situação com o tom pelo código.
enum PlatformTone {
    static func envelope(_ status: String) -> StatusTone {
        switch status {
        case "sent", "delivered": .info
        case "correct", "expired": .warning
        case "completed": .success
        case "declined": .danger
        default: .neutral
        }
    }

    static func tenant(_ status: String) -> StatusTone {
        switch status {
        case "ACTIVE": .success
        case "TRIAL": .info
        case "PAST_DUE": .warning
        case "SUSPENDED", "CANCELED": .danger
        default: .neutral
        }
    }

    static func invoice(_ status: String) -> StatusTone {
        switch status {
        case "CONFIRMED", "RECEIVED", "RECEIVED_IN_CASH": .success
        case "OVERDUE": .danger
        case "PENDING", "AWAITING_RISK_ANALYSIS": .info
        case "REFUNDED", "REFUND_REQUESTED", "REFUND_IN_PROGRESS", "CHARGEBACK_REQUESTED", "CHARGEBACK_DISPUTE": .warning
        default: .neutral
        }
    }

    static func service(_ status: String) -> StatusTone {
        switch status {
        case "ok": .success
        case "warning": .warning
        case "error": .danger
        default: .neutral
        }
    }
}
