# Inventário C — Agenda, atividades, contatos, atendimentos, documentos e relatórios

Levantado do código atual (branch `feat/ios-app`, 28/11/2026). Fontes: `backend/app/Modules/{Activities,Ical,Contacts,Consultations,Documents,Reports}`, `backend/app/Core/Shared/{Permissions.php,Schemas/Activities.php,Schemas/Documents.php}`, `frontend/apps/web/src/modules/{activities,calendar,contacts,consultations,documents,reports}`. O que não foi confirmado no código está marcado como **a confirmar**.

## 0. Convenções comuns a todos os módulos

| Item | Regra no código |
|---|---|
| Base | `/api/v1` (`bootstrap/app.php`, `apiPrefix`). Rotas registradas por `routes.php` de cada módulo. |
| Sessão (web) | Cookie de sessão + `X-CSRF-Token` (double-submit, cookie `orvya_csrf`) em todo método ≠ GET; cabeçalho `X-Orvya-Context` com a identidade do escritório. Como o app iOS autentica fica no inventário de autenticação (**a confirmar**). |
| Status de sucesso | POST responde **201**, demais **200**, salvo `#[HttpCode]` (indicado nas tabelas). Retorno `null` ou 204 → corpo vazio. |
| Envelope de erro | `{"error":{"code","message","details?","requestId?"}}`. Validação: **422** `VALIDATION_ERROR` com `details.fieldErrors: [{path, message}]`. Regra de negócio: **422** com código próprio. Conflito: **409**. Sem permissão: **403** `FORBIDDEN`. Fora do plano: **403** `FEATURE_DISABLED` ("Esta função não está incluída no plano do escritório."). Não encontrado: **404** `NOT_FOUND`. |
| Escritório bloqueado | Escrita com assinatura suspensa/cancelada → 403 `TENANT_READ_ONLY`; não admin com escritório suspenso → 403 `TENANT_BLOCKED`; impersonação somente leitura → 403 `IMPERSONATION_READ_ONLY`. O web desabilita ações com `perms.readOnly`. |
| Instantes | Saída sempre UTC com milissegundos: `YYYY-MM-DDTHH:mm:ss.sssZ` (`Model::serializeDate`). Entrada de data-hora exige offset (`Z` ou `±hh:mm`; `Z::string()->datetime(['offset'=>true])`). |
| Datas civis | `YYYY-MM-DD` (ex.: `dueDate`, `recurrenceUntil`, feriados). "Hoje", início de dia e filtros por dia usam **America/Sao_Paulo** (`ActivityUtils::spToday`, `-03:00` nos filtros de documentos e atendimentos). O web converte data+hora local de SP para UTC (`combineDateTime`). |
| Paginação | Cursor opaco = base64url de `{"o":offset}` (`Pagination`). Resposta `{items, nextCursor: string|null, total}`. Para a próxima página, reenviar `cursor=nextCursor` com os mesmos filtros. |
| Listas na query | `a,b` ou `x=a&x=b` (o web repete o parâmetro). |
| Idempotência | Cabeçalho `Idempotency-Key` (UUID v4; outro formato → 422 `request`). Mesma chave com outro corpo → 409 `REQUEST_INTENT_CONFLICT`. Usado em `POST /contacts` e na conclusão/cancelamento de atividade com arquivos. |
| Upload | `multipart/form-data`. Por arquivo ≤ 25 MB (anexos e documentos), ≤ 10 MB (modelo .docx), ≤ 5 MB (CSV de contatos). ≤ 20 arquivos por envio (excesso → 400 "Too many files"; campo inesperado → 400 "Unexpected field"; arquivo grande → 413 "File too large"). O nginx corta o envio inteiro em **30 MB** com 413 em HTML (o web limita o total a 29 MB). |
| Download | Nunca URL assinada: sempre resposta autenticada da própria API. Arquivos do storage saem em **stream** (`StreamedResponse`, `Content-Length` quando conhecido, `Cache-Control: private, no-store`, `CSP: sandbox`, `nosniff`); PDFs/XLSX/DOCX gerados saem como corpo inteiro. Sempre `Content-Disposition: attachment; filename*=UTF-8''<nome>`. |
| Perfis | `COLLABORATOR` (Colaborador), `SUPERVISED_LAWYER` (Advogado supervisionado), `AUTONOMOUS_LAWYER` (Advogado com autonomia), `COORDINATOR` (Coordenador). `isAdmin` é independente do perfil (`admin.access`). |
| Visibilidade por processo | Atividades, documentos e atendimentos só aparecem se não tiverem processo ou se o processo for visível (`canViewMatter`: `PUBLIC` todos; coordenador admin vê tudo; `PRIVATE` só criador/responsável/equipe responsável/envolvido; demais também a equipe do processo). Item invisível responde 404. |
| Apoio (outros inventários) | Autocompletes usam `GET /suggest?type=<contact|client|matter|consultation|matter-or-consultation|user|team|responsible|…>&q=&limit=10`; nomes de membros/equipes vêm de `GET /lookups/members` e `GET /lookups/teams`. |

---

## 1. Atividades (tarefas, eventos, prazos, audiências, registros)

### 1.1 Telas e pontos de entrada da SPA

O módulo `activities` não tem rota própria: é usado pela Agenda (`/app/calendar`), pela Área de trabalho (`/app/workspace`, módulo `workspace`, tarefas/listas/lixeira) e pela aba Atividades do processo.

| Tela / componente | Como abre | O que mostra |
|---|---|---|
| Página flutuante da atividade (`ActivityOverlay`) | Qualquer URL com `?activity=<id>` (também o link dos avisos: `/app/workspace?activity=ID` para tarefa, `/app/calendar?activity=ID` para os demais) | Título, tipo, vínculos (breadcrumbs: processo, atendimento, atividade-pai), data (badge vermelha se atrasada), responsável (usuário ou equipe), status, prioridade, criado por, envolvidos, local/modalidade, fórum/sala, link da sala virtual, aviso antecipado, recorrência. Observações (texto simples, salvas no lugar). Abas: **Documentos** (anexos), **Atividades** (subatividades), **Checklists**, **Comentários**, **Histórico**. Para `RECORD`: data, responsável, registrado por/em; só Excluir e Editar. |
| Formulário de atividade (`ActivityFormModal`, via "quick add") | Botões "Adicionar …", duplo clique na grade da semana, Editar | Campos por tipo (ver 1.3). Anexos pendentes na criação (enviados depois de criar). Diálogo "Somente esta / Esta e as próximas" ao editar série recorrente. |
| Formulário de registro (`ActivityRecordModal`) | Aba Atividades do processo | Processo (obrigatório), texto rico, responsável, data e hora. |
| Diálogo de conclusão/cancelamento (`ActivityCompletion`) | Concluir/Cancelar em qualquer lista | Resultado/motivo (≤ 5.000) e documentos anexos opcionais. |
| Ações em lote (`ActivityBulk`) | Seleção em listas | Concluir, Reabrir, Alterar responsável, Reagendar, Alterar prioridade, Excluir (com Desfazer = restaurar). |
| Painel de comentários recentes (`CommentsPanel`) | Cabeçalho do app | Últimos 30 comentários/menções em atividades em que o usuário está envolvido; atualiza a cada 60 s. |
| Lembrete por WhatsApp (`ActivityReminderButton`) | Ícone no cabeçalho do overlay (exceto `RECORD`) | Abre `https://wa.me/?text=<mensagem>` montada no cliente (`reminder.ts`: tipo, título, data, horário, processo/partes por polo, atendimento, modalidade, local, fórum, link, observações). Sem chamada à API. |

### 1.2 Ações da UI → contrato

| Ação na UI | Chamada | Observações |
|---|---|---|
| Abrir atividade | `GET /activities/{id}` | Resposta "detalhe" (1.4). |
| Criar | `POST /activities` | Depois, anexos pendentes: `POST /activities/{id}/attachments`. |
| Editar | `PUT /activities/{id}?scope=this|following` + `If-Match: <version>` | `following` só para séries; o web guarda a versão que preencheu o formulário. |
| Salvar observações | `PUT /activities/{id}?scope=this` corpo `{description}` + `If-Match` | |
| Trocar responsável / prioridade / data rápida | `PATCH /activities/{id}/quick` | Arrastar na agenda também usa `quick` (`startAt`+`endAt` para itens com hora, `dueDate` para os demais). Prazo/audiência pedem confirmação; série recorrente abre o formulário. |
| Reagendar (popover / lote) | `POST /activities/{id}/reschedule` `{preset:'DATE',date}` ou `{preset:'NONE'}`; com hora: `PATCH …/quick {startAt}` | |
| Concluir | `POST /activities/{id}/complete` (JSON ou multipart) | Com arquivos: multipart + `Idempotency-Key`. |
| Cancelar | `POST /activities/{id}/cancel` | Idem. |
| Reabrir | `POST /activities/{id}/reopen` | Confirmação "Deseja reabrir…?". |
| Excluir | `DELETE /activities/{id}` (`?scope=following` existe na API; o web exclui só a ocorrência) | Vai para a lixeira por 30 dias. |
| Restaurar (lixeira / Desfazer) | `POST /activities/{id}/restore` | |
| Anexos: enviar / baixar / excluir | `POST /activities/{id}/attachments`, `GET …/attachments/{aid}`, `DELETE …/attachments/{aid}` | |
| Checklists | `POST/PUT/DELETE /activities/{id}/checklists[/{cid}]`, `PATCH …/items/{itemId}` | Itens são salvos com `PUT` da lista inteira. |
| Comentar (com @menção) | `POST /activities/{id}/comments {text, mentions}` | Texto plano com `@Nome`; `mentions` = ids de usuários. |
| Histórico | `GET /activities/{id}/history` | Botão "Atualizar histórico". |
| Subatividade | `POST /activities` com `parentActivityId` | |
| Registro | `POST /activities/records`, `PUT /activities/records/{id}` | |
| Nova lista de tarefas (no formulário) | `POST /task-lists {name}` | |
| Título tabelado (modal) | `GET/POST /activity-title-items/{type}` | Todo título exige item da tabela (`titleItemId`), salvo ao editar atividade antiga sem item e com título inalterado. |

### 1.3 Contratos HTTP — atividades

**`GET /activities`** — lista/agenda.

| Query | Tipo | Regra |
|---|---|---|
| `types` | lista de `TASK,EVENT,DEADLINE,HEARING,RECORD` | Sem `matterId` e sem `RECORD` explícito, registros são excluídos. |
| `status` | `OPEN`\|`DONE`\|`CANCELED`\|`ALL`\|`OVERDUE` | `OVERDUE` = OPEN com `dueDate` < hoje (SP). Ausente = todos. |
| `from`, `to` | data ou data-hora | Comparados com `dueDate` (só os 10 primeiros caracteres). |
| `includeOverdue` | `true`/`1` | Com `from`: inclui OPEN atrasadas anteriores ao período. |
| `responsibleIds`, `responsibleTeamIds` | listas | OR entre si; responsável usuário inclui atividades das equipes dele. |
| `participantIds`, `createdByIds` | listas | |
| `people` + `roles` | listas; roles ⊂ `RESPONSIBLE,PARTICIPANT,CREATOR` (padrão: os três) | OR das atribuições para as pessoas. |
| `matterId`, `consultationId`, `taskListId`, `parentActivityId` | string | |
| `q` | string | ILIKE em título, descrição, local, título do processo, assunto do atendimento (`%`/`_` são curingas). |
| `mine` | bool | Responsável (eu ou minhas equipes) ou dono da lista. |
| `priority` | 0–3 | |
| `view` | `list` (padrão) \| `calendar` | `calendar`: sem paginação, até **3.000** itens, resposta inclui `truncated`. |
| `sort` | `dueDate|priority|title|createdAt` + `:asc|:desc` | Sempre ordena por `status` primeiro na lista. Padrão: `dueDate` asc (nulos no fim), `startAt`, `createdAt` desc. Calendar sem `sort`: dueDate, allDay primeiro, startAt. |
| `limit` / `cursor` | 1–200 (padrão 50) | |

Resposta: `{items: Activity[], nextCursor, total}` (+ `truncated` no calendar).

`Activity` (item de lista): `id, type, title, titleItemId, description, status, priority (0–3), startAt, endAt (instantes), allDay, dueDate (YYYY-MM-DD), location, modality (PRESENCIAL|VIRTUAL|HIBRIDO|NAO_SE_APLICA), courthouse, courtRoom, meetingUrl, alertAmount, alertUnit (HOURS|DAYS), alertAt, alertSentAt, externalEmails[], responsibleId, responsibleTeamId, responsibleTeam{id,name}|null, createdById, participantIds[], taskListId, matterId, matter{id,title,type,cnjNumber}|null, consultationId, consultation{id,subject}|null, parentActivityId, recurrenceRule, recurrenceUntil (YYYY-MM-DD), recurrenceParentId, sourcePublicationId, sourceMovementId, completedAt, completedById, completionResult, version, createdAt, updatedAt, deletedAt, overdue (bool calculado), commentCount (só manuais), checklistCount`.
Para `EVENT`/`HEARING`, o servidor deriva `dueDate` do dia de `startAt` em SP; com `allDay`, `startAt`/`endAt` viram meia-noite de SP. `RECORD` guarda a data do fato em `startAt` (`allDay=true` quando sem hora).

| Método e caminho | Corpo / query | Resposta | Erros especiais |
|---|---|---|---|
| `GET /activities/trash` | — | `{items: Activity+{purgeAt}, nextCursor:null}`; últimos 30 dias, ≤ 200; não coordenador só vê as que criou | |
| `GET /activities/export` | mesma query da lista (força `view=calendar`, até 3.000) | XLSX `atividades-AAAAMMDD-HHmm.xlsx` (Tipo, Título, Início, Fim, Responsável, Processo, Status) | |
| `GET /activities/print` | mesma query | PDF `atividades-….pdf` | Não usado pelo web (o web usa `/reports/activities/print`). |
| `GET /comments/recent` | — | até 30 `Comment + {authorName, mentioned: bool, activity:{id,title,type}}` | |
| `POST /activities` | ver tabela de campos abaixo + `type` obrigatório | 201, detalhe | 403 "Seu perfil não permite criar prazos e audiências."; 422 `titleItemId` "Selecione um título cadastrado."; 409 `HEARING_ALREADY_SCHEDULED`, `HEARING_NOT_MATCHED`; 422 `INVALID_HEARING_MOVEMENT` (sugestão de audiência por andamento) |
| `GET /activities/{id}` | — | detalhe (1.4) | 404 |
| `PUT /activities/{id}` | campos parciais + `version?`; query `scope=this|following` (padrão `this`); cabeçalho `If-Match` (aceita `W/"n"`) | detalhe | **409 `VERSION_CONFLICT`** `details.version` atual; mescla com o registro e revalida por tipo (422) |
| `DELETE /activities/{id}` | `?scope=this|following` | 200 `{deleted: n}` | `following` apaga as ocorrências seguintes e encerra a série |
| `POST /activities/{id}/restore` | — | 200, detalhe | |
| `POST /activities/{id}/complete` | JSON `{result?}` **ou** multipart: `result` (texto ≤ 5.000) + `files`/`file` (≤ 20 × 25 MB) + `Idempotency-Key` | 200, detalhe | 422 `RECORD_READONLY`; 409 `VERSION_CONFLICT` em corrida |
| `POST /activities/{id}/cancel` | igual + `sourceMovementId?` (cancelamento sugerido por andamento) | 200, detalhe | 422 `INVALID_HEARING_MOVEMENT`; 409 `HEARING_NOT_ACTIVE`, `HEARING_NOT_MATCHED`, `HEARING_MOVEMENT_HANDLED` |
| `POST /activities/{id}/reopen` | — | 200, detalhe | |
| `PATCH /activities/{id}/quick` | `{responsibleId? \| responsibleTeamId?, dueDate?, startAt?, priority?}` (ao menos um) | 200, detalhe | Em EVENT/HEARING, `dueDate` desloca `startAt` mantendo a hora e a duração; 422 `dueDate` Obrigatório |
| `POST /activities/{id}/reschedule` | `{preset: TOMORROW|NEXT_MONDAY|NONE|DATE, date?}` (`date` obrigatório em `DATE`) | 200, detalhe | 422 `DATE_REQUIRED` (só tarefa pode ficar sem data); `RECORD_READONLY` |
| `POST /activities/{id}/attachments` | multipart `files` (repetido) ou `file` | 201, lista `[{id,fileName,mimeType,sizeBytes,createdAt}]` | 422 `files` "Envie até 20 arquivos de no máximo 25 MB cada." |
| `GET /activities/{id}/attachments/{aid}` | — | stream do arquivo; tipos fora da lista segura saem como `application/octet-stream` | 404 |
| `DELETE /activities/{id}/attachments/{aid}` | — | 200, lista restante | |
| `GET /activities/{id}/checklists` | — | `[{id,activityId,title,items:[{id,text,done}],createdAt}]` | |
| `POST /activities/{id}/checklists` | `{title (1–200), items?: [{id?, text (1–500), done?}] (≤ 200)}` | 201, checklist | `RECORD_READONLY` |
| `PUT /activities/{id}/checklists/{cid}` | mesmo corpo (substitui itens; item sem `id` ganha UUID) | 200, checklist | |
| `PATCH /activities/{id}/checklists/{cid}/items/{itemId}` | `{done?}` (ausente = inverte) | 200, checklist | |
| `DELETE /activities/{id}/checklists/{cid}` | — | 204 | |
| `GET /activities/{id}/comments` | — | `[{id,activityId,authorId,authorName,kind:'MANUAL',text,mentions[],createdAt}]` asc | |
| `POST /activities/{id}/comments` | `{text (1–5.000), mentions?: userId[] (≤ 50)}` | 201, comentário | Menções a não membros ativos são descartadas |
| `GET /activities/{id}/history` | — | até 300 `kind:'AUTOMATIC'` desc (`authorName` "Sistema" quando sem autor) | |
| `POST /activities/{id}/apply-workflow` | `{workflowId}` | 200 `{created, ids[], dates[]}` | Plano `workflows`; não usado pelo web atual |
| `POST /activities/records` | `{contentHtml (1–100.000), matterId, responsibleId?, date (YYYY-MM-DD), time? (HH:mm)}` | 201, detalhe | |
| `PUT /activities/records/{id}` | idem | 200, detalhe | 404 se não for `RECORD` |

Campos de criação/edição (`activityFields` + `validateActivityByType`):

| Campo | Tipo / limite | Regra |
|---|---|---|
| `type` | `TASK\|EVENT\|DEADLINE\|HEARING` | Só na criação. |
| `title` | 1–500 | Obrigatório. |
| `titleItemId` | id | Exigido pelo servidor na criação (título da tabela do tipo). |
| `description` | ≤ 10.000, texto simples | Na criação, sem `description`, usa a descrição padrão do item de título. |
| `priority` | 0–3 (padrão 0) | |
| `startAt`, `endAt` | data-hora com offset ou `''`/`null` | `endAt` ≥ `startAt`. EVENT: ambos obrigatórios. HEARING: `startAt` obrigatório (o web também exige hora). |
| `allDay` | bool | Só EVENT. |
| `dueDate` | `YYYY-MM-DD` | DEADLINE obrigatório; TASK opcional. |
| `location` ≤ 300, `courthouse` ≤ 200, `courtRoom` ≤ 100 | | |
| `modality` | enum ou vazio | |
| `meetingUrl` | `http(s)://…` ≤ 500 | |
| `alertAmount` 1–365 + `alertUnit` HOURS\|DAYS | | Unidade obrigatória com quantidade. Aviso = início (ou 08:00 SP do `dueDate`) menos a antecedência. |
| `externalEmails` | ≤ 20 e-mails | Web: só EVENT. |
| `responsibleId` **ou** `responsibleTeamId` | | Um dos dois obrigatório, nunca os dois. Equipe sem membros → 422. |
| `participantIds` | ≤ 50 | |
| `taskListId` | | TASK obrigatório (lista do próprio usuário). |
| `matterId` | | HEARING obrigatório. |
| `consultationId`, `parentActivityId` | | |
| `recurrenceRule` | `DAILY, WEEKDAYS, WEEKLY, MONTHLY, YEARLY, BIWEEKLY, QUARTERLY, SEMIANNUAL` | Web: só EVENT. Ocorrências são materializadas numa janela de 90 dias (e por cron diário). |
| `recurrenceUntil` | data | Exige `recurrenceRule`. |
| `sourcePublicationId`, `sourceMovementId` | | Publicação exige `publications.access`. |

### 1.4 Detalhe da atividade (`GET /activities/{id}` e respostas de mutação)

`Activity` + `matter: {id,title,type,cnjNumber, parties:[{contactName, roleName}]}|null`, `breadcrumbs: [{id,title,type}]` (type = `LAWSUIT|CASE|CONSULTATION|<tipo da atividade-pai>`), `attachments[]`, `permissions: {canEdit, canDelete, canComplete}`, `checklists[]`, `children: (Activity+permissions)[]`, `seriesId`.

### 1.5 Listas de tarefas, feriados e títulos tabelados

| Método e caminho | Corpo / query | Resposta | Restrições / erros |
|---|---|---|---|
| `GET /task-lists` | — | `[{id,tenantId,ownerId,name,isDefault,sortOrder,openCount}]` (cria a lista padrão se faltar) | Só as do usuário |
| `POST /task-lists` | `{name (1–60)}` | 201, lista | |
| `PATCH /task-lists/reorder` | `{ids[] (≥ 1)}` | 200, listas | |
| `PUT /task-lists/{id}` | `{name}` | 200, lista | 404 se não for do usuário |
| `DELETE /task-lists/{id}` | — | 204; tarefas vão para a lista padrão | 422 `DEFAULT_LIST` |
| `GET /holidays?year=` | 1990–2100 (padrão ano atual UTC) | `[{id, date (YYYY-MM-DD), name, scope (NACIONAL|FORENSE|MUNICIPAL|ESTADUAL), uf, city, isNational}]`; nacionais calculados têm id `nat-YYYY-MM-DD` | |
| `POST /holidays` | `{date, name (1–120), scope (FORENSE|MUNICIPAL|ESTADUAL, padrão FORENSE), uf? (2), city? (≤ 120)}` | 201 | `admin.access` |
| `DELETE /holidays/{id}` | — | 204 | `admin.access` |
| `GET /activity-title-items/{TASK|EVENT|DEADLINE|HEARING}` | — | `[{id,type,name,defaultDescription,…}]` por nome | |
| `POST /activity-title-items/{type}` | `{name (1–500), defaultDescription? (≤ 10.000)}` | 201 | Admin ou quem pode criar o tipo; 422 nome repetido |
| `PUT` / `DELETE /activity-title-items/{type}/{id}` | idem / — | 200 / 204 | `admin.access` |

### 1.6 Permissões (matriz `Permissions.php`)

| Ação | COORDINATOR | AUTONOMOUS_LAWYER | SUPERVISED_LAWYER | COLLABORATOR |
|---|---|---|---|---|
| Criar TASK/EVENT | sim | sim | sim | sim |
| Criar DEADLINE/HEARING | sim | sim | sim | **não** |
| Editar TASK/EVENT/RECORD | todas | criador ou responsável (usuário/equipe) | só criador | só criador |
| Editar DEADLINE/HEARING | todas | responsável ou criador | só criador | não |
| Concluir/cancelar/reabrir TASK/EVENT | todas | responsável ou envolvido | responsável ou envolvido | só responsável |
| Concluir/cancelar DEADLINE/HEARING | todas | só responsável | só criador | não |
| Concluir RECORD | nunca | nunca | nunca | nunca |
| Excluir/restaurar | todas | só criador | só criador | só criador (não DEADLINE/HEARING) |
| Anexar | quem edita, ou quem conclui (no envio da conclusão) |||
| Checklists / aplicar workflow | quem edita ou conclui |||
| Comentar, ver comentários/histórico | quem vê a atividade |||

A API devolve `permissions` por atividade no detalhe e em `children`; nas listas o web recalcula com `@orvya/shared/permissions` (mesma matriz). Plano: só `apply-workflow` exige `workflows`.

### 1.7 Avisos e lembretes gerados pelo servidor

Crons (`ActivitiesModule`): recorrência 00:10, atrasadas 07:00, avisos antecipados a cada 5 min (`alertAt`), resumo do dia 07:00 e relatório do dia 19:00 (e-mail), expurgo da lixeira 04:30. Avisos (`alert.created`) saem ao atribuir responsável, envolver pessoas, comentar, mencionar e concluir atividade criada por outra pessoa.

---

## 2. Agenda (`/app/calendar`) e iCal

### 2.1 Tela

| Elemento | Detalhe |
|---|---|
| Visões | `?view=week` (padrão sem parâmetro; o menu lateral abre `?view=list`), `month`, `list`. `?date=YYYY-MM-DD` (padrão hoje SP). Navegação ← → por semana ou mês. |
| Período pedido | Semana: domingo a sábado. Mês: semanas completas que cobrem o mês. Lista: mês inteiro, ou `from`/`to` da URL (link "dia" do mês/semana). `?status=OVERDUE` mostra "Atividades atrasadas" sem período. |
| Filtros (`?filters=<JSON>`) | `people[]` (ids, ≤ 200), `roles[]` (Responsáveis/Envolvidos/Quem criou), `types[]` (Tarefas, Eventos, Prazos, Audiências), `status` (A concluir=OPEN padrão, Concluídas, Canceladas, Todas). Busca `?q=`. Chips dos filtros aplicados. |
| Semana | Grade horária (60 px/h, linha "Dia todo", indicador de agora a cada 60 s, até 4 itens por hora + "mais N"). Duplo clique cria EVENT no horário (passos de 15 min). Arrastar reagenda. |
| Mês | Itens por dia (`dueDate`); clicar no dia abre a semana. Arrastar muda o dia. |
| Lista | Agrupada por dia ("Sem data" no fim), paginação local de 30/60/100 (`calendar.page`, `calendar.size`) sobre os itens já carregados. |
| Cabeçalho | "Adicionar atividade" (menu por tipo, oculta tipos sem permissão), link para Business Intelligence (`/app/dashboards`). Estado vazio quando `GET /activities?limit=1` tem `total=0`. |
| Abrir item | `?activity=<id>` (overlay). |

Chamada: `GET /activities?view=calendar&from&to&types&status&people&roles&q`. Concluídas/canceladas aparecem riscadas. Só arrasta quem pode editar e com status OPEN.

### 2.2 iCal

| Método e caminho | Autenticação | Resposta |
|---|---|---|
| `GET /me/ical-url` | sessão | `{url: "<APP_URL>/api/v1/ical/<token>.ics", webcalUrl: "webcal://…"}`; 404 em impersonação (Meu perfil) |
| `POST /me/ical-url/rotate` | sessão | 200, mesmo formato com token novo (o antigo deixa de funcionar) |
| `GET /ical/{token}.ics` | **pública** (token de 32 bytes na URL, sem CSRF) | `text/calendar; charset=utf-8`, `inline; filename="orvya.ics"`, `Cache-Control: private, max-age=300`. 404 se token inválido ou usuário inativo. |

Conteúdo do feed: `EVENT`, `HEARING`, `DEADLINE` não canceladas em que o usuário é responsável (inclusive por equipe) ou envolvido, de todos os escritórios ativos dele (escritório suspenso só entra se ele for admin), janela −90 a +400 dias, até 5.000. `UID=<id>@<host>`; com hora: `DTSTART/DTEND` UTC (sem fim → +1 h); dia inteiro/prazo: `VALUE=DATE`. `SUMMARY:[Tipo] Título`; `DESCRIPTION` com processo, modalidade, fórum, sala virtual e observações; `LOCATION`, `URL`. `X-WR-TIMEZONE:America/Sao_Paulo`. O token também é trocado na redefinição de senha.

---

## 3. Contatos (pessoas e clientes)

### 3.1 Telas

| Rota | O que mostra / faz |
|---|---|
| `/app/contacts` | Lista paginada (busca `?q=` com espera, filtros `isClient` Todos/Cliente/Contato, `notifications` Com/Sem, `notificationType`), total e total geral. Ações: Adicionar contato, Importar planilha, Editar/Excluir por linha (`canEdit`/`canDelete`). Seleção (inclusive "todos os resultados", carregados em páginas de 50) com lote: Definir como clientes, Definir como contatos, Mesclar (2 a 10), Excluir selecionados. |
| `/app/contacts/new`, `/app/contacts/:id/edit` | Formulário completo (dados pessoais/PJ, telefones, e-mails, sites, endereços com CEP pelo **ViaCEP direto do navegador**, documentos, conta bancária, observações, "não usar IA"). Volta para `?back=/app/...` ou para o detalhe. |
| `/app/contacts/:id` | Redireciona para `/app/contacts/:id/data`. |
| `/app/contacts/:id/:tab` | Abas: `data` (Cadastro), `documents`, `consultations`, `matters`, `expenses` e `honoraries` (com `honoraries.access`), `charges` (financeiro, outro inventário), `notifications`, `signatures` (ODSign, outro inventário). Contadores pelo resumo. Menu "Adicionar" (Processo, Atendimento, Documento, Honorário, Despesa). Editar e Excluir. |
| `/app/contacts/merge?ids=a,b,…` | Comparação lado a lado (2 a 10 contatos), escolha do contato mantido e do valor de cada campo. |
| Modal Importar | CSV até 5.000 linhas; baixa planilha modelo (gerada no cliente) e o CSV das linhas rejeitadas (`rejectedCsv`). |

### 3.2 Contratos HTTP

| Método e caminho | Corpo / query | Resposta | Erros / regras |
|---|---|---|---|
| `GET /contacts` | `limit` 1–200 (25), `cursor`, `q` ou `search` (nome/apelido sem acento; ≥ 5 dígitos também CPF/CNPJ), `letter` (A–Z), `isClient` (`true`/`false`/`all`), `notifications` (ALL/WITH/WITHOUT), `notificationType` (MOVEMENTS/HEARINGS/BILLS), `ids` (lista) | `{items, nextCursor, total, totalAll}`; item: `id, kind (PERSON|COMPANY), isClient, name, nickname, phones[], emails[], documents{}, createdAt, notificationsCount, canEdit, canDelete`. Ordem: nome, id | |
| `GET /contacts/export` | mesma query | XLSX `contatos-….xlsx` | 422 `EXPORT_LIMIT_EXCEEDED` (> 20.000) |
| `POST /contacts/import` | multipart `file` (CSV ≤ 5 MB; UTF-8 ou ISO-8859-1; separador `;` ou `,`; cabeçalho com `nome` e opcionais `tipo,cliente,cpf_cnpj,email,telefone`) | 200 `{created, errors:[{line,message}], rejectedCsv}` | 422 `file` (vazio, cabeçalho, > 5.000, aspas abertas) |
| `POST /contacts/merge` | `{keepId, mergeIds[] (≥ 1), fieldChoices: {campo: contactId}}` | 200 `{contact: <detalhe>, moved: {…contagens}}` | 403 sem permissão em algum; 409 `CONTACT_PORTAL_ACCESS` (acesso/convite ao portal ativo) |
| `POST /contacts` | contato (abaixo) + `Idempotency-Key` | 201, detalhe | |
| `POST /contacts/batch` | `{ids[] (1–100), action: DELETE|SET_CLIENT|SET_CONTACT}` | 200 `{updated[], failed:[{id,message}]}` | Falhas por item não abortam (o web envia em lotes de 100) |
| `GET /contacts/{id}` | — | todos os campos + `createdByName, canEdit, canDelete` | 404 |
| `PUT /contacts/{id}` | contato completo (mesmo esquema) | 200, **modelo cru** (sem `canEdit`/`createdByName`) | 403 |
| `DELETE /contacts/{id}` | — | 204; desativa acessos ao portal do contato | 409 `CONTACT_HAS_MATTERS` (`details.matters`) |
| `GET /contacts/{id}/summary` | — | `{counts:{documents, consultations, matters, activeMatters, expenses|null, honoraries|null, notifications}, expenses:{advanced,used,balance}|null, honoraries:{gross,billedReceived,toBill}|null}`; valores em string decimal `"123.45"`; nulos sem `honoraries.access` ou sem plano `billing` | |
| `GET /contacts/{id}/related/{kind}` | `kind`: `matters` (≤ 200, com `isClient`, `responsibleName`), `consultations` (≤ 200), `documents` (≤ 200), `expenses` (≤ 300, com `clientBalance` acumulado), `honoraries` (≤ 300) | lista | `expenses`/`honoraries`: plano `billing` + `honoraries.access`; outro `kind` → 404 |
| `GET /contacts/{id}/notifications` | — | `[{id,contactId,type,email,isActive,lastSentAt,createdAt}]` | |
| `POST /contacts/{id}/notifications` | `{type: MOVEMENTS|HEARINGS|BILLS, email}` | 201 | 422 `email` duplicado |
| `DELETE /contacts/{id}/notifications/{nid}` | — | 204 | |

Esquema do contato (`Contacts/Schemas::contact`): `kind` (PERSON padrão), `isClient`, `name` 1–200 (obrigatório), textos opcionais (`nickname, code, origin, treatment (SR|SRA|DR|DRA|EXMO|EXMA|MM), gender, maritalStatus, profession, company, economicActivity, fatherName, motherName, birthplaceCity, birthplaceCountry, nationality, contactPerson, contactRole`), `birthDate`/`deathDate` (`YYYY-MM-DD`; `deathDate` só com `isDeceased`), `simplesNacional`, `aiOptOut`, `comments` ≤ 5.000, `phones[]` ≤ 20 `{type (MOBILE_BUSINESS…OTHER), number*, operator}`, `emails[]` ≤ 20 `{type, address* válido}`, `websites[]` ≤ 10 `{url*}`, `addresses[]` ≤ 10 `{type, zipCode*, street*, number*, district*, complement, city*, state*, country*}`, `documents` `{cpf, cnpj (só dígitos, validados), rg{number,issuedAt,issuer}, ctps{…}, pis, voter{…}, cnh{…}, passport{…}, reservist{…}, stateRegistration}`, `bankAccount {type CHECKING|SAVINGS, bank, agency, account, pix}`. Na saída, `birthDate`/`deathDate` vêm como instante (`…T00:00:00.000Z`, cast `date`; **a confirmar** — usar só a parte da data).

### 3.3 Permissões

Editar (inclui lote e mesclagem): coordenador ou **criador** do contato. Excluir: coordenador ou criador. Ver e criar: todos os membros. Somente leitura do escritório bloqueia escrita.

---

## 4. Atendimentos

### 4.1 Telas

| Rota | O que mostra / faz |
|---|---|
| `/app/consultations` | Lista (Assunto, Clientes, Último registro, Responsável), busca, filtros em painel (Situação Ativos/Encerrados/Todos, período de criação, cliente). Seleção com lote: Encerrar, Reabrir, Excluir (laço de chamadas individuais). "Adicionar atendimento". Não há item no menu lateral (entrada por links/contatos/busca — **a confirmar**). |
| `/app/consultations/:id` | Cabeçalho (clientes, processo, responsável, criado por), registros em ordem decrescente com Editar/Excluir por registro (texto rico), novo registro. Menu: Editar, Encerrar/Reabrir, "Transformar em processo" (vai para `/app/matters/new?type=LAWSUIT&fromConsultation=<id>`, que chama `/convert`), Excluir. "Adicionar ao atendimento": Tarefa, Evento, Prazo, Documento, Honorário. Lote em registros: Excluir (preserva o último). |
| Modal (`ConsultationFormModal`) | Clientes (multi), Assunto, Processo, Primeiro registro (só na criação), responsável. |

### 4.2 Contratos HTTP

| Método e caminho | Corpo / query | Resposta | Erros / regras |
|---|---|---|---|
| `GET /consultations` | `limit` 1–200 (25), `cursor`, `q` (assunto ou texto dos registros), `status` ACTIVE (padrão)/CLOSED/ALL, `clientId`, `matterId`, `from`/`to` (data de criação, dia em SP) | `{items, nextCursor, total, grandTotal}`; item: `id, subject, status, clientIds[], clients[{id,name}], matter{id,title,type}|null, responsibleId, responsibleName, lastNoteAt, notesCount, closedAt, createdAt, permissions{canEdit,canDelete}`. Ordem: último registro desc | |
| `POST /consultations` | `{clientIds[] (≥ 1), subject (1–300), matterId?, responsibleId? (padrão eu), noteHtml (HTML, obrigatório)}` | 201, detalhe; marca os contatos como clientes | 422 cliente/processo/responsável inválido |
| `GET /consultations/{id}` | — | campos do atendimento + `clients[], matter, responsibleName, createdByName, notes:[{id, contentHtml, occurredAt, authorId, authorName, permissions{canEdit,canDelete}}] (desc), permissions` | 404 |
| `PUT /consultations/{id}` | `{clientIds, subject, matterId?, responsibleId?}` | 200, detalhe | 403 |
| `DELETE /consultations/{id}` | — | 204 | |
| `POST /consultations/{id}/close` / `reopen` | — | 200, detalhe | |
| `POST /consultations/{id}/notes` | `{contentHtml, occurredAt? (data-hora com offset; padrão agora)}` | 201, detalhe | 422 texto vazio após sanitização |
| `PUT /consultations/{id}/notes/{nid}` | idem | 200, detalhe | autor ou coordenador |
| `DELETE /consultations/{id}/notes/{nid}` | — | 200, detalhe | 422 `CONSULTATION_NEEDS_NOTE` |
| `POST /consultations/{id}/convert` | `{type: LAWSUIT|CASE}` | 200 `{type, title, fromConsultationId, responsibleId, clients[], notes (texto do 1º registro ≤ 2.000)}` (pré-preenchimento; não cria nada) | |
| `GET /consultations/{id}/report` | — | PDF `atendimento-<assunto>.pdf` | Não usado pelo web atual |

Permissões: editar/encerrar/reabrir = `canEditRecord` (coordenador; colaborador só criador; demais criador, responsável ou equipe responsável); excluir = coordenador ou criador; registros = autor ou coordenador; adicionar registro = quem vê. Sem função de plano.

---

## 5. Documentos e modelos

### 5.1 Telas

| Rota | O que mostra / faz |
|---|---|
| `/app/documents` | Lista paginada (tipo com ícone, descrição, arquivo/tamanho ou link ou modelo, vínculos, responsável, datas). Busca, ordenação "Última edição" (`UPDATED_DESC`/`UPDATED_ASC`; sem `sort` = criação desc), filtros (Criados entre / Atualizados entre, responsável, cliente, processo ou atendimento, origem). Ações por linha: Abrir/baixar (link abre a URL), Pré-visualizar PDF, Editar, Excluir, "Ler com IA" / "Revisar peça com IA" (módulo AiAnalysis, fora deste inventário). Lote: Baixar arquivos (um a um, links ignorados), Alterar responsável, Compartilhar com clientes, Ocultar dos clientes, Excluir. Menu: Enviar documento, Gerar documento. `?matterId=` pré-filtra. |
| `/app/documents/new` | Modal de envio: Arquivos (até 20, 25 MB cada, 29 MB no total) **ou** Link; descrição (≤ 500), processo/atendimento, cliente, responsável. Contexto por `?matterId|processo`, `?consultationId`, `?contactId|pessoa`. |
| `/app/documents/:id/edit` | Edição de descrição e vínculos; "Substituir arquivo"; link; documento padrão HTML (passo 2 com editor e exportar PDF/DOCX). |
| `/app/documents/generate` | Gerador: Modelo, Processo ou atendimento, Pessoa, Responsável (obrigatório), Título (calculado das variáveis do nome do arquivo), Formato DOCX/PDF (PDF só se `pdfAvailable`), variáveis próprias do modelo. Gera e baixa. |
| `/app/documents/templates` | Lista de modelos (ordenável), Adicionar/Editar modelo HTML (variáveis `{{grupo.campo}}`) ou Word (.docx com `${Variavel}` e variáveis próprias), Baixar, Duplicar, Excluir. Gestão só para admin. |

### 5.2 Contratos HTTP — documentos

Formato `DocumentItem`: `id, kind (FILE|LINK|STANDARD), description, url, fileName, mimeType, sizeBytes (int|null), templateId, template{id,title}|null, contentHtml (só em GET por id e mutações), matterId, matter{id,title,type}|null, consultationId, consultation{id,subject}|null, contactId, contact{id,name}|null, responsibleId, createdById, shareWithClient, canEdit, createdAt, updatedAt`.

| Método e caminho | Corpo / query | Resposta | Erros / regras |
|---|---|---|---|
| `GET /documents` | `limit` 1–200 (25), `cursor`, `q` (descrição/arquivo), `sort`, `matterId`, `consultationId`, `contactId` ou `clientId`, `responsibleId` (lista), `kind`/`origin` (listas de FILE/LINK/STANDARD), `createdFrom/To`, `updatedFrom/To` (`YYYY-MM-DD`, dia em SP) | `{items, nextCursor, total}` | |
| `POST /documents` | **multipart**: `files` (repetido; aceita `file` e `files[...]`), `description` (1–500, obrigatório), `matterId?`, `consultationId?`, `contactId?`, `responsibleId?` (padrão eu), `shareWithClient?` (`true/false/1/0/on`) | 201, **lista** `DocumentItem[]` (um por arquivo; tudo ou nada) | 422 `files` vazio; 400/413 limites |
| `POST /documents/link` | `{url (≤ 2.000; sem esquema vira https://), description, matterId?, consultationId?, contactId?, responsibleId?, shareWithClient?}` | 201 | 422 "Link inválido" |
| `POST /documents/draft` | `{description, contentHtml (≤ 2 MB), vínculos…}` | 201 (STANDARD em HTML, não compartilhado) | Não usado pelo web atual |
| `POST /documents/from-template` | `{templateId, clientId (obrigatório), matterId?, consultationId?, responsibleId?, title (1–500), contentHtml?}` | 201 | 422 `DOCX_TEMPLATE` (modelo Word usa o gerador) |
| `POST /documents/generated` | `{templateId, title (1–500; aceita variáveis), matterId?, consultationId?, contactId?, responsibleId (obrigatório), format DOCX|PDF (padrão DOCX), customValues: {nome: valor ≤ 2.000}}` | 201, documento STANDARD com arquivo (`fileName` termina em .docx/.pdf) | 503 `ENGINE_UNAVAILABLE`; 422 `TEMPLATE_FILE_MISSING`; erros do engine repassados |
| `POST /documents/batch` | `{ids[] (1–100), action: DELETE|RESPONSIBLE|SHARE|UNSHARE, responsibleId? (obrigatório em RESPONSIBLE)}` | 201 `{updated[], failed[] (ids)}` | |
| `GET /documents/{id}` | — | `DocumentItem` com `contentHtml` | 404 |
| `POST /documents/{id}/file` | multipart `file` (1 arquivo ≤ 25 MB) + campos de `documentUpdate` | 201, documento | 403; 409 `SIGNED_DOCUMENT_IMMUTABLE`; 422 `DOCUMENT_IS_LINK`, `file` |
| `PUT /documents/{id}` | `{description?, url? (só LINK), matterId?, consultationId?, contactId?` (ausente = mantém; `''`/`null` = desvincula)`, responsibleId? (só troca se preenchido), contentHtml? (só STANDARD sem arquivo), shareWithClient?}` | 200, documento | 403 |
| `DELETE /documents/{id}` | — | 204 (exclusão lógica; devolve a cota de armazenamento) | |
| `GET /documents/{id}/download` | — | FILE/STANDARD com arquivo: **stream** do storage; STANDARD HTML: PDF gerado na hora; LINK: **302** para a URL | 404 arquivo ausente |
| `GET /documents/{id}/export?format=pdf|docx` | padrão `pdf` | PDF/DOCX gerado do HTML; STANDARD com arquivo: só no formato original | 422 `DOCUMENT_NOT_STANDARD`, `FORMAT_UNAVAILABLE` |

Permissão de editar/substituir/excluir: criador, responsável ou coordenador (`records.editOthers`); a lista traz `canEdit`. Ver: regra de visibilidade por processo/atendimento. `shareWithClient` publica o documento no Portal do cliente (outro inventário). A função de plano `documents` existe em `FeatureAccess::PLAN_MODULES`, mas **não é verificada** nestas rotas nem no menu do web (**a confirmar** se deve bloquear no iOS).

### 5.3 Contratos HTTP — modelos

`DocumentTemplate`: `id, title, contentHtml, fileName (padrão do título gerado), storageKey (com .docx), sourceName, customVariables[{name,label}], position, authorId, authorName ('Orvya' sem autor), sizeBytes, createdAt, updatedAt`.

| Método e caminho | Corpo | Resposta | Restrição / erros |
|---|---|---|---|
| `GET /document-templates` | — | lista por `position`, título | todos |
| `GET /document-templates/variables` | — | grupos `{group, items[{key,label}]}` dos modelos HTML | todos |
| `GET /document-templates/docx-variables` | — | grupos de variáveis Word | todos; não usado pelo web atual |
| `GET /document-templates/capabilities` | — | `{pdfAvailable: bool}` | todos |
| `POST /document-templates/generated-title` | corpo de `generated` | 201 `{title}` (pré-visualização do título) | |
| `POST /document-templates/validate` | multipart `file` .docx ≤ 10 MB | 201 `{variables[], custom[]}` | admin; 422 > 30 variáveis próprias |
| `POST /document-templates/docx` | multipart `file`, `title` (1–200), `fileName` (1–500; variáveis válidas), `customVariables` (texto JSON `[{name,label}]`, ≤ 30) | 201, modelo | admin |
| `POST /document-templates/{id}/docx` | idem (arquivo opcional) | 201 | admin; 409 `TEMPLATE_CHANGED` |
| `POST /document-templates/order` | `{ids[]}` (todos os modelos, sem repetir) | 201 `{ok:true}` | admin; 422 "A lista mudou…" |
| `POST /document-templates/{id}/duplicate` | — | 201, cópia "(cópia)" | admin |
| `GET /document-templates/{id}/download` | — | DOCX (original ou convertido do HTML) | todos |
| `GET /document-templates/{id}` | — | modelo | 404 |
| `POST /document-templates/{id}/render` | `{matterId?, consultationId?, clientId?}` | 200 `{templateId, title, contentHtml}` preenchido | |
| `POST /document-templates` / `PUT /{id}` | `{title (1–200), contentHtml (obrigatório)}` | 201 / 200 | admin |
| `DELETE /document-templates/{id}` | — | 204 (documentos gerados não mudam) | admin |

Geração DOCX/PDF: o backend chama o serviço de engine (`/v1/documents/docx/fill`, `/docx/pdf`, `/html/pdf`, `/html/docx`); o logotipo do escritório entra em `${Logo_escritório}`. Engine fora do ar → 503 `ENGINE_UNAVAILABLE`.

---

## 6. Relatórios (`/app/reports`)

### 6.1 Tela

Menu lateral do app só mostra "Relatórios" com o plano `reports`. Seletor agrupado: **Rotina do escritório** (Atividades, Contatos, Atendimentos), **Processos e partes** (Processos, Partes, Valores dos processos), **Financeiro** (Fluxo de caixa — também exige plano `financial`; Cobranças; Extrato — os três exigem `financial.access`). Aba por `?tab=`. Filtros com rascunho → "Aplicar filtros" / "Restaurar padrão"; depois aparece a contagem ("N registros/meses no relatório") e os botões **Gerar PDF** e **Exportar planilha/CSV** (desabilitados com filtros pendentes, período invertido, seleção obrigatória faltando ou contagem 0).

Filtros relevantes aqui: Atividades (`q`, `status` ALL/OPEN padrão/OVERDUE/DONE/CANCELED, `types`, `people`, `from`/`to`, `roles`, `matterId`, `consultationId`, `taskListId`, `priority`, `sort` padrão `dueDate:asc`, `includeOverdue`); Contatos (`q`, `isClient`, `letter`, `notifications`, `notificationType`, `ids`); Atendimentos (`q`, `status` padrão ACTIVE, `clientId`, `from`/`to`, `matterId`). Processos, partes, valores e financeiro: outros inventários.

### 6.2 Contratos HTTP

Toda a classe exige o plano `reports` (403 `FEATURE_DISABLED`). `filters` é **um objeto JSON serializado na query** (`?filters={"status":"OPEN",…}`); inválido → 422 `filters`; `from` > `to` → 422 `from`. `cursor` dos filtros é ignorado.

| Método e caminho | Resposta | Regras |
|---|---|---|
| `GET /reports/{type}/count?filters=` | `{count, unit: 'registros'|'meses'}` | `type` ∈ `activities, matters, contacts, consultations, parties, values, cash-flow, charges, statement`. `parties`/`values`/`matters` com `model=DETAIL` exigem `matterId`; `charges`/`statement` exigem `accountId`. |
| `GET /reports/{type}/print?filters=` | PDF `<type>.pdf` (atividades: `atividades.pdf`) | Atividades usa o PDF da agenda; contatos reaproveita a planilha de exportação; atendimentos gera fichas com todos os registros (422 `REPORT_LIMIT` acima de 3.000). |
| `GET /reports/consultations/export?filters=` | XLSX `atendimentos-….xlsx` (registros na mesma célula) | Até 3.000. |
| Exportação de dados de atividades / contatos | `GET /activities/export?<query simples>` / `GET /contacts/export?<query simples>` | O web achata os filtros em parâmetros nativos (listas repetidas). |

Permissões: `cash-flow` exige plano `financial`; `cash-flow`, `charges`, `statement` exigem `financial.access`. Os demais seguem a visibilidade de cada módulo.

---

## 7. Tempo real

| Mecanismo | Uso nestes módulos |
|---|---|
| SSE `GET /api/v1/events/stream` (eventos `ready`, `alert.created`, `alert.read`, `alert.updated`) | Nenhum destes módulos publica evento próprio. Atividades geram avisos (`alert.created`, payload `{id, category (TASK|CALENDAR), title, link}`; link `/app/workspace?activity=ID` ou `/app/calendar?activity=ID`) ao atribuir, envolver, comentar, mencionar, concluir e no aviso antecipado. O web mostra toast com "Ver" e invalida a contagem de avisos; **não** recarrega listas de atividades/contatos/documentos por SSE. |
| Polling | `GET /comments/recent` a cada 60 s (painel do cabeçalho). Agenda: relógio local a cada 60 s. |
| Push | `AlertsService` também chama `PushService` (APNs) — integração e entrega no iOS **a confirmar** (inventário de avisos). |

---

## 8. Observações para o iOS

1. **Datas e fusos**: tratar `dueDate`/`recurrenceUntil`/feriados como datas civis sem fuso; instantes chegam em UTC e devem ser exibidos e editados em `America/Sao_Paulo` (o servidor calcula "hoje", atrasadas e `dueDate` de eventos em SP). Enviar data-hora sempre com offset (`…Z`).
2. **Concorrência**: enviar `If-Match: <version>` no `PUT /activities/{id}`; em 409 `VERSION_CONFLICT`, recarregar e oferecer reaplicar. Série recorrente: perguntar "Somente esta / Esta e as próximas" (`scope`).
3. **Agenda nativa**: `view=calendar` traz até 3.000 itens sem paginação (`truncated`); pedir só o intervalo visível. Arrastar = `PATCH /quick`; manter a confirmação para prazo/audiência e o bloqueio de séries.
4. **Assinatura do calendário**: oferecer "Assinar no Calendário" com `webcalUrl` (`GET /me/ical-url`) em vez de gravar no EventKit; o feed é público pelo token, tem cache de 5 min e não funciona em impersonação. "Gerar novo link" = `rotate`.
5. **Uploads**: multipart com campo `files` repetido; limitar no app a 25 MB por arquivo, 20 arquivos e ~29 MB no total (o nginx devolve 413 em HTML acima de 30 MB). Conclusão/cancelamento com arquivos e criação de contato: gerar UUID em `Idempotency-Key` e reutilizá-lo nas novas tentativas.
6. **Downloads**: não há URL assinada; baixar com a sessão autenticada (`URLSession` com cookie/credencial), ler o nome de `Content-Disposition` (`filename*=UTF-8''`) e abrir no QuickLook / compartilhar com `UIActivityViewController`. Documento LINK: abrir `url` direto (a API responde 302). Documento padrão sem arquivo: usar `/export?format=pdf|docx`. Relatórios: `filters` como JSON na query.
7. **Conteúdo rico**: registros de atendimento, registros de processo (`contentHtml`) e modelos são HTML sanitizado no servidor; observações e comentários de atividade são texto simples. Menções: texto com `@Nome` + `mentions[]` com ids (lista de `GET /lookups/members`, só ativos).
8. **Lembrete por WhatsApp**: montar a mensagem localmente como `reminder.ts` e abrir `https://wa.me/?text=…` (ou a folha de compartilhamento).
9. **CEP**: o web consulta `viacep.com.br` direto do cliente; o iOS pode repetir (**a confirmar** se deve haver proxy na API).
10. **Lote**: atividades e atendimentos não têm endpoint de lote (o web faz um laço por item e trata falhas parciais; atividades excluídas têm "Desfazer" via `restore`). Contatos e documentos têm `/batch` com até 100 ids e relatório de falhas.
11. **Permissões**: usar `permissions`/`canEdit`/`canDelete` devolvidos pela API quando existirem; nas listas de atividades, replicar a matriz de 1.6 (ou abrir o detalhe). Ocultar "Prazo"/"Audiência" para colaborador; modelos e feriados só para admin.
12. **Planos**: `reports` (tela e rotas), `workflows` (aplicar workflow), `billing` (despesas/honorários do contato), `financial` (fluxo de caixa). `documents` não é verificado hoje (**a confirmar**).
13. **Endpoints existentes sem uso no web** (podem servir ao iOS): `GET /activities/print`, `POST /activities/{id}/apply-workflow`, `POST /documents/draft`, `GET /document-templates/docx-variables`, `GET /consultations/{id}/report`.

---

## Resumo

- Atividades: 41 rotas (atividades, listas, feriados, títulos tabelados); 4 tipos editáveis + `RECORD`; validação por tipo no servidor; controle de versão por `If-Match` com 409 `VERSION_CONFLICT`; recorrência com `scope`.
- Agenda: semana/mês/lista sobre `GET /activities?view=calendar` (até 3.000 itens), filtros em JSON na URL, arrastar = `PATCH /quick`.
- iCal: feed público `GET /ical/{token}.ics` (eventos, audiências e prazos do usuário, −90/+400 dias); URL e rotação em `/me/ical-url`.
- Contatos: CRUD, lote (100), mesclagem (2–10), importação CSV (5.000 linhas/5 MB), exportação XLSX (20.000), resumo e abas relacionadas, notificações por e-mail.
- Atendimentos: CRUD, registros em HTML (mínimo 1), encerrar/reabrir, pré-preenchimento para virar processo, PDF.
- Documentos: arquivo (multipart, 20 × 25 MB, ~29 MB por envio), link, documento padrão HTML e gerado por modelo Word (engine DOCX/PDF); lote (100); downloads sempre autenticados, sem URL assinada (stream ou 302 para links).
- Modelos: HTML e .docx; gestão só para admin.
- Relatórios: plano `reports`; contagem, PDF e planilha com `filters` em JSON; financeiro exige `financial.access`.
- Permissões: matriz por perfil (coordenador, advogado com autonomia, supervisionado, colaborador) + admin; visibilidade herdada do processo.
- Tempo real: só avisos `alert.created` via SSE; nenhuma lista destes módulos é atualizada por evento. Push APNs a confirmar.
- Datas: instantes em UTC com ms; datas civis `YYYY-MM-DD`; regras de dia em America/Sao_Paulo.
- Pontos a confirmar: autenticação do iOS, plano `documents`, formato de `birthDate`, push, proxy de CEP, entrada da tela de atendimentos.
