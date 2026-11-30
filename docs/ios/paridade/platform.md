# Paridade iOS: Portal do Cliente, ODSign e Super Admin (grupo Platform)

Levantado do código do backend (`backend/app/Modules/{Portal,Odsign,Superadmin,Subscription,Support}`) e do web
(`frontend/apps/web/src/modules/{portal,odsign,superadmin}`, `layouts/PortalShell.tsx`) em 28/11/2026, no branch `ios/platform`.
Inventário de partida: `docs/ios/inventario/E-superadmin-portal-odsign.md`.

- Camada de dados: `ios/OrvyaKit/Sources/OrvyaKit/{Models,Services}/{Portal,Odsign,Superadmin,SuperadminBilling,SuperadminSupport,PlatformShared}*.swift` (102 endpoints).
- Interface: `ios/Orvya/Features/Platform/` (tipos públicos `PortalRootView`, `SuperAdminRootView`, `SuperAdminHomeView`, `OdsignHomeView`).
- Testes: unidade `ios/OrvyaKit/Tests/OrvyaKitTests/{Portal,Odsign,Superadmin}DecodingTests.swift`; integração
  `ios/OrvyaKit/Tests/OrvyaIntegrationTests/{Portal,Odsign,Superadmin}IntegrationTests.swift`; interface `ios/OrvyaUITests/PlatformFlowTests.swift`.
- Situação `implementado` = código pronto, aguardando o CI (nada está `verificado` ainda).

Abreviações das colunas: **DT** = teste de decodificação/unidade; **IT** = teste de integração; **UI** = teste de interface.

## Portal do Cliente (sessão PORTAL, função `customerPortal`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Shell do portal: nome do escritório no cabeçalho | cliente do portal | `PortalRootView` (abas) e linha "Portal do Cliente · escritório" em Processos | `GET portal/me` | `PortalService.me` | DT `testMeAndMatters`; IT `testPortalReadsMatters…` | `PortalViews.swift` | implementado |
| Portal indisponível no plano / escritório bloqueado, com Sair | cliente | `PortalBlockedView` | `403 FEATURE_DISABLED`, `TENANT_BLOCKED` | `PortalRootView` | — | `PortalViews.swift` | implementado |
| Meus processos (título, ficha, tipo, CNJ, classe, juízo, último andamento, andamentos compartilhados, situação) | cliente | aba Processos, lista com busca local e puxar para atualizar | `GET portal/matters` | `PortalMattersView` | DT, IT, UI `testPortalClient…` | `PortalViews.swift` | implementado |
| Outros documentos (fora de processo) com download | cliente | seção "Outros documentos" na aba Processos | `GET portal/documents`, `GET portal/documents/{id}/download` | `PortalDocumentRow` + Quick Look | DT `testServiceRoutes`; IT | `PortalViews.swift` | implementado |
| Processo: andamentos compartilhados, explicação do escritório e "Ver o texto do andamento" | cliente | `PortalMatterDetailView` (HTML em texto simples, `DisclosureGroup`) | `GET portal/matters/{id}` | `PortalMovementRow` | DT `testMatterDetail…`; IT | `PortalViews.swift` | implementado |
| Processo: dados (ficha, tipo, número, classe, juízo, distribuição, advogado) | cliente | seção "Dados do processo" | idem | `PortalMatterDetailView` | DT | `PortalViews.swift` | implementado |
| Próximas audiências com "Acessar sala virtual" | cliente | seção com botão que abre o link | idem | `PortalMatterDetailView` | DT | `PortalViews.swift` | implementado |
| Documentos do processo (download; link abre no navegador) | cliente | seção Documentos; LINK abre `url`, arquivo abre no Quick Look (compartilhar/salvar) | `GET portal/documents/{id}/download` | `PortalDocumentRow` | IT (PDF do seed) | `PortalViews.swift` | implementado |
| Pagamentos: lista (nº, emissão, vencimento, valor, situação, paga em, vencida) | cliente | aba Pagamentos | `GET portal/invoices` | `PortalPaymentsView` | DT `testInvoices…`; IT; UI | `PortalViews.swift` | implementado |
| Opções de pagamento: Copiar PIX, Copiar linha digitável, Abrir boleto, Abrir fatura no provedor, "Fale com o escritório" | cliente | folha `PortalPaymentSheet` (copiar e abrir no navegador) | dados da fatura | `PortalPaymentSheet` | DT | `PortalViews.swift` | implementado |
| Novidades | cliente | aba Novidades com estado vazio | `GET portal/news` | `PortalNewsView` | DT; IT; UI | `PortalViews.swift` | adaptado: no web o item some do menu sem novidades; no iPhone a aba fica fixa com o estado "Nenhuma novidade no momento" (abas do `TabView` não mudam sem quebrar a navegação) |
| Meu perfil: telefones, e-mails e endereços (adicionar, remover, tipos, UF, erros por campo, descartar alterações) | cliente | aba Perfil + folha "Meus dados" | `GET/PUT portal/profile` | `PortalProfileView`, `PortalProfileForm` | DT round-trip; IT `testProfileUpdateRoundTrip` (422 por campo) | `PortalViews.swift` | implementado |
| Sair | cliente | Perfil › Sair (confirmação) | `POST auth/logout` | `SessionStore.logout` | UI | `PortalViews.swift` | implementado |
| Excluir minha conta | cliente | Perfil › Excluir minha conta (`AccountDeletionView`) | da tela compartilhada | `NavigationLink { AccountDeletionView() }` (`portal.deleteAccount`) | UI (existência) | `PortalViews.swift` | adaptado: App Store 5.1.1(v) |
| Isolamento: rotas do app 404 no portal; portal 404 no app; processo de outro contato/escritório 404 | — | erros pelo `ErrorStateView` | `AuthGuard` (`PortalRoute`) | — | IT `testPortalAndOfficeWorlds…`, `testOtherOffice…` | — | implementado |

## ODSign (Assinaturas eletrônicas do escritório, função `odsign`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Entrada pelo menu (Assinaturas eletrônicas) | membros com `features.odsign` | Menu › Assinaturas eletrônicas | `GET odsign/connection` | `OdsignHomeView` | IT; UI `testOdsignOpens…` | `OdsignHomeView.swift` | implementado |
| Sem conta conectada: convite para conectar (admin) ou pedir ao admin | admin / demais | `OdsignNotConnectedView` com "Conectar pelo navegador" | `connection.canManage`, `oauthAvailable` | — | UI | `OdsignHomeView.swift` | implementado |
| Conectar com ODSign / Criar conta / Trocar de conta (OAuth 2.0 + PKCE, janela e espera da tentativa, confirmação de troca) | admin | abre `/app/odsign/settings` no Safari | `POST odsign/oauth/start`, `GET odsign/oauth/callback`, `GET/POST odsign/oauth/attempts/{id}[/confirm\|/cancel]` | serviço completo em `OdsignService.oauth*`; a tela usa o navegador | IT `testOAuthStart…` | `OdsignOAuthService::callback` exige que o cookie `orvya_sid` da volta seja o da sessão que começou (`$c->sessionId !== $attempt->sessionId` → `sessao`); o app guarda a sessão no Keychain e não compartilha cookies com o `ASWebAuthenticationSession` | adaptado: conectar pelo navegador (a volta do OAuth depende do cookie da sessão do navegador); o app mostra a situação da conexão |
| Aviso de conexão parada (reconectar, desfeita no ODSign, conta parada) | todos | `OdsignConnectionBanner` na lista | `connection.status/reason` | — | DT | `OdsignHomeView.swift` | implementado |
| Importando envelopes na primeira conexão | todos | faixa "Importando…" | `lastSyncAt == nil` | — | — | `OdsignHomeView.swift` | implementado |
| Lista de envelopes (assunto, destinatários, contato, processo, excluído por, estado/progresso, quem está na vez, data) | todos | lista com rolagem infinita; em curso, o selo do estado (como o de Concluído) e "Aguardando…", sem a barra de progresso nem a contagem de envelopes; botão "Novo" azul no topo à direita | `GET odsign/envelopes` | `OdsignEnvelopeRow` | DT `testEnvelopePageAndCounts`; IT | `OdsignHomeView.swift` | implementado |
| Busca | todos | `.searchable` | `q` | — | IT | idem | implementado |
| Filtro de situação com contadores (Em curso, Expiram, Concluídos, Rascunhos, Recusados…, Excluídos) | todos | — | `folder`, `GET odsign/envelopes/counts` | — | DT; IT | idem | fora do iOS: o "…" da lista de assinaturas saiu a pedido do dono do produto (30/11/2026); a lista mostra a situação padrão (Todas, alteradas mais recentes) e segue completa no web |
| Filtro Enviados por mim e por processo; Limpar filtros | todos | — | `sender`, `matterId` | — | IT | idem | fora do iOS: o "…" da lista de assinaturas saiu a pedido do dono do produto (30/11/2026); a lista mostra a situação padrão (Todas, alteradas mais recentes) e segue completa no web |
| Ordenação por nome, estado e última alteração | todos | — | `sort`, `dir` | — | IT | idem | fora do iOS: o "…" da lista de assinaturas saiu a pedido do dono do produto (30/11/2026); a lista mostra a situação padrão (Todas, alteradas mais recentes) e segue completa no web |
| Atualizar (conferência com o ODSign) e "Atualizado há…" | todos (também leitura) | puxar para atualizar (o menu "Atualizar com o ODSign" e o "Atualizado há…" saíram em 30/11/2026) | `POST odsign/sync` | — | IT (409 sem conexão) | idem | implementado |
| Exportar CSV | todos | — | `GET odsign/envelopes/export` | `OdsignService.exportCSV` | IT | idem | fora do iOS: o "…" da lista de assinaturas saiu a pedido do dono do produto (30/11/2026); a lista mostra a situação padrão (Todas, alteradas mais recentes) e segue completa no web |
| Botão principal da linha (Enviar, Reenviar, Baixar, Copiar, Restaurar) | conforme situação e leitura | arrasto à esquerda | ações abaixo | `OdsignActionCenter.primary` | — | idem | implementado |
| Mais ações (Abrir, Enviar, Reenviar, Baixar, Salvar no Orvya, Copiar, Vincular, Anular, Excluir/Anular e excluir, Restaurar) | conforme situação | menu de contexto e arrasto à direita (Excluir) | ações abaixo | `OdsignHomeView.menu` | — | idem | implementado |
| Ações em lote: Enviar rascunhos, Reenviar convites, Salvar no Orvya, Vincular, Anular (um motivo), Excluir (fora de curso), Restaurar | conforme cada ação | — | as mesmas rotas, item a item | `OdsignHomeView.bulk` | — | idem | sem entrada no iOS: o Selecionar ficava no "…" da lista, que saiu a pedido do dono do produto (30/11/2026); enviar e reenviar seguem por envelope (deslizar, menu de contexto e detalhe) |
| Lote: Baixar documentos assinados | conectado | baixar um a um pela linha ou pelos detalhes | `GET …/documents/signed` | — | — | o iPhone abre um arquivo por vez no Quick Look | adaptado: sem download em lote no iPhone (cada arquivo abre e é compartilhado individualmente) |
| Detalhes: situação, remetente, identificador (copiar), expira em, quem está na vez | todos | `OdsignEnvelopeDetailView` | `GET odsign/envelopes/{id}` | — | DT `testEnvelopeDetail…`; IT (404) | `OdsignEnvelopeDetailView.swift` | implementado |
| Avisos: excluído do Orvya, versão sincronizada (stale/missing) com Excluir do Orvya, anulado, recusado, em correção, rascunho | todos | seções de aviso | `stale`, `missing`, `status` | `banners` | DT | idem | implementado |
| Aba Destinatários (ordem, atual, função, canal, autenticação, códigos, CPF, recusa, mensagem privada, contato, processo, documento guardado) | todos | segmento Destinatários | idem | `recipients` | DT | idem | implementado |
| Aba Detalhes (assunto, origem, datas, ordem, lembretes, validade, motivo, mensagem, SHA-256, verificar autenticidade, carimbo do tempo, selo ICP) | todos | segmento Detalhes | idem | `details` | DT | idem | implementado |
| Aba Histórico (trilha do ODSign) com copiar e exportar eventos | conectado | segmento Histórico; copiar no menu de contexto (o compartilhar do histórico saiu em 30/11/2026) | `GET odsign/envelopes/{id}/events` | `history` | IT (404) | idem | adaptado: a seleção de eventos e o CSV viram "Copiar evento" e "Compartilhar o histórico" (texto) |
| Documentos do envelope concluído (assinado, original, relatório, trilha .zip) e lista de documentos | conectado | seção Documentos | `GET odsign/envelopes/{id}/documents/{kind}` | `documents`, `OdsignActionCenter.download` | — | idem | implementado |
| Enviar rascunho | escrita | ação Enviar | `POST …/send` | — | — | idem | implementado |
| Reenviar (aviso do servidor) | escrita | ação Reenviar | `POST …/resend` | — | IT (404) | idem | implementado |
| Anular (motivos do ODSign ou outro, até 200) | escrita | folha `PlatformReasonSheet` | `POST …/void` | — | IT (404) | idem | implementado |
| Excluir do Orvya / Anular e excluir (em curso, com motivo) / Desfazer | escrita | confirmação ou folha de motivo (sem o filtro Excluídos, o Restaurar fica no web desde 30/11/2026) | `DELETE odsign/envelopes/{id}` (`{reason?}`), `POST …/restore` | — | DT (corpo do DELETE); IT (404) | idem | adaptado: o "Desfazer" do aviso vira Restaurar na situação Excluídos (o aviso do iPhone não tem botão) |
| Salvar nos documentos do Orvya | escrita, concluído | ação | `POST …/archive` | — | — | idem | implementado |
| Vincular contato/processo e arquivamento automático | escrita | `OdsignLinkSheet` | `PATCH odsign/envelopes/{id}` | `PlatformNullable` (null desvincula) | DT; IT (404) | idem | implementado |
| Copiar envelope (pré-preenche o Configurar envelope; original do concluído) | escrita | ação Copiar | `GET …/{id}` + `odsign:<id>` | `OdsignComposeView.prefill` | — | `OdsignComposeView.swift` | implementado |
| Configurar envelope: carregar arquivos (PDF, imagens, DOC/DOCX conforme o plano), ordem, remover | escrita, conectado | Arquivos, Fotos ou digitalização; menu Mover para cima/baixo | `POST odsign/envelopes` (multipart `payload` + `files[]`) | `OdsignService.create` | DT multipart; IT (409/422) | idem | implementado |
| Escolher dos documentos do Orvya (seleção múltipla) | escrita | `OdsignOrvyaDocumentsSheet` | `GET /documents` → `document:<id>` | `OdsignService.orvyaDocuments` | — | idem | implementado |
| Destinatários: nome, contato do Orvya, função, canal (e-mail/WhatsApp/SMS) com disponibilidade do plano, e-mail, celular | escrita | `OdsignRecipientEditor` | `recipients[]` | — | IT (422) | idem | implementado |
| Autenticação, CPF/CNPJ, código por SMS/WhatsApp para abrir | escrita | idem | idem | — | DT regras | idem | implementado |
| Papel na assinatura (até 3, ações sozinhas, "Outro"), rubrica, documentos pedidos (sugestões, até 10) | escrita | idem | idem | — | — | idem | implementado |
| Sou o único signatário; ordem de assinatura | escrita | toggles do formulário | `signingOrder`, `routingOrder` | — | — | idem | implementado |
| Vincular no Orvya (contato, processo, guardar o assinado) | escrita | seção do formulário | `contactId`, `matterId`, `autoArchive` | — | — | idem | implementado |
| Assunto automático "Assine: …" e mensagem | escrita | seção Mensagem | `subject`, `message` | — | — | idem | implementado |
| Campos no documento (destinatário, documento, tipo, página, X, Y, largura, altura, obrigatório) | escrita | `OdsignFieldEditor` | `fields[]` | — | — | idem | implementado |
| Uso do plano do ODSign (limite do mês atingido) | escrita | aviso no topo do formulário | `connection.plan.usage.envelopes` | `OdsignPlan.usage` | DT | idem | implementado |
| Enviar para assinatura / Salvar rascunho; rascunho com pendências (`draftId`) | escrita | botões do formulário | `send`; `422 ODSIGN_VALIDATION` | `findDraft` | IT | o `APIError` da base não expõe `details`; o app localiza o rascunho recém-guardado pela lista de Rascunhos (mesmo critério do `adoptDraft` do servidor) | adaptado: o rascunho com pendências é aberto pela busca em Rascunhos, sem ler o `draftId` do corpo do erro |
| Configurações do ODSign: conta, conectada como/por, última conferência, situação | admin | — | `GET odsign/connection?atualizar=1` | — | IT | `OdsignEnvelopeDetailView.swift` | fora do iOS: a entrada ficava no "…" da lista, que saiu a pedido do dono do produto (30/11/2026); segue no web |
| Atualizar dados | admin | botão | `POST odsign/connection/test` | — | IT (409) | idem | implementado |
| Desconectar | admin | confirmação | `DELETE odsign/connection` | — | IT (409/403) | idem | implementado |
| Arquivamento automático e Sincronizar agora | admin | toggle e botão | `PUT odsign/connection`, `POST odsign/sync` | — | IT (409/403) | idem | implementado |
| Plano no ODSign (uso de envelopes, WhatsApp, SMS; fora do plano; mudar de plano) | admin | seção Plano | `connection.plan` | `OdsignPlan` | DT | idem | implementado |
| Retorno da janela `/app/odsign/conexao` | admin | — | `GET odsign/oauth/callback` (público, redireciona) | — | — | página do navegador | fora do iOS: é a página de volta do OAuth no navegador (ver Conectar) |
| Aba Assinaturas do contato e card da Área de trabalho | — | — | `GET odsign/envelopes?contactId=` | `OdsignListQuery.contactId`, `OdsignComposeSeed(contactId:)` | — | telas do grupo Contatos/Shell | implementado (contrato e seed prontos para o grupo dono da tela do contato) |
| Isolamento entre escritórios | — | — | RLS | — | IT `testUnknownAndForeignEnvelopes…` | — | implementado |

## Super Admin

Entrada: `SuperAdminRootView` (só plataforma, com Sair) e `SuperAdminHomeView` (menu Mais › Super Admin). Áreas e papel por
`SAAccess` (`Me.User.platformRole/platformAreas/isPrimarySuperAdmin`): SUPPORT só lê (e responde no Atendimento), escrita de
cobrança pede BILLING. A allowlist de IP (`403 IP_NOT_ALLOWED`) e a Operação sem allowlist (`OPERATIONS_IP_ALLOWLIST_REQUIRED`)
aparecem pelo `ErrorStateView` com a mensagem do servidor (DT `testIpAllowlistErrorKeepsServerMessage`).

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Menu por papel e área (`visibleNav`) | SA/SUPPORT | lista de áreas da home | `/auth/me` | `SAAccess` | DT `testAccessRules`; UI | `SuperAdminViews.swift` | implementado |
| Busca do cabeçalho (escritórios, usuários, faturas) | acesso total | `.searchable` na home | `GET superadmin/search` | — | IT | idem | implementado |
| Painel: indicadores, escritórios por situação, MRR por mês, pendências, serviços, integrações, versão, manutenção, atividade recente; cartões por área (painel parcial) | comum | `SADashboardView` | `GET superadmin/dashboard` | — | DT; IT; UI | idem | implementado (o gráfico de MRR vira lista dos 6 últimos meses) |
| Painel › Sistema (versão, commit, agentes, erros) | OPERATIONS | seção Sistema em leitura | `GET superadmin/system` | — | IT | idem | implementado |
| Painel › Reprocessar tarefas com falha, limpar cache, reiniciar workers, limpar erros, uso do servidor ao vivo | OPERATIONS (escrita) | — | `POST system/actions/*`, `POST system/queues/{name}/retry-failed`, `DELETE system/errors`, `GET system/resources` | — | — | `AuthGuard::operationsAllowed` exige a allowlist preenchida em produção (IP fixo/VPN); inventário §1.3 | fora do iOS: ações de servidor da área Operação, liberadas só de IP autorizado |
| Painel › Alterar versão e notas por IA | OPERATIONS | — | `POST system/releases*` | — | — | `HostBridge`/`ReleaseService` (build e reversão no host) | fora do iOS: depende do agente do host |
| Contas › indicadores de escritórios | CLIENTS | tiles no topo | `GET superadmin/accounts/stats` | — | IT | `SAAccountsViews.swift` | implementado |
| Contas › lista de escritórios (busca, situação, teste termina em 7 dias, inadimplência, excluídos, ordenação, paginação) | CLIENTS | `SATenantsListView` | `GET superadmin/tenants` | `SATenantQuery` | DT; IT; UI | idem | implementado |
| Contas › CSV de escritórios | CLIENTS | menu › Exportar CSV | `GET superadmin/tenants/export.csv` | — | IT | idem | implementado |
| Contas › lote (suspender, reativar, estender teste, encerrar sessões) com resultado por item | escrita (+BILLING) | Selecionar › Ações; `SABulkResultSheet` | `POST superadmin/tenants/bulk` | — | IT | idem | implementado |
| Escritório › visão geral, plano e cobrança, uso e limites, atividade recente | CLIENTS | `SATenantDetailView` | `GET superadmin/tenants/{id}` | — | DT; IT; UI | idem | implementado |
| Escritório › Suspender (motivo, detalhe, avisar) | escrita | `SASuspendSheet` | `POST tenants/{id}/suspend` | — | IT | idem | implementado |
| Escritório › Reativar | BILLING (escrita) | confirmação | `POST tenants/{id}/reactivate` | — | IT | idem | implementado |
| Escritório › Estender/renovar teste (1–90 dias) e encerrar teste | BILLING (escrita) | `SATrialSheet`, confirmação | `POST tenants/{id}/trial-extension`, `/trial-end` | — | IT | idem | implementado |
| Escritório › Transferir titularidade | escrita | `SATransferSheet` (membros ativos) | `POST tenants/{id}/transfer-ownership` | — | — | idem | implementado |
| Escritório › Encerrar sessões | escrita | confirmação | `POST tenants/{id}/sessions/revoke` | — | IT | idem | implementado |
| Escritório › Membros: lista, reenviar convite, ativar/desativar (titular protegido) | CLIENTS / escrita | `SATenantMembersView` | `GET tenants/{id}/members`, `PATCH …/members/{mid}`, `POST …/resend-invite` | — | IT (`NOT_INVITED`) | idem | implementado |
| Escritório › Membros: adicionar pessoa, mudar perfil e permissões | escrita | — | `POST tenants/{id}/members`, `PATCH …` (perfil) | — | — | inventário §1.3 (cadastro de equipe é tarefa de mesa) | fora do iOS: o próprio escritório gerencia a equipe no app (Configurações) e o ajuste fino fica no web |
| Escritório › Faturas e histórico de planos | CLIENTS | `SATenantInvoicesView` | `GET tenants/{id}/invoices` | — | IT | idem | implementado |
| Escritório › Atividade (lista e detalhe) | CLIENTS | `SAActivityView(tenantId:)`, `SAAuditDetailView` | `GET tenants/{id}/audit[/{auditId}]` | — | IT | idem | implementado |
| Escritório › Criar e editar (nome, slug, documento, anotações) | escrita | — | `POST/PATCH superadmin/tenants` | — | — | inventário §1.3 ("funcionam, mas são de mesa") | fora do iOS: cadastro administrativo completo, feito no web |
| Escritório › Limites personalizados, trocar plano (prévia/aplicar), cancelar assinatura | BILLING | — | `PUT tenants/{id}/limits`, `POST /change-plan[/preview]`, `/cancel` | — | — | mudam a cobrança no Asaas da plataforma (`SubscriptionService::changePlan`) e pedem conferência da prévia | fora do iOS: decisão comercial com prévia de valores, no web |
| Escritório › Integrações (situação) | CLIENTS | — | `GET tenants/{id}/integrations` | — | — | segredos e testes ficam em Integrações (web) | fora do iOS |
| Escritório › Exportação ZIP, excluir e restaurar | escrita / `tenants.delete` | — | `POST/GET tenants/{id}/exports`, `GET exports/{id}/download`, `DELETE tenants/{id}`, `POST /restore` | — | — | `TenantsAdminService::remove` exige `confirmName`, motivo ≥10 e exportação; o ZIP pode ter GB (job `tenants.export`) | fora do iOS: operação irreversível e arquivo grande, no computador |
| Escritório › Acessar como (impersonação) | CLIENTS | — | `POST tenants/{id}/impersonate`, `POST impersonation/end` | — | — | `ImpersonationService` troca o cookie `orvya_sid` e guarda o pai em cookie de path próprio; devolve `redirectTo:'/app/workspace'` | fora do iOS: depende de cookies do navegador |
| Usuários › lista (busca, situação, papel, nunca entraram, ordenação) e CSV | CLIENTS | `SAUsersListView` | `GET superadmin/users`, `/export.csv` | `SAUserQuery` | DT; IT | idem | implementado |
| Usuários › lote (encerrar sessões, desbloquear, redefinição de senha) | escrita | Selecionar › Ações | `POST superadmin/users/bulk` | — | IT | idem | implementado |
| Usuário › detalhe (dados, escritórios, sessões) e auditoria | CLIENTS | `SAUserDetailView`, `SAActivityView(userId:)` | `GET users/{id}`, `/audit` | — | DT; IT | idem | implementado |
| Usuário › redefinir senha por e-mail ou gerar link (copiar/compartilhar) | escrita | ações + folha do link | `POST users/{id}/password-reset` | — | IT | idem | implementado |
| Usuário › encerrar sessões (todas ou uma), desbloquear, desativar/reativar | escrita | ações e arrasto na sessão | `POST /sessions/revoke`, `/unlock`, `PATCH users/{id}` (`isActive`) | — | IT | idem | implementado |
| Usuário › editar nome/e-mail e excluir | escrita | — | `PATCH users/{id}` (nome/e-mail), `DELETE users/{id}` | — | — | `UsersAdminService::remove` apaga vínculos, alertas e foto (irreversível); troca de e-mail avisa os dois endereços | fora do iOS: alteração cadastral sensível, no web |
| Limites (lista) | CLIENTS | — | `GET superadmin/limits` | — | — | relatório de mesa (tabela por uso) | fora do iOS |
| Atendimento › lista de conversas (contadores, canal, aguardando, assistente, não lidas, escritórios), busca, atualização a cada 10 s | CLIENTS + `features.support` | `SASupportListView` | `GET superadmin/support/conversations`, `/counts` | — | DT; IT | `SASupportViews.swift` | implementado |
| Atendimento › conversa: linha do tempo, anteriores, atualização a cada 4 s (`after`+`since`), arquivos (baixar), localização | CLIENTS | `SAConversationView` | `GET conversations/{id}`, `GET …/files/{item}` | `SAThread.merge` | DT `testSupportThreadAndMerge`; IT | idem | implementado |
| Atendimento › responder texto, arquivo com legenda, respostas rápidas, "digitando…" | `support.reply` | barra de resposta | `POST …/messages`, `…/files`, `…/typing`, `GET quick-replies` | — | IT (422) | idem | implementado |
| Atendimento › modelos aprovados (campos, prévia, bloqueio) | `support.reply` | `SATemplatesSheet` | `GET/POST …/templates` | — | — | idem | implementado |
| Atendimento › assumir, devolver ao assistente, encerrar, salvar contato | `support.reply` | menu Ações | `POST …/take`, `/release`, `/close`, `PUT …/contact` | — | — | idem | implementado |
| Atendimento › nova conversa (agenda ou número) | `support.reply` | `SANewConversationSheet` | `GET support/contacts`, `POST support/conversations` | — | IT (agenda) | idem | implementado |
| Atendimento › excluir contato a pedido do titular | escrita | menu Ações (confirmação) | `DELETE support/contacts/{id}?reason=` | — | — | idem | implementado |
| Atendimento › editar respostas rápidas, ajustes, assistente de IA, envios ativos (outreach) | escrita | — | `PUT quick-replies`, `GET/PUT settings`, `GET/PUT assistant`, `GET/PUT outreach`, `GET outreach/sends`, `POST outreach/run` | — | — | inventário §1.3 (configuração rara) | fora do iOS: configuração do atendimento, no web |
| Atendimento › WhatsApp (Cloud API: credenciais, números, webhook, modelos) | PLATFORM | — | `superadmin/integrations/whatsapp*` | — | — | segredos da Meta e registro de número | fora do iOS |
| Cobranças › indicadores (MRR, recebido, em aberto, vencido, modo de testes) | BILLING | topo de Faturas | `GET superadmin/billing/summary` | — | IT | `SABillingViews.swift` | implementado |
| Cobranças › faturas (busca, situação, forma, ordenação, totais) e CSV | BILLING | `SAInvoicesListView` | `GET superadmin/invoices`, `/export.csv` | `SAInvoiceQuery` | DT; IT | idem | implementado |
| Fatura › detalhe, assinatura, histórico (webhooks e auditoria), abrir link e boleto | BILLING | `SAInvoiceDetailView` | `GET superadmin/invoices/{id}` | — | DT; IT | idem | implementado |
| Fatura › PIX copia e cola (QR Code) | BILLING | `SAPixSheet` | `GET invoices/{id}/pix` | — | DT; IT (409) | idem | implementado |
| Fatura › reenviar link (prévia de destinatários e outros e-mails) | B | `SAResendSheet` | `GET /resend-preview`, `POST /resend` | — | IT | idem | implementado |
| Fatura › alterar vencimento, receber em dinheiro, desfazer, estornar, atualizar situação, cancelar | B | folhas e confirmações | `POST /due-date`, `/receive-in-cash`, `/undo-receive-in-cash`, `/refund`, `/sync`, `/cancel` | — | IT (regras 409/422) | idem | implementado |
| Fatura › simular pagamento, vencimento e estorno (modo de testes) | B | ações do modo de testes | `POST /simulate` | `SAInvoice.canSimulate` | DT | idem | implementado |
| Cobranças › criar fatura avulsa | B | — | `POST superadmin/invoices` | — | — | emite cobrança real no Asaas da plataforma com `operationId`; fora das ações pontuais recomendadas (inventário §1.3) | fora do iOS: emissão de cobrança, no web |
| Cobranças › inadimplência (indicadores, etapa, faixa de atraso, próxima ação, pausa), abrir o escritório para suspender/reativar | BILLING | `SADunningView` | `GET superadmin/dunning` | — | DT; IT | idem | implementado |
| Cobranças › pausar a régua (1–60 dias, motivo) | B | `SAPauseSheet` | `POST dunning/{tenantId}/pause` | — | IT | idem | implementado |
| Cobranças › assinaturas (lista, detalhe, trocar plano, checkout, cancelar, reativar, forma de cobrança, sincronizar) | BILLING | — | `superadmin/subscriptions*` | — | — | mudanças contratuais com prévia (`previewChangePlan`, `previewCheckout`) | fora do iOS: análise comercial, no web |
| Cobranças › regras da régua, conferência com o provedor, webhooks, resultados e métricas | BILLING | — | `dunning/policy`, `billing/reconciliation/*`, `billing/webhook-events*`, `billing/asaas/*`, `billing/metrics*` | — | — | inventário §1.3 (análise e configuração, com CSVs) | fora do iOS |
| Atividades › indicadores, lista com período (até 366 dias), ação, entidade, só plataforma, só acessos como outra pessoa, detalhe (antes/depois), CSV | PLATFORM | `SAActivityView`, `SAAuditDetailView` | `GET superadmin/audit-logs`, `/stats`, `/{id}`, `/export.csv` | `SAAuditQuery` | DT; IT (`PERIOD_TOO_LONG`) | `SuperAdminViews.swift` | implementado |
| Perfil › trocar senha | comum | `SAProfileView` | `PUT /auth/password` | `AuthService.changePassword` | — | idem | implementado |
| Planos, funções, cupons e adicionais | BILLING | — | `superadmin/plans*`, `superadmin/coupons*` | — | — | `PlanFormDrawer` (352 linhas) e reajuste em lote mudam todos os escritórios (inventário §1.3) | fora do iOS |
| Integrações (Asaas, SMTP, S3, Google, ODSign da plataforma, Fábrica de Cálculos, buscas judiciais, índices, IA, créditos de IA) | PLATFORM/OPERATIONS | — | `superadmin/integrations*`, `api-buscas*`, `calculation-indices*`, `ai-*` | — | — | credenciais e segredos; Operação exige IP autorizado | fora do iOS |
| Revisões por IA e GitHub | OPERATIONS | — | `superadmin/reviews*`, `integrations/github*` | — | — | as rotas só existem com `orvya.reviews_enabled` (desligado em produção) | fora do iOS: não existe em produção |
| Equipe Superadmin (conceder, papéis, áreas, revogar) | 4 áreas | — | `superadmin/admins*` | — | — | regras de proteção do principal e do último SA; inventário §1.3 | fora do iOS |
| Configurações (geral, cadastro, comunicação, segurança/allowlist, retenção, manutenção, servidor), notícias públicas e avisos | PLATFORM/OPERATIONS | — | `superadmin/settings*`, `news*`, `notices*`, `system/vps*` | — | — | formulários de configuração; servidor pelo agente root | fora do iOS |
| Aquisição (funil, gastos, convênios, conversões de anúncios) | CLIENTS/PLATFORM | — | `superadmin/acquisition*`, `partners*` | — | — | relatório de marketing de mesa; conversões com credenciais de anúncios | fora do iOS |
| Horizon | OPERATIONS | — | `/horizon` | — | — | página do pacote Laravel Horizon, fora da SPA (`HorizonServiceProvider`) | fora do iOS |
| Sem papel de plataforma: 404 em toda rota | — | o item Super Admin não aparece | `AuthGuard` | — | IT `testOfficeMembersHaveNoPlatformAccess`; UI `testCollaborator…` | — | implementado |
