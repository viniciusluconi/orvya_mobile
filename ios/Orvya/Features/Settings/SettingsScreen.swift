import OrvyaKit
import SwiftUI

/// Configurações do escritório (`/app/config` do web, só administradores): escritório, equipe, acesso, segurança,
/// etiquetas, tabelas, feriados, workflows, integrações e lixeira. Plano e assinatura ficam fora (Plano de uso, só
/// leitura).
struct SettingsScreen: View {
    @Environment(SessionStore.self) private var session

    init() {}

    var body: some View {
        let me = session.me
        Group {
            if session.member?.can(.adminAccess) != true {
                OEmptyState(icon: .lock, title: "Acesso restrito", message: "Somente administradores do escritório acessam as configurações.")
            } else {
                AcctScroll {
                    if me?.isReadOnly == true {
                        OBanner("O escritório está em modo somente leitura: as alterações ficam bloqueadas até a regularização.",
                                tone: .warning, icon: .lock)
                    }
                    officeGroup
                    organizationGroup
                    integrationsGroup
                }
                .refreshable { await session.refresh() }
            }
        }
        .accessibilityIdentifier("settings.screen")
    }

    private var officeGroup: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text("Escritório").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader)
            ORowGroup {
                AcctNavLink("Escritório", subtitle: "Dados, logotipo e zona de perigo", icon: .building, identifier: "settings.office") {
                    CfgOfficeScreen()
                }
                ODivider()
                AcctNavLink("Equipe", subtitle: "Equipes para restringir o acesso aos processos", icon: .users, identifier: "settings.teams") {
                    CfgTeamsScreen()
                }
                ODivider()
                AcctNavLink("Acesso", subtitle: session.me?.feature("customerPortal") == false ? "Usuários, convites e perfis de acesso"
                    : "Usuários, convites, perfis de acesso e clientes do portal", icon: .lock, identifier: "settings.access") {
                    CfgAccessScreen()
                }
                ODivider()
                AcctNavLink("Segurança", subtitle: "Sessões abertas dos usuários", icon: .shieldCheck, identifier: "settings.security") {
                    CfgSecurityScreen()
                }
            }
        }
    }

    private var organizationGroup: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text("Organização").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader)
            ORowGroup {
                AcctNavLink("Etiquetas", subtitle: "Para contatos, processos e atendimentos", icon: .tag, identifier: "settings.tags") {
                    CfgTagsScreen()
                }
                ODivider()
                AcctNavLink("Tabelas", subtitle: "Títulos de tarefas, eventos, prazos e audiências", icon: .table, identifier: "settings.tables") {
                    CfgTablesScreen()
                }
                ODivider()
                AcctNavLink("Feriados", subtitle: "Forenses, municipais e estaduais na contagem de prazos", icon: .calendar,
                            identifier: "settings.holidays") {
                    CfgHolidaysScreen()
                }
                if session.me?.feature("workflows") != false {
                    ODivider()
                    AcctNavLink("Workflows", subtitle: "Listas de atividades predefinidas", icon: .sitemap, identifier: "settings.workflows") {
                        CfgWorkflowsScreen()
                    }
                }
                ODivider()
                AcctNavLink("Lixeira", subtitle: "Contatos, processos e atendimentos excluídos", icon: .trashAlt, identifier: "settings.trash") {
                    CfgTrashScreen()
                }
            }
        }
    }

    private var integrationsGroup: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text("Integrações").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader)
            ORowGroup {
                AcctNavLink("Integrações", subtitle: "ODSign, cobranças e agenda no calendário", icon: .plug, identifier: "settings.integrations") {
                    CfgIntegrationsScreen()
                }
            }
        }
    }
}
