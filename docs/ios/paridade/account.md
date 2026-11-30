# Paridade iOS — grupo Conta (perfil, troca de escritório, configurações, integrações, plano, suporte e pesquisa)

Fontes: `frontend/apps/web/src/modules/{profile,admin,integrations,plan,support,supportChat,search}` e
`backend/app/Modules/{Me,Auth,Office,Activities (tabelas e feriados),Subscription,Support/Site/AppChatController,Search,Odsign,Asaas}`.
Inventários: `docs/ios/inventario/A-conta-plano.md` (§1, 3, 6, 8–11) e `D-financeiro-calculos-ia-admin.md` (§4.3, 5).

Abreviações das colunas: **Impl.** = arquivo em `ios/Orvya/Features/Account/` (interface) e em `ios/OrvyaKit/Sources/OrvyaKit/`
(dados); **Teste** = `AccountDecodingTests` (unidade, `OrvyaKitTests`), `Account*IntegrationTests` (integração,
`OrvyaIntegrationTests/AccountIntegrationTests.swift`) e `AccountFlowTests` (interface, `OrvyaUITests`). A coluna Evidência
fica vazia até o CI rodar; nenhuma linha está como `verificado`.

## Meu perfil

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Identificação: nome e apelido (Cancelar/Salvar) | todos; vale em modo leitura | Meu perfil › Identificação, Salvar na barra | `GET/PUT /me/profile` | ProfileView.swift (`ProfileIdentificationView`), `AccountProfileService.updateProfile` | testProfileNicknameRoundTrip; AccountFlowTests.testProfileNicknameEditAndRestore | | implementado |
| Enviar ou trocar foto (JPG/PNG/WEBP ≤ 5 MB) | todos | PhotosPicker; a imagem é reduzida para JPEG ≤ 5 MB | `POST /me/photo` (multipart `file`) | `ProfileIdentificationView`, `AccountImagePrep`, `uploadPhoto` | testPhotoUploadReadAndRemove | | implementado |
| Remover foto (com confirmação) | todos | "Remover foto" + confirmação | `DELETE /me/photo` | `ProfileIdentificationView` | testPhotoUploadReadAndRemove | | implementado |
| Avatar com a foto | todos | `AccountAvatar` baixa a foto | `GET /me/photo`, `GET /users/{id}/photo` | AccountSupportViews.swift | testPhotoUploadReadAndRemove | | implementado |
| E-mail só leitura ("procure o suporte") | todos | Identificação › Acesso | `/auth/me` | `ProfileIdentificationView` | — | | implementado |
| Informar/alterar celular (some em impersonação) | todos | sheet "Alterar celular" com validação de DDD | `PUT /auth/phone` | `ProfilePhoneSheet`, `ProfileRules.validateMobile` | testProfileRules; testPhoneAndPasswordValidationWithoutChangingCredentials | | implementado |
| Alterar senha (encerra as outras sessões) | todos | sheet "Alterar senha atual" (Identificação e Segurança) | `PUT /auth/password` | `ProfilePasswordSheet` | testProfileRules; testPhoneAndPasswordValidationWithoutChangingCredentials | | implementado |
| Notificações: rádio de canal por tipo (11 tipos; ODSign só com o módulo) | todos | Meu perfil › Notificações, um Picker por tipo | `GET/PUT /me/preferences` (`notificationPrefs`, mescla no servidor) | `ProfileNotificationsView`, `NotificationPreferences` | testNotificationPreferencesReadAndWriteLikeTheWeb; testPreferencesTimezoneAndNotificationsMerge | | implementado |
| Coluna "Celular" (push) por tipo, indisponível quando a área de notificações está desligada | todos | Toggle "Receber no celular" em cada tipo | `notificationPrefs.push.*` | `ProfileNotificationsView` | testNotificationPreferencesReadAndWriteLikeTheWeb; testPreferencesTimezoneAndNotificationsMerge; AccountFlowTests.testProfileSectionsOpen | | implementado |
| (iOS) Pedir autorização de notificações no aparelho | todos | "Permitir notificações neste iPhone" (`PushCoordinator.shared.requestAuthorization()`), ou atalho para os Ajustes quando negado | `POST /me/devices` (pelo PushCoordinator) | `ProfileNotificationsView.pushRow` | — | | adaptado: recurso nativo do iOS, sem equivalente no web |
| Andamentos: incluir "processos que sou envolvido" e "todos os públicos" | todos | dois Toggles na seção Andamentos | `notificationPrefs.movementsScope` | `NotificationPreferences.setMovementsScope` | testNotificationPreferencesReadAndWriteLikeTheWeb | | implementado |
| Compromissos do dia e Relatório do dia (todos os dias, dias úteis, nunca) | todos | Picker por tipo | `notificationPrefs.dailyDigest/dailyReport` | `NotificationPreferences` | testNotificationPreferencesReadAndWriteLikeTheWeb | | implementado |
| Cartão "WhatsApp do Orvya" (avisos da conta e novidades) | com `features.whatsappNotices` e canal disponível | seção no fim de Notificações; cada chave grava na hora | `GET/PUT /me/whatsapp` | `ProfileWhatsAppSection` | testProfilePreferencesPrivacyAndWhatsApp; testWhatsAppAndPublicSettingsDecode | | implementado |
| Agenda › Fuso horário (select, Cancelar/Salvar) | todos | Meu perfil › Fuso horário | `PUT /me/preferences { timezone }` | `ProfileTimeZoneView`, `TimeZoneOptions` | testPreferencesTimezoneAndNotificationsMerge | | implementado |
| Agenda › Feed iCal (copiar, passo a passo, gerar novo link, Apple Calendar, Outlook) | todos (não em impersonação) | no grupo Agenda/Atividades | `GET /me/ical-url`, `POST /me/ical-url/rotate` | — (grupo activities) | — | | adaptado: o feed iCal fica no grupo Agenda (activities), por decisão de coordenação |
| Segurança › Sessões ativas (aparelho, IP, último acesso, início, "Sessão atual") | todos | Meu perfil › Segurança | `GET /auth/sessions` | `ProfileSecurityView`, `ProfileRules.describeUserAgent` | testSessionsRevokeAnotherOwnSession; AccountFlowTests.testProfileSectionsOpen | | implementado |
| Encerrar uma sessão | todos | botão "Encerrar" e swipe | `DELETE /auth/sessions/{id}` | `ProfileSecurityView.revoke` | testSessionsRevokeAnotherOwnSession | | implementado |
| Encerrar outras sessões (com confirmação, contagem de falhas) | todos | "Encerrar outras sessões" + confirmação | `DELETE /auth/sessions/{id}` em lote | `ProfileSecurityView.revoke` | testSessionsRevokeAnotherOwnSession | | implementado |
| (iOS) Bloqueio do app por Face ID/Touch ID | todos | `AppLockToggle()` na seção de acesso de Segurança | — (local) | ProfileView.swift; `ios/Orvya/Core/AppLock.swift` (base) | — | | adaptado: recurso nativo do iOS; a autenticação continua no servidor |
| Conta Google: desconectar (pede a senha) | todos, com conta ligada | Segurança › Conta Google › Desconectar (alerta com senha) | `DELETE /auth/google/link { password }` | `ProfileSecurityView.unlinkGoogle`, `AccountProfileService.unlinkGoogle` | testRequestsSendTheWebBodies; testGoogleUnlinkWithoutLinkIsANoOp | | implementado |
| Conta Google: conectar | todos, com login Google ligado | texto orientando o uso do navegador | `POST /auth/google/link` → `{ url }` | `ProfileSecurityView.googleSection` | — | | fora do iOS: o estado OAuth fica num cookie gravado na resposta da API (`GoogleAuthService::redirectToGoogle`, `OAUTH_COOKIE`) e o callback volta ao domínio web; o navegador do iOS não tem esse cookie nem a sessão do app |
| Privacidade: "Não usar meus dados na medição de anúncios" | todos | Meu perfil › Privacidade, Toggle que grava na hora | `GET/PUT /me/privacy` | `ProfilePrivacyView` | testPrivacyToggleAndRestore; AccountFlowTests.testProfileSectionsOpen | | implementado |
| Link da Política de Privacidade | todos | abre o site no navegador | — | `ProfilePrivacyView` | — | | implementado |
| Excluir minha conta | todos | Meu perfil › "Excluir minha conta" → `AccountDeletionView` | `GET/POST /me/account-deletion` | ProfileView.swift (atalho); `ios/Orvya/Features/AccountDeletion` (outro grupo) | — | | adaptado: exigência da App Store 5.1.1(v), contrato novo no backend |

## Troca de escritório

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lista de escritórios (o atual marcado) no menu do avatar, com mais de um vínculo | quem tem 2+ vínculos; bloqueado em impersonação | Menu › Conta › Trocar de escritório | `/auth/me` (`memberships`) | ProfileView.swift (`SwitchTenantView`) | testIdentityMatchesWebFormat (base) | | implementado |
| Trocar de escritório e recarregar a sessão | idem | toque no escritório → `session.switchTenant` | `POST /auth/switch-tenant` | `SwitchTenantView.choose` | testSwitchTenantToForeignOfficeIsNotFound | | implementado |

## Configurações do escritório (`admin.access`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| "Acesso restrito" para quem não é administrador | não admin | tela vazia com o aviso | 403 do servidor | AdminHomeView.swift | testCollaboratorIsDeniedEverywhereInAdmin | | implementado |
| Abas/atalhos: Plano de uso, Modelos de documento, Integrações, Workflows, Publicações | admin; plano `workflows`/`publications` | seção "Outras configurações" | — | `AdminHomeView` | — | | adaptado: só o atalho de Publicações (com o plano) ficou; Modelos de documento saiu em 30/11/2026 (decisão do dono do produto) |
| Dados do escritório (nome, e-mail, telefone, endereço, site, CPF/CNPJ, CCM, OAB, áreas, prazos no fim do ano) | admin | Configurações › Escritório | `GET /office` | `AdminOfficeView`, `OfficeAdminService.office` | testOfficeUsageMembersTeamsSessions; testOfficeDataRoundTripAndUsage | | implementado |
| Editar dados do escritório (com endereço e suspensão 20/12–20/01) | admin; bloqueado em modo leitura | sheet "Editar dados do escritório" | `PUT /office` | `AdminOfficeFormSheet`, `OfficeUpdate` | testOfficeDataRoundTripAndUsage | | implementado |
| CEP preenche o endereço (ViaCEP) | admin | ao digitar o CEP | `https://viacep.com.br/ws/{cep}/json/` | `AccountViaCep` | — | | implementado |
| Logotipo: enviar/trocar (PNG/JPG/GIF ≤ 1 MB), ver e remover | admin | seção Logotipo com PhotosPicker; JPEG reduzido até 1 MB | `GET/POST/DELETE /office/logo` | `AdminOfficeView.logoSection` | testLogoUploadAndRemove | | implementado |
| Cartão "Análise com IA" (provedores) | `features.aiAnalysisSetup` | seção no Escritório | `GET /office/ai-analysis` | `AdminOfficeView`, `OfficeAiSettings.providerText` | testTitleItemsHolidaysAndAi | | implementado |
| Créditos de IA: saldo, franquia, usados no mês, origem e validade, custo por tarefa, extrato | `features.aiCredits` | Escritório › Créditos de IA | `GET /office/ai-credits` | `AdminAiCreditsView` | testTitleItemsHolidaysAndAi; testOfficeDataRoundTripAndUsage | | implementado |
| Créditos de IA: comprar pacote e pagar pedidos (Pix, boleto, cartão) | `plan.manage` | não aparece | `POST /office/ai-credits/purchase`, `/subscription/invoices/{id}/{pix,boleto,card}` | — | — | | adaptado: venda de bem digital fora do In-App Purchase (App Review 3.1.1); o iOS mostra saldo e extrato sem preço nem link de compra |
| Zona de perigo: limpar dados do financeiro (digitar LIMPAR) | admin | sheet com o texto de confirmação | `POST /office/maintenance/cleanup-financial` | `AdminOfficeView`, `AccountTypeToConfirmSheet` | testCollaboratorIsDeniedEverywhereInAdmin (permissão) | | implementado |
| Zona de perigo: limpeza de conta (digitar o nome do escritório) | admin | idem | `POST /office/maintenance/cleanup-account` | idem | — | | implementado |
| Usuários: lista com busca e "Apenas ativos" | admin | Acesso › Usuários, `.searchable` + Toggle | `GET /office/members?q&activeOnly` | AdminAccessView.swift (`AdminMembersList`) | testMemberInviteEditResendDeactivateAndDelete; AccountFlowTests.testAdminAccessListsTheSignedInUser | | implementado |
| Vagas do plano ("x de y usuários") e bloqueio do convite sem vaga | admin | linha "Vagas"; botão de adicionar desabilitado | `GET /office/usage` | `AdminMembersList` | testOfficeDataRoundTripAndUsage | | implementado |
| Banner "Conhecer planos" sem vagas | admin | texto informativo, sem link para planos | — | `AdminMembersList` | — | | adaptado: sem chamada para contratação no iOS (App Review 3.1.1) |
| Adicionar usuário (convite): nome, e-mail, perfil, administrador, financeiro, honorários, painel do perfil | admin | sheet "Adicionar usuário" com o painel "pode/não pode" | `POST /office/members` | `AdminMemberFormSheet`, `MemberInvite`, `AccessProfileInfo` | testMemberInviteEditResendDeactivateAndDelete | | implementado |
| Editar perfil e acessos | admin | toque na linha ou menu de contexto | `PATCH /office/members/{id}` | `AdminMemberFormSheet`, `MemberUpdate` | testMemberInviteEditResendDeactivateAndDelete | | implementado |
| Desativar (com confirmação) e reativar | admin | swipe e menu de contexto | `PATCH /office/members/{id} { status }` | `AdminMembersList.setStatus` | testMemberInviteEditResendDeactivateAndDelete; testSelfDeactivationAndSelfDeletionAreRefused | | implementado |
| Excluir usuário (com confirmação) | admin | swipe e menu de contexto | `DELETE /office/members/{id}` | `AdminMembersList.remove` | testMemberInviteEditResendDeactivateAndDelete; testSelfDeactivationAndSelfDeletionAreRefused | | implementado |
| Reenviar convite | admin | swipe à esquerda e menu de contexto | `POST /office/members/{id}/resend-invite` | `AdminMembersList.resend` | testMemberInviteEditResendDeactivateAndDelete | | implementado |
| Lote: reenviar convites, desativar, reativar, excluir | admin | "Selecionar" + menu "Ações" na barra inferior, com confirmação | as rotas acima, uma por item | `AdminMembersList.runBulk` | — | | implementado |
| Clientes do portal: lista e busca | admin; plano `customerPortal` | Acesso › Clientes | `GET /office/portal-clients?q` | `AdminPortalClientsList` | testPortalClientInviteAndDeactivate | | implementado |
| Adicionar cliente ao portal (contato com e-mail preenchido) | idem | sheet com EntityPicker de clientes | `POST /office/portal-clients`, `GET /contacts/{id}` | `AdminPortalClientSheet` | testPortalClientInviteAndDeactivate | | implementado |
| Desativar/reativar acesso e reenviar convite do portal | idem | swipe e menu de contexto | `PATCH /office/portal-clients/{id}`, `POST …/resend-invite` | `AdminPortalClientsList` | testPortalClientInviteAndDeactivate | | implementado |
| Lote do portal: reenviar, desativar, reativar | idem | "Selecionar" + "Ações" | idem | `AdminPortalClientsList.runBulk` | — | | implementado |
| Equipes: lista (nome, envolvidos, pessoas) e estado vazio | admin | — | `GET /office/teams` | AdminTeamsTablesView.swift (`AdminTeamsView`) | testTeamCrud | | fora do iOS: saiu das Configurações a pedido do dono do produto (30/11/2026); segue no web |
| Adicionar/editar equipe (nome ≤ 80, envolvidos ≥ 1) | admin | — | `POST /office/teams`, `PUT /office/teams/{id}`, `GET /office/teams/{id}` | `AdminTeamFormSheet` | testTeamCrud | | fora do iOS: saiu das Configurações a pedido do dono do produto (30/11/2026); segue no web |
| Excluir equipe (individual e lote) | admin | — | `DELETE /office/teams/{id}` | `AdminTeamsView.delete` | testTeamCrud | | fora do iOS: saiu das Configurações a pedido do dono do produto (30/11/2026); segue no web |
| Tabelas de títulos por tipo (Tarefas, Eventos, Prazos, Audiências) | admin | — | `GET /activity-title-items/{type}` | `AdminTablesView`, `AdminTitleItemsList` | testTitleItemsCrud | fora do iOS: saiu das Configurações a pedido do dono do produto (30/11/2026); segue no web |
| Cadastrar/editar item (título ≤ 500, observação padrão ≤ 10000) | admin | sheet | `POST/PUT /activity-title-items/{type}[/{id}]` | `AdminTitleItemSheet` | testTitleItemsCrud; AccountFlowTests.testAdminTitleItemCreateAndDelete | | implementado |
| Excluir item (individual e lote) | admin | swipe, menu de contexto, "Selecionar" | `DELETE /activity-title-items/{type}/{id}` | `AdminTitleItemsList.delete` | testTitleItemsCrud; AccountFlowTests.testAdminTitleItemCreateAndDelete | | implementado |
| Feriados por ano (nacionais e do escritório) | admin | — | `GET /holidays?year=` | `AdminHolidaysView` | testHolidaysAddListAndRemove | fora do iOS: saiu das Configurações a pedido do dono do produto (30/11/2026); segue no web |
| Adicionar feriado (nome, data, abrangência, UF, cidade; repete o último local) | admin | sheet "Adicionar feriado" | `POST /holidays` | `AdminHolidaySheet`, `HolidayInput` | testHolidaysAddListAndRemove; testRequestsSendTheWebBodies | | implementado |
| Remover feriado do escritório (com confirmação) | admin | swipe e menu de contexto | `DELETE /holidays/{id}` | `AdminHolidaysView` | testHolidaysAddListAndRemove | | implementado |
| Segurança do escritório: sessões dos membros | admin | — | `GET /office/security/sessions` | `AdminSecurityView` | testOfficeSessionsListsCurrent | fora do iOS: saiu das Configurações a pedido do dono do produto (30/11/2026); segue no web |
| Encerrar as sessões de todos (menos a atual) | admin; vale em modo leitura | botão + confirmação | `POST /office/security/logout-all` | `AdminSecurityView` | testCollaboratorIsDeniedEverywhereInAdmin (permissão) | | implementado |
| Faturamento (numeração e retenções) | admin; plano `financial` | — | `GET/PUT /office/billing-settings` | — | — | | fora do iOS: não é aba de Configurações no web; fica no Financeiro (grupo financial) |

## Integrações

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Menu "Do escritório"/"Pessoais" com a situação de cada item | todos (itens por permissão) | Configurações › Integrações | `/auth/me`, `GET /public/settings` | IntegrationsView.swift | — | | implementado |
| ODSign: situação, conta, conectada como/por, última conferência, motivo da parada | `features.odsign`; gestão só admin | Integrações › ODSign | `GET /odsign/connection?atualizar=1` | `IntegrationOdsignView` | testIntegrationsPayloads; testOdsignConnectionFollowsTheFeature | | implementado |
| ODSign: conectar, criar conta, reconectar e trocar de conta (OAuth) | admin | abre a autorização no Safari dentro do app e acompanha a tentativa a cada 2 s (até 10 min); confirmação e cancelamento | `POST /odsign/oauth/start`, `GET /odsign/oauth/attempts/{id}`, `POST …/confirm`, `POST …/cancel` | `IntegrationOdsignView.start/pollAttempt/decide` | testIntegrationsPayloads; testOdsignConnectionFollowsTheFeature | | implementado |
| ODSign: atualizar dados, sincronizar agora, guardar o PDF assinado, desconectar | admin | botões e Toggle | `POST /odsign/connection/test`, `POST /odsign/sync`, `PUT /odsign/connection`, `DELETE /odsign/connection` | `IntegrationOdsignView` | testIntegrationsPayloads | | implementado |
| ODSign: plano no ODSign (uso do mês, link "Mudar de plano no ODSign") | admin | seção "Plano no ODSign"; o link abre o site do ODSign | dentro de `GET /odsign/connection` | `IntegrationOdsignView`, `IntegrationOdsignConnection.planUsage` | testIntegrationsPayloads | | implementado |
| Cobranças: escolha da conta financeira e situação do credenciamento | `financial.access` | Integrações › Cobranças | `GET /financial/accounts`, `GET /financial/accounts/{id}/charge-provider` | `IntegrationChargesView` | testChargeProviderStatusPerAccount | | implementado |
| Cobranças: verificar webhook (Asaas) e descredenciar | `financial.access` + admin | botões com confirmação | `POST …/charge-provider/webhook/verify`, `DELETE …/charge-provider` | `IntegrationChargesView` | testNonAdminWithFinanceCannotVerifyOrDisconnect | | implementado |
| Cobranças: credenciar (testar e conectar Asaas/Efí com chave de API) e ajustes (multa, juros, desconto, instruções) | `financial.access` + admin | texto orientando o navegador | `POST …/test`, `POST …/connect`, `PUT …/settings` | — | — | | fora do iOS: credenciais secretas do provedor; recomendação do inventário D §7 item 9 (credenciamento só no web na v1) |
| Cobranças: certificado Efí (.p12: enviar, testar, remover) | idem | — | `GET/POST/DELETE /financial/efi/{accountId}/certificate`, `POST …/test` | — | — | | fora do iOS: arquivo .p12 do Efí; inventário D §7 item 9 |
| Sem conta financeira: "Cadastrar conta financeira" | `financial.access` | estado vazio com atalho para o Financeiro | — | `IntegrationChargesView` | — | | implementado |
| Agenda no calendário (fuso + feed) | todos | Integrações › Agenda no calendário abre o fuso horário | `PUT /me/preferences` | `IntegrationsView` → `ProfileTimeZoneView` | testPreferencesTimezoneAndNotificationsMerge | | adaptado: o feed iCal fica no grupo Agenda (activities) |
| Conta Google | Google ligado ou já conectado | Integrações › Conta Google abre Segurança | ver Meu perfil | `IntegrationsView` | — | | implementado (conectar: fora do iOS, ver Meu perfil) |
| "Precisa de ajuda? Acesse o Suporte" | todos | link para Suporte | — | `IntegrationsView` | — | | implementado |

## Plano de uso (`plan.manage`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Sua assinatura: situação, plano, ciclo, cortesia, renovação/fim do teste/acesso até, período | admin | Link `/app/plan` | `GET /subscription` | PlanUsageView.swift, `PlanService.overview` | testSubscriptionOverviewAndInvoices; testOverviewAndInvoicesForAdmin; AccountFlowTests.testPlanUsageShowsSubscriptionWithoutPurchase | | adaptado: fora da navegação do app desde 29/11/2026 (decisão do dono do produto); abre só por link e notificação |
| Valor da assinatura, forma de pagamento escolhida | admin | não mostra valores | `GET /subscription` | — | — | | adaptado: sem preço no iOS (App Review 3.1.1; CONVENCOES.md › Compras) |
| Limites e uso (usuários, processos monitorados, suspensos, nomes de publicação) | admin | seção "Limites e uso" com barras | `GET /subscription` (`limits`, `usage`) | `PlanUsageView.usageSection` | testSubscriptionOverviewAndInvoices | | implementado |
| Faixas: demonstração/sandbox, fatura vencida, falta concluir pagamento, cancelamento agendado, mudança agendada, modo leitura | admin | faixas e textos no topo e na assinatura, sem botões de pagamento | `GET /subscription` | `PlanUsageView` | testSubscriptionOverviewAndInvoices | | implementado |
| Consulta repetida a cada 10 s enquanto aguarda pagamento | admin | `.task` enquanto `PENDING_PAYMENT` | `GET /subscription` | `PlanUsageView` | — | | implementado |
| Cancelar mudança agendada | admin | "Cancelar mudança" + confirmação | `DELETE /subscription/scheduled-change` | `PlanUsageView` | — | | implementado |
| Cancelar assinatura (motivo e detalhes; vale no fim do período) | admin | sheet "Cancelar assinatura?" | `POST /subscription/cancel` | `PlanCancelSheet` | testRequestsSendTheWebBodies; testNonAdminIsDenied | | implementado |
| Reativar (desfazer cancelamento) | admin | não aparece | `POST /subscription/reactivate` | — | — | | adaptado: retomar a cobrança da assinatura é etapa de compra (App Review 3.1.1); fica no navegador |
| Vitrine de planos, alternância mensal/anual, "Economize X%", contratar, upgrade, mudar de plano (prévia e confirmação), complementos | admin | não aparece | `GET /plans`, `POST /subscription/change-plan[/preview]` | — | — | | adaptado: contratação e troca de plano são vendas de serviço digital (App Review 3.1.1) |
| Checkout (dados de cobrança, cupom, resumo, primeira fatura), desistir da contratação | admin | não aparece | `POST /subscription/checkout[/preview]`, `DELETE /subscription/checkout`, `GET /subscription/suggested-coupon` | — | — | | adaptado: App Review 3.1.1 |
| Pagar fatura: PIX, boleto, cartão; alterar forma de pagamento | admin | não aparece (só o texto "o pagamento é feito pelo navegador", sem link) | `GET /subscription/invoices/{id}/pix`, `…/boleto`, `POST …/card`, `POST /subscription/billing-type` | — | — | | adaptado: App Review 3.1.1 |
| Tabela de faturas com filtro (Todas, Em aberto, Pagas) e busca | admin | seção Faturas: segmentos + `.searchable` | `GET /subscription/invoices` | `PlanUsageView.invoicesSection`, `InvoiceFilter` | testSubscriptionOverviewAndInvoices; testOverviewAndInvoicesForAdmin; testOfficesSeeOnlyTheirOwnInvoices | | implementado |
| Detalhe da fatura (descrição, tipo, vencimento, situação, forma, pago em, emissão) | admin | `InvoiceDetailView(id:)` (também por `AppRoute.invoice`) | `GET /subscription/invoices` (sem leitura individual) | `InvoiceDetailView`, `PlanService.invoice(id:)` | testOverviewAndInvoicesForAdmin | | adaptado: sem valor nem link de pagamento (App Review 3.1.1) |
| Card do fim do menu e faixa "Regularizar assinatura" | todos/admin | dias de teste aparecem nas faixas da base; sem "Contratar"/"Regularizar" | `/auth/me` | `SessionBanners` (base) | — | | adaptado: sem chamada de compra (App Review 3.1.1) |

## Suporte e chat de suporte

Fora da navegação do app desde 29/11/2026 (decisão do dono do produto): sem entrada no Menu nem na Conta; a tela continua e abre só por link (`/app/support`).

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Saudação "Olá, {nome}! Como podemos ajudar?" | todos | topo do Suporte | `/auth/me` | SupportView.swift | — | | implementado |
| Central de ajuda (site/ajuda) | todos | abre no Safari dentro do app | — | `SupportView` | AccountFlowTests.testSupportAndGlobalSearch | | implementado |
| Atalhos "Comece por aqui" (Processos, Agenda, Contatos, Documentos) | todos | links para as telas nativas | — | `SupportView` | — | | implementado |
| Vídeos "Aprenda mais sobre o Orvya" | todos | lista com miniatura, abre no Safari | `GET /public/settings` (`support.videos`) | `SupportView` | testProfilePreferencesPrivacyAndWhatsApp | | implementado |
| E-mail de contato suporte@orvya.net | todos | botão `mailto:` | — | `SupportView` | — | | implementado |
| Chat: situação (equipe online, assistente, horário, "atendimento por e-mail") | `features.supportChat` | Suporte › Conversar com o suporte; linha de status no título | `GET /support/chat/status` | `SupportChatView`, `AccountSupportChatModel`, `SupportChatStatus.line` | testSupportChatPayloadsAndRules; testSupportChatStatusAndPollingWithoutConversation | | implementado |
| Conversa guiada (saudação → telefone, com o já conhecido preenchido → mensagem) | idem | balões e campos na própria tela | `POST /support/chat` | `SupportChatView.composer`, `SupportChatRules.phoneE164` | testSupportChatPayloadsAndRules; testSupportChatStatusAndPollingWithoutConversation | | implementado |
| Mensagens com polling de 4 s com o painel aberto, recuo em falha (10 s a 60 s) | idem | `.task` enquanto a tela está aberta | `GET /support/chat/messages?after=` | `AccountSupportChatModel.poll` | testSupportChatStatusAndPollingWithoutConversation | | implementado |
| Polling de 30 s com o painel fechado e contador de não lidas no botão flutuante | idem | — | idem | — | — | | adaptado: no iPhone o chat é uma tela; fora dela não há consulta (o contador não existe sem o botão flutuante) |
| Enviar mensagem (envio otimista "Enviando…", 1,5 s entre mensagens, 20 em 10 min, ≤ 1000 caracteres, ≤ 3 links) | idem | campo e botão de enviar | `POST /support/chat/messages` | `AccountSupportChatModel.send`, `SupportChatRules` | testSupportChatPayloadsAndRules | | implementado |
| "Digitando", "Recebemos a sua mensagem!", atendimento encerrado (escrever reabre) | idem | textos na conversa | `typing`, `status` do poll | `SupportChatView` | testSupportChatPayloadsAndRules | | implementado |
| Autores (equipe, assistente virtual · IA, avisos) e links http/https clicáveis, sem HTML | idem | `SupportChatBubble` com `AttributedString` | — | `SupportChatBubble`, `SupportChatRules.linkParts` | testSupportChatPayloadsAndRules | | implementado |
| Prévia para a equipe da plataforma (sem enviar) | equipe da plataforma | aviso e envio desabilitado | `preview` | `SupportChatView` | testPlatformStaffOnlyPreviewsTheChat | | implementado |
| Volta à conversa guiada quando não há atendimento (404) e "atendimento por e-mail" (503) | idem | `restart()` e estado "Atendimento por e-mail" | `CHAT_NOT_FOUND`, `CHAT_DISABLED` | `AccountSupportChatModel` | testSupportChatStatusAndPollingWithoutConversation | | implementado |

## Pesquisa global

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Resultados com abas (Todos, Tarefas, Prazos, Audiências, Eventos, Judiciais, Extrajudiciais, Recursos, Desdobramentos, Atendimentos, Contatos) | todos (visibilidade do membro) | Menu › lupa: a Pesquisa abre em tela inteira (`fullScreenCover`), com o campo do app no alto (`OrvyaSearchBar`, voltar à esquerda, sem "Cancelar") e chips por tipo | `GET /search?q&type&limit` | GlobalSearchView.swift, `GlobalSearchService` | testSearchResultsAndRecents; testGlobalSearchFindsMatterAndIsolatesOffices; AccountFlowTests.testSupportAndGlobalSearch | | implementado |
| Mínimo de 2 caracteres ou o número da ficha | todos | estado "Digite ao menos 2 caracteres" | — | `GlobalSearchRules.canSearch` | testSearchResultsAndRecents; AccountFlowTests.testSupportAndGlobalSearch | | implementado |
| Abrir o resultado (link da SPA → tela nativa) | todos | `NavigationLink(value: AppRoute)` via `AppRouter.route(fromPath:query:)` | `link` | `GlobalSearchView.route(for:)` | testGlobalSearchFindsMatterAndIsolatesOffices | | implementado |
| Itens recentes por usuário e escritório (até 5) e "Excluir item recente" | todos | seção Recentes com swipe para excluir (UserDefaults) | — | `GlobalSearchRules.remember`, `GlobalSearchView` | testSearchResultsAndRecents | | implementado |
| Sugestões no cabeçalho com atraso de digitação (`limit=3`) | todos | a própria tela de pesquisa busca com atraso de 300 ms | `GET /search?limit=3` | `GlobalSearchView` | — | | adaptado: no iPhone não há campo no cabeçalho; a busca é a tela dedicada |
