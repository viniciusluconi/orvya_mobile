import OrvyaKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit

// Peças compartilhadas pelas telas do grupo Conta (perfil, configurações, plano, suporte, pesquisa e integrações).
// Todos os tipos levam o prefixo `Account` para não colidir com os de outros grupos no mesmo alvo.

/// Consulta do estado de uma tela: mantém o valor anterior quando a atualização falha por rede ou é cancelada.
@MainActor
func accountFetch<T>(_ current: LoadState<T>, _ operation: () async throws -> T) async -> LoadState<T> {
    do {
        return .loaded(try await operation())
    } catch APIError.cancelled {
        return current
    } catch is CancellationError {
        return current
    } catch {
        if case .loaded = current, (error as? APIError)?.isNetwork == true { return current }
        return .failed(error)
    }
}

/// Conteúdo de uma consulta: carregando, erro (sem conexão, acesso negado, plano) ou o valor.
struct AccountLoadView<Value, Content: View>: View {
    let state: LoadState<Value>
    let retry: () async -> Void
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        switch state {
        case .idle, .loading:
            LoadingStateView()
        case let .loaded(value):
            content(value)
        case let .failed(error):
            ErrorStateView(error: error, retry: retry)
        }
    }
}

extension ActionRunner {
    /// Executa a ação; no sucesso mostra o toast (só depois da confirmação do servidor), na falha mostra o erro.
    @discardableResult
    func perform(_ toasts: ToastCenter, success: String?, _ action: (_ idempotencyKey: String) async throws -> Void) async -> Bool {
        let ok = await run(action)
        if ok {
            if let success { toasts.success(success) }
        } else if let error, error != .cancelled {
            toasts.error(error.userMessage)
        }
        return ok
    }
}

/// URL para `.sheet(item:)`.
struct AccountWebPage: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Navegador do sistema dentro do app (central de ajuda, vídeos, autorização do ODSign).
struct AccountSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

extension View {
    func accountSafariSheet(_ page: Binding<AccountWebPage?>) -> some View {
        sheet(item: page) { p in
            AccountSafariView(url: p.url).ignoresSafeArea()
        }
    }
}

/// Linha de status com a bolinha colorida (situação das integrações e do plano).
struct AccountStatusLine: View {
    let text: String
    var tone: StatusTone = .neutral

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(tone.color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(text).font(.orvya(.subheadline)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Imagem baixada da API (foto do perfil, logotipo), com o substituto enquanto carrega ou quando não há imagem.
struct AccountRemoteImage<Placeholder: View>: View {
    /// Muda para recarregar (depois de enviar uma nova imagem).
    let version: Int
    let fetch: () async throws -> DownloadedFile
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                placeholder()
            }
        }
        .task(id: version) {
            if let file = try? await fetch(), let img = UIImage(data: file.data) {
                image = img
            } else {
                image = nil
            }
        }
    }
}

/// Foto do perfil ou iniciais.
struct AccountAvatar: View {
    let name: String
    let hasPhoto: Bool
    var size: CGFloat = 44
    var version = 0

    @Environment(SessionStore.self) private var session

    var body: some View {
        if hasPhoto {
            AccountRemoteImage(version: version, fetch: { try await AccountProfileService(client: session.client).photo() }) {
                AvatarView(name: name, size: size)
            }
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
        } else {
            AvatarView(name: name, size: size)
        }
    }
}

/// Imagem escolhida nas Fotos, convertida para JPEG e reduzida até caber no limite do servidor.
@MainActor
enum AccountImagePrep {
    static func jpeg(from item: PhotosPickerItem, maxBytes: Int, maxSide: CGFloat = 1600) async -> Data? {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return nil }
        return jpeg(image, maxBytes: maxBytes, maxSide: maxSide)
    }

    static func jpeg(_ image: UIImage, maxBytes: Int, maxSide: CGFloat) -> Data? {
        var side = maxSide
        while side >= 200 {
            let scale = min(1, side / max(image.size.width, image.size.height))
            let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            // Fundo branco: o JPEG não tem transparência, e o PNG transparente (logotipo) ficava com o fundo preto.
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            for quality in [0.85, 0.7, 0.55] {
                if let d = resized.jpegData(compressionQuality: quality), d.count <= maxBytes { return d }
            }
            side *= 0.7
        }
        return nil
    }
}

/// Confirmação que pede para digitar um texto (zona de perigo: "LIMPAR" ou o nome do escritório).
struct AccountTypeToConfirmSheet: View {
    let title: String
    let message: String
    let warning: String?
    let expected: String
    let confirmLabel: String
    let onConfirm: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text(message)
                        if let warning { Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(Color.statusDanger) }
                    }
                    Section {
                        TextField(expected, text: $typed)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("account.confirmText")
                    } header: {
                        Text("Digite \(expected) para confirmar")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            // A ação destrutiva fixa embaixo, em vermelho; só libera com o texto de confirmação digitado.
            .orvyaBottomAction(confirmLabel, role: .destructive, isEnabled: typed.trimmingCharacters(in: .whitespaces) == expected,
                               isLoading: running, identifier: "account.confirmDanger") {
                Task {
                    running = true
                    await onConfirm()
                    running = false
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// UFs do Brasil (`UFS` do pacote compartilhado).
enum AccountUF {
    static let all = ["AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO"]
}

/// Endereço pela ViaCEP (como o web), preenchendo só o que estiver vazio.
enum AccountViaCep {
    struct Result: Sendable {
        let street: String
        let district: String
        let city: String
        let state: String
    }

    static func lookup(_ cep: String) async -> Result? {
        let digits = cep.filter(\.isNumber)
        guard digits.count == 8, let url = URL(string: "https://viacep.com.br/ws/\(digits)/json/") else { return nil }
        guard let response = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: response.0) as? [String: Any], obj["erro"] == nil else { return nil }
        return Result(street: obj["logradouro"] as? String ?? "", district: obj["bairro"] as? String ?? "",
                      city: obj["localidade"] as? String ?? "", state: obj["uf"] as? String ?? "")
    }
}
