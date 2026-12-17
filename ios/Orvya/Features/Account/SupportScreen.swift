import OrvyaKit
import SwiftUI

/// Suporte (`/app/support` do web): conversa com o suporte (com `features.supportChat`), e-mail, central de ajuda com os
/// assuntos do site, vídeos e a versão do app.
struct SupportScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var settings: PublicSettings?
    @State private var page: AcctWebPage?

    init() {}

    /// Assuntos da central de ajuda (orvya.net/ajuda), com os títulos e descrições do site.
    private static let topics: [(title: String, tip: String, path: String, icon: OIcon)] = [
        ("Primeiros passos", "Crie seu acesso e volte ao escritório quando precisar.", "/ajuda/primeiros-passos/", .rocketLaunch),
        ("Agenda, atividades e workflows", "Faça a distribuição de prazos, tarefas, audiências e rotinas.", "/ajuda/agenda/", .calendarAlt),
        ("Processos e monitoramento", "Cadastre casos, acompanhe andamentos e administre as vagas de monitoramento.", "/ajuda/processos/", .folder),
        ("Publicações", "Configure os nomes pesquisados e encaminhe as publicações recebidas.", "/ajuda/publicacoes/", .bullhorn),
        ("Clientes e atendimentos", "Mantenha o histórico de pessoas, empresas, atendimentos e acessos ao portal.", "/ajuda/clientes/", .user),
        ("Documentos e assinaturas", "Guarde arquivos, gere modelos e use a integração de assinatura quando habilitada.", "/ajuda/documentos/", .fileAlt),
        ("Financeiro, honorários e cobranças", "Acompanhe contas, lançamentos, faturas e cobranças do escritório.", "/ajuda/financeiro/", .dollarSign),
        ("Cálculos jurídicos e previdenciários", "Revise parâmetros, consulte a memória e compare cenários.", "/ajuda/calculos/", .calculator),
        ("Relatórios e indicadores", "Escolha o conjunto de dados, filtre e exporte o relatório.", "/ajuda/relatorios/", .analytics),
        ("Conta, equipe e permissões", "Organize o escritório, os convites, a visibilidade e as notificações.", "/ajuda/escritorio/", .users),
        ("Resolução de problemas", "Identifique a origem de problemas recorrentes de acesso e de visualização.", "/ajuda/problemas/", .lifeRing),
    ]

    var body: some View {
        let me = session.me
        let firstName = SupportChatRules.callName(name: me?.user.name ?? "", nickname: me?.user.nickname)
        AcctScroll {
            VStack(alignment: .leading, spacing: 4) {
                Text("Olá, \(firstName)!").font(.oTitle).foregroundStyle(Color.oText)
                Text("Como podemos ajudar?").font(.oCallout).foregroundStyle(Color.oTextMuted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            contactCard
            Text("Central de ajuda").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader).padding(.top, OSpace.xs)
            ORowGroup {
                ForEach(Array(Self.topics.enumerated()), id: \.offset) { index, t in
                    if index > 0 { ODivider() }
                    Button { open(path: t.path) } label: {
                        AcctRowLabel(title: t.title, subtitle: t.tip, icon: t.icon, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            videos
            VStack(spacing: 4) {
                Text("Orvya para iPhone").font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted)
                Text("Versão \(AppEnvironment.appVersion)").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, OSpace.md)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("support.version")
        }
        .acctSafariSheet($page)
        .refreshable { await load() }
        .task { if settings == nil { await load() } }
        .accessibilityIdentifier("support.screen")
    }

    private var contactCard: some View {
        OSectionCard("Fale com a gente", icon: .userHeadset) {
            VStack(spacing: 0) {
                if session.me?.flag("supportChat") == true {
                    NavigationLink { AcctSupportChatScreen() } label: {
                        AcctRowLabel(title: "Conversar com o suporte",
                                     subtitle: "Atendimento pela equipe do Orvya, com o assistente virtual identificado como IA.",
                                     icon: .comments)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("support.chat")
                    ODivider()
                }
                Button {
                    if let url = URL(string: "mailto:\(SupportChatRules.supportEmail)") { openURL(url) }
                } label: {
                    AcctRowLabel(title: "Enviar e-mail", subtitle: SupportChatRules.supportEmail, icon: .envelope, showsChevron: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("support.email")
                ODivider()
                Button { open(path: "/ajuda") } label: {
                    AcctRowLabel(title: "Central de ajuda", subtitle: "Guias passo a passo e soluções para problemas comuns.",
                                 icon: .bookOpen, showsChevron: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("support.helpCenter")
            }
        }
    }

    @ViewBuilder
    private var videos: some View {
        if let list = settings?.videos, !list.isEmpty {
            Text("Aprenda mais sobre o Orvya").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader).padding(.top, OSpace.xs)
            ORowGroup {
                ForEach(Array(list.enumerated()), id: \.offset) { index, v in
                    if index > 0 { ODivider() }
                    Button {
                        if let url = URL(string: v.url) { page = AcctWebPage(url: url) }
                    } label: {
                        HStack(spacing: OSpace.md) {
                            AsyncImage(url: v.thumbnail.flatMap(URL.init(string:))) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                IconView(.playCircle, size: 20).foregroundStyle(Color.oTextMuted)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(Color.oSubtle)
                            }
                            .frame(width: 88, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .accessibilityHidden(true)
                            Text(v.title).font(.oCallout).foregroundStyle(Color.oText).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            IconView(.play, size: 16).foregroundStyle(Color.oTextMuted)
                        }
                        .padding(.vertical, OSpace.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Assistir: \(v.title)")
                }
            }
        }
    }

    private func open(path: String) {
        if let url = URL(string: "https://orvya.net\(path)") { page = AcctWebPage(url: url) }
    }

    private func load() async {
        if let s = try? await AccountProfileService(client: session.client).publicSettings() { settings = s }
    }
}
