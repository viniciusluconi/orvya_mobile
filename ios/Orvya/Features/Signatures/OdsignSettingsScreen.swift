import OrvyaKit
import SwiftUI

/// Configurações do ODSign (`/app/odsign/settings`): conta conectada, situação da conexão, guardar o PDF assinado,
/// sincronização, plano e uso no ODSign, atualizar dados e desconectar (administradores). Conectar, reconectar e trocar
/// de conta passam pelo Orvya no navegador (a volta do ODSign exige a sessão do navegador).
struct SigSettingsScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    @State private var loader: Loader<OdsignConnection>?
    @State private var busy = false
    @State private var confirmDisconnect = false

    private var service: OdsignService { OdsignService(client: session.client) }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { c in content(c) }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle("Configurações do ODSign")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if loader == nil {
                let service = service
                loader = Loader { try await service.connection(refresh: true) }
            }
        }
        .confirmationDialog("Desconectar o ODSign?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Desconectar", role: .destructive) { Task { await disconnect() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O Orvya para de enviar e de acompanhar envelopes, e a conexão é desfeita também no ODSign. Envelopes, vínculos e preferências continuam no Orvya.")
        }
    }

    private func content(_ c: OdsignConnection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                if !c.canManage {
                    OBanner(c.connected
                            ? "A conta ODSign \(c.account?.name ?? "") está conectada. Só administradores do escritório configuram a integração."
                            : "Peça a um administrador para conectar a conta ODSign do escritório.",
                            tone: .primary)
                } else {
                    accountCard(c)
                    if c.status != nil { archiveCard(c) }
                    if let plan = c.plan, c.status != nil { planCard(plan) }
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await loader?.load() }
        .accessibilityIdentifier("odsign.settings.screen")
    }

    private func accountCard(_ c: OdsignConnection) -> some View {
        OSectionCard("Conta ODSign", icon: .odsign, trailing: {
            OBadge(c.statusLabel ?? "Não conectada", tone: statusTone(c))
        }) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if c.status != nil {
                    OInfoRow("Conta", c.account?.name)
                    OInfoRow("Conectada como", c.connectedAs.map { "\($0.name)\($0.roleLabel.map { " · \($0)" } ?? "")" })
                    OInfoRow("Conectada por", c.connectedBy.map { "\($0.name ?? "")\(c.connectedAt.map { " em \(BR.dateTime($0, timeZone: timeZone))" } ?? "")" })
                    OInfoRow("Última conferência", c.lastCheckedAt.map { BR.dateTime($0, timeZone: timeZone) })
                }
                if let stopped = c.status, stopped != "ACTIVE" {
                    OBanner(c.reason ?? c.lastError ?? "Os envelopes e os vínculos continuam no Orvya.",
                            tone: stopped == "ACCOUNT_INACTIVE" ? .warning : .danger)
                }
                if c.connected {
                    OButton("Atualizar dados", icon: .syncAlt, variant: .secondary, fullWidth: true, isLoading: busy) {
                        Task { await refresh() }
                    }
                }
                if let url = SigWeb.url("/app/odsign/settings") {
                    OButton(c.status == nil ? "Conectar pelo navegador" : (c.connected ? "Trocar de conta pelo navegador" : "Reconectar pelo navegador"),
                            icon: .externalLink, variant: c.connected ? .outline : .primary, fullWidth: true) { openURL(url) }
                        .disabled(!c.oauthAvailable)
                        .accessibilityIdentifier("odsign.settings.web")
                    Text("A autorização do ODSign é feita no Orvya pelo navegador. Depois, volte para cá e puxe a tela para atualizar.")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                }
                if c.status != nil {
                    OButton("Desconectar", icon: .plugs, variant: .dangerGhost) { confirmDisconnect = true }
                        .disabled(busy)
                        .accessibilityIdentifier("odsign.settings.disconnect")
                }
            }
        }
    }

    private func archiveCard(_ c: OdsignConnection) -> some View {
        OSectionCard("Documentos assinados e sincronização", icon: .fileSignature) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OToggleRow("Guardar o PDF assinado nos documentos do contato ou do processo vinculado",
                           subtitle: "Cada envelope pode mudar essa escolha.",
                           isOn: Binding(get: { c.autoArchive }, set: { value in Task { await save(value) } }),
                           identifier: "odsign.settings.autoArchive")
                    .disabled(busy)
                OInfoRow("Última sincronização", c.lastSyncAt.map { "\(BR.dateTime($0, timeZone: timeZone)) (\(BR.relative($0)))" } ?? "Importando os envelopes da conta…")
                if let at = c.lastWebhookAt {
                    OInfoRow("Último aviso do ODSign", "\(BR.dateTime(at, timeZone: timeZone))\(c.lastWebhookEvent.map { " · \($0)" } ?? "")")
                }
                OButton("Sincronizar agora", icon: .syncAlt, variant: .secondary, fullWidth: true) { Task { await sync() } }
                    .disabled(!c.connected || busy)
            }
        }
    }

    private func planCard(_ plan: OdsignPlan) -> some View {
        OSectionCard("Plano no ODSign", icon: .creditCard) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OInfoRow("Plano", "\(plan.name ?? "—")\(plan.free ? " (gratuito)" : "")")
                let situation = [plan.statusLabel, plan.until.map { "até \(BR.date($0))" }].compactMap { $0 }.joined(separator: " ")
                if !situation.isEmpty { OInfoRow("Situação", situation) }
                ForEach([("envelopes", "Envelopes"), ("whatsapp", "Envios por WhatsApp"), ("sms", "Envios por SMS")], id: \.0) { item in
                    if let u = plan.usage(item.0) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.1).font(.oCallout).foregroundStyle(Color.oText)
                                Spacer()
                                Text(u.text).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                            }
                            if let limit = u.limit, limit > 0 {
                                OProgressBar(value: Double(min(u.used, limit)) / Double(limit), tone: u.used >= limit ? .danger : .primary)
                            }
                        }
                    }
                }
                if !plan.unavailable.isEmpty {
                    Text("Fora do plano: \(plan.unavailable.joined(separator: " · "))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                Text("O plano é contratado e alterado na conta ODSign.").font(.oFootnote).foregroundStyle(Color.oTextSubtle)
            }
        }
    }

    private func statusTone(_ c: OdsignConnection) -> OTone {
        switch c.status {
        case "ACTIVE": .success
        case "ACCOUNT_INACTIVE": .warning
        case nil: .neutral
        default: .danger
        }
    }

    // MARK: Ações

    private func perform(_ success: String, _ op: () async throws -> OdsignConnection) async {
        busy = true
        defer { busy = false }
        do {
            let c = try await op()
            loader?.set(c)
            toasts.success(c.message ?? success)
        } catch {
            await loader?.load()
            toasts.error(error)
        }
    }

    private func save(_ value: Bool) async {
        let service = service
        await perform("Preferência salva.") { try await service.saveConnection(autoArchive: value) }
    }

    private func refresh() async {
        let service = service
        await perform("Dados atualizados.") { try await service.refreshConnection() }
    }

    private func disconnect() async {
        let service = service
        busy = true
        defer { busy = false }
        do {
            let c = try await service.disconnect()
            loader?.set(c)
            toasts.success(c.revokedOnOdsign == false
                           ? "ODSign desconectado no Orvya. O ODSign não respondeu: confira em Configurações › API › Aplicativos conectados, no ODSign."
                           : "ODSign desconectado. Os envelopes e os vínculos continuam no Orvya.")
            ChangeFeed.shared.bump(.envelopes)
            await session.refresh()
        } catch {
            toasts.error(error)
        }
    }

    private func sync() async {
        let service = service
        busy = true
        defer { busy = false }
        do {
            let r = try await service.sync()
            toasts.success("Sincronizado: \(r.imported) novo(s) e \(r.updated) alterado(s).")
            ChangeFeed.shared.bump(.envelopes)
            await loader?.load()
        } catch {
            toasts.error(error)
        }
    }
}
