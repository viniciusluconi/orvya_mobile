# Inventário B — Processos, publicações, busca de processos e workflows

Levantado do código em 28/11/2026 (commit `e47eade`, worktree `/opt/orvya-ios`). Fontes: `frontend/apps/web/src/modules/{matters,publications,lawsuitSearch,workflows}`, `frontend/packages/shared/src/schemas/*`, `backend/app/Modules/{Matters,Monitors,Publications,SearchApi,Workflows,Rgps}` e `backend/app/Core/*`. Itens marcados **a confirmar** não foram verificados até o fim.

## 0. Convenções gerais da API (valem para todo este inventário)

| Tema | Regra |
|---|---|
| Base | `/api/v1/...`. Sessão por cookie; toda requisição não-GET leva `X-CSRF-Token` = cookie `orvya_csrf` (obtido em `GET /api/v1/auth/csrf`). |
| Status padrão | Sem atributo: `201` em POST e `200` nos demais. Exceções indicadas como (200), (202), (204). |
| Envelope de erro | `{ "error": { "code", "message", "details"?, "requestId" } }`. Validação: `422 VALIDATION_ERROR` com `details.fieldErrors: [{ path, message }]` (caminho com pontos/colchetes, ex. `parties[0].contactId`). |
| Códigos gerais | `403 FORBIDDEN`, `403 FEATURE_DISABLED` (função fora do plano), `403 TENANT_READ_ONLY` / `IMPERSONATION_READ_ONLY` (escrita bloqueada), `403 TENANT_BLOCKED` (não admin em escritório suspenso), `404 NOT_FOUND`, `409 VERSION_CONFLICT`, `402 PLAN_LIMIT_REACHED` (com `details` da cota), `422 <REGRA>` (regra de negócio), `502 UPSTREAM_ERROR` (tribunal/fonte), `503 DATABASE_BUSY` (com `Retry-After: 5`). |
| Datas-instante | ISO UTC com milissegundos: `2026-11-28T17:13:00.000Z`. |
| Datas puras | Colunas `date` (ex. `distributedAt`, `dueDate`, `baseDate`) também saem como `AAAA-MM-DDT00:00:00.000Z`; no envio são `AAAA-MM-DD`. Use os 10 primeiros caracteres. |
| Fuso | Filtros de período e data/hora de andamento manual usam America/Sao_Paulo fixo em UTC−3 (`date` + `time` → instante UTC). |
| Dinheiro | String decimal com ponto, **sem zeros à direita** (`"1500"`, `"1234.5"`). Envio aceita string ou número, até 12 dígitos inteiros e 2 decimais (`^-?\d{1,12}(\.\d{1,2})?$`). Somatórios do Resumo saem com 2 casas (`"1500.00"`). |
| CNJ | Enviado com ou sem máscara; gravado e devolvido só com dígitos (20). Respostas trazem `cnjFormatted` quando útil. |
| Paginação por cursor | Corpo/consulta `limit` + `cursor`; resposta `{ items, nextCursor: string\|null, total? }`. O cursor é opaco (deslocamento codificado). A SPA usa tamanhos 30/60/100. |
| Jobs em segundo plano | `GET /jobs/{id}` → `{ id, state, progress, result, failedReason }`; `result = { total, done, failed, errors: [{ id, title?, message }] }` (lote de processos). A SPA consulta a cada 1,2 s. Estados possíveis `completed`/`failed` e intermediários (**a confirmar** os nomes). Só o próprio usuário do escritório vê o job. |
| Permissões (perfil) | `COORDINATOR`, `AUTONOMOUS_LAWYER`, `SUPERVISED_LAWYER`, `COLLABORATOR` + `isAdmin`. Ações: `records.create` (todos), `publications.access` (todos menos COLLABORATOR), `admin.access` (isAdmin), `honoraries.access`. |
| Plano | `me.features[chave] === false` desliga a função (`lawsuitSearch`, `publications`, `workflows`, `billing`, `aiAnalysis`...). Ausência = ligada. Limites em `me.plan.limits` / `me.plan.usage` (`monitoredLawsuits`, `publicationNames`). |
| Somente leitura | `perms.readOnly` = escritório suspenso/cancelado/trial vencido ou impersonação READ_ONLY: a SPA esconde toda ação de escrita. |

## 1. Rotas da SPA

| Rota | Tela | Query params | Gate |
|---|---|---|---|
| `/app/matters` | Lista de processos e casos | `filters` (JSON de `matterFilters`), `q`, `sort` (`campo:asc\|desc`), `clientId` (filtro rápido vindo do contato), `matters.page`, `matters.size` | — |
| `/app/matters/new` | Formulário de cadastro | `type=LAWSUIT\|CASE`, `clientId`, `fromConsultation` (transformar atendimento), `cnj` (pré-preenche e busca), `returnTo` (`/app/...`) | — |
| `/app/matters/:id/edit` | Redireciona para `/app/matters/:id?edit=1` | — | — |
| `/app/matters/:id` | Detalhe do processo | `tab=data\|events\|activities\|documents\|financial` (legado: `history`→events, `summary`→data), `edit=1` (abre gaveta de edição), `isNew=true` (após criar), `movementId`, `movementInstance` (`''`\|`ROOT`\|id de instância), `activityStatus` (`ALL` padrão, `OVERDUE`...), `activityQ`, `activityType`, `activityPriority`, `activityFrom`, `activityTo`, `activitySort` (`dueDate:asc`), `documentQ`, `documentKind`, `financialSection=registered\|values\|records`, `financialKind=honoraries\|expenses` | — |
| `/app/matters/:id/values` | Valores do processo (matérias/demandas) em página própria (também embutida na aba Financeiro) | — | — |
| `/app/matters/history` | Andamentos globais (todos os processos visíveis) | estado local (fonte, texto) | — |
| `/app/publications` | Publicações (abas Recebidas/Concluídas/Dispensadas) | `status=RECEIVED\|ASSIGNED\|REJECTED`, `q`, `period=all\|7d\|30d\|90d\|365d` | plano `publications`; perfil ≠ COLLABORATOR |
| `/app/publications/:id` | Página da publicação | `status`, `q`, `period` (contexto da lista para anterior/próxima), `activity` (abre a atividade) | idem |
| `/app/publications/settings` | Pesquisas em diários (nomes monitorados) | — | idem |
| `/app/lawsuit-search` | Redireciona para `results` | — | plano `lawsuitSearch` |
| `/app/lawsuit-search/new` | Nova busca automática | `mode=CNJ\|OAB\|SOURCE` (aceita legados `COURT_SELECTION`, `OAB_BATCH`) | plano + `records.create` + não read-only |
| `/app/lawsuit-search/results` | Monitor de buscas | `tab=individual\|batch\|links`, `search=<id>` (abre o modal do resultado; vínculo usa `monitoring:<id>`), `status`, `q`, `lawsuit-monitors.page` | plano `lawsuitSearch` |
| `/app/workflows` | Lista de workflows | — | plano `workflows` |
| `/app/workflows/new`, `/app/workflows/:id` | Editor de workflow | — | plano + `admin.access` |

Plano desligado: a SPA mostra "Função fora do plano" (componente `PlanModule`) e o backend responde `403 FEATURE_DISABLED`.

Links de notificação que abrem estas telas: `/app/matters/{id}?tab=events&movementId={mid}` (novo andamento), `/app/lawsuit-search/results?tab=individual|batch&search={id}` (busca concluída/importação em lote), `/app/matters/{id}` (processo encerrado com honorário de êxito).

---

## 2. Processos (matters)

### 2.1 Lista `/app/matters`

Mostra: tabela com Processo (título, ficha, CNJ com botão copiar, ícone de monitoramento, importante), Classe/Assunto, Juízo, Últ. andamento; contagem "N de M processos" (`total` de `grandTotal`); chips dos filtros ativos.

| Ação | Detalhe |
|---|---|
| Pesquisar | Texto (debounce 350 ms) → `q`. Busca em título, ficha, CNJ (≥4 dígitos), classe, juízo, assunto, pasta e nome das partes. |
| Filtros | Situação (Ativos/Encerrados/Todos); período por tipo (Último andamento, Sem movimento, Cadastrados, Distribuídos, Encerrados) com presets Hoje/7/30/60/90 dias ou intervalo; Responsável / Cliente / Equipe; Tipo (Judicial/Caso); Importantes; Monitoramento (Vinculados, Não vinculados, Com falha); Grau (1º, 2º, Superior, Supremo). |
| Ordenar | Colunas `title`, `createdAt`, `distributedAt`, `lastMovementAt` (padrão `lastMovementAt:desc`). A SPA aceita `updatedAt`, mas o backend cai no padrão (**surpresa**). |
| Paginar | Cursor; "selecionar todos os resultados" percorre todas as páginas (`limit 25`). |
| Adicionar | Menu: "Processo" (`/app/matters/new`) e "Busca de processos automática". |
| Ações em lote | Alterar clientes (modal: cliente + qualificação opcional), Alterar responsáveis, Marcar/Remover importante, Encerrar (confirmação), Ativar, Vincular ao tribunal (confirmação sobre vagas), Desvincular do tribunal, Excluir (confirmação). Enviado em lotes de 500; progresso por job; os que falharam continuam selecionados. |

| Endpoint | Contrato |
|---|---|
| `POST /matters/search` (200) | Corpo: `status` (`ACTIVE`\|`CLOSED`\|`ALL`, padrão ACTIVE), `type` (`LAWSUIT`\|`CASE`\|`ALL`), `lastMovement` `{ kind: LAST_MOVEMENT\|NO_MOVEMENT\|CREATED\|DISTRIBUTED\|CLOSED, from?: AAAA-MM-DD, to? } \| null`, `responsibleIds: string[]`, `clientIds: string[]`, `teamId?`, `important?: bool`, `monitorStatus: (LINKED\|UNLINKED\|FAILED)[]`, `instances: (FIRST\|SECOND\|SUPERIOR\|SUPREME\|OTHER)[]`, `q?`, `sort?`, `limit` (1–200, padrão 25), `cursor?`. Resposta: `{ items: MatterListItem[], nextCursor, total, grandTotal }`. |
| `MatterListItem` | `id, recordNumber` (string formatada da ficha), `title, type, status` (`ACTIVE`\|`CLOSED`), `instance, cnjNumber, clientNames[], clientIds[]` (principal primeiro), `subject, folder {id,name,number}\|null, actionType, forum` (juízo formatado), `lastMovementAt, isImportant, isMonitored, monitorStatus` (`LINKED`\|`PENDING`\|`FAILED`\|`SUSPENDED`\|null), `responsibleId, responsibleTeamId, responsibleTeamName, createdById, parentMatterId, attachedCount, createdAt, distributedAt, closedAt`. |
| `POST /matters/bulk` (202) | `{ action: CHANGE_CLIENT\|CHANGE_RESPONSIBLE\|CLOSE\|ACTIVATE\|DELETE\|CREATE_MONITORS\|UNLINK\|MARK_IMPORTANT\|UNMARK_IMPORTANT, ids: string[1..500], params: { clientId?, roleId?, responsibleId? } }`. `CHANGE_CLIENT` exige `params.clientId`; `CHANGE_RESPONSIBLE` exige `params.responsibleId`. Resposta `{ jobId }`. Cada item reaplica a regra individual (permissão, financeiro, cota). |
| `GET /movements` | Usado em Andamentos globais (2.6). |
| Sugestões | `GET /suggest?type=contact\|client\|matter\|team\|user\|responsible\|stakeholder-role\|court\|folder\|action-type&q=&limit=10` → `[{ id, label, sublabel?, kind?, ... }]` (módulo Search). |

### 2.2 Cadastro e edição (`/app/matters/new`, gaveta de edição)

Campos: tipo (Judicial/Caso), partes (polos Ativo/Passivo/Terceiro; por linha: contato ou nome novo, qualificação ou nome novo, cliente, cliente principal), número CNJ, botão "Buscar dados" (consulta a capa no tribunal), instância, distribuído em, tribunal, juízo, classe, valor da causa, valor da condenação, link no tribunal, assunto, observações, responsável (usuário ou equipe), acesso (Público/Privado/Equipe + equipe), segredo de justiça. Caso (CASE) esconde os campos judiciais. A edição no detalhe é por grupos (`process`, `parties`, `access`, `values`, `notes`), mas o PUT é sempre completo: a SPA mescla os campos do grupo com o processo atual.

Validações (cliente e servidor): ao menos um cliente; cliente exige contato + qualificação; envolvido com qualificação exige contato; responsável (usuário ou equipe) obrigatório; `visibility=TEAM` exige `teamId`; CNJ válido (dígito verificador); `tribunalUrl` `http(s)://`; valores monetários no formato acima; datas `AAAA-MM-DD`.

| Endpoint | Contrato |
|---|---|
| `POST /matters/lookup` (200) | `{ cnjNumber, courtId? }`. Exige `records.create` e plano `lawsuitSearch` (`403 FEATURE_DISABLED`). Resposta: `{ cnjNumber, court {id,code,name}\|null, instance, courtDivision, actionType, subject, claimValue` (2 casas), `distributedAt, parties: [{ contactId\|null, contactName, roleId\|null, roleName, pole, isClient }] }`. Erros: `404` não encontrado, `502` número divergente, `422 courtId`. Não grava nada. |
| `POST /matters` | Corpo `matter`: `type` (padrão LAWSUIT), `title?` (ignorado: título derivado das partes), `parties: [{ id?, contactId?, contactName?, roleId?, roleName?, pole?: ACTIVE\|PASSIVE\|THIRD, isClient: bool, isMainClient: bool }]`, `instance?`, `cnjNumber?`, `courtId?`, `courtDivision?`, `courtBranch?`, `courtForum?`, `actionType?`, `tribunalUrl?`, `subject?`, `notes?`, `claimValue?`, `convictionValue?`, `distributedAt?`, `responsibleId?`, `responsibleTeamId?`, `visibility` (`PUBLIC` padrão\|`PRIVATE`\|`TEAM`), `teamId?`, `fromConsultationId?`, `judicialSecrecy?`. `contactName`/`roleName` sem id criam contato/qualificação na hora. Resposta: `MatterDetail` (2.3). Erros: `422` em `fromConsultationId` (já vinculado), `parties[i].*`, `responsibleId`; `422 MATTER_RECORD_NUMBER_EXHAUSTED`. Publicações já recebidas com o mesmo CNJ são vinculadas automaticamente. |
| `PUT /matters/{id}` | Mesmo corpo; cabeçalho `If-Match: <version>` (aceita aspas/`W/`). `409 VERSION_CONFLICT` se mudou. Regras: não vira CASE com monitoramento/recursos; com monitoramento ativo não muda CNJ nem tribunal (`422`). Resposta `MatterDetail`. |
| `GET /matters/{id}` | `MatterDetail` (a SPA usa no formulário). |
| `POST /consultations/{id}/convert` | Pré-preenchimento a partir de atendimento (`{ type }` → `{ title, clients[], responsibleId, notes }`). Módulo Consultations. |
| `GET /contacts/{id}` | Pré-preenche cliente (`?clientId`). |
| `POST /stakeholder-roles` | `{ name }` → `{ id, name }` (criar qualificação). |

### 2.3 Detalhe `/app/matters/:id`

Cabeçalho: título, badges Ativo/Encerrado e Importante, CNJ formatado com copiar, link para o tribunal, classe, ficha; botões "Modelo de documento" (gerar documento padrão), "Adicionar" e "Mais ações". Abas com contadores (andamentos, atividades em aberto, documentos). No celular as abas viram um seletor.

Carga principal: `GET /matters/{id}/overview` → `Overview`:

| Campo | Conteúdo |
|---|---|
| `matter` | `MatterDetail`: `id, recordNumber, type, title, status, instance, instanceLabel, cnjNumber, cnjFormatted, court{id,code,name}, courtId, courtDivision, courtBranch, courtForum, actionType, tribunalUrl, subject, notes, claimValue, convictionValue, distributedAt, responsibleId, responsibleName` ("Equipe X" quando equipe), `responsibleTeamId, responsibleTeam, createdById, createdByName, visibility, judicialSecrecy, teamId, team, isImportant, isMonitored, monitorStatus, lastMovementAt, closedAt, folder, folderId, parentMatter{id,title,type,status}\|null, attached[{id,title,type,status,cnjNumber}], instances[MatterInstanceRow], honoraryBannerDismissed, fromConsultation{id,subject}\|null, parties[{id,contactId,contactName,contactKind,roleId,roleName,roleOppositeId,pole,isClient,isMainClient}], clientNames[], version, createdAt, updatedAt, permissions{canEdit,canDelete}` |
| `honoraryBanner` | bool: sugerir cadastro de honorário (só com `honoraries.access` e plano `billing`). |
| `movements` | `{ total, items: Movement[5] }` com `linkedActivities`. |
| `instances` | `{ root: { id:null, kind:'ROOT', instance, status, isMonitored, monitorStatus, cnjNumber }, items: MatterInstanceRow[] }`; `MatterInstanceRow = { id, kind: APPEAL\|INCIDENT, parentId, instance, courtId, court, cnjNumber, searchType, status` (`ACTIVE`\|`NOT_FOUND`...), `isMonitored, createdAt }`. |
| `demands` | `{ count, totals, items[≤10], lastCorrectedAt }` (ver 2.8). |
| `attachments` | `{ parent, children }` (apensos). |
| `nextActivities` | `{ open, done, overdue, canceled, items[≤5]: { id, type, title, dueDate, startAt, allDay, status, priority, responsibleId, responsibleTeamId, responsibleName } }` (registros RECORD não entram). |
| `documents` | `{ total, items[≤5]: { id, kind, description, fileName, url, mimeType, createdAt } }`. |
| `consultations` | `{ total, items[≤5]: { id, subject, status, lastNoteAt, createdAt } }`. |
| `honoraries` / `expenses` | `null` sem `honoraries.access` ou sem plano `billing`; senão `{ billed, toBill, total, count, items[≤5] }` / `{ reimbursed, toReimburse, total, count, items[≤5] }` (valores com 2 casas). |

Erros: `404` (inexistente, excluído ou sem visibilidade). A SPA trata 403/404 com "Processo não encontrado".

#### Menu "Mais ações" e "Adicionar"

| Ação | Visível quando | Endpoint | Resposta / observação |
|---|---|---|---|
| Marcar/Desmarcar importante | `canEdit` | `PATCH /matters/{id}/important` `{ important: bool }` | `{ id, isImportant }` |
| Editar (gaveta por grupo) | `canEdit` | `PUT /matters/{id}` | ver 2.2 |
| Encerrar / Ativar | `canEdit` | `POST /matters/{id}/close` (200) / `POST /matters/{id}/reopen` (200) | `MatterDetail`. Encerrar desliga o monitoramento e avisa responsáveis de honorário com alerta de êxito. Confirmação no encerrar. |
| Vincular ao tribunal / Tentar novamente | LAWSUIT, `canEdit`, não monitorado ou com falha | `POST /matters/{id}/monitor` (200) | `MatterDetail + { quota: { limit, active, suspended, available } }`. `monitorStatus` pode voltar `SUSPENDED` (sem vaga, retoma depois) ou `FAILED`. Erros: `422 MONITORING_INELIGIBLE` (encerrado), `422 MATTER_WITHOUT_CNJ`, `402 PLAN_LIMIT_REACHED` (sem vagas, `details` = quota). |
| Desvincular do tribunal | LAWSUIT, `canEdit`, monitorado (processo ou instância) | `DELETE /matters/{id}/monitor` | `MatterDetail`. Mantém andamentos importados. |
| Alterar instância atual | LAWSUIT, `canEdit` | `PATCH /matters/{id}/current-instance` `{ instance }` | `MatterDetail`; `422 MATTER_NOT_LAWSUIT`. |
| Apensar outro processo a este | `canEdit` | `POST /matters/{id}/attach` (200) `{ childId }` | `MatterDetail`. Erros `422 MATTER_ATTACH_SELF`, `MATTER_ATTACH_CYCLE`. Processo escolhido por `GET /suggest?type=matter`. |
| Apensar este processo a outro | `canEdit`, sem pai | `POST /matters/{id}/attach-to` (200) `{ parentId }` | `MatterDetail` deste processo. |
| Desapensar | `canEdit`, com pai | `DELETE /matters/{id}/attach` | `MatterDetail`; `422 MATTER_NOT_ATTACHED`. |
| Excluir | `canDelete` (coordenador ou criador) | `DELETE /matters/{id}` (204) | Exclui prazos/audiências vinculados, desvincula tarefas/eventos/atendimentos/documentos/apensos, avisa envolvidos. `409 MATTER_HAS_FINANCIAL_ENTRIES` se houver lançamento, honorário faturado ou despesa reembolsada. Confirmação forte. |
| Adicionar: Prazo, Audiência, Tarefa, Evento | `canCreateActivity(tipo)` (COLLABORATOR não cria prazo/audiência) | módulo Activities (`POST /activities` com `matterId`) | formulário compartilhado (quick add). |
| Adicionar: Atendimento, Documento | — | módulos Consultations / Documents | — |
| Adicionar: Recurso, Desdobramento | LAWSUIT, `canEdit` | `POST /matters/{id}/instances` | ver abaixo. |
| Modelo de documento | não read-only | módulo Documents (`DOCUMENT_STANDARD`) | — |
| Banner de honorário | `honoraryBanner` | `PATCH /matters/{id}/honorary-banner` `{ dismissed: bool=true }` → `{ id, honoraryBannerDismissed }` | Endpoint existe; **não encontrei chamada no web atual** (a confirmar). Ao dispensar, volta após um intervalo (`BANNER_SNOOZE_MS`). |

#### Recurso / Desdobramento (modal com "Buscar no tribunal" | "Adicionar manualmente")

| Endpoint | Contrato |
|---|---|
| `GET /matters/{id}/instances` | `{ root, items }` (igual ao `overview.instances`). |
| `POST /matters/{id}/instances` | `{ kind: APPEAL\|INCIDENT, mode: AUTO\|MANUAL (padrão MANUAL), parentId?` (só INCIDENT; null = processo principal), `instance` (APPEAL: SECOND/SUPERIOR/SUPREME), `courtId` (obrigatório), `searchType?: CNJ\|ORIGIN` (obrigatório em AUTO), `cnjNumber?` (obrigatório em AUTO+CNJ), `monitor: bool }`. Resposta: `MatterInstanceRow + { court, found? }` (AUTO informa `found`). Se `monitor` e sem vaga, grava com `isMonitored=false` (sem erro; a SPA avisa). Erros: `422 MATTER_NOT_LAWSUIT`, `422 instance/courtId/parentId/searchType`, `502` fonte devolveu outro processo. |
| `POST /matters/{id}/instances/{iid}/monitor` (200) | Liga monitoramento da instância → `MatterInstanceRow + { quota }`. `422 MONITORING_INELIGIBLE`, `422 cnjNumber`, `402 PLAN_LIMIT_REACHED`. |
| `DELETE /matters/{id}/instances/{iid}/monitor` | Desliga → `MatterInstanceRow + { quota }`. |

#### Aba Visão geral (`tab=data`)

Cards: alerta de atividades atrasadas (link para `activityStatus=OVERDUE`), Dados processuais, Partes e envolvidos (agrupadas por polo e qualificação, com CPF/CNPJ dos contatos), Assunto e observações, Responsável e acesso, Próximas atividades, Últimos andamentos, Processos relacionados (pai, apensos, recursos/desdobramentos com chave de monitoramento), Atendimentos, Resumo com IA e Ferramentas de IA (se `features.aiAnalysis`).

| Chamada extra | Contrato |
|---|---|
| `GET /contacts?ids=a,b,c&limit=200` | Documentos (CPF/CNPJ) das partes (módulo Contacts). |
| `GET /consultations?matterId=&limit=&cursor=` | Atendimentos do processo (módulo Consultations). |
| IA | `MatterAiSummaryCard`, `MatterAiToolsCard` (módulo AiAnalysis; fora deste inventário). |

Partes têm endpoints próprios **não usados pelo web** (a edição passa pelo PUT completo): `GET /matters/{id}/parties`, `POST /matters/{id}/parties`, `PUT /matters/{id}/parties/{partyId}` (corpo `matterParty`; exige contato e, se cliente, qualificação), `DELETE /matters/{id}/parties/{partyId}` (`422 MATTER_NEEDS_CLIENT`). Podem simplificar a edição no iOS.

### 2.4 Aba Andamentos (`tab=events`)

Lista no formato das consultas dos tribunais (Data | Movimento | Movimentado por), do mais recente ao mais antigo; badge "Registro manual", "Compartilhado", instância; classificação visual por regex (Audiência, Intimação, Prazo, Decisão...); audiências vinculadas e sugestões de audiência abaixo de cada andamento. Filtro de instância (Todas / Processo principal / cada recurso/desdobramento). Realce do andamento vindo da notificação (`movementId`): a SPA descobre a página com `/position`, rola até ele e remove o parâmetro da URL.

| Ação | Endpoint | Contrato |
|---|---|---|
| Listar | `GET /matters/{id}/movements` | Query: `limit` (1–200, padrão 25), `cursor?`, `q?` (texto no conteúdo/título), `source=ALL\|MANUAL\|AUTOMATIC`, `instanceId?` (`ROOT` = sem instância). Resposta `{ items: Movement[], nextCursor, total }`. |
| `Movement` | — | `id, matterId, instanceId, source` (`MANUAL`\|`AUTOMATIC`\|`PUBLICATION`), `occurredAt` (instante), `contentHtml` (HTML sanitizado), `responsibleId, responsibleName, createdById, createdByName, shareWithClient, provenance?{source,provisional,loadedAt?}, createdAt, permissions{canEdit,canDelete}` (só MANUAL editável), `linkedActivities[{id,title,status,startAt,sourceMovementId}]`. |
| Localizar andamento | `GET /matters/{id}/movements/{mid}/position` | Query `q?, source?, instanceId?` → `{ position }` (índice 0-based na mesma ordem). `404` se não existir. |
| Adicionar andamento manual | `POST /matters/{id}/movements` | `{ contentHtml` (obrigatório, texto não vazio), `responsibleId?` (membro ativo; padrão o usuário), `date: AAAA-MM-DD`, `time?: HH:MM`, `instanceId?`, `shareWithClient: bool }` → `Movement`. `shareWithClient=true` exige edição do processo. |
| Editar | `PUT /matters/{id}/movements/{mid}` | mesmo corpo → `Movement`. `422 MOVEMENT_AUTOMATIC` para automáticos; `403` sem permissão. |
| Excluir | `DELETE /matters/{id}/movements/{mid}` (204) | Só MANUAL. Exclusão em lote na SPA = N chamadas. |
| Criar prazo/audiência/tarefa a partir do andamento | módulo Activities (contexto `movementId`) | — |
| Explicar ao cliente com IA | módulo AiAnalysis (`MOVEMENT_CLIENT`) | visível com `features.aiAnalysis`. |
| Sugestões de audiência | `GET /matters/{id}/hearing-suggestions` → `{ items: [{ movementId, excerpt, action: CREATE\|RESCHEDULE\|CANCEL, activities[{id,title,startAt,canApply}], canApply, feedback: UP\|DOWN\|null, ...detecção }] }`; voto `POST /matters/{id}/hearing-suggestions/{movementId}/feedback` `{ vote: UP\|DOWN }` / `DELETE` mesmo caminho (ambos 200, liberados em somente leitura) | módulo Alerts. |

### 2.5 Abas Atividades, Documentos e Financeiro

| Aba | Endpoint(s) | Observação |
|---|---|---|
| Atividades (`tab=activities`) | `GET /activities?matterId=&status=ALL\|OPEN\|DONE\|CANCELED\|OVERDUE&types=&priority=&from=&to=&q=&sort=dueDate:asc&limit=&cursor=` | Inclui registros (RECORD). Contrato completo no inventário de Atividades. |
| Documentos (`tab=documents`) | `GET /documents?matterId=&q=&kind=&limit=&cursor=`; excluir `DELETE /documents/{id}` (também em lote); abrir/baixar pelo módulo Documents | Upload e geração por modelo via quick add (`DOCUMENT_FILE`, `DOCUMENT_STANDARD`). |
| Financeiro (`tab=financial`) | Seções: Valores cadastrais (só LAWSUIT; edita grupo `values` pelo PUT), Valores do processo (2.8), Lançamentos do escritório (só `honoraries.access`): `GET /honoraries?matterId=` e `GET /expenses?matterId=` (`financialKind`) | Honorários/despesas no inventário de Financeiro/Billing. |

### 2.6 Andamentos globais `/app/matters/history`

| Ação | Endpoint |
|---|---|
| Listar (filtro Todos/Manuais/Automáticos, busca por texto) | `GET /movements?source=&q=&matterId?&limit=&cursor=` → `{ items: Movement & { matter: { id, title, type, cnjNumber } }, nextCursor, total }` (só processos visíveis, não excluídos). |
| Adicionar andamento (escolhe processo por `GET /suggest?type=matter`) | `POST /matters/{id}/movements` |
| Editar / excluir / criar atividade a partir do andamento | como em 2.4 |

### 2.7 Exportações e impressões (usadas pelo módulo Relatórios)

| Endpoint | Contrato |
|---|---|
| `GET /matters/export?filters=<json>&sort=` | XLSX (`processos-<carimbo>.xlsx`). `filters` = mesmo objeto de `/matters/search` (só objeto JSON; senão `422 filters`). Até 5.000 processos (`422 REPORT_LIMIT_EXCEEDED`). |
| `GET /matters/print?kind=LISTA\|FICHA\|RESUMO&filters=&sort=` | PDF. |
| `GET /matters/{id}/report` | PDF do processo (dados, partes, últimos andamentos, valores, próximas atividades, faturamento). |
| `GET /matters/{id}/parties/export` | XLSX das partes. |
| `GET /matters/{id}/demands/export` | XLSX dos valores. |

### 2.8 Valores do processo (demandas) `/app/matters/:id/values`

Mostra KPIs (valor original total, corrigido total, provisão original, provisão corrigida), tabela de matérias com valor original, data base, índice, juros, multa, risco, provisão, corrigido; aviso de índice sem série.

| Ação | Endpoint | Contrato |
|---|---|---|
| Listar | `GET /matters/{id}/demands` | `{ matter: { id, title, type, canEdit }, items: DemandRow[], totals: { original, corrected, provision, correctedProvision }, lastCorrectedAt }`. `DemandRow = { id, subject, originalValue, baseDate, indexCode, interestType` (1 Original, 2 Corrigido), `interestPct, penaltyType, penaltyPct, risk` (1 Provável, 2 Possível, 3 Remoto), `riskLabel, provisionPct, correctedValue, correctedAt, provisionValue, correctedProvisionValue, indexMissing?, calc?{factor, indexMissing, months, corrected, interest, penalty, total, indexStartMonth, indexEndMonth} }`. Percentuais como string. |
| Tabelas de referência | `GET /reference/demand-types` | `{ economicIndexes: [{ value, label, hasSeries, lastMonth: 'AAAA-MM'\|null }], chargeTypes, interestTypes, penaltyTypes: [{ value: 1\|2, label }], riskTypes: [{ value: 1\|2\|3, label }] }`. |
| Adicionar / editar | `POST /matters/{id}/demands` / `PUT /matters/{id}/demands/{did}` | `{ subject` (1–300), `originalValue` (dinheiro), `baseDate` (AAAA-MM-DD), `indexCode?`, `interestType?: 1\|2\|''`, `interestPct?` (string/número, vírgula aceita, até 4 casas, ≤1000), `penaltyType?`, `penaltyPct?`, `risk?: 1\|2\|3\|''`, `provisionPct?` }`. Exige edição do processo. Resposta: `DemandRow`. |
| Excluir | `DELETE /matters/{id}/demands/{did}` (204) | Também em lote (N chamadas). |
| Recalcular correção | `POST /matters/{id}/demands/recalculate` (200) | `{ items, totals, lastCorrectedAt, indexMissing: bool }`. Só exige visibilidade. |

---

## 3. Busca de processos automática (lawsuitSearch → Monitors / SearchApi)

### 3.1 Nova busca `/app/lawsuit-search/new`

Abas: "Pelo número CNJ" (até 40 números separados por vírgula/ponto e vírgula/linha), "Pela OAB" (número + UF + tribunais opcionais, até 40, uma busca por tribunal), "Por tribunal ou fonte" (escolhe grupo e modalidade do catálogo e preenche os campos dinâmicos). Painel lateral de vagas de monitoramento. Os formulários ficam montados para não perder o digitado; após aceitar, leva a `results?tab=individual|batch`.

| Endpoint | Contrato |
|---|---|
| `GET /lawsuit-monitors/catalog` | Exige `records.create`. `{ version, checkedAt, items: [{ id, version, group, groupLabel, segment: NATIONAL\|STATE\|FEDERAL\|LABOR\|SUPERIOR, label, source: COURT\|JUSBR\|STF\|OAB, court, grade: G1\|G2\|TR\|SUP\|null, systems[], fields[], routes?, notices[{code,text,tone}], available, availability{ state: available\|degraded\|unavailable\|disabled, message } }] }`. `fields[]`: `type: 'cnj'` (`accepts?`, `acceptsMessage?`), `'text'` (`pattern`, `patternMessage`, `maxLength`, `inputMode?`, `placeholder?`, `uppercase?`) ou `'select'` (`options[{value,label}]`, `default?`), todos com `required` e campos base (nome/rótulo; **a confirmar** nomes exatos de `fieldBase`). Cache de 60 s. |
| `GET /lawsuit-monitors/quota` (alias `/credits`) | `{ limit, active, suspended, available, used, remaining, provider, sandbox }`. A SPA atualiza a cada 30 s. |
| `POST /lawsuit-monitors` (202) | Cabeçalho opcional `Idempotency-Key` (a SPA envia uma chave por intenção; repetir devolve as mesmas buscas; `409 REQUEST_RESOURCE_REMOVED` se uma foi removida). Corpo por `mode`: `CNJ` `{ cnjNumbers: string \| string[] }`; `OAB_BATCH` `{ oabNumber` (2–8 dígitos + letra opcional), `oabUf, courtIds?: string[≤40] }`; `MODALITY` `{ modalityId, parameters: Record<string,string≤120> }`; `COURT_SELECTION` (legado, não usado pelo web) `{ courtId, searchType: CNJ\|OAB, cnjNumber?, oabNumber?, oabUf? }`. Exige `records.create` e plano. Resposta `{ items: LawsuitMonitor[], creditsUsed: 0, credits }`. |

### 3.2 Monitor de buscas `/app/lawsuit-search/results`

Abas: Consulta processual (`individual` = CNJ + fonte), Consulta por advogado (`batch` = OAB), Em monitoramento (`links` = vínculos de processos monitorados). Filtro de situação (Em andamento, Pausadas, Com resultados, Importadas, Sem resultados, Com falha) e busca por CNJ/OAB (até 40 caracteres). Lista com situação, resultados e ação de abrir. Avisos (toast) quando uma busca termina enquanto a tela está aberta. A SPA consulta a cada 2,5 s enquanto houver busca pendente (sem SSE).

| Ação | Endpoint | Contrato |
|---|---|---|
| Listar | `GET /lawsuit-monitors` | Query `mode=INDIVIDUAL\|BATCH\|LINKS` (ou um modo), `status=PENDING\|PAUSED\|FOUND\|LINKED\|NOT_FOUND\|FAILED`, `q?`, `limit` (1–100, padrão 25), `cursor?` → `{ items: LawsuitSearch[], nextCursor, total }`. |
| `LawsuitSearch` | — | `id` (vínculo: `monitoring:<id>`), `mode: CNJ\|COURT_SELECTION\|OAB_BATCH\|MODALITY\|LINK`, `status: QUEUED\|RUNNING\|PAUSED\|FOUND\|NOT_FOUND\|FAILED\|LINKED`, `pausedAt, canManage` (criador ou coordenador), `canPause, canResume, canRetry?, monitoringStatus?` (vínculos: `SUSPENDED\|PENDING\|QUEUED\|RUNNING\|FAILED\|LINKED`), `sourceLabel, autoImport, autoImportPending, importedCount, importFailedCount, importableCount, resultCount, resultNextCursor, cnjNumber, cnjFormatted, oabNumber, oabUf, court{id,code,name}, matterId, matterTitle, errorMessage, errorCode` (`OAB_RERUN_FAILED`), `lastSyncAt, nextAttemptAt, createdAt, finishedAt, result[]` (só no detalhe). |
| Detalhe (modal) | `GET /lawsuit-monitors/{id}?cursor=&limit=30\|60\|100` | `LawsuitSearch` com `result: [{ resultIndex, cnjNumber, cnjFormatted, title, actionType?, courtCode, courtBranch` (juízo normalizado), `distributedAt?, provenance?, importError?, importedMatterId, importedMatterTitle }]` paginado por `resultNextCursor`. Consulta a cada 2,5 s enquanto pendente. `404` inexistente. |
| Importar um resultado | `POST /lawsuit-monitors/{id}/import` (200) | `{ resultIndex: int≥0, monitor: bool }` → `{ id` (processo), `created, movements, movementsPending, monitoring }`. Erros `409 SEARCH_PAUSED\|SEARCH_PENDING\|SEARCH_STOPPED`, `409 MONITOR_ALREADY_IMPORTED` (`details.matterId`), `422 MONITOR_RESULT_NOT_FOUND`. Busca por CNJ monitora ao importar; OAB/fonte só se `monitor`. |
| Importar selecionados (lote) | `POST /lawsuit-monitors/{id}/import-batch` (202) | `{ all: bool, monitor: bool, resultIndexes: int[≤1000], exclude: int[≤1000] }` (`all` ou ao menos um índice) → `{ jobId, total }`; acompanhar `GET /jobs/{id}`; aviso ao concluir. `422 MONITOR_NOTHING_TO_IMPORT`. |
| Repetir importação automática pendente | `POST /lawsuit-monitors/{id}/retry-auto-import` (202) | (buscas de boas-vindas com `autoImport`). |
| Tentar novamente | `POST /lawsuit-monitors/{id}/retry` (202) | Para vínculos reagenda a coleta. `409 SEARCH_ALREADY_FINISHED\|SEARCH_ALREADY_RETRIED`. |
| Pausar / Retomar | `POST /lawsuit-monitors/{id}/pause` (200) / `/resume` (202) | → `LawsuitSearch`. Só `canManage`. |
| Remover | `DELETE /lawsuit-monitors/{id}` (204) | Só `canManage`; vínculos: `422 MONITORING_SEPARATE` (desligar no processo). |
| Lote na lista | Tentar novamente / Pausar / Retomar / Remover | N chamadas individuais. |

Boas-vindas da OAB (onboarding, mesmo módulo): `GET /lawsuit-monitors/welcome-oab` → `{ search: {...}\|null }`; `POST /lawsuit-monitors/welcome-oab` (202) `{ oabNumber, oabUf }`; `DELETE /lawsuit-monitors/welcome-oab` (204, "não tenho OAB").

Restrições: plano `lawsuitSearch` (todas as escritas e `lookup`; leitura da lista não checa plano — a SPA bloqueia a rota); `records.create` para criar/importar/pausar/repetir; cota `monitoredLawsuits` = vagas por CNJ distinto (processos encerrados liberam a vaga; excedentes ficam `SUSPENDED` e retomam quando houver vaga).

O `SearchApi` restante (`/superadmin/api-buscas/*`) é do Super Admin: fora do app do escritório.

---

## 4. Publicações

### 4.1 Lista `/app/publications`

Abas com contadores (Recebidas, Concluídas, Dispensadas); período; busca; cada item mostra data, diário, processo (ficha, CNJ, título) ou sugestão de processo pelo CNJ, trecho do conteúdo, nº de atividades, botão "Analisar com IA"/"Ver análise da IA". Botões "Importar publicações" e "Configurar publicações". Seleção (exceto na aba Concluídas) com lote: Adicionar atividades (fila de modais), Concluir, Dispensar (confirmação), Restaurar (Dispensadas), "Não é do escritório (excluir)" (confirmação).

| Endpoint | Contrato |
|---|---|
| `GET /publications/counts` | `{ RECEIVED, ASSIGNED, REJECTED, searches }` (inteiros). |
| `GET /publications` | Query `status=RECEIVED\|ASSIGNED\|REJECTED` (padrão RECEIVED), `q?` (conteúdo, diário, CNJ ≥4 dígitos), `period=all\|7d\|30d\|90d\|365d`, `limit` (1–100, padrão 20), `cursor?` → `{ items: Publication[], nextCursor, total }`, ordem `publishedAt` desc. |
| `Publication` | `id, tenantId, searchId, source` (`DJEN`, `IMPORT`...), `publishedAt` (instante), `journal, content` (texto), `cnjNumber, cnjFormatted, status, matterId` (null se o processo não for visível), `matter: { id, recordNumber, label, sublabel }\|null`, `matterSuggestion` (mesmo formato, pelo CNJ, quando sem vínculo), `treatedById, treatedByName, treatedAt, activitiesCount, hasAiAnalysis, createdAt`. |
| Lote | `POST /publications/{id}/complete\|discard\|restore\|exclude` por item. |

### 4.2 Página da publicação `/app/publications/:id`

Mostra dados (data, diário, número com copiar, pesquisa que capturou), texto, card do processo (vincular/trocar), card de atividades (sugestões pelo texto + atividades criadas), análise com IA, navegação anterior/próxima na lista de origem ("3 de 120").

| Ação | Endpoint | Contrato |
|---|---|---|
| Carregar | `GET /publications/{id}` | `Publication + { search: { id, name, oabNumber, oabUf }\|null, activities: [{ id, type, title, status, dueDate, startAt, allDay, responsibleName }] }` (≤50, só visíveis). `404` também para excluídas. |
| Anterior/próxima | `GET /publications/{id}/neighbors?status=&q=&period=` | `{ previousId, nextId, position: int\|null, total }`. |
| Sugestões de atividade | `GET /publications/{id}/suggestions` | `{ suggestions: [{ type: TASK\|EVENT\|DEADLINE\|HEARING, title, dueDate?, startAt?, reason? }] }` (regras sobre o texto, feriados e suspensões). |
| Vincular a processo (sem concluir) | `POST /publications/{id}/link` (200) `{ matterId }` | `PublicationDetail`. `409 PUBLICATION_ALREADY_ASSIGNED`, `422 matterId`. |
| Concluir no processo (modal) | `POST /publications/{id}/assign` (200) | `{ matterId, createActivities: [{ type, title (≤500), dueDate?: AAAA-MM-DD, startAt?: ISO com offset, responsibleId }] (≤20), workflowId? }`. DEADLINE exige `dueDate`; HEARING/EVENT exigem `startAt`. Cria atividades, aplica workflow (exige plano `workflows`), grava andamento `source=PUBLICATION` no processo. Resposta `Publication + { createdActivities: [{ id, type, title, dueDate, startAt, responsibleId }] }`. Erros `409 PUBLICATION_ALREADY_ASSIGNED`, `403` tipo de atividade não permitido ao perfil, `422 matterId\|createActivities\|workflowId`. |
| Concluir (sem modal) | `POST /publications/{id}/complete` (200) | Se houver processo vinculado visível, equivale a `assign` sem atividades; senão só marca concluída. → `Publication`. |
| Dispensar | `POST /publications/{id}/discard` (200) | → `Publication`; `409` se concluída. |
| Restaurar | `POST /publications/{id}/restore` (200) | → `Publication`; `422 PUBLICATION_NOT_REJECTED`. |
| Não é do escritório | `POST /publications/{id}/exclude` (200) | Apaga o conteúdo e some de tudo → `{ id, excluded: true }`; `409` se concluída. |
| Adicionar atividade avulsa | módulo Activities (`POST /activities` com `sourcePublicationId`) | — |
| Workflows no modal | `GET /workflows` (só com plano `workflows`) | ver 5. |
| IA | módulo AiAnalysis (`kind=PUBLICATION`) | com `features.aiAnalysis`. |

### 4.3 Importação manual (modal)

Arquivo `.csv`/`.json` ou texto colado. CSV com cabeçalho `data;diario;conteudo;cnj` (separador `;` ou `,`); JSON = lista ou `{ items }`.

`POST /publications/import` → corpo `{ items?: [{ publishedAt` (AAAA-MM-DD, ISO com offset ou DD/MM/AAAA), `journal?` (≤200), `content` (10–50.000), `cnjNumber? }] (≤500), csv?: string (≤5 MB), searchId? }` (um dos dois). Resposta `{ imported, rejected, errors: [{ line, message }], rejectedItems: [] }`; `422 IMPORT_INVALID` (`details.errors`) se nada válido; `422 csv` vazio/acima de 500.

### 4.4 Configurações `/app/publications/settings`

Lista de nomes pesquisados com uso do limite (`used`/`limit`), provedor, última captura e falha. Criar/editar (modal), excluir (também em lote).

| Endpoint | Contrato |
|---|---|
| `GET /publication-searches` | `{ items: PublicationSearch[], limit, used, provider: { name, automatic } }`. `PublicationSearch = { id, kind: 'DIARIO', personKind: PF\|PJ, name, homonymRisk, oabNumber, oabUf, cpf, scope: ALL\|ONE_STATE\|MANY_STATES, states[], recipientIds[], isActive, activeFrom, createdAt, lastSyncAt?, lastError?, lastErrorAt? }`. |
| `POST /publication-searches` / `PUT /publication-searches/{id}` | `{ kind?, personKind (padrão PF), name (3–200), homonymRisk: bool (obrigatório), oabNumber?` (PF: obrigatório), `oabUf?` (PF: obrigatório), `cpf?` (válido), `scope`, `states` (ONE_STATE: 1; MANY_STATES: ≥2), `recipientIds` (≥1, membros ativos), `isActive` (padrão true) }` → `PublicationSearch`. Ativar além do limite: `402 PLAN_LIMIT_REACHED` (`details { limit:'publicationNames', used, max, remaining }`). |
| `DELETE /publication-searches/{id}` (204) | `404` inexistente. |

Restrições: tudo em Publicações exige `publications.access` (COLLABORATOR fica fora) e plano `publications`. Não há restrição por admin nas configurações (qualquer perfil com acesso).

---

## 5. Workflows (modelos de atividades)

Lista com título, descrição, nº de atividades; editor com título (≤116), descrição (≤256), lista de etapas (tipo, título ≤500, somar/subtrair N dias úteis/corridos a partir da data da atividade ou da criação, prioridade 0–3, responsável: criador / responsável pela atividade / pessoa específica), simulação de datas e "Criar outra".

| Ação | Endpoint | Contrato |
|---|---|---|
| Listar | `GET /workflows` | Array (sem paginação): `[{ id, title, description, createdAt, stepCount, steps: Step[] }]`, ordem por título. Qualquer perfil (plano `workflows`). |
| Abrir | `GET /workflows/{id}` | `Workflow + { steps: Step[] }`. `Step = { id, position, type, title, sign: 1\|-1, days, businessDays, baseDate: ACTIVITY_DATE\|CREATION_DATE, priority, responsibleMode: CREATOR\|ACTIVITY_RESPONSIBLE\|SPECIFIC_USER, responsibleUserId }`. |
| Criar / salvar | `POST /workflows` / `PUT /workflows/{id}` | `admin.access`. `{ title, description?, steps: [{ id?, type (padrão TASK), title, sign, days (0–3650), businessDays, baseDate, priority, responsibleMode, responsibleUserId? }] (≤100) }`. SPECIFIC_USER exige `responsibleUserId` (membro do escritório). |
| Excluir | `DELETE /workflows/{id}` (204) | `admin.access`; lote = N chamadas. |
| Simular (rascunho) | `POST /workflows/preview` (200) | `{ baseDate?: AAAA-MM-DD, steps: [{ sign, days, businessDays, baseDate }] }` → `{ baseDate, dates: string[] }` (considera feriados). |
| Simular salvo | `POST /workflows/{id}/preview` (200) | `{ baseDate? }` → `{ baseDate, steps: Step & { date } }` (não usado pelo web). |
| Aplicar | Na conclusão da publicação (`workflowId`) e em `POST /activities/{id}/apply-workflow` `{ workflowId }` (módulo Activities; **sem chamada no web atual**). | — |

Na SPA, quem não é admin vê a lista sem ações e sem abrir o editor.

---

## 6. RGPS (relação com processos)

O módulo `Rgps` (cálculos previdenciários) não aparece nas telas de processo. Os cálculos guardam `matterId`/`contactId` opcionais e `GET /rgps-calculations` aceita filtro `matterId`; a visibilidade segue a do processo. Inventário completo fica com Cálculos.

---

## 7. Restrições consolidadas

| Regra | Onde |
|---|---|
| Visibilidade do processo | `PUBLIC` todos; `PRIVATE` criador, responsável (ou membro da equipe responsável); `TEAM` também membros de `teamId`. Coordenador admin vê tudo. Fora disso: `404`. |
| Editar processo (`canEdit`) | Coordenador; COLLABORATOR só o que criou; demais: criador, responsável ou membro da equipe responsável. Vale para editar, encerrar, importante, monitorar, apensar, valores, recursos. |
| Excluir processo (`canDelete`) | Coordenador ou criador. |
| Andamento manual | Editar: `canEditRecord` sobre o andamento (criador/responsável); excluir: editar ou ser criador; automáticos não mudam. Compartilhar com cliente exige editar o processo. |
| Atividades a partir do processo/publicação | COLLABORATOR não cria Prazo/Audiência. |
| Publicações | `publications.access` + plano `publications`. |
| Busca automática | plano `lawsuitSearch` + `records.create`; gerenciar busca = criador ou coordenador. |
| Workflows | plano `workflows`; escrita só admin. |
| Honorários/despesas no processo | `honoraries.access` + plano `billing`. |
| IA | `features.aiAnalysis`; processo em segredo de justiça desliga a análise. |
| Cotas | `monitoredLawsuits` (vagas por CNJ distinto; `402` ao vincular manualmente, silencioso em importação/instância automática); `publicationNames` (nomes ativos; `402`). |
| Somente leitura | Todas as escritas `403 TENANT_READ_ONLY`; exceção: voto em sugestão de audiência. |

## 8. Tempo real (SSE)

| Item | Detalhe |
|---|---|
| Canal | `GET /api/v1/events/stream` (EventSource com cookie), um por usuário/escritório; heartbeat a cada 25 s. |
| Eventos | `ready`, `alert.created` (`payload { id, category, title, link, matterId? }`), `alert.read`, `alert.updated` (`{ movementId }` no voto de sugestão). |
| Uso nestes módulos | `alert.created` com `matterId` (novo andamento capturado) invalida as consultas de processos e andamentos. Busca concluída, importação em lote, novos processos pela OAB e processo excluído chegam como alerta (`category LAWSUIT`/`MOVEMENT`) com `link` para as telas da seção 1. |
| Sem SSE | Monitor de buscas e modal do resultado usam polling (2,5 s pendente; atividade do menu 5 s/60 s; vagas 30 s); jobs em lote por `GET /jobs/{id}` (1,2 s). |

## 9. Observações para iOS

1. Use `GET /matters/{id}/overview` como carga única do detalhe; as abas paginam à parte (`/movements`, `/activities`, `/documents`, `/honoraries`, `/expenses`).
2. A edição é PUT completo com `If-Match: version`: replique `mergeMatterEdit` (manter campos fora do grupo, `contactName/roleName` nulos nas partes existentes) e trate `409 VERSION_CONFLICT` recarregando. Os endpoints de partes avulsas (`/parties`) são alternativa mais simples para uma tela de partes.
3. Filtros da lista vão no corpo de `POST /matters/search` (não em query). Ordenação `updatedAt` é ignorada pelo backend.
4. `contentHtml` de andamentos e o editor de andamento manual são HTML (rich text): o iOS precisa renderizar HTML sanitizado e produzir HTML simples (`<p>`, `<strong>`...). O texto de publicações é texto puro.
5. Deep link de notificação `tab=events&movementId=`: chamar `/position`, calcular a página (`floor(position/pageSize)`) e destacar. Push (APNs) traz `matterId` no escopo (`PushService`).
6. `Movement.source` pode ser `PUBLICATION` (gravado ao concluir publicação), embora o tipo do web só preveja `MANUAL|AUTOMATIC` e o filtro só aceite `MANUAL|AUTOMATIC|ALL`: tratar como automático/não editável.
7. Datas puras chegam como `...T00:00:00.000Z`: nunca converter para o fuso local (cortar os 10 primeiros caracteres). Instantes em UTC devem ser exibidos em America/Sao_Paulo.
8. Dinheiro como string sem zeros à direita: usar `Decimal`, nunca `Double`.
9. Ações em lote do web são, em parte, N chamadas individuais (andamentos, documentos, valores, publicações, buscas, workflows); só processos (`/matters/bulk`, ≤500 por job) e importação de resultados (`import-batch`) são jobs no servidor.
10. `POST /lawsuit-monitors` aceita `Idempotency-Key`: gerar uma chave por toque em "Buscar" para evitar duplicatas em rede ruim.
11. O catálogo da busca por fonte é dinâmico (campos `cnj`/`text`/`select` com regex): montar o formulário a partir dele.
12. Cotas de monitoramento: mostrar `GET /lawsuit-monitors/quota` antes de vincular e tratar `402` com `details` (limit/active/suspended/available); `monitorStatus=SUSPENDED` não é erro.
13. Relatórios (XLSX/PDF) chegam como arquivo binário: abrir com Quick Look / compartilhar.
14. Rotas gated por plano devem consultar `me.features` e esconder a entrada no menu; o servidor responde `403 FEATURE_DISABLED`.
