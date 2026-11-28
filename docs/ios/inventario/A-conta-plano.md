# Inventário A — Conta, acesso, plano e módulos de apoio

Levantado do código atual do worktree `feat/ios-app` (28/11/2026): `frontend/apps/web/src` (rotas, páginas e módulos), `frontend/packages/shared` e `backend/app/Modules/*` + `backend/app/Core`. Nada aqui vem de documentação antiga. Onde o código não deixou claro, está marcado **a confirmar**.

Módulos cobertos: acesso (login, cadastro, convite, recuperação de senha, saída, troca de escritório), `onboarding`, `profile`, `workspace`, `search`, `alerts`, `dashboards`, `support`, `supportChat`, `integrations`, `plan` (assinatura do Orvya) e `billing` (honorários e despesas do escritório).

---

## 0. Convenções da API (valem para tudo abaixo)

| Tema | Regra encontrada no código |
|---|---|
| Base | `/api/v1/...`, JSON (`Accept: application/json`). |
| Autenticação | **Somente cookie de sessão** `orvya_sid` (HttpOnly, SameSite=Lax). Não há Bearer token nem rota de login para apps móveis (`SessionService::resolve` só lê o cookie). |
| Validade da sessão | Inatividade de 12 h (renovação deslizante). Validade absoluta de 24 h, ou 30 dias com `remember: true` ("Manter conectado"). |
| CSRF | Todo `POST/PUT/PATCH/DELETE` exige o cabeçalho `X-CSRF-Token` igual ao cookie `orvya_csrf` (double submit). O cookie vem de `GET /auth/csrf` → `{ csrfToken }`. Sem ele: `403 CSRF_INVALID`. |
| Contexto | O cabeçalho opcional `X-Orvya-Context` (JSON `[userId, tenantId, kind, impersonationMode]`) só restringe. Se não bater: `409 SESSION_CONTEXT_CHANGED` (troca de escritório feita em outra aba ou aparelho). Rotas públicas, `/plans` e `/version` não o enviam. |
| Erros | `{ "error": { "code", "message", "details?": { "fieldErrors": [{ "path", "message" }] }, "requestId" } }`. Códigos gerais: `401 UNAUTHENTICATED`, `403 FORBIDDEN`, `403 NO_TENANT`, `403 FEATURE_DISABLED` (função fora do plano), `402 PLAN_LIMIT_REACHED` (`details: { limit, used, max, remaining }`), `403 TENANT_READ_ONLY`, `403 TENANT_BLOCKED`, `403 IMPERSONATION_READ_ONLY`, `404 NOT_FOUND`, `409 <código>` (conflito), `422 VALIDATION_ERROR` (com `fieldErrors`) ou `422 <código>` (regra), `429 RATE_LIMITED`, `502 UPSTREAM_ERROR`, `503 MAINTENANCE`, `503 INSTALL_REQUIRED`, `413 PAYLOAD_TOO_LARGE`. |
| Datas | Data e hora: string ISO UTC com milissegundos (`2026-11-28T17:13:00.000Z`). Datas civis (vencimento, `dueDate` de honorário, `month`): `YYYY-MM-DD` ou `YYYY-MM`. Atenção: `dueDate` das faturas do plano é coluna `datetime` e sai como ISO completo. |
| Dinheiro | **Decimal em string**, com 2 casas, em reais (`"149.90"`), e não em centavos. Na entrada o backend aceita string ou número. |
| Paginação | Por cursor: `{ items, nextCursor, total? }`, com `limit` e `cursor` na query. O web usa um cursor de deslocamento `base64url(JSON {"o": offset})` para pular páginas (30/60/100 por página). |
| Upload | `multipart/form-data` via `POST`. Limites: 25 MB por arquivo, 20 arquivos, 29 MB por envio (`UPLOAD_LIMITS`). |
| Perfis do escritório | `COORDINATOR`, `AUTONOMOUS_LAWYER`, `SUPERVISED_LAWYER`, `COLLABORATOR`, mais as chaves `isAdmin`, `canAccessFinancial` e `canAccessHonoraries`. Ações da matriz (`Permissions::can`): `admin.access` e `plan.manage` = `isAdmin`; `financial.access` = `canAccessFinancial`; `honoraries.access` = honorários **ou** financeiro; `publications.access` e `activity.create.legal` = perfil ≠ `COLLABORATOR`; `records.create` = todos; `records.editOthers` = `COORDINATOR`. |
| Funções do plano | `me.features` (lidas de `plan.features`; ausente = ligada): `lawsuitSearch`, `publications`, `customerPortal`, `reports`, `workflows`, `calculations`, `rgpsCalculations`, `documents`, `billing`, `financial`, `odsign`, `aiCredits`, `aiAnalysisOpenAi`, `aiAnalysis` e `aiAnalysisSetup`. Chaves de exibição: `support`, `siteChat`, `reviews` (só a equipe da plataforma), `whatsappNotices` e `supportChat`. O backend recusa com `403 FEATURE_DISABLED` quando a rota tem `#[RequirePlanFunction]`. |
| Escritório em modo leitura | `tenant.readOnly` quando o status é `SUSPENDED` ou `CANCELED`, ou quando o `TRIAL` terminou. Escritas recebem `403 TENANT_READ_ONLY`, exceto nas rotas `#[AllowReadOnly]` (perfil, alertas, assinatura). Quem não é admin recebe `403 TENANT_BLOCKED` em tudo do escritório e vê a tela "Acesso bloqueado". |
| Tempo real | Um SSE por sessão: `GET /api/v1/events/stream` (cookie). Detalhes no §5. |

---

## 1. Acesso: login, cadastro, convite, recuperação de senha, saída e troca de escritório

### 1.1 Telas (SPA, fora do `/app`)

| Rota | O que mostra |
|---|---|
| `/login` (`?next=`, `?expired=1`, `?erroGoogle=`) | E-mail, senha, "Manter conectado", "Esqueceu sua senha?", botão Google (One Tap/popup do GIS) quando `googleLoginEnabled`, link "Cadastre-se grátis" quando `signupEnabled`, aviso "Sua sessão expirou", faixa de erro do Google e links para Termos e Privacidade (no site). |
| `/signup` (`?oab=&uf=`, `?google=1`, `?aviso=sem-conta`, UTM e origem) | Cadastro em 3 etapas: (1) e-mail ou "Cadastrar com o Google"; (2) nome, celular (obrigatório), senha (mín. 6) e "Como conheceu o Orvya?" (opcional); (3) código de 6 dígitos enviado por e-mail (vale 15 min, reenvio após 60 s, "Corrigir e-mail"). E-mail já cadastrado leva a "Bem-vindo(a) de volta!". Com `?google=1`: nome e celular, já com o e-mail do Google. Com `signupEnabled=false`: tela "cadastro fechado". |
| `/forgot-password` | 3 etapas: e-mail → código de 6 dígitos (vale 1 h, reenvio após 60 s) → nova senha e confirmação. |
| `/reset-password/:token` | Nova senha pelo link do e-mail. |
| `/invite/:token` | "Bem-vindo(a) ao {escritório}". Conforme a conta: definir nome e senha, confirmar a senha existente ou aceitar só com o Google. |
| `/sair?volta=` | Encerra a sessão e volta ao site (usado pelo menu do site). |
| `/install` | Instalação inicial da plataforma. **Não se aplica ao iOS.** |
| Tela "Acesso bloqueado" (dentro de `/app`) | Escritório em modo leitura e usuário não admin: aviso e botão Sair. |
| Troca de escritório | Menu do avatar (cabeçalho), quando `me.memberships.length > 1`: lista os escritórios, com o atual marcado. |
| Faixas no topo do app | Impersonação ("Voltar ao painel") e "Escritório em modo somente leitura", com o botão "Regularizar assinatura" → `/app/plan`. |
| Card do fim do menu (`layouts/PlanCard.tsx`) | Dias de teste restantes (para todos). "Contratar", "Concluir pagamento" ou "Regularizar" só para `plan.manage`. |

### 1.2 Contratos

| Ação | Método e caminho | Corpo / query | Resposta | Erros especiais |
|---|---|---|---|---|
| Obter CSRF | `GET /auth/csrf` | — | `{ csrfToken }`; grava o cookie `orvya_csrf` | — |
| Configurações públicas | `GET /public/settings` | — | `{ signupEnabled, googleLoginEnabled, offer: { signupEnabled, trialEnabled, trialDays, trialPlanCode, cardRequiredForTrial:false, automaticPaidTrialConversion:false, renewal:"AUTOMATIC", paymentMethods:["PIX","BOLETO","CREDIT_CARD"], timezone, billingExplanation }, support: { videos?: [{title,url,thumbnail?}] } }` | — |
| Versão | `GET /version` | — | `{ version, gitSha }` | — |
| Entrar | `POST /auth/login` | `{ email*, password*, remember?: bool=false }` | `200 { redirectTo: "/app/workspace" \| "/portal" \| "/superadmin" }` e o cookie `orvya_sid` | `401 INVALID_CREDENTIALS`, `429 ACCOUNT_LOCKED`, `403 NO_ACTIVE_MEMBERSHIP`, `503 MAINTENANCE` |
| Sessão atual | `GET /auth/me` | — | `{ sessionKind: "APP"\|"PORTAL", user: { id, name, nickname, email, welcomeOabPending, platformRole: "NONE"\|"SUPER_ADMIN"\|"SUPPORT", platformAreas[], isPrimarySuperAdmin, hasPhoto, hasPassword, phone, phoneVerifiedAt, google: {email, linkedAt}\|null }, tenant: { id, name, status, trialEndsAt, trialDaysLeft, readOnly, subscriptionStatus }\|null, membership: { userId, profile, isAdmin, canAccessFinancial, canAccessHonoraries, teamIds[] }\|null, memberships: [{ tenantId, tenantName, tenantStatus }], impersonation: {by, mode, endsAt, reason}\|null, plan: { limits: { planCode, maxUsers, monitoredLawsuits, publicationNames, … }, usage: { users, monitoredLawsuits, suspendedMonitorings, publicationNames } }\|null, features: {…}, preferences: { timezone, notificationPrefs, widgetsConfig, icalToken? }, appVersion }` | `401` sem sessão |
| Sair | `POST /auth/logout` | — | `204` | — |
| Trocar de escritório | `POST /auth/switch-tenant` | `{ tenantId* }` (e o `X-Orvya-Context` atual) | `204`; depois, recarregar `/auth/me` | `403` durante impersonação, `404` escritório não encontrado |
| Iniciar cadastro | `POST /auth/signup` | `{ name* (2–120), email*, phone* (celular com DDD, com ou sem máscara), password* (6–200), officeName?, attribution?: { sources: [GOOGLE\|INSTAGRAM\|FACEBOOK\|YOUTUBE\|LINKEDIN\|REFERRAL\|WHATSAPP\|ADS\|EVENTS\|OTHER] (1–10), other?: string ≤300 (obrigatório com OTHER, mín. 2) }, origin?: {utm…} }` | `201 { token, email, phone, expiresAt, resendAt }` | `422` em `email` ("Este e-mail já possui cadastro…"), `phone`, `password`; `403 SIGNUP_DISABLED` |
| Reenviar ou corrigir | `POST /auth/signup/resend` | `{ token*, email?, phone? }` | mesmo formato do anterior | `429 SIGNUP_RESEND_WAIT`, `422 SIGNUP_COMPLETED`, `422 SIGNUP_EXPIRED` |
| Confirmar código | `POST /auth/signup/verify` | `{ token*, code* (6 dígitos) }` | `200 { redirectTo }`; cria o escritório e a sessão | `422 SIGNUP_CODE_INVALID` / `SIGNUP_CODE_LOCKED` / `SIGNUP_CODE_EXPIRED`, `409 GOOGLE_ACCOUNT_EXISTS` |
| Pedir recuperação | `POST /auth/forgot-password` | `{ email* }` | `200 { token, expiresAt, resendAt }` (o mesmo formato com ou sem conta) | `429 RESET_RESEND_WAIT`, `429 RATE_LIMITED` |
| Nova senha com código | `POST /auth/reset-password/code` | `{ token* (32–128), code* (6 dígitos), password* (mín. 6) }` | `204` | `422 RESET_CODE_*` (volta à etapa do código), `422` em `password` |
| Nova senha pelo link | `POST /auth/reset-password` | `{ token*, password* }` | `204` | `422 TOKEN_INVALID` |
| Ler convite | `GET /auth/invite/{token}` | — | `{ email, name, tenantName, hasPassword, requiresGoogle, portal }` | `422 TOKEN_INVALID` |
| Aceitar convite | `POST /auth/accept-invite` | `{ token*, name* (mín. 2), password* (mín. 6) }` (com conta existente, a senha atual) | `200 { redirectTo }` e a sessão | `422 GOOGLE_SIGNIN_REQUIRED`, `422` em `password` ("Senha incorreta…") |
| Google (fluxo de página inteira) | `GET /auth/google/start?purpose=LOGIN\|SIGNUP\|INVITE&next=&remember=1&invite=&utm…` | — | `302` para o Google; o callback `GET /auth/google/callback` responde `302` para `/app/...`, `/signup?google=1` ou `<origem>?erroGoogle=<código>` | códigos: `indisponivel`, `cancelado`, `sessao-expirada`, `email-nao-verificado`, `vinculo-necessario`, `sem-conta`, `sem-acesso`, `desativado`, `convite-invalido`, `convite-email`, `conta-ligada`, `cadastro-desativado`, `limite`, `manutencao`, `falhou` |
| Google (One Tap/popup) | `POST /auth/google/identity/start` → `POST /auth/google/callback` | `{ next?, remember? }` → `{ credential }` (ID token JWT) | `{ clientId, nonce }` (estado num cookie cifrado) → `{ redirectTo }` (com `erroGoogle` em caso de falha) | aud = client ID **web** fixo; nonce obrigatório |
| Dados do cadastro Google | `GET /auth/google/signup` → `POST /auth/google/signup` | → `{ name*, phone*, officeName?, attribution?, origin? }` | `{ email, name }` → `201 { redirectTo }` | `409 GOOGLE_ACCOUNT_EXISTS` |

Validações no cliente: e-mail pelo `email` do pacote compartilhado, senha com mín. 6, confirmação igual à senha, código com `^\d{6}$`, celular pela máscara `(45) 99999-9999`. O destino `next` só aceita `/app`, `/portal` ou `/superadmin`.

**Para o iOS:**
- A sessão é só por cookie: usar `URLSession` com `HTTPCookieStorage` persistente. Para mandar o `X-CSRF-Token`, é preciso ler o cookie `orvya_csrf`, que não é HttpOnly.
- O Google depende de navegador. O fluxo de página inteira grava o estado num cookie e redireciona para o domínio do app web. O `ASWebAuthenticationSession` não compartilha cookies com o `URLSession`, então a sessão criada no callback não chega ao app. O One Tap valida `aud` = client ID **web** e um nonce guardado em cookie. Para o SDK nativo `GoogleSignIn` (com `serverClientID` = client web e nonce), o app teria de obter o nonce por `identity/start` no mesmo jar de cookies. **A confirmar:** viabilidade, ou um endpoint novo para iOS.
- O aviso de Termos e Privacidade abre o site no navegador externo.

---

## 2. `onboarding`: boas-vindas pela OAB

Não há rota própria. São três elementos montados no `AppShell`:

| Elemento | O que faz |
|---|---|
| Lembrete no fim do menu (`WelcomeOabReminder`) | Aparece com `me.user.welcomeOabPending` e só para quem pode (sem impersonação, escritório que aceita edição, `records.create`, função `lawsuitSearch`). Botões: "Cadastrar OAB", "Não tenho OAB" e "X" (lembrar depois: 7 dias, gravado em `localStorage`). |
| Modal "Que bom ter você no Orvya!" | Campos Número da OAB (`^\d{2,8}[A-Z]?$` depois de tirar `. / -` e espaços) e UF (obrigatória). Botões "Buscar meus processos", "Agora não" e "Não tenho OAB". |
| Importação automática | `?oab=&uf=` trazidos do site pelo cadastro (guardados em `sessionStorage` durante o cadastro) iniciam a busca sem modal. |
| Andamento | Card no canto: "buscando", "encontrados", "importados", "monitorados", "falhas", com "Ocultar". Repete a consulta a cada 3 s enquanto estiver `pending` ou `QUEUED/RUNNING`. |

| Ação | Contrato | Resposta | Restrições |
|---|---|---|---|
| Situação | `GET /lawsuit-monitors/welcome-oab` | `{ search: { id, status: QUEUED\|RUNNING\|COMPLETED\|FAILED\|PAUSED, pending, found, imported, monitored, monitoringFull, failed, errorMessage } \| null }` | escritório |
| Iniciar | `POST /lawsuit-monitors/welcome-oab` `{ oabNumber*, oabUf* }` | `202 { id }` | `records.create`; `403 FEATURE_DISABLED` sem `lawsuitSearch` |
| Recusar | `DELETE /lawsuit-monitors/welcome-oab` | `204`; zera `welcomeOabPending` em todos os aparelhos | — |

Fica no mesmo grupo o **aviso do WhatsApp** na Área de trabalho (`WhatsAppOptInBanner`). Aparece com `features.whatsappNotices`, celular cadastrado e sem decisão (`account === null`). Botões "Receber no WhatsApp" (`PUT /me/whatsapp { account:true, marketing? }`) e "Agora não" (some por 30 dias, `localStorage`). O contrato está no §3.

---

## 3. `profile`: Meu perfil (`/app/profile/:tab`)

Rota `/app/profile` → `/app/profile/identification`. Abas: `identification`, `notifications`, `calendar`, `security`, `privacy`. Todas as rotas `/me/*` e `/auth/*` daqui são `#[NoTenant]` e `#[AllowReadOnly]`: funcionam sem escritório e com o escritório em modo leitura. Sessão do Portal recebe 404.

| Aba | O que mostra e ações | Contratos |
|---|---|---|
| Identificação | Foto (enviar ou remover), Nome* (2–120), Apelido (≤60), Cancelar e Salvar. E-mail só para leitura ("procure o suporte"). Celular: Informar ou Alterar (modal; some em impersonação). Senha: Alterar (modal). | `PUT /me/profile { name*, nickname? }` → `{ id, name, nickname, email, hasPhoto }`. `POST /me/photo` multipart `file` (JPG, PNG ou WEBP, ≤5 MB) → `{ hasPhoto: true }`; também `PUT /me/photo`. `DELETE /me/photo` → 204. `GET /me/photo` e `GET /users/{id}/photo` → imagem binária (404 sem foto). `PUT /auth/phone { phone* }` → `{ phone }` (11 dígitos; 403 em impersonação). `PUT /auth/password { currentPassword*, newPassword* (mín. 6), confirm* }` → 204, encerra as demais sessões (`422` em `currentPassword` "Senha atual incorreta."). `GET /me/profile` também existe. |
| Notificações | Para cada tipo, um rádio de canal e uma coluna **Celular** (push do iPhone). Tipos: Andamentos (escopo: "processos em que sou envolvido" e "todos os públicos"), Eventos da agenda (eventos, audiências e prazos), Publicações, Financeiro, Pagamentos de boletos, ODSign (só com o módulo), Compromissos do dia e Relatório do dia (e-mail todos os dias, só em dias úteis ou nunca), Tarefas atrasadas, Tarefas delegadas, Comentários. Abaixo, o card "WhatsApp do Orvya". | `GET /me/preferences` → `{ userId, timezone, notificationPrefs: { email:{chave:bool}, inApp:{…}, push:{…}, dailyDigest, dailyReport: EVERY_DAY\|BUSINESS_DAYS\|NONE, movementsScope:{involved, allPublic} }, widgetsConfig:{…}, icalToken }`. `PUT /me/preferences { timezone?, notificationPrefs?, widgetsConfig? }`: o backend **mescla** com o que já existe e devolve o mesmo formato. Chaves: `tasks, deadlines, hearings, events, publications, movements, financial, comments, overdueTasks, billPaid, odsign`. O push só sai se `inApp[k] !== false` e `push[k] !== false`. Por e-mail, `movements` e `overdueTasks` só saem com opção explícita (`true`). |
| WhatsApp (card) | Duas caixas: avisos da conta e novidades/ofertas. | `GET /me/whatsapp` → `{ available, phone (E.164 formatado), hasPhone, account: bool\|null, marketing: bool\|null, texts:{account:{label,text}, marketing:{label,text}} }`. `PUT /me/whatsapp { account?: bool, marketing?: bool }` → o mesmo formato. Erros: `409 WHATSAPP_NOTICES_OFF`, `403` em impersonação, `422` em `phone` (sem celular). |
| Agenda | Fuso horário (select IANA, Salvar ou Cancelar). Feed iCal: copiar link, passo a passo do Google Calendar, "Gerar novo link" (com confirmação), "Apple Calendar" (`webcal://`) e "Outlook" (abre outlook.live.com). | `PUT /me/preferences { timezone }`. `GET /me/ical-url` → `{ url, webcalUrl }`. `POST /me/ical-url/rotate` → o mesmo (o link antigo para de funcionar). 404 em impersonação. |
| Segurança | "Alterar senha atual". Card Conta Google: conectar ou desconectar, pede a senha atual. Sessões ativas: aparelho (pelo user agent), IP, último acesso, início, "Sessão atual", "Encerrar" e "Encerrar outras sessões" (com confirmação). | `GET /auth/sessions` → `[{ id (16 hex), ip, userAgent, createdAt, lastSeenAt, current }]`. `DELETE /auth/sessions/{id}` → 204. `POST /auth/google/link { password* }` → `{ url }` (o web navega para a URL do Google; o retorno chega por redirect). `DELETE /auth/google/link { password* }` → 204. |
| Privacidade | "Não usar meus dados na medição de anúncios". | `GET /me/privacy` → `{ adMeasurementOptOut, since }`. `PUT /me/privacy { adMeasurementOptOut* }` → o mesmo. |

**Push do iPhone (já existe no backend):**
- `POST /me/devices { token* (hex 64–200), environment*: "production"\|"sandbox", platform*: "IOS", appVersion? (≤40) }` → `204`. Faz upsert pelo token e associa à sessão atual. 404 em impersonação.
- `DELETE /me/devices/{token}` → `204`.
- Payload APNs: `{ aps: { alert: { title (≤120), body (≤180) }, sound: "default", badge: <não lidas>, "thread-id": <categoria> }, alertId, tenantId, link, movementMatterId }`. O `link` é uma rota da SPA (ex.: `/app/matters/{id}`).
- Quando o `tenantId` for diferente do escritório atual, o app precisa trocar de escritório antes de abrir o link.
- Só envia com as chaves `APNS_*` configuradas.

**Para o iOS:** não existe exclusão da própria conta pelo usuário. O e-mail só muda pelo suporte, e `POST /office/maintenance/cleanup-account` apaga os **dados do escritório**, não a conta. A diretriz 5.1.1(v) da App Store exige exclusão de conta dentro do app quando o app permite criar conta. **A confirmar:** endpoint novo ou fluxo pelo suporte.

---

## 4. `workspace`: Área de trabalho

| Rota | O que mostra |
|---|---|
| `/app/workspace` (`?list=`, `?trash=1`, `?activity=<id>`) | Saudação ("Bom dia, {nome}") e o aviso do WhatsApp. **Compromissos**: Hoje, Atrasados, Próximos 7 dias. **Processos**: Andamentos hoje, Parados há 30 dias, Parados há 60 dias. **Assinaturas eletrônicas** (com `odsign`): Em curso, Concluídos hoje, Concluídos na semana. **Financeiro e Cobranças** (com `financial.access`). Mini calendário com o número de compromissos por dia. Lista de atividades do dia e atrasadas (abertas, "Concluídas (n)", "Canceladas (n)"), ou as tarefas de uma lista (`?list=`), ou a lixeira (`?trash=1`, com "Restaurar" em lote). "Adicionar atividade" por tipo (pelas permissões). Cada card leva à lista já filtrada (agenda, processos ou ODSign). |
| `/app/workspace/lists` e `/app/workspace/lists/:id` | "Gerenciar listas": adicionar, renomear (≤60), mover para cima ou para baixo, excluir em lote ou uma a uma. As tarefas vão para a lista padrão, que não pode ser excluída. |

| Ação | Contrato | Resposta |
|---|---|---|
| Resumo | `GET /workspace/summary` (`?responsibleIds=` csv, opcional) | `{ commitments: { today, overdue, next7Days }, matters: { newMovementsToday, withoutMovements30dActive, withoutMovements60dActive } }` (inteiros) |
| Mini calendário | `GET /workspace/calendar?month=YYYY-MM*` | `{ days: { "YYYY-MM-DD": n } }` (só os dias com compromisso) |
| Atividades do dia | `GET /activities?from=hoje&to=hoje&includeOverdue=true&limit&cursor` ou `?types=TASK&taskListId=` | `{ items: Activity[], nextCursor, total }` (contrato no inventário de Atividades) |
| Lixeira | `GET /activities/trash`; `POST /activities/{id}/restore` | `{ items: (Activity & { purgeAt })[] }` |
| Listas | `GET /task-lists`; `POST /task-lists { name* ≤60 }`; `PUT /task-lists/{id} { name* }`; `PATCH /task-lists/reorder { ids[]* }`; `DELETE /task-lists/{id}` | `TaskList[]` |
| Card Financeiro | `GET /financial/accounts`; `GET /financial/entries?from&to&limit=1` (usa `totals`); com a visão Cobranças, `GET /financial/charges/summary?accountId&from&to` → `{ groups: { <grupo>: { count, value, netValue } } }` | valores em string decimal |
| ODSign | `GET /odsign/envelopes/counts`; `GET /odsign/envelopes?folder=completed&period=7d&limit&cursor` | ver inventário de ODSign |
| Outros (sem uso na tela atual) | `GET /dashboards/my-activities?period=TODAY\|WEEK\|MONTH\|NEXT_WEEK&responsibleIds&scope=MINE\|ALL`, `GET /workspace/statistics`, `GET /workspace/reminders`, `GET /workspace/matters` | `statistics`: `honorariesToBill` e `expensesToBill` em string decimal, ou `null` sem permissão |

Preferências locais do card Financeiro, por usuário e escritório: visão (Financeiro ou Cobranças), período (dia, semana ou mês) e "mostrar valores" (oculto por padrão), tudo em `localStorage`. O botão "Convidar colaboradores" existe mas está **oculto** (`className="hidden"`). O modal dele chamaria `POST /office/members`.

---

## 5. `alerts`: Notificações

| Rota ou elemento | O que mostra |
|---|---|
| Sino do cabeçalho (painel lateral) | Contador de não lidas. Lista infinita com Hoje, Ontem e Anteriores. "Marcar todas como lidas", "Ver todas", marcar uma como lida ou não lida, importante, e sugestões de audiência. |
| `/app/alerts?tab=&status=` | Abas: `ALL`, `IMPORTANT`, `PUBLICATION`, `MOVEMENT`, `LAWSUIT`, `TASK`, `CALENDAR`, `FINANCIAL`, `CUSTOMER_PORTAL`, `INTEGRATION`, `OTHER`. Filtro Não lidas ou Lidas (padrão: não lidas). Paginação 30/60/100. Seleção em lote: marcar como lidas ou não lidas, importantes ou não importantes, com opção de selecionar todos os resultados. "Marcar todas como lidas" e "Marcar todas como não lidas" (valem para a aba aberta). Abrir um aviso marca como lido e navega para `link`. Atualiza a cada 60 s e pelo SSE. |
| Sugestão de audiência (no aviso ou no processo) | Chips com a data detectada no andamento, votos "correta" ou "incorreta", "Revisar": cria ou remarca a audiência (abre o formulário da atividade já preenchido) ou cancela (`POST /activities/{id}/cancel { sourceMovementId }`). |

| Ação | Contrato | Resposta |
|---|---|---|
| Listar | `GET /alerts?category=&important=true&unread=true\|read=true&limit (1–100, padrão 30)&cursor` | `{ items: [{ id, category, important, title, body, link, readAt, createdAt, movementMatterId?, contextLabel?, matter?: {id,title,cnjNumber}, hearingSuggestions?: [{ movementId, event: SCHEDULED\|RESCHEDULED\|CANCELED, title, date, time, previousDate, previousTime, modality, location, courthouse, courtRoom, meetingUrl, rule, confidence (0–1), excerpt, action: CREATE\|RESCHEDULE\|CANCEL, activities:[{id,title,startAt,canApply}], canApply, feedback: UP\|DOWN\|null }] }], nextCursor, total }` |
| Contadores | `GET /alerts/counts` | `{ unread, important, byCategory: { <categoria>: n } }` |
| Marcar lida ou não lida | `POST /alerts/{id}/read { createdAt? (ISO) }`; `POST /alerts/{id}/unread` | o alerta |
| Todas lidas ou não lidas | `POST /alerts/read-all` e `POST /alerts/unread-all` `{ category?, important? }` | `{ updated: n }` |
| Importante | `PATCH /alerts/{id}/important { important* }` | o alerta |
| Sugestão tratada | `POST /alerts/{id}/hearing-suggestions/{movementId}/handled` | `{ ok }` |
| Voto | `POST /alerts/{id}/hearing-suggestions/{movementId}/feedback { vote: UP\|DOWN }`; `DELETE …/feedback` | `{ ok, vote }` |
| Sugestões do processo | `GET /matters/{id}/hearing-suggestions` → `{ items }`; `POST` e `DELETE /matters/{id}/hearing-suggestions/{movementId}/feedback` | — |
| Contexto do aviso | `GET /matters/{id}/overview`, `/activities/{id}`, `/lawsuit-monitors/{id}`, `/contacts/{id}`, `/financial/bills/{id}` (para o rótulo) | — |

As rotas de alertas são `#[AllowReadOnly]` e exigem escritório.

**SSE (`GET /api/v1/events/stream`, cookie de sessão):**
- `retry: 5000`.
- Evento `ready` com `data: { at }`.
- Eventos `alert.created`, `alert.read` e `alert.updated`, com `data` = JSON `{ type, payload }`. O `payload` traz `id`, `link`, `matterId` ou `movementId`, conforme o caso.
- Heartbeat (comentário `: heartbeat`) a cada 25 s. Em manutenção, só envia `retry` e fecha.
- Por escritório e usuário. Um serviço Node (`services/realtime`) atende em produção.

O web, ao receber um evento, invalida alertas, contadores do ODSign e processos. **Para o iOS:** em primeiro plano, usar SSE (há clientes Swift; `URLSession` com `bytes(for:)` também resolve). Em segundo plano, o push APNs substitui o SSE.

---

## 6. `search`: busca global

| Rota ou elemento | O que mostra |
|---|---|
| Campo no cabeçalho (no celular, um modal) | Sugestões com atraso de digitação. Itens recentes guardados em `localStorage` por usuário e escritório (com "Excluir item recente"). Entrada "Ver todos os resultados". |
| `/app/search?q=&type=` | Abas: Todos, Tarefas, Prazos, Audiências, Eventos, Processos, Casos, Recursos, Incidentes, Atendimentos, Contatos. Mínimo de 2 caracteres, ou o número da ficha do processo. |

| Ação | Contrato | Resposta |
|---|---|---|
| Buscar | `GET /search?q=&type=all\|task\|deadline\|hearing\|event\|lawsuit\|case\|appeal\|incident\|consultation\|contact&limit (1–20, padrão 20)` (o cabeçalho usa `limit=3`) | **Array** `[{ id, title, type, typeLabel, subtitle, link }]` (sem paginação). `link`: `/app/matters/{id}`, `/app/matters/{matterId}?instance={id}`, `/app/workspace?activity={id}`, `/app/consultations/{id}`, `/app/contacts/{id}/data` |
| Autocompletar | `GET /suggest?type=contact\|client\|matter\|lawsuit\|consultation\|matter-or-consultation\|user\|team\|responsible\|stakeholder-role\|court\|folder\|action-type&q (≤200)&limit (1–50, padrão 10)` | `[{ id, label, sublabel?, kind?, … }]` |
| Membros | `GET /lookups/members` | `[{ userId, name, email, profile, isAdmin, status }]` |
| Equipes | `GET /lookups/teams` | `[{ id, name, memberIds[] }]` |
| Nova qualificação | `POST /stakeholder-roles { name* (2–60), oppositeName? }` | a qualificação (`422` se o nome já existir) |

A visibilidade segue as regras de processo e atividade do membro. Os links são rotas da SPA, e o iOS precisa traduzi-los para as telas nativas.

---

## 7. `dashboards`: Business Intelligence

Entrada: link "Business Intelligence" na Agenda (`/app/calendar`). Não aparece no menu lateral.

| Rota | O que mostra e filtros |
|---|---|
| `/app/dashboards/overview` | Atividades atrasadas do escritório (por tipo e responsável). Movimentação de processos: ativos com e sem andamento em 30, 60 ou 90 dias, agrupada por semana ou por mês. Processos do escritório: novos por mês com variação, processos judiciais e casos. Filtro por cliente. |
| `/app/dashboards/strategic` | Movimentação por responsável, atividades a concluir por responsável, distribuição de processos ativos (pizza), atividades concluídas por responsável, processos cadastrados e encerrados. Filtros: período (`week`, `month`, `next30`, `last30`, `last90`, `year`) e pessoas. |
| `/app/dashboards/personal` | Atividades concluídas sob a responsabilidade do usuário, por mês. |
| `/app/dashboards/activities` | Análise: a concluir no período e concluídas nos últimos 3 meses. Filtros de período e pessoas. |

| Contrato | Resposta (resumo) |
|---|---|
| `GET /dashboards/overview?period=30\|60\|90&clientId=` | `{ updatedAt, overdue: { totals, byResponsible[] }, movement: { periodDays, active, withMovement, withoutMovement, weekly[{key,label,count}], monthly[…] }, matters: { months[{key,label,count,variation}], current, variation, lawsuits, cases } }` |
| `GET /dashboards/strategic?period=&responsibleIds=a,b` | `{ updatedAt, period:{label}, movementByResponsible:{insufficient, minimum, items[{userId,name,count}]}, toDoByResponsible:{totals, items}, activeMattersByResponsible:{total, items[{userId,name,count,pct}]}, doneByResponsible:{…}, mattersCreatedClosed[{key,label,created,closed}] }` |
| `GET /dashboards/personal` | `{ updatedAt, months[{key,label,total,TASK,EVENT,DEADLINE,HEARING…}], totals }` |
| `GET /dashboards/activities?period=&responsibleIds=` | `{ updatedAt, period:{label}, toDo:{totals, byResponsible}, done:{…} }` |

`Totals` e `ByResp` têm contagens por tipo de atividade. Não há restrição de perfil na rota: os números são limitados pela visibilidade do membro (`visibleActivityWhere` e `visibleMatterWhere`). Os gráficos no web usam Recharts; no iOS, Swift Charts.

---

## 8. `support`: Suporte (`/app/support`)

Página estática: saudação, card "Central de ajuda" (abre `site/ajuda` no navegador), atalhos "Comece por aqui" (Processos, Agenda, Contatos, Documentos) e carrossel de vídeos (`support.videos` de `GET /public/settings`, abertos em link externo). O menu do avatar também tem "Central de ajuda" (externo). Não há ações de escrita. **Para o iOS:** usar `SFSafariViewController` para a central e os vídeos.

## 9. `supportChat`: chat de suporte no app

Botão flutuante no canto, com `features.supportChat`. Painel no estilo Messenger: Início, Mensagens e Conversa.
- Sem atendimento aberto, há uma conversa guiada: saudação → telefone (o já conhecido vira resposta rápida) → mensagem.
- A conversa tem envio otimista, "digitando" e o aviso "Recebemos a sua mensagem!".
- Autores: `VISITOR`, `TEAM`, `ASSISTANT` (IA, sempre identificada) e `SYSTEM`. Links http e https são clicáveis; o texto nunca é renderizado como HTML.

| Ação | Contrato | Resposta | Erros |
|---|---|---|---|
| Situação | `GET /support/chat/status` | `{ enabled, online, hours, assistant, open, phone (dígitos), preview }` | `404` em impersonação |
| Começar ou reabrir | `POST /support/chat { phone* (≤30), message* (≤4000; o texto do erro fala em 1.000), page? }` | `{ status: open\|closed, online, messages: [{ id, seq, author, text, at }] }` | `503 CHAT_DISABLED`, `422` em `phone` ou `message` |
| Buscar novas | `GET /support/chat/messages?after=<seq>` | `{ status, online, typing, messages[] }` | `404 CHAT_NOT_FOUND` (volta para a conversa guiada), `503 CHAT_DISABLED` |
| Enviar | `POST /support/chat/messages { text* (≤4000) }` | `{ message }` | idem |

- Não há SSE no chat: o web consulta a cada **4 s** com o painel aberto e a cada **30 s** fechado. Em falha, espera de 10 s a 60 s.
- Limites no cliente: 1,5 s entre mensagens e no máximo 20 em 10 min.
- As rotas são `#[NoTenant]` e `#[AllowReadOnly]`, então funcionam com o escritório bloqueado.
- Para a equipe da plataforma é só prévia (`preview`): o envio é recusado no cliente.
- O e-mail de contato fixo é `suporte@orvya.net`.

---

## 10. `integrations`: Configurações › Integrações (`/app/integrations/:item`)

Fica dentro das abas de Configurações. Quem não tem `admin.access` vê a página com o título "Integrações". Menu secundário com a situação de cada item:

| Item | Grupo | Visível quando | Conteúdo e contratos |
|---|---|---|---|
| `odsign` | Do escritório | `features.odsign` (`useOdsignEnabled`) | Conexão ODSign: `GET`, `PUT` e `DELETE /odsign/connection`, `POST /odsign/connection/test`, `POST /odsign/sync` → `{ imported, updated }`. Situação: `ACTIVE`, `ACCOUNT_INACTIVE` ou outra (reconexão). Detalhes no inventário E (ODSign). |
| `cobrancas` | Do escritório | `financial.access` | Escolha da conta financeira (`?conta=`). Credenciamento Asaas ou Efí por conta: `GET /financial/accounts/{id}/charge-provider`, `POST …/test { provider, environment: SIMULATED\|SANDBOX\|PRODUCTION, apiKey \| clientId+clientSecret }`, `POST …/connect { …credenciais, settings }`, `PUT …/settings`, `POST …/webhook/verify`, `DELETE …`. Certificado Efí: `GET`, `POST` (upload) e `DELETE /financial/efi/{accountId}/certificate`, `POST …/certificate/test`. Sem conta: botão para `/app/financial/settings`. Detalhes no inventário do Financeiro. |
| `agenda` | Pessoais | sempre | O mesmo conteúdo da aba Agenda do perfil (§3). |
| `google` | Pessoais | Google ligado ou já conectado | O mesmo card Conta Google do perfil (§3). |

As integrações de cobrança aqui são do **escritório com os clientes dele**, não do pagamento ao Orvya.

---

## 11. `plan`: Plano de uso (assinatura do escritório com o Orvya)

Acesso: `plan.manage` (`isAdmin`). Aparece no menu do avatar, nas abas de Configurações, no card do fim do menu e na faixa de modo leitura. O `SubscriptionController` inteiro tem `#[RequireOffice('plan.manage')]` e a maioria das ações é `#[AllowReadOnly]`, para permitir regularizar com o escritório bloqueado.

### 11.1 Como o escritório paga o Orvya

- **Gateway: Asaas**, numa conta da plataforma. O modo é `SIMULATED`, `SANDBOX` ou `PRODUCTION` (`subscription.mode`).
- Assinatura **recorrente** no Asaas (`asaasSubscriptionId`), com ciclo **mensal ou anual** (o anual é cobrado pelo total). A renovação é automática.
- Formas de pagamento:
  - **PIX**: QR code em base64 e copia-e-cola.
  - **Boleto**: linha digitável e PDF (`bankSlipUrl`, no domínio do Asaas).
  - **Cartão de crédito**: duas vias. Com `cardInApp: true`, digitado no próprio Orvya; o número, a validade, o CVV e os dados do titular vão ao backend do Orvya, que repassa ao Asaas (`payWithCreditCard`) sem tokenizar nem gravar. A outra via é a página da fatura no Asaas (`invoiceUrl`).
- No Asaas, quem paga com cartão fica com a recorrência em `UNDEFINED`, e cada fatura é paga individualmente.
- O cadastro não pede cartão. O teste grátis (`trialDays`) não converte sozinho para plano pago: o modo leitura entra quando o teste vence.
- Inadimplência: uma régua (`DunningService`) com avisos e suspensão após `suspendAfterDays` e cancelamento após `cancelAfterDays`, ambos configuráveis no Super Admin. A suspensão leva ao modo leitura.
- A troca de plano tem pro-rata. O upgrade é imediato e gera uma fatura `PRORATION`, que não é criada se ficar abaixo do mínimo (R$ 5). O downgrade e a redução de ciclo ficam para a renovação.
- Há cupons de desconto. Complementos (`EXTRA_USER`) só pelo suporte.
- Tipos de fatura: `SUBSCRIPTION`, `PRORATION`, `MANUAL` (avulsa, criada no Super Admin) e `AI_CREDITS`. Os créditos de IA são comprados em Configurações › Escritório (`POST /office/ai-credits/purchase`, fora deste inventário) e também cobrados pelo Asaas.

### 11.2 Telas

| Rota | O que mostra e ações |
|---|---|
| `/app/plan?cycle=MONTHLY\|YEARLY` | Faixas: ambiente de demonstração ou sandbox; fatura vencida ("Pagar" ou abrir no Asaas); "Falta concluir o pagamento"; cancelamento agendado; mudança agendada ("Cancelar mudança"). Card **Sua assinatura**: status (`TRIAL`, `PENDING_PAYMENT`, `ACTIVE`, `PAST_DUE`, `SUSPENDED`, `CANCELED`), plano, ciclo, valor, período e uso de monitoramento (só acima de 80%). Botões: pagar a fatura aberta (PIX, boleto ou cartão), "Alterar forma de pagamento", "Reativar" (com cancelamento agendado), "Desistir da contratação" (com `PENDING_PAYMENT`) e "Cancelar assinatura". Vitrine de planos com alternância mensal ou anual (selo "Economize X%"), limites (usuários, processos monitorados, nomes de publicação), "Ver funções no site" (externo) e botão por plano: Contratar, Plano atual, Concluir pagamento, Fazer upgrade, Mudar para, Trocar para este plano, ou indisponível. Complementos (só informativo). Tabela de faturas com filtro Todas, Em aberto ou Pagas, busca, e as colunas descrição, vencimento, valor, status, forma e pago em, com a ação de pagar. |
| Modal "Mudar para o plano X" | Prévia (atual → novo, quando vale, valor do pro-rata, renovação, excesso de uso) e "Confirmar mudança". |
| Modal "Alterar forma de pagamento" | PIX, Boleto ou Cartão. |
| Modal "Cancelar assinatura?" | Motivo* (Preço, Não estou usando, Mudança para outro sistema, Encerramento do escritório, Outro) e Detalhes (≤1000). O cancelamento vale no fim do período. |
| Modais de pagamento | PIX (QR code, copia-e-cola e consulta repetida da situação), Boleto (linha digitável copiável e "Abrir boleto"), Cartão (nome, número com verificação Luhn, validade MM/AAAA, CVV, e o titular: CPF ou CNPJ, celular, CEP e número). |
| `/app/plan/checkout?plan=&cycle=&cupom=` | Página única. **Dados de cobrança**: nome ou razão social*, CPF ou CNPJ*, celular, e-mail das faturas*, CEP (preenche o endereço pela **ViaCEP**, `https://viacep.com.br`), número, endereço, bairro, complemento, cidade e UF. **Forma de pagamento**. **Cupom** (aplicado da URL ou sugerido). **Resumo do pedido** (subtotal, desconto do plano, cupom, total, primeiro vencimento e renovação). Botão de contratar. Depois, o pagamento da primeira fatura na mesma página. Avisa quando o preço mudou (`quoteToken`). Consulta a assinatura a cada 10 s enquanto estiver `PENDING_PAYMENT`. |

### 11.3 Contratos

| Ação | Contrato | Resposta | Erros especiais |
|---|---|---|---|
| Planos públicos | `GET /plans` (rota pública) | `[{ id, code, name, description, audience, maxUsers, monitoredLawsuits, publicationNames, features:{…}, prices: { MONTHLY?: { value, promoValue, promoEndsAt }, YEARLY?: {…} }, addons: [{ type, included, maxQuantity, unitPrice }], trialDays, offer }]` | — |
| Assinatura | `GET /subscription` | `{ mode, cardInApp, tenant: { id, name, document, email, status, trialEndsAt, trialDaysLeft, readOnly, suspendedReason }, subscription: { id, status, cycle, billingType, asaasSubscriptionId, isComplimentary, customPrice, value, monthlyValue, currentPeriodStart, currentPeriodEnd, cancelAt, canceledAt, pendingPlan:{code,name}, pendingCycle, pendingChangeAt, billingCustomer:{…}, plan:{id,code,name} } \| null, limits, usage, openInvoice, overdueInvoice }` | `403` sem `plan.manage` |
| Faturas | `GET /subscription/invoices` (até 200, sem paginação) | `[{ id, kind, description, value, netValue, refundedValue, dueDate, status, billingType, paidAt, invoiceUrl, bankSlipUrl, identificationField, failureReason, simulated, issuanceStatus, createdAt, … }]` | — |
| PIX | `GET /subscription/invoices/{id}/pix` | `{ encodedImage (PNG base64), payload (copia-e-cola), expirationDate }` | `409 INVOICE_NOT_PAYABLE`, `409 NOT_PIX`, `502 UPSTREAM_ERROR` |
| Boleto | `GET /subscription/invoices/{id}/boleto` | `{ identificationField, bankSlipUrl, dueDate, value }` | `409 NOT_BOLETO`, `502` |
| Pagar com cartão | `POST /subscription/invoices/{id}/card { card: { holderName*, number*, expiryMonth* "MM", expiryYear* "20AA", ccv* }, holder: { cpfCnpj*, email?, phone* (10–11 dígitos), postalCode* (8), addressNumber*, addressComplement? } }` | `200 { outcome: PAID\|ANALYSIS\|PENDING, invoice, subscription }` | `422 CARD_DECLINED`, `502 CARD_PAYMENT_UNCERTAIN`, `409 PAYMENT_IN_ANALYSIS`, `409 CARD_PAYMENT_VERIFYING`, `429` (5 tentativas em 15 min, 20 em 24 h) |
| Prévia do checkout | `POST /subscription/checkout/preview { planCode*, cycle, couponCode? }` | `{ planCode, planName, cycle, subtotal, discount, value, dueDate (YYYY-MM-DD ou null), mode, coupon: {code, discount}\|null, quoteToken (64) }` | `422` em `cycle` ou `couponCode` |
| Cupom sugerido | `GET /subscription/suggested-coupon` (módulo Marketing) | `{ couponCode \| null }` | — |
| Contratar | `POST /subscription/checkout { planCode*, cycle, billingType: PIX\|BOLETO\|CREDIT_CARD, customer: { name*, cpfCnpj*, email*, phone?, postalCode?, address?, addressNumber?, complement?, province?, city?, state? }, couponCode?, quoteToken?, origin? }` | `{ subscription, invoice: { id, invoiceUrl, bankSlipUrl, dueDate, value } \| null, simulated }` | `409 SUBSCRIPTION_BUSY`, `409 PREVIEW_CHANGED`, `409 ISSUANCE_VERIFYING`, `422` em `couponCode` |
| Desistir | `DELETE /subscription/checkout` | a assinatura (volta ao estado anterior) | — |
| Prévia da troca | `POST /subscription/change-plan/preview { planCode*, cycle }` | `{ current:{planCode,planName,cycle,price}, next:{…}, when: NOW_PRORATA\|NEXT_RENEWAL\|…, effectiveAt, renewalAt, prorationAmount, excess, quoteToken }` | `409 NO_ASAAS_CUSTOMER` |
| Trocar | `POST /subscription/change-plan { planCode*, cycle, quoteToken? }` | `{ subscription, scheduled, effectiveAt, prorationInvoice }` | `409 PREVIEW_CHANGED` |
| Cancelar mudança agendada | `DELETE /subscription/scheduled-change` | a assinatura | — |
| Cancelar | `POST /subscription/cancel { reason* (≤100), detail? (≤1000) }` | `{ status, cancelAt }` | — |
| Reativar | `POST /subscription/reactivate` (sinônimo: `undo-cancel`) | a assinatura | — |
| Forma de pagamento | `POST /subscription/billing-type { billingType* }` | a assinatura (vale para as faturas pendentes e as próximas) | — |

**Para o iOS (App Store), a confirmar com o jurídico e o App Review:** contratar, trocar de plano, pagar faturas e comprar créditos de IA são vendas de serviço digital dentro do app, o que a diretriz 3.1.1 obriga a fazer por In-App Purchase. O caminho mais seguro, nos moldes da diretriz 3.1.3(b), "multiplataforma", é o app iOS **não ter** vitrine, checkout, pagamento PIX, boleto ou cartão, nem links ou chamadas para eles (inclusive "Regularizar assinatura", "Contratar" e "Pagar diferença"). Nesse caminho, o app mostra só a situação do plano e do teste e um texto neutro. A exceção 3.1.3(c), "serviços corporativos", pode caber porque o Orvya é vendido a escritórios (B2B), mas precisa ser confirmada. A mesma cautela vale para a página de checkout, que digita cartão no app e consulta a ViaCEP.

---

## 12. `billing`: Honorários e despesas do escritório

O nome é antigo: o módulo **não** tem relação com a assinatura do Orvya. As rotas `/app/billing` e `/app/billing/:tab` redirecionam para `/app/financial/honoraries[/:tab]`. A página está dentro do Financeiro, com as abas `honoraries` e `expenses`.

Restrições: `honoraries.access` (honorários **ou** financeiro) e a função `billing` do plano. O backend usa `#[RequireOffice('honoraries.access')]` e `#[RequirePlanFunction('billing')]`. Sem acesso, a tela mostra "Acesso restrito". Com o escritório em modo leitura, as ações em lote são escondidas.

| Tela | O que mostra e ações |
|---|---|
| Honorários | KPIs: total lançado (bruto), faturado ou recebido (líquido), a faturar (líquido). Filtro de status (`TO_BILL`, `BILLED`, `RECEIVED`, `PENDING_SUCCESS`) e busca. Tabela com status, vencimento, descrição (com "% no êxito"), processo ou cliente, responsável, valor e valor recebido. Paginação. Editar, excluir e excluir em lote (só `TO_BILL` e `PENDING_SUCCESS`). Estado vazio com "Adicionar honorário". |
| Despesas | Alternância Despesas ou Adiantamentos. KPIs: reembolsado e a reembolsar; ou adiantado, utilizado e saldo. Filtro de status (`TO_REIMBURSE`, `BILLED`, `REIMBURSED`, `ADVANCED`) e busca. Tabela com status, data, descrição (clipe quando há anexo), processo ou cliente, responsável e valor. Editar e excluir (em lote: `TO_REIMBURSE` e `ADVANCED`). |
| Modal Honorário (`HONORARY`) | Processo ou atendimento*, cliente*, responsável* e linhas (até 60): vencimento*, valor*, descrição* e "Repetir mensalmente". |
| Modal Honorário com % no êxito (`HONORARY_SUCCESS`) | Percentual* (0–100), "Alertar ao encerrar o processo" e descrição*. |
| Modal Despesa ou Adiantamento (`EXPENSE`) | Vínculos e linhas (até 60): data*, valor* e descrição*. Comprovantes por linha (upload, baixar e remover). |

| Ação | Contrato | Resposta e erros |
|---|---|---|
| Listar | `GET /honoraries` e `GET /expenses` `?limit (1–200, padrão 50)&cursor&q&status=csv&kind=CLIENT_EXPENSE\|ADVANCE&clientId&matterId&consultationId&responsibleId&from&to` | `{ items, nextCursor, total }`. Item de honorário: `{ id, kind, description, dueDate, value, successPct, alertOnClose, recurringMonthly, status, receivedValue, matterId, consultationId, clientId, responsibleId, billId, client, matter, consultation }`. Item de despesa: `{ id, kind, date, value, description, status, attachments:[{id, index, name}], … }` |
| Totais | `GET /billing/summary?clientId&matterId&consultationId` | `{ honoraries:{count, gross, billedReceivedNet, toBillNet, toBillGross}, expenses:{count, reimbursed, toReimburse}, advances:{count, advanced, used, balance} }` (strings decimais) |
| Detalhe | `GET /honoraries/{id}` e `GET /expenses/{id}` | o item |
| Criar honorários | `POST /honoraries { kind: FIXED\|SUCCESS_PERCENTAGE, items[{ dueDate*, value* (>0, ≤12 dígitos inteiros), description* (≤1000), recurringMonthly }], successPct?, alertOnClose?, description?, matterId \| consultationId (um deles é obrigatório), clientId*, responsibleId* }` | `422` por campo e linha (`items.0.value`) |
| Editar honorário | `PUT /honoraries/{id} { dueDate?, value?, description?, successPct?, alertOnClose?, recurringMonthly?, matterId?, consultationId?, clientId?, responsibleId? }` | o item |
| Excluir | `DELETE /honoraries/{id}` e `DELETE /expenses/{id}` | `204` |
| Criar despesas | `POST /expenses` em JSON `{ kind, items[{ date*, value*, description* }] (1–60), matterId\|consultationId, clientId*, responsibleId* }`. Com arquivos, **multipart**: campo `data` com o JSON e arquivos `files.<índice da linha>` | os itens criados |
| Editar despesa | `PUT /expenses/{id} { kind?, date?, value?, description?, vínculos? }` | o item |
| Anexos | `POST /expenses/{id}/attachments` (multipart, até 20 arquivos); `GET /expenses/{id}/attachments/{index}` (download, `Content-Disposition` com `filename*`); `DELETE /expenses/{id}/attachments/{index}?id=<hash>` | `409 ATTACHMENTS_CHANGED` quando a lista está desatualizada |

---

## 13. Resumo para o iOS

| Item | Contagem aproximada |
|---|---|
| Telas e estados de tela | ~32: 9 de acesso, 3 de onboarding, 5 abas de perfil, 2 da Área de trabalho, 2 de busca, 2 de notificações, 4 de BI, suporte, chat, 4 itens de integrações, 2 páginas de plano mais 6 modais, 2 abas de honorários mais 3 modais |
| Ações do usuário | ~120 |
| Endpoints usados por estes módulos | ~140, fora os do Super Admin. Cerca de 110 são dos próprios módulos: 25 de autenticação e Google, 17 de `/me`, 16 de assinatura e planos, 14 de honorários e despesas, 15 de alertas e SSE. O restante pertence a Atividades, Financeiro e ODSign e aparece nestas telas. |

Pontos críticos:
1. A autenticação é só por cookie, com CSRF por double submit. Não há token para apps, e o login Google depende de cookie e redirect no domínio web.
2. Não há exclusão de conta pelo usuário (diretriz 5.1.1(v)).
3. A cobrança da assinatura é pelo Asaas (PIX, boleto e cartão digitado no app), o que conflita com a diretriz 3.1.1. A recomendação é não oferecer compra no iOS.
4. O push APNs já está pronto no backend (`/me/devices`, preferência `push.*`).
5. O SSE só cobre alertas; o chat é por consulta periódica.
6. Os `link` de alertas, busca e push são rotas da SPA e precisam de um roteador de deep links no app.
