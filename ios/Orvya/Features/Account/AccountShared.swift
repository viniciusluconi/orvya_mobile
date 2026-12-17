import OrvyaKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit

// Peças compartilhadas pelas telas da conta, das configurações do escritório e do portal (grupo J). Todos os tipos
// levam o prefixo `Acct` para não colidir com os de outros grupos no mesmo alvo.

extension ActionRunner {
    /// Executa a ação; no sucesso mostra o toast (depois da confirmação do servidor), na falha mostra o erro geral.
    @discardableResult
    func acctPerform(_ toasts: ToastCenter, success: String?, _ action: (_ idempotencyKey: String) async throws -> Void) async -> Bool {
        let ok = await run(action)
        if ok {
            if let success { toasts.success(success) }
        } else if let error, error != .cancelled {
            toasts.error(error.userMessage)
        }
        return ok
    }
}

/// Toast de uma ação em lote (x de y concluídos).
@MainActor
func acctBulkToast(_ toasts: ToastCenter, done: Int, total: Int, failure: String?) {
    if failure == nil {
        toasts.success(done == 1 ? "1 item atualizado." : "\(done) itens atualizados.")
    } else if done > 0 {
        toasts.info("\(done) de \(total) concluídos. \(failure ?? "")")
    } else {
        toasts.error(failure ?? APIError.genericMessage)
    }
}

// MARK: - Navegador

/// Endereço aberto no navegador do sistema dentro do app (central de ajuda, vídeos, autorização do ODSign).
struct AcctWebPage: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
}

struct AcctSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = .oPrimary
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

extension View {
    func acctSafariSheet(_ page: Binding<AcctWebPage?>) -> some View {
        sheet(item: page) { p in
            AcctSafariView(url: p.url).ignoresSafeArea()
        }
    }
}

// MARK: - Imagens

/// Imagem baixada da API (foto do perfil, logotipo), com o substituto enquanto carrega ou quando não há imagem.
struct AcctRemoteImage<Placeholder: View>: View {
    /// Muda para recarregar (depois de enviar uma nova imagem).
    let version: Int
    let fetch: () async throws -> DownloadedFile
    /// Preenche o quadro (foto do perfil) ou cabe nele (logotipo).
    var fill = true
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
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

/// Foto do perfil (quando há) ou as iniciais no círculo do web.
struct AcctAvatar: View {
    let name: String
    let hasPhoto: Bool
    var size: CGFloat = 44
    var version = 0

    @Environment(SessionStore.self) private var session

    var body: some View {
        if hasPhoto {
            AcctRemoteImage(version: version, fetch: { try await AccountProfileService(client: session.client).photo() }) {
                OAvatar(name: name, size: size)
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
        } else {
            OAvatar(name: name, size: size)
        }
    }
}

/// Imagem escolhida nas Fotos, convertida para JPEG e reduzida até caber no limite do servidor.
@MainActor
enum AcctImagePrep {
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
            // Fundo branco: o JPEG não tem transparência (o PNG transparente ficava com o fundo preto).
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

// MARK: - Linhas e cartões

/// Linha de navegação dentro de um `ORowGroup`: ícone, título, subtítulo opcional, valor e seta. O destino é empilhado
/// na pilha da seção (`NavigationLink` com destino).
struct AcctNavLink<Destination: View>: View {
    let title: String
    var subtitle: String?
    var icon: OIcon?
    var value: String?
    var identifier: String?
    @ViewBuilder var destination: () -> Destination

    init(_ title: String, subtitle: String? = nil, icon: OIcon? = nil, value: String? = nil, identifier: String? = nil,
         @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.value = value
        self.identifier = identifier
        self.destination = destination
    }

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            AcctRowLabel(title: title, subtitle: subtitle, icon: icon, value: value, showsChevron: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// Conteúdo de uma linha de configuração (ícone solto no cinza, título, subtítulo, valor e seta).
struct AcctRowLabel: View {
    let title: String
    var subtitle: String?
    var icon: OIcon?
    var value: String?
    var tint: Color = .oText
    var showsChevron = true

    var body: some View {
        HStack(spacing: OSpace.md) {
            if let icon {
                IconView(icon, size: 16)
                    .foregroundStyle(tint == .oText ? Color.oTextMuted : tint)
                    .frame(width: 20)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.oCallout).foregroundStyle(tint)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: OSpace.sm)
            if let value { Text(value).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1) }
            if showsChevron { OChevron() }
        }
        .frame(minHeight: 48)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

/// Par rótulo/valor numa linha só (valor à direita), como as linhas de resumo do web.
struct AcctValueRow<Trailing: View>: View {
    let label: String
    @ViewBuilder var trailing: () -> Trailing

    init(_ label: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.label = label
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: OSpace.md) {
            Text(label).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            Spacer(minLength: OSpace.sm)
            trailing()
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }
}

extension AcctValueRow where Trailing == AcctValueText {
    init(_ label: String, value: String) {
        self.init(label) { AcctValueText(text: value) }
    }
}

struct AcctValueText: View {
    let text: String
    var body: some View {
        Text(text.isEmpty ? "—" : text)
            .font(.oSubheadlineMedium)
            .foregroundStyle(Color.oText)
            .multilineTextAlignment(.trailing)
    }
}

/// Texto de apoio abaixo de um grupo (o rodapé das seções do iOS, no cinza do web).
struct AcctFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.oFootnote)
            .foregroundStyle(Color.oTextMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, OSpace.xs)
    }
}

/// Bolinha de situação com o texto (integrações, chat de suporte).
struct AcctStatusLine: View {
    let text: String
    var tone: OTone = .neutral

    var body: some View {
        HStack(spacing: 6) {
            ODot(color: tone.color)
            Text(text).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Tela rolável padrão das telas de conta e configurações: fundo cinza, cartões empilhados, largura legível no iPad.
struct AcctScroll<Content: View>: View {
    var spacing: CGFloat = OSpace.lg
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .oScreenBackground(.oCanvas)
    }
}

// MARK: - Listas

extension View {
    /// `List` no desenho das listas do app (o mesmo do `OPagedList`): seções em cartões brancos arredondados sobre o
    /// fundo cinza, com divisórias finas. Linhas com `.listRowBackground(Color.oSurface)`; cabeçalhos, vazios e erros com
    /// `.listRowBackground(Color.clear)` (e `.padding(.horizontal, -OSpace.page)` para ocupar a largura toda).
    func acctCardList() -> some View {
        listStyle(.insetGrouped)
            .listSectionSpacing(OSpace.md)
            .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .environment(\.defaultMinListRowHeight, 1)
    }
}

// MARK: - Confirmação digitada

/// Confirmação que pede para digitar um texto (zona de perigo: "LIMPAR" ou o nome do escritório).
struct AcctTypeToConfirmSheet: View {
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
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    Text(message).font(.oCallout).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                    if let warning { OBanner(warning, tone: .danger) }
                    OTextField("Digite \(expected) para confirmar", text: $typed, placeholder: expected,
                               autocapitalization: .never, identifier: "account.confirmText")
                    OButton(confirmLabel, variant: .danger, size: .large, fullWidth: true, isLoading: running) {
                        Task {
                            running = true
                            await onConfirm()
                            running = false
                            dismiss()
                        }
                    }
                    .disabled(typed.trimmingCharacters(in: .whitespaces) != expected)
                    .accessibilityIdentifier("account.confirmDanger")
                }
                .padding(OSpace.page)
                .oReadableWidth(640)
            }
            .scrollDismissesKeyboard(.interactively)
            .oScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(running)
    }
}

// MARK: - Endereço

/// UFs do Brasil.
enum AcctUF {
    static let all = ["AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ",
                      "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO"]

    /// Opções do `OSelectField` com "Selecione" vazio.
    static var options: [(String, String)] { [("", "UF")] + all.map { ($0, $0) } }
}

/// Endereço pela ViaCEP (como o web), para preencher só o que estiver vazio.
enum AcctViaCep {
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

// MARK: - Datas

extension SessionStore {
    /// Fuso das preferências da pessoa (padrão São Paulo).
    var acctTimeZone: TimeZone { me?.timeZone ?? .saoPaulo }
}
