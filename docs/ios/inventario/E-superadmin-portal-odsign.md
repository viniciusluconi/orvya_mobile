# Inventário E: Super Admin, Portal do Cliente e ODSign

Levantado do código em `feat/ios-app` (igual a `origin/main`) em 28/11/2026. Todas as rotas ficam sob `/api/v1`. Quando o código não basta, o item está marcado como **a confirmar**.

## 0. Regras comuns de acesso (valem para os três)

| Regra | Onde está no código | Efeito |
| --- | --- | --- |
| Sessão por cookie `orvya_sid` (`SessionService::idFromRequest`), sem Bearer | `app/Core/Services/SessionService.php` | O app iOS precisa de um cookie jar (`HTTPCookieStorage`) que guarde `orvya_sid` e `orvya_csrf`. |
| CSRF: todo POST/PUT/PATCH/DELETE manda `X-CSRF-Token` igual ao cookie `orvya_csrf` (exceto `#[SkipCsrf]`) | `AuthGuard::authorize` | `403 CSRF_INVALID` se faltar. |
| `X-Orvya-Context` opcional: JSON `[userId, tenantId, kind, impersonationMode]`. Se vier e não bater, responde `409 SESSION_CONTEXT_CHANGED` | `SessionService::assertContext` | Só restringe, nunca autoriza. |
| `#[PortalRoute]` só atende sessão `kind=PORTAL`; as outras rotas só atendem `APP`. Se não bater, responde **404** | `AuthGuard` (`$isPortal !== ($session->kind === 'PORTAL')`) | O portal e o app são "mundos" separados na mesma API. |
| `#[RequirePlatform(perm)]` + `#[RequirePlatformAreas(...)]`: papel (`SUPER_ADMIN`/`SUPPORT`) + áreas (`CLIENTS`, `BILLING`, `PLATFORM`, `OPERATIONS`). O atributo do método prevalece sobre o da classe (`RouteMeta`). `RequirePlatformAreas` sem argumentos = área comum | `AuthGuard`, `Core/Shared/Permissions.php` | Com `platformRole=NONE`, responde 404; com papel mas sem a área, 403. Sessão de "acessar como" (impersonação), 404 em toda rota de plataforma. Rota de plataforma sem área explícita exige **todas** as áreas. |
| O Super Admin principal (`InstallationState.firstSuperAdminId`) tem todas as áreas | `Permissions::hasPlatformArea` | |
| **Allowlist de IP** (`security.superadminIpAllowlist`, Configurações › Segurança): conferida em **toda** rota de plataforma, depois da permissão | `AuthGuard` → `403 IP_NOT_ALLOWED` | Preenchida, bloqueia o painel inteiro fora dos IPs listados, inclusive no 4G/5G do iPhone. |
| **Área Operação**: rotas com `RequirePlatformAreas('OPERATIONS')` explícito só abrem com a allowlist **preenchida** quando `orvya.operations_require_ip_allowlist` está ligada (padrão em produção) | `AuthGuard::operationsAllowed` → `403 OPERATIONS_IP_ALLOWLIST_REQUIRED` | Na prática, a Operação só abre de IP fixo ou de VPN. |

Permissões por papel (`Permissions::PLATFORM_ROLE_PERMISSIONS`):

| Papel | Permissões | Área exigida por permissão |
| --- | --- | --- |
| `SUPER_ADMIN` | `platform.read`, `platform.write`, `platform.superadmins.manage`, `platform.billing.write`, `platform.impersonate`, `platform.impersonate.readonly`, `platform.ops.read`, `platform.ops.write`, `platform.tenants.delete`, `platform.support.reply` | `billing.write` pede BILLING; `ops.*` pedem OPERATIONS; `impersonate*`, `tenants.delete` e `support.reply` pedem CLIENTS; `superadmins.manage` pede as 4 áreas |
| `SUPPORT` | `platform.read`, `platform.impersonate.readonly`, `platform.ops.read`, `platform.support.reply` | idem |

Perfis prontos (`PLATFORM_ACCESS_PRESETS`): Atendimento (SUPPORT + CLIENTS), Comercial e cobrança (SA + CLIENTS, BILLING), Gestão (SA + CLIENTS, BILLING, PLATFORM), Operação técnica (SA + OPERATIONS).

---

## 1. Super Admin (`/superadmin`)

### 1.1 Telas da SPA

Rotas em `frontend/apps/web/src/modules/superadmin/routes.tsx`, menu em `layouts/superAdminNav.tsx` e áreas da guarda de rota em `packages/shared/src/permissions.ts` (`platformAreasForPage`). Na SPA, o login sem escritório e com `platformRole != NONE` vai para `/superadmin`. Sem nenhuma área, vai para `/superadmin/profile` (`platformHome`).

| Menu / rota | Abas e telas | Área (guarda da SPA) |
| --- | --- | --- |
| Painel `/superadmin` | situação dos serviços, alertas; para Operação: uso do servidor ao vivo (5 s), cartão Sistema (versão, commit, ações, Alterar versão, histórico), últimos erros | comum (os cartões seguem a área) |
| Contas e usuários `/superadmin/accounts?tab=offices\|users` | listas com filtros e lote; detalhe do escritório `/accounts/offices/:id?tab=overview\|members\|plan\|billing\|integrations\|activity\|exports`; detalhe do usuário `/accounts/users/:id?tab=tenants\|sessions\|audit` | CLIENTS |
| Aquisição `/superadmin/acquisition`, `/acquisition/conversions` | funil por origem, gastos, convênios; configuração das conversões de anúncios | CLIENTS ou PLATFORM (conversões: PLATFORM) |
| Atendimento `/superadmin/support?conversation=`, `/support/whatsapp?tab=overview\|connection\|templates` | conversas do WhatsApp/chat do site, assistente de IA, envios ativos (outreach); configuração do WhatsApp | CLIENTS (conversas), PLATFORM (WhatsApp); só com `features.support` |
| Planos `/superadmin/plans?tab=plans\|functions\|coupons\|addons` | planos (gaveta), funções por plano, cupons, adicionais | BILLING |
| Cobranças `/superadmin/billing?tab=invoices\|subscriptions\|dunning\|reconciliation\|rules\|results`, `/billing/invoices/:id` | faturas, assinaturas, inadimplência, conferência/webhooks, regras, resultados | BILLING |
| Integrações `/superadmin/integrations`, `/integrations/:key`, `/integrations/courts/*`, `/integrations/indices` | visão geral e o detalhe de cada uma (asaas, office-charges, smtp, storage, google, odsign, fabrica-calculos, ads-conversions → PLATFORM; courts, indices, anthropic, openai, ai-offices, github → OPERATIONS) | PLATFORM ou OPERATIONS |
| Revisões por IA `/superadmin/reviews?tab=targets\|history\|repository` | alvos, histórico, repositório Git | OPERATIONS; só com `features.reviews` |
| Equipe Superadmin `/superadmin/team` | administradores, papéis e áreas | CLIENTS para ver; acesso total para gerenciar |
| Atividades `/superadmin/activity` | auditoria com filtro, detalhe e CSV | PLATFORM |
| Configurações `/superadmin/settings?tab=general\|communication\|security\|maintenance\|server` | Geral (`app.general`, `signup`), Comunicação (`support.links`, `public.tools`, notícias públicas, avisos), Segurança (`security`, `retention`), Manutenção, Servidor (VPS) | conforme a seção (Servidor: OPERATIONS) |
| Perfil `/superadmin/profile` | troca de senha (`PUT /auth/password`) | comum |
| Busca do cabeçalho | `GET /superadmin/search?q=` | todas as áreas (rota exige as 4) |

Formato das listas do painel: `{ data: [], page, pageSize, total }` (`AdminPage`). Os filtros usam querystring plana (`Common::flatQuerySchema`) e `sort=campo:asc|desc`.

### 1.2 Ações e endpoints por área

Legenda: **R** = `platform.read`, **W** = `platform.write`, **B** = `platform.billing.write`, **OR/OW** = `platform.ops.read/write`. A área vem da classe, salvo quando a coluna indica outra.

#### Painel e Sistema (`Superadmin/PlatformAdminController`, `Superadmin/System/SystemController`)

| Ação | Endpoint | Perm / área | Corpo / resposta |
| --- | --- | --- | --- |
| Indicadores e alertas | `GET superadmin/dashboard` | R, comum | resumo por área (escritórios, faturas, limites, fila, release) |
| Painel do sistema | `GET superadmin/system` | OR, OPERATIONS | `version`, `current`, `gitSha`, `deployAgent`, `hostAgent`, `actions[]`, `errors`, `releases`, `releaseNotes`, `ai`, `executor`, `github` |
| Uso do servidor ao vivo | `GET superadmin/system/resources` | OR | vCPU, memória, disco, rede |
| Limpar cache / reiniciar workers / reprocessar falhas | `POST superadmin/system/actions/{clear-cache\|restart-workers\|retry-failed}` | OW | `{message}`; `restart-workers` roda `horizon:terminate` |
| Reprocessar a fila | `POST superadmin/system/queues/{name}/retry-failed` | W, OPERATIONS | |
| Limpar erros | `DELETE superadmin/system/errors` | OW | |
| Alterar versão (release) | `POST superadmin/system/releases`, `GET .../releases/status`, `POST .../releases/{id}/cancel` | OW/OR | `{version (semver > atual), notes}`; o pedido vai para o agente do host (`HostBridge`), que faz o build e reverte se falhar |
| Notas da versão por IA | `POST/PUT superadmin/system/releases/notes`, `GET .../notes/{id}` | OW/OR | gera pelo executor de revisões a partir do histórico Git |

#### Contas e usuários (`TenantsAdminController`, `UsersAdminController`; classe CLIENTS)

| Ação | Endpoint | Perm / área | Corpo / resposta |
| --- | --- | --- | --- |
| Listar escritórios, contagens, CSV | `GET superadmin/tenants`, `GET accounts/stats`, `GET tenants/export.csv` | R | lista paginada; filtros `status`, `plan`, `sort` (`name`, `status`, `createdAt`, `storage`, `nextDate`, `plan`, `mrr`) |
| Ação em lote | `POST superadmin/tenants/bulk` | W (+ regra de cada ação) | `{action: suspend\|reactivate\|trial-extension\|revoke-sessions, ids[≤100], reason?, detail?, notify?, days?}` → resultado por item |
| Criar escritório | `POST superadmin/tenants` | W | nome, slug, documento, e-mail etc. |
| Detalhe / editar | `GET`/`PATCH superadmin/tenants/{id}` | R / W | |
| Suspender | `POST tenants/{id}/suspend` | W | `{reason: DELINQUENCY\|ABUSE\|CUSTOMER_REQUEST\|OTHER, detail?, notify}` |
| Reativar, encerrar/estender teste, limites, trocar plano (prévia + aplicar), cancelar | `POST tenants/{id}/reactivate`, `/trial-end`, `/trial-extension` (`{days 1–90, reason?}`), `PUT /limits`, `POST /change-plan/preview`, `/change-plan`, `/cancel` | B, **BILLING** | |
| Transferir titularidade, encerrar sessões | `POST tenants/{id}/transfer-ownership` (`{newOwnerUserId}`), `/sessions/revoke` (`{sessionId?}`) | W | |
| Membros | `GET`/`POST tenants/{id}/members`, `PATCH .../members/{mid}`, `POST .../resend-invite` | R / W | `{email, name?, profile, isAdmin, canAccessFinancial, canAccessHonoraries, exceedLimit}` |
| Atividade, faturas, integrações, atribuição | `GET tenants/{id}/audit[/{auditId}]`, `/invoices`, `/integrations`, `/attribution` (Marketing) | R | |
| Exportação (ZIP) | `POST tenants/{id}/exports` (`{includeFiles}`, 202 + job), `GET tenants/{id}/exports`, `GET exports/{exportId}/download` | W / R / W | job `tenants.export` |
| Excluir / restaurar | `DELETE tenants/{id}` (`{confirmName, reason≥10, skipExport}`), `POST /restore` | `platform.tenants.delete` / W | |
| Acessar como (impersonação) | `POST tenants/{id}/impersonate` | `impersonate.readonly` (READ_WRITE pede `platform.impersonate`) | `{mode: READ_WRITE\|READ_ONLY, reason≥10, minutes 5–120, targetUserId?}` → `{redirectTo:'/app/workspace', expiresAt, mode}`; troca o cookie de sessão e guarda o pai em cookie com path `/api/v1/superadmin/impersonation` |
| Encerrar a impersonação | `POST superadmin/impersonation/end` | sessão impersonada | `{redirectTo}` |
| Usuários: lista, lote, CSV, detalhe, auditoria, editar, excluir | `GET users`, `POST users/bulk` (`revoke-sessions\|unlock\|password-reset`), `GET users/export.csv`, `GET/PATCH/DELETE users/{id}`, `GET users/{id}/audit` | R / W | |
| Redefinir senha, encerrar sessões, desbloquear | `POST users/{id}/password-reset` (`{delivery: EMAIL\|LINK}`), `/sessions/revoke`, `/unlock` | W | |
| Limites (lista) | `GET superadmin/limits` | R, CLIENTS | |

#### Aquisição (`Marketing/AcquisitionAdminController`; classe CLIENTS)

| Ação | Endpoint | Perm / área |
| --- | --- | --- |
| Relatório do funil e exportação | `GET superadmin/acquisition`, `GET acquisition/export` | R |
| Gastos por canal | `GET`/`PUT superadmin/acquisition/spend` | R / W |
| Convênios (parceiros) | `GET`/`POST superadmin/partners`, `PUT partners/{id}` | R / W |
| Fila de conversões | `GET superadmin/acquisition/conversions` (R, CLIENTS), `POST .../retry` (W, **PLATFORM**) | |
| Configurar conversões (Google/Meta/Microsoft Ads) | `GET`/`PUT superadmin/integrations/ads-conversions`, `POST .../google/test` | R/W, **PLATFORM** |

#### Atendimento (`Support/SupportController`, `Support/Outreach/OutreachController`: classe CLIENTS; `WhatsApp/WhatsAppIntegrationController`: PLATFORM)

| Ação | Endpoint | Perm |
| --- | --- | --- |
| Conversas: lista, contadores (selo do menu, a cada 30 s), abrir | `GET superadmin/support/conversations`, `/counts`, `/{id}` | R |
| Iniciar conversa | `POST superadmin/support/conversations` | `support.reply` |
| Responder texto / arquivo / modelo | `POST .../{id}/messages`, `POST .../{id}/files` (multipart), `GET`/`POST .../{id}/templates` | `support.reply` (GET: R) |
| Assumir, devolver, encerrar, digitando, salvar contato | `POST .../{id}/take`, `/release`, `/close`, `/typing`, `PUT .../{id}/contact` | `support.reply` |
| Baixar arquivo da conversa | `GET .../{id}/files/{item}` | R |
| Contatos (lista, exclusão a pedido do titular) | `GET superadmin/support/contacts`, `DELETE contacts/{id}?reason=` | R / W |
| Respostas rápidas | `GET`/`PUT superadmin/support/quick-replies` | R / `support.reply` |
| Ajustes e assistente de IA | `GET`/`PUT superadmin/support/settings`, `GET`/`PUT .../assistant` | R / W |
| Envios ativos (outreach) | `GET`/`PUT superadmin/support/outreach`, `GET .../sends`, `POST .../run` | R / W |
| Configurar WhatsApp (Cloud API da Meta) | `GET/PUT/DELETE superadmin/integrations/whatsapp`, `PUT /enabled`, `POST /test`, `/verify-token`, `GET /overview`, `POST /refresh`, `/webhook`, `/numbers/{id}/use`, `/numbers/{id}/register`, modelos `GET/POST /templates`, `POST /templates/sync`, `/templates/recommended`, `PUT/DELETE /templates/{id}` | R / W, PLATFORM |

#### Planos (`Plans/PlansAdminController`, `Coupons/CouponsController`; BILLING)

| Ação | Endpoint | Perm |
| --- | --- | --- |
| Planos: listar (`?active=true`), detalhe, criar, editar (inclui `features` = Funções), duplicar, arquivar, excluir, reordenar | `GET/POST superadmin/plans`, `GET/PATCH/DELETE plans/{id}`, `POST plans/{id}/duplicate`, `/archive`, `POST plans/reorder` | R / B |
| Reajuste de preço (prévia, andamento, retomar) | `POST plans/{id}/reprice-preview`, `GET plans/{id}/reprices/{runId}`, `POST .../resume` | B / R |
| Cupons | `GET/POST superadmin/coupons`, `GET/PATCH/DELETE coupons/{id}` | R / B (`NoTenant`) |
| Adicionais | usa `GET superadmin/plans` (sem rota própria) | R |

#### Cobranças (`Subscription/BillingAdminController`; BILLING)

| Ação | Endpoint | Perm |
| --- | --- | --- |
| Assinaturas: lista, CSV, detalhe | `GET superadmin/subscriptions`, `/export.csv`, `/{id}` | R |
| Assinatura: trocar plano (prévia), cancelar, reativar, forma de cobrança, sincronizar, abandonar checkout, cancelar mudança agendada, checkout (prévia, aplicar, repetir) | `POST subscriptions/{id}/change-plan[/preview]`, `/cancel`, `/reactivate`, `/billing-type`, `/sync`, `/abandon-checkout`, `DELETE /scheduled-change`, `POST /checkout[/preview]`, `/retry-checkout` | B |
| Faturas: lista, CSV, criar, detalhe, PIX, prévia do reenvio | `GET/POST superadmin/invoices`, `GET invoices/export.csv`, `GET invoices/{id}`, `/pix`, `/resend-preview` | R / B |
| Fatura: reenviar, cancelar, receber em dinheiro (e desfazer), estornar, vencimento, sincronizar, simular | `POST invoices/{id}/resend`, `/cancel`, `/receive-in-cash`, `/undo-receive-in-cash`, `/refund`, `/due-date`, `/sync`, `/simulate` | B |
| Inadimplência e regras | `GET superadmin/dunning`, `GET/PUT dunning/policy`, `POST dunning/{tenantId}/pause` | R / B |
| Conferência com o provedor | `GET/POST billing/reconciliation/runs`, `GET .../items`, `POST .../items/{id}/resolve` | R / B |
| Webhooks do provedor | `GET billing/webhook-events[/{id}]`, `POST .../reprocess-failed`, `POST .../{id}/reprocess`, `GET billing/asaas/webhook-status`, `POST billing/asaas/remove-backoff` | R / B |
| Resumo e resultados | `GET billing/summary`, `GET billing/metrics`, `/metrics/export.csv` | R |

#### Integrações (`PlatformAdminController`: PLATFORM; `SearchApi`, `CalculationIndices`, `AiIntegrations`, `AiAnalysisAdmin`, `AiCreditsAdmin`: OPERATIONS; `RgpsAdmin`, `EconomicIndexes`: PLATFORM)

| Integração | Endpoints | Perm / área |
| --- | --- | --- |
| Visão geral | `GET superadmin/integrations/overview` (itens filtrados pela área), `GET superadmin/integrations` | R, comum / R, PLATFORM |
| Asaas da plataforma | `PUT/DELETE integrations/asaas` (`{environment, apiKey, webhookToken}`), `POST /test`, `POST /webhook` | B / R |
| Cobranças dos escritórios | `GET integrations/charges/tenants` | R |
| E-mail (SMTP) e caixa de saída | `PUT integrations/smtp`, `POST /test`, `GET integrations/smtp/messages`, `POST .../messages/{id}/retry` | W / R |
| Armazenamento S3 | `PUT/DELETE integrations/storage`, `POST /copy` (job longo), `POST /test` | W, **OPERATIONS** (o teste: PLATFORM) |
| Login com Google | `PUT/DELETE integrations/google`, `PUT /enabled`, `POST /test` | W / R |
| ODSign (aplicativo Orvya) | `PUT integrations/odsign` (`{clientId, clientSecret odcs_…, eventsSecret whsec_…}`), `DELETE`, `POST /test` | W / R |
| Fábrica de Cálculos (TRF3) | `GET/PUT/DELETE integrations/fabrica-calculos`, `POST /test` | R/W |
| Buscas judiciais | `GET superadmin/api-buscas` (+ `/availability` em PLATFORM, `/jobs/{id}`, `/coverage`, `/credentials`), CAPTCHA `GET/PUT/DELETE /captcha`, `GET /captcha/solves`, `POST /captcha/test`, tribunais `GET/PUT /courts/{slug}`, `GET /events`, `POST /test`, `PUT/DELETE /account`, `POST /account/test`, fontes `GET/PUT/DELETE /sources/{kind}`, `POST /test`, `/restart`, `POST /daily-list/run` | R/W, OPERATIONS |
| Índices de cálculo | `GET superadmin/calculation-indices` (+ `/availability` em PLATFORM, `/jobs`), `POST /sync`, `/{code}/sync`, `POST /IPC_FIPE/values`; `GET superadmin/economic-indexes`, `POST /import` (PLATFORM) | R/W |
| Anthropic | `GET/PUT/DELETE integrations/anthropic`, `PUT /enabled`, `POST /test` | OR/OW |
| OpenAI / Codex | `GET integrations/openai`, `PUT/DELETE /api-key`, `PUT /enabled`, `POST /test`, `POST/DELETE /codex/login` (código de dispositivo), `DELETE /codex` | OR/OW |
| IA dos escritórios e créditos | `GET/PUT superadmin/ai-analysis`, `GET/PUT superadmin/ai-credits`, `GET ai-credits/offices/{tenantId}`, `POST .../grant` | OR/OW |
| Ligar/desligar genérico | a SPA chama `PUT integrations/{key}/enabled`; existem as rotas `google`, `anthropic`, `openai`, `github` e `whatsapp`. O `PUT integrations/odsign/enabled` citado em `docs/modulos/odsign.md` **não existe** em `routes.php` (a confirmar) | |

#### Revisões por IA e GitHub (`Reviews/*`; OPERATIONS)

| Ação | Endpoint | Perm |
| --- | --- | --- |
| Catálogo, lista, iniciar, detalhe, diff, cancelar | `GET superadmin/reviews/catalog`, `GET/POST superadmin/reviews`, `GET reviews/{id}`, `/diff`, `POST /cancel` | OR / OW |
| GitHub: ver, salvar, remover, ligar, testar; tarefa de Git (commit/push) | `GET/PUT/DELETE integrations/github`, `PUT /enabled`, `POST /test`, `POST integrations/github/tasks`, `GET .../tasks/{id}` | OR/OW |

Essas rotas só são registradas com `orvya.reviews_enabled` (`REVIEWS_ENABLED`, padrão `!production`), e `features.reviews` só vem nesse caso. **Em produção, a área não existe.**

#### Equipe, Atividades, Configurações (PLATFORM, salvo indicação)

| Ação | Endpoint | Perm / área |
| --- | --- | --- |
| Equipe: listar, procurar pessoa | `GET superadmin/admins`, `GET admins/lookup` | R, CLIENTS |
| Conceder, mudar papel/áreas, revogar | `POST admins` (`{email, name?, role, platformAreas[]}`), `PATCH admins/{userId}`, `DELETE admins/{userId}` | `superadmins.manage` (as 4 áreas) |
| Auditoria: lista, estatísticas, CSV, detalhe | `GET superadmin/audit-logs`, `/stats`, `/export.csv`, `/{id}` | R |
| Configurações: ler, gravar seção | `GET superadmin/settings`, `PUT settings/{key}` (`{value}`; chaves `app.general`, `signup`, `support.links`, `billing.general`, `billing.webhookIps`, `billing.reconcile`, `security`, `retention`, `public.tools`, `maintenance`) | R / W, comum (a seção depende da chave) |
| Opções dos formulários | `GET options/plans`, `options/tenants`, `options/users`, `options/billing-mode`, `options/evaluation-policy` | R, comum |
| Notícias públicas (site/app) | `GET/POST superadmin/news`, `PUT/DELETE news/{id}` (`{title≤120, category, body≤1200, published, expectedUpdatedAt}`) | R / W |
| Avisos e faixas aos escritórios | `GET/POST superadmin/notices`, `PUT/DELETE notices/{id}` | R / W |
| Servidor (VPS) | `GET superadmin/system/vps`, `POST system/vps/hostname`, `POST system/vps/dns` (pedido ao agente do host, aplicado como root com backup) | OR/OW, OPERATIONS |
| Avisos ativos (todos os usuários do app) | `GET notices`, `POST notices/{id}/dismiss` (`NoTenant`, `AllowReadOnly`) | qualquer sessão APP |

### 1.3 Recomendação para o iPhone, por área

| Área | iPhone? | Justificativa com fatos do código |
| --- | --- | --- |
| Painel (serviços e indicadores) | **Sim, consulta** | `GET dashboard` e `GET system` são leituras JSON. As ações do Sistema são POSTs simples, mas ficam na **área Operação** (IP na allowlist, obrigatória em produção). No celular fora da VPN dá `IP_NOT_ALLOWED`. |
| Painel › Alterar versão, notas por IA | **Não** | Depende do agente do host (`HostBridge`/`ReleaseService`: build e reversão no servidor) e do executor de revisões (Git + CLI de IA). O memorial lembra para não editar durante o build. |
| Contas e usuários | **Sim**, para consulta e ações operacionais | Lista, detalhe, suspender, reativar, estender teste (`{days}`), encerrar sessões, desbloquear e redefinir senha são JSON pequeno. Exportação ZIP e criação de escritório funcionam, mas são de mesa. |
| Contas › Acessar como | **Depois / web** | Troca o cookie `orvya_sid` e guarda o pai em outro cookie com path próprio (`ImpersonationService`), e devolve `redirectTo:'/app/workspace'`. O app nativo teria que trocar todo o contexto (APP impersonado), com risco de misturar sessões. |
| Aquisição | **Consulta** | O relatório (`GET acquisition`) cabe. Gastos e convênios são formulários curtos (opcionais). A configuração das conversões (PLATFORM, credenciais de anúncios) fica na mesa. |
| Atendimento (conversas) | **Sim, melhor candidata** | É operação em tempo real: lista, contadores, responder (texto, arquivo, modelo), assumir, devolver e encerrar, tudo JSON/multipart, com polling (10 s / 4 s na SPA). O preset Suporte foi feito para isso. Push de conversa nova: **a confirmar** (hoje o aviso é por e-mail e pelo selo). |
| Atendimento › Configurar WhatsApp e assistente | **Não** | Credenciais da Meta, registro de número, webhook e edição de modelos (`WhatsAppTemplateDrawer`): configuração rara, com segredos. |
| Planos | **Não** (no máximo consulta) | A gaveta de plano (`PlanFormDrawer`, 352 linhas), o reajuste em lote (`reprice-preview`/`resume`) e as funções por plano mudam todos os escritórios: é tarefa de mesa. Cupons até cabem, mas raramente. |
| Cobranças (faturas, inadimplência) | **Sim, consulta e ações pontuais** | Detalhe da fatura, PIX, reenviar, receber em dinheiro, mudar vencimento, pausar a cobrança e suspender/reativar a partir da inadimplência: POSTs pequenos. |
| Cobranças (conferência, webhooks, regras, resultados) | **Não** | Conferência com o provedor, reprocessamento de webhooks e regras de multa e juros são análise/configuração, com CSVs. |
| Integrações | **Não** (só a visão geral, para leitura) | São credenciais e segredos (Asaas, SMTP, S3, Google, ODSign, Meta), testes, cópia do S3 (job longo), tribunais e CAPTCHA. Buscas judiciais, índices, IA e GitHub ficam na **Operação** (allowlist). `GET integrations/overview` poderia virar um cartão de situação. |
| Revisões por IA | **Não** | As rotas **não existem em produção** (`reviews_enabled`). Dependem do executor com Claude Code/Codex CLI (`ExecutorStatus`), do repositório Git local (`GitRepository`), de diffs e do push no GitHub. |
| Equipe Superadmin | **Não** (raro) | Conceder ou revogar acesso exige acesso total e tem regras de proteção (o principal, o último SA). Cabe, mas não tem urgência móvel. |
| Atividades | **Sim, consulta** | `GET audit-logs` paginado + detalhe sob demanda (sem segredos). O CSV fica na mesa. |
| Configurações | **Não**, exceto talvez Manutenção | São seções de formulário (`PUT settings/{key}`). Ligar a manutenção (`maintenance.enabled`, `blockNonAdminLogin`) é a única ação de emergência plausível. Servidor (hostname/DNS) é Operação + agente root. |
| Horizon (`/horizon`) | **Não** | O painel do Laravel Horizon (fora da SPA) exige SA com Operação e IP autorizado (`HorizonServiceProvider`). É página web do pacote. |

---

## 2. Portal do Cliente (`/portal`, sessão `kind=PORTAL`)

### 2.1 Como o cliente entra

| Passo | Contrato | Fatos do código |
| --- | --- | --- |
| 1. O escritório concede o acesso | `POST office/portal-clients` `{contactId, email}` (`admin.access` + função `customerPortal`); também `GET office/portal-clients`, `PATCH .../{id}` (ativar/desativar), `POST .../{id}/resend-invite` | Cria `Membership` com `isCustomerPortal=true` e `contactId`. Recusa um e-mail que já é de usuário do escritório ou que já tem portal. |
| 2. Convite por e-mail | `GET auth/invite/{token}` → `POST auth/accept-invite` (define a senha) | `activateInvite` abre a sessão com `kind=PORTAL` → `{redirectTo:'/portal'}`. |
| 3. Logins seguintes | **Mesmo `POST auth/login`** `{email, password, remember}` (e Login com Google) | `openLoginSession`: se a pessoa **não tem vínculo ativo de equipe** (`pickTenant` ignora os do portal) **e** `platformRole=NONE`, usa o primeiro vínculo de portal ativo → `kind=PORTAL`, `{redirectTo:'/portal'}`. Quem também é da equipe de algum escritório entra como APP (sem escolha do portal: a confirmar se `auth/switch-tenant` permite). |
| 4. `/auth/me` | `sessionKind: 'PORTAL'`; o escritório vem sem plano nem assinatura | `AuthService::me` (tenant reduzido para o PORTAL). A SPA manda o PORTAL para `/portal` (`router.tsx`). |
| Bloqueios | 404 em toda rota do app; `403 FEATURE_DISABLED` sem `customerPortal` no plano; `403 TENANT_BLOCKED` com o escritório suspenso, cancelado ou com teste vencido (o cliente do portal não é admin); vínculo ou contato removido → a sessão é revogada (401) | `AuthGuard` e `applyTenant` |

### 2.2 Telas e endpoints (`modules/portal/*`, `layouts/PortalShell.tsx`, `Portal/PortalService.php`)

Tudo é recortado pelo `portalContactId` da sessão. Recurso de outro contato ou escritório responde 404. Só o perfil aceita escrita.

| Tela (rota SPA) | Endpoint | O que mostra / corpo |
| --- | --- | --- |
| Cabeçalho | `GET portal/me` | `{contact{id,name,kind}, office{id,name}, user{name,email}}` |
| Meus processos `/portal` | `GET portal/matters`, `GET portal/documents` | Processos em que o contato é parte **cliente** (`isClient`), sem os excluídos: nº, título, tipo, situação, CNJ formatado, juízo, último andamento, `sharedMovements`. Abaixo, os documentos compartilhados ligados ao contato que não estão num processo dele. |
| Processo `/portal/matters/:id` | `GET portal/matters/{id}` | Dados do processo, responsável, até 200 andamentos (texto só se `shareWithClient`; explicação da IA se publicada, `MOVEMENT_CLIENT`), audiências futuras abertas, documentos com `shareWithClient`. |
| Baixar documento | `GET portal/documents/{id}/download` | Arquivo (stream), PDF gerado para documento padrão ou 302 para LINK. |
| Pagamentos `/portal/payments` | `GET portal/invoices` | Faturas (`Bill`) do contato, sem as canceladas: nº, emissão, vencimento, valor, situação, `overdue`, `paidAt`. O modal tem Copiar PIX (`pixPayload`), Copiar linha digitável, Abrir boleto (`boletoUrl`) e Abrir fatura no provedor (`chargeUrl`). |
| Novidades `/portal/news` (só aparece com itens) | `GET portal/news` | Até 50 itens de `portal.news` (global) + `portal.news.{tenantId}`. **Não há rota que grave essas chaves** (a confirmar quem as preenche). |
| Meu perfil `/portal/profile` | `GET`/`PUT portal/profile` | `{phones[≤10]{type,number,operator}, emails[≤10]{type,address}, addresses[≤5]{type,zipCode,street,number,district,complement?,city,state,country}}`. Grava auditoria e avisa os responsáveis dos processos (alerta `CUSTOMER_PORTAL`). |
| Sair | `POST auth/logout` | |

No iPhone, o portal é pequeno (9 rotas, só leitura + perfil) e cabe inteiro. Downloads e boletos abrem por URL autenticada com cookie. Push para o cliente: **a confirmar** (`PushService` filtra `isCustomerPortal=false`, ou seja, hoje o push é só para a equipe).

---

## 3. ODSign

### 3.1 O que é

| Pergunta | Resposta (fato do código ou da doc do repositório) |
| --- | --- |
| O que é | Plataforma de **assinatura eletrônica** de terceiro/parceiro (`app.odsign.com.br`, API v1 em `ODSIGN_API_URL`), com produto e site próprios. O Orvya nasceu de um fork do código do ODSign e hoje é separado dele (commit `257862d`, "Separa o Orvya do ODSign fora da integração"). |
| No Orvya | **Integração ativa**: cada escritório conecta a **própria conta ODSign** por OAuth 2.0 + PKCE (desde 16/11/2026) e envia, acompanha, anula e baixa envelopes pelo Orvya (menu "Assinaturas eletrônicas"). Os eventos chegam por `POST webhooks/odsign` (HMAC). |
| Ativo ou descontinuado? | **Ativo no código**: é função de plano `odsign` em `FeatureAccess::PLAN_MODULES` (vem incluída por padrão), tem jobs `odsign.sync.all` (a cada hora) e não aparece em `docs/modulos/descontinuados.md`. Em produção, **a confirmar**: `docs/modulos/odsign.md` registra a homologação do "Conectar com ODSign" como **pendente** (o servidor de autorização do ODSign ainda não estava publicado em 16/11/2026). Sem as credenciais da plataforma, o botão fica desabilitado. |
| Quem acessa | Membros do escritório com `features.odsign=true` (o plano). Conectar, desconectar e confirmar troca de conta: só `admin.access`, fora do "acessar como". Credenciais do aplicativo Orvya no ODSign: Super Admin, área PLATFORM. O cliente do portal não tem acesso. |

### 3.2 Telas (relativas a `/app`, `modules/odsign/routes.tsx`)

| Rota | Tela |
| --- | --- |
| `/app/odsign` | Lista de envelopes (busca, filtro de situação, seleção e lote, "Excluídos") |
| `/app/odsign/new` | Configurar envelope (arquivos ou documentos do Orvya, até 50 destinatários, função, canal e-mail/WhatsApp/SMS, autenticação, campos posicionados, vínculos) |
| `/app/odsign/envelopes/:id` | Detalhes: destinatários, trilha, downloads, ações |
| `/app/odsign/settings` (também `/app/integrations/odsign`) | Conexão, plano da conta ODSign, arquivamento automático |
| `/app/odsign/conexao` | Retorno da janela OAuth (BroadcastChannel/postMessage + polling) |
| Fora do módulo | Aba Assinaturas do contato; card na Área de trabalho; contador `unseen` no menu |

### 3.3 Endpoints (`Odsign/routes.php`; sem atributo = membro do escritório)

| Ação | Endpoint | Corpo / resposta |
| --- | --- | --- |
| Conexão | `GET odsign/connection` (`?atualizar=1` relê o plano), `PUT` `{autoArchive}`, `POST /test`, `DELETE` | admin nas escritas |
| OAuth | `POST odsign/oauth/start` `{mode: connect\|signup\|switch}` → URL de `/oauth/authorize`; `GET odsign/oauth/callback` (público, redireciona para `/app/odsign/conexao?resultado=`); `GET odsign/oauth/attempts/{id}` (polling); `POST .../confirm` (admin), `POST .../cancel` | A tentativa fica presa à **mesma sessão** Orvya que começou |
| Lista, contadores, CSV, sincronizar | `GET odsign/envelopes` (`folder, q, status (csv), period, sender all\|mine, contactId, matterId, sort subject\|status\|updated, dir, limit≤100, offset, cursor`), `GET /counts` (inclui `unseen`), `GET /export`, `POST odsign/sync` | |
| Criar | `POST odsign/envelopes` (multipart: `payload` JSON + `files[]`; `subject≤100, message, signingOrder, send, recipients[], fields[], documents, contactId, matterId, autoArchive`) | Em 422, devolve `draftId` |
| Detalhe, vínculos, ações | `GET`/`PATCH odsign/envelopes/{id}` (`{contactId, matterId}`), `POST /send`, `/resend`, `/void` (`{reason≤200}`), `DELETE` (`{reason?}`; em curso: anula antes), `POST /restore`, `GET /events`, `POST /archive` (`{kind: signed\|package}`) | |
| Downloads | `GET odsign/envelopes/{id}/documents/{signed\|original\|package\|final\|certificate\|timestamp}` | O servidor intermedia; os tokens não chegam ao cliente |
| Eventos | `POST webhooks/odsign` | público, `SkipCsrf`, `X-Signature` |

**iPhone:** lista, detalhe, reenviar, anular, baixar e vincular cabem bem. O Configurar envelope (multipart, campos com x/y por página) é pesado: vale deixar para depois. A conexão OAuth depende da janela e do cookie da mesma sessão. Com `ASWebAuthenticationSession`, o cookie pode não ser compartilhado com o `URLSession` (a confirmar), então a conexão deve ficar na web no começo.

---

## 4. Demais módulos de backend pedidos

| Módulo | Rotas | Quem | Relevância para o iOS |
| --- | --- | --- | --- |
| Health | `GET healthz`, `livez`, `readyz` (banco, Redis, storage), `version` (`{version, gitSha}`), `public/settings` (oferta, cadastro, Google, links), `public/news` | públicas, valem durante a instalação | `version`/`public/settings` servem para o app (aviso de versão, login com Google ligado) |
| Health › Jobs | `GET jobs/{id}` | sessão do mesmo escritório e usuário | Acompanhar lote e exportação |
| Marketing (fora do SA) | `GET subscription/suggested-coupon` (`plan.manage`); `GET marketing/conversions/{google-ads\|microsoft-ads}.csv` (público, Basic Auth próprio) | | Só o cupom no checkout, se houver checkout nativo |
| Coupons | só `superadmin/coupons*` | BILLING | Ver Planos |
| PublicSite | `GET public/site`; com `X-Site-Key`: `POST public/site/hits`, `oab-preview` (challenge, pedido, status), `public/site/chat/*` | servidor do site externo | **Não** (servidor a servidor) |
| PublicTools | sem rotas próprias; job da busca pela OAB do site (`OabPreviewService`, prova de trabalho) | via PublicSite | **Não** |
| Install | `install/status`, `verify-token`, `context`, `validate`, `smtp-test`, `asaas-test`, `complete` | públicas, só antes de concluir (`DuringInstall`); token por `orvya:install-token` | **Não**; até a instalação concluir, todo o resto responde `503 INSTALL_REQUIRED` |
| Reviews | ver 1.2 (Anthropic/OpenAI sempre; revisões e GitHub só com `REVIEWS_ENABLED`) | OPERATIONS | **Não** |

---

## Resumo

1. O Super Admin tem 11 áreas e 289 rotas `superadmin/*` espalhadas em 13 módulos (incluídas as de revisões, que só existem fora da produção). Cada rota pede papel (`SUPER_ADMIN`/`SUPPORT`) e área (`CLIENTS`/`BILLING`/`PLATFORM`/`OPERATIONS`), checados no `AuthGuard`. Sem papel, a resposta é 404.
2. A allowlist de IP do painel, quando preenchida, vale para **todo** o painel. A área Operação exige essa lista preenchida em produção. No iPhone, a Operação só funciona por VPN ou IP fixo.
3. Candidatas ao iPhone: Atendimento (conversas, que é a melhor), consulta e ações pontuais em Contas e usuários, Cobranças (faturas e inadimplência), Atividades e o Painel em modo leitura.
4. Ficam na web ou no servidor: Alterar versão (agente do host), Revisões por IA e Git (as rotas nem existem em produção), Integrações (segredos), Planos, Configurações, Servidor (VPS), Horizon e a impersonação (troca de cookies).
5. O Portal usa o mesmo `POST /auth/login`. A sessão vira `PORTAL` quando a pessoa não tem vínculo de equipe e não é da plataforma. O acesso nasce de um convite do escritório (`office/portal-clients`).
6. O cliente vê os processos em que é cliente, com os andamentos compartilhados ou explicados pela IA, as audiências, os documentos compartilhados, as faturas (PIX, linha digitável, boleto) e as novidades. Só edita o próprio perfil (telefones, e-mails, endereços). São 9 rotas, todas cabem no iPhone.
7. O portal depende da função de plano `customerPortal` e fica bloqueado (`TENANT_BLOCKED`) com o escritório suspenso ou com o teste vencido.
8. O ODSign é um produto de assinatura eletrônica separado (o Orvya veio de um fork dele). No Orvya, é uma integração ativa por escritório (OAuth + PKCE, envelopes, webhooks), ligada por plano (`odsign`, incluída por padrão).
9. Pela documentação, a homologação do OAuth do ODSign em produção está pendente (a confirmar).
10. No iPhone, a lista, o detalhe e as ações dos envelopes do ODSign cabem. A composição do envelope e a conexão OAuth ficam na web no início.
11. A sessão é só por cookie (`orvya_sid`), e as mutações exigem `X-CSRF-Token` igual ao cookie `orvya_csrf`.
12. Diferença achada: `docs/modulos/odsign.md` cita `PUT superadmin/integrations/odsign/enabled`, que não existe nas rotas.
13. Também falta rota que grave `portal.news`: quem preenche as novidades do portal está a confirmar.
