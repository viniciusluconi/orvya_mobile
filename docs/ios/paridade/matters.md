# Paridade iOS — Processos (módulo `matters`)

Fontes conferidas: `frontend/apps/web/src/modules/matters/*`, `backend/app/Modules/Matters/{routes.php,MattersController,MattersService,MatterOverviewService,MovementsService,DemandsService,Schemas}.php`, rotas de sugestões de audiência (`Alerts`), jobs (`Health/JobsController`) e os endpoints de Atividades, Documentos, Atendimentos e Honorários/Despesas chamados de dentro do processo.

Código iOS: camada de dados em `ios/OrvyaKit/Sources/OrvyaKit/{Models/Matters*.swift, Services/Matters*.swift}`; telas em `ios/Orvya/Features/Matters/`. Testes: `OrvyaKitTests/MattersDecodingTests.swift` (unidade), `OrvyaIntegrationTests/MattersIntegrationTests.swift` (integração), `OrvyaUITests/MattersFlowTests.swift` (interface). Nenhuma linha está "verificado": a situação muda depois da execução no CI.

Legenda das colunas de teste: **U** = `MattersDecodingTests` (unidade, roda no Linux), **I** = `MattersIntegrationTests` (CI), **UI** = `MattersFlowTests` (CI). Perfil/plano: "todos" = qualquer perfil do escritório; "editar" = `permissions.canEdit` do processo (coordenador; colaborador só o que criou; demais criador, responsável ou equipe responsável); "excluir" = coordenador ou criador; "leitura" = escrita escondida em modo somente leitura.

## Lista de processos (`/app/matters`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lista com número/ficha, partes, classe/assunto, juízo e último andamento | todos | Aba Processos; cada linha só com as partes em negrito, o número (com o ícone de monitoramento), a classe e o juízo | `POST /matters/search` | `MattersListView`, `MatterListRow`, `MattersService.search` | U `testDecodesSearchPageWithGrandTotal`, I `testCreateReadEditActionsAndDelete`, UI `testListSearchAndFilters` | — | adaptado: assunto, clientes e último andamento ficam no detalhe (decisão do dono do produto, 29/11/2026) |
| Ícone do vínculo com o tribunal (ativo, com problema, desligado) | todos | Ícone de Wi-Fi na linha e no detalhe | `isMonitored`/`monitorStatus` | `MatterMonitorIcon`, `MatterLabels.monitorState` | U `testDecodesSearchPageWithGrandTotal` | — | implementado |
| Copiar o número do processo na linha | todos | Menu de contexto › Copiar número | — | `MattersListContent.row` | — | — | implementado |
| Pesquisa (título, ficha, CNJ, classe, juízo, assunto, pasta, partes) com espera de 350 ms | todos | Campo de busca da barra | `q` no corpo de `/matters/search` | `MattersListModel.query` | I `testCreateReadEditActionsAndDelete`, UI `testListSearchAndFilters` | — | implementado |
| Filtro Situação (Ativos padrão, Encerrados, Todos) | todos | Filtros › Situação | `status` | `MatterFiltersSheet` | I `testCreateReadEditActionsAndDelete`, UI `testListSearchAndFilters` | — | implementado |
| Filtro Tipo (Judicial/Extrajudicial) e "Processos importantes" | todos | Filtros › Tipo | `type`, `important` | `MatterFiltersSheet` | U `testFiltersCountAndJson` | — | implementado |
| Filtro Período por tipo (último andamento, sem movimento, cadastrados, distribuídos, encerrados) com Hoje/7/30/60/90 dias ou intervalo | todos | Filtros › Período | `lastMovement {kind, from, to}` | `MatterFiltersSheet.apply` | U `testFiltersCountAndJson` | — | implementado |
| Filtro Pessoas: Responsável, Cliente ou Equipe | todos | Filtros › Pessoas | `responsibleIds`, `clientIds`, `teamId` | `MatterFiltersSheet` (`MatterMemberField`, `MatterSuggestField`) | — | — | implementado |
| Filtro Vínculo com o tribunal (vinculados, não vinculados, com falha) | todos | Filtros › Vínculo | `monitorStatus[]` | `MatterFiltersSheet` | U `testFiltersCountAndJson` | — | implementado |
| Filtro Grau do processo | todos | Filtros › Grau | `instances[]` | `MatterFiltersSheet` | — | — | implementado |
| Etiquetas dos filtros em vigor com remoção individual e contador no botão | todos | Faixa de etiquetas no topo da lista; ícone de filtros preenchido com a contagem | — | `MattersListContent.chips`, `MatterFilters.activeCount` | U `testFiltersCountAndJson`, UI `testListSearchAndFilters` | — | implementado |
| Contagem "N de M processos" com busca/filtro | todos | Linha de contagem no topo | `total`, `grandTotal` | `MattersListModel.grandTotal` | U `testDecodesSearchPageWithGrandTotal` | — | implementado |
| Ordenação por processo, cadastro, distribuição e último andamento (asc/desc) | todos | — | `sort` (`campo:dir`) | `MatterSort` | U `testUpdateSendsIfMatchAndSearchBody` | — | fora do iOS: o botão "…" da lista de processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Paginação | todos | Rolagem infinita (cursor, 30 por página) e puxar para atualizar | `cursor`, `limit` | `PagedLoader` | U `testDecodesSearchPageWithGrandTotal` | — | adaptado: páginas numeradas do web viram rolagem contínua por cursor, padrão do app |
| Estado vazio do módulo ("Gerencie e organize seus processos") com "Adicionar processo" | todos | Tela vazia com botão | `grandTotal = 0` | `MattersListContent.content` | — | — | implementado |
| Adicionar › Processo | todos, leitura | Botão + › Processo | `POST /matters` | `MatterFormView(.create)` | I `testCreateReadEditActionsAndDelete`, UI `testCreateOpenAddMovementAndDeleteMatter` | — | implementado |
| Adicionar › Busca de processos automática | plano `lawsuitSearch` | Botão + › Busca de processos automática (abre o módulo) | rota `lawsuitSearch` | `router.push(.module("lawsuitSearch"))` | — | — | implementado |
| Seleção e "selecionar todos os resultados" | todos, leitura | Botão Selecionar à esquerda do topo; barra inferior "Todos (N)" | `/matters/search` percorrido (`limit` 200) | `MattersService.allIds` | I `testAttachmentsAndBulkJob` | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Lote: Alterar clientes | editar (reaplicado por item) | Seleção › Ações › Alterar clientes | `POST /matters/bulk` `CHANGE_CLIENT` + `GET /jobs/{id}` | `MattersBulkParamsSheet`, `MattersListModel.runBulk` | U `testRunBulkPollsJobsAndCollectsFailures` | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Lote: Alterar responsáveis | editar | Seleção › Ações | `CHANGE_RESPONSIBLE` | idem | U `testRunBulkPollsJobsAndCollectsFailures`, I `testAttachmentsAndBulkJob` (422 sem responsável) | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Lote: Marcar/Remover importante | editar | Seleção › Ações | `MARK_IMPORTANT`/`UNMARK_IMPORTANT` | idem | I `testAttachmentsAndBulkJob` | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Lote: Encerrar (com confirmação) e Ativar | editar | Seleção › Ações › Encerrar/Ativar | `CLOSE`/`ACTIVATE` | `MattersBulkAskAction.close` | I `testCollaboratorCanReadButNotChangeOthersMatter` | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Lote: Vincular ao tribunal (confirmação das vagas) e Desvincular | editar, plano | Seleção › Ações | `CREATE_MONITORS`/`UNLINK` | `MattersBulkAskAction.monitor` | — | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Lote: Excluir (confirmação forte) | excluir | Seleção › Ações › Excluir | `DELETE` | `MattersBulkAskAction.delete` | — | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Lote em blocos de 500, progresso e falhas permanecem selecionadas | — | Barra de progresso; toast com o resumo; seleção mantém as falhas | `POST /matters/bulk` (202) + `GET /jobs/{id}` a cada 1,2 s | `MattersService.runBulk` | U `testRunBulkPollsJobsAndCollectsFailures`, I `testCollaboratorCanReadButNotChangeOthersMatter` | — | fora do iOS: o Selecionar do topo de Processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Ações rápidas por linha (marcar importante, encerrar/ativar, excluir) | editar/excluir | Deslizar (Importante para a direita, Encerrar/Ativar para a esquerda, um de cada lado desde 30/11/2026) e menu de contexto | `PATCH important`, `POST close/reopen`, `DELETE /matters/{id}` | `MattersListContent.row` | — | — | adaptado: o web só faz em lote ou no detalhe; no iPhone também por deslizar/menu de contexto |
| Exportar planilha da lista (Relatórios) | todos | — | `GET /matters/export?filters=&sort=` | `MattersService.exportList` + Quick Look | U `testMovementsQueryAndExportFilters`, I `testAttachmentsAndBulkJob` | — | fora do iOS: o botão "…" da lista de processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Imprimir lista, fichas e resumo (Relatórios) | todos | — | `GET /matters/print?kind=` | `MattersService.printList` | — | — | fora do iOS: o botão "…" da lista de processos saiu a pedido do dono do produto (30/11/2026); segue no web |
| Andamentos globais (`/app/matters/history`) | todos | — | `GET /movements` | `MattersHistoryView` | I `testMovementsPositionAndGlobalList` | — | fora do iOS: o botão "…" da lista de processos saiu a pedido do dono do produto (30/11/2026); segue no web |

## Cadastro e edição

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Tipo do processo (Judicial/Extrajudicial; confirmação ao virar extrajudicial na edição) | todos/editar | Seletor segmentado | `type` | `MatterFormView.processSection` | U `testCaseClearsJudicialFields`, UI `testCreateOpenAddMovementAndDeleteMatter` | — | implementado |
| Número CNJ com máscara e validação do dígito | todos | Campo com máscara | `cnjNumber` (dígitos) | `MatterCNJ.mask/isValid` | U `testCnjValidationAndMask` | — | implementado |
| "Buscar dados" no tribunal (preenche capa e partes) | plano `lawsuitSearch`, leitura | Botão "Buscar dados" no cadastro | `POST /matters/lookup` | `MatterFormView.lookup`, `MatterLookupResult.mergedParties` | U `testDecodesLookupJobAndQuota`, I `testLookupByNumberRespectsPlanAndSource` | — | implementado |
| Instância, distribuído em, tribunal, juízo, classe (cria nova), link no tribunal | todos | Campos do cadastro | `instance`, `distributedAt`, `courtId`, `courtDivision`, `actionType`, `tribunalUrl` | `MatterFormView` (`MatterSuggestField` com `/suggest?type=court/action-type`) | U `testMatterInputSendsNullsAndDerivedTitle` | — | implementado |
| Valor da causa e da condenação | todos | Campos em reais | `claimValue`, `convictionValue` (decimal em texto) | `MatterMoneyField` | U `testMatterInputSendsNullsAndDerivedTitle` | — | implementado |
| Partes por polo: contato existente ou nome novo, qualificação existente ou nova, cliente, mover de polo, remover, adicionar ao polo, terceiros vindos da busca | todos | Seções Polo ativo/passivo/Terceiros | `parties[]` (`contactId`/`contactName`, `roleId`/`roleName`, `pole`, `isClient`) | `MatterPartyEditor`, `MatterSuggestField(creatable)` | U `testMatterInputSendsNullsAndDerivedTitle`, UI `testCreateOpenAddMovementAndDeleteMatter` | — | implementado |
| Qualificação oposta automática (Autor → Réu) | todos | Ao escolher a qualificação | `/suggest?type=stakeholder-role` | `MatterFormView.fillOpposite`, `MatterPoles.oppositeRole` | U `testPolesAndOpposites` | — | implementado |
| Título derivado das partes ("A e Outro x B") | todos | Rodapé do polo passivo mostra o título | `title` | `MatterTitle.make` | U `testTitleFromPoles` | — | implementado |
| Assunto/Descrição e observações | todos | Seção Assunto e observações | `subject`, `notes` | `MatterFormView.notesSection` | I `testCreateReadEditActionsAndDelete` | — | implementado |
| Responsável usuário ou equipe | todos | Campo Responsável (`/suggest?type=responsible`) | `responsibleId`/`responsibleTeamId` | `MatterFormView.accessSection` | — | — | implementado |
| Acesso (todos, privado, equipe) e equipe | todos | Seletor Acesso + Equipe | `visibility`, `teamId` | idem | I `testPrivateMatterIsHiddenFromCollaborator` | — | implementado |
| Segredo de justiça (aviso de IA desligada) | todos | Chave na seção de acesso | `judicialSecrecy` | idem | — | — | implementado |
| Validações do cliente (cliente obrigatório, qualificação do cliente, envolvido, responsável, equipe, CNJ, link) e erros de campo do servidor | — | Mensagens sob os campos | `422 VALIDATION_ERROR` (`parties[i].campo`) | `MatterFormView.validate`, `ActionRunner.message(for:)` | — | — | implementado |
| Edição por grupo (dados processuais, partes, responsável e acesso, valores cadastrais, assunto e observações) com PUT completo | editar, leitura | Lápis de cada seção da visão geral / Mais ações › Editar | `PUT /matters/{id}` + `If-Match` | `MatterEditGroup.merge`, `MatterFormView(.edit)` | U `testEditGroupMergeKeepsOtherFields`, I `testCreateReadEditActionsAndDelete` | — | implementado |
| Conflito de versão (409) | editar | Aviso e releitura do processo; a próxima gravação mescla sobre a versão atual | `409 VERSION_CONFLICT` | `MatterFormView.save` | U `testVersionConflictSurfacesCode`, I `testCreateReadEditActionsAndDelete` | — | implementado |
| Pré-preenchimento pelo contato (`?clientId`) e "Transformar em processo" (`?fromConsultation`) | todos | `MatterFormView(mode: .create(MatterFormPrefill(clientId:/fromConsultationId:)))`, disponível para as telas de Contatos e Atendimentos | `GET /contacts/{id}`, `POST /consultations/{id}/convert` | `MatterFormView.prefill` | — | — | implementado |
| Número vindo da publicação (`?cnj`) e retorno (`returnTo`) | publicações | `MatterFormPrefill(cnj:)`; ao salvar abre o processo | — | `MatterFormView.init` | — | — | adaptado: no app a navegação volta pela pilha; o vínculo da publicação é feito pelo servidor ao salvar |
| Atalho `?edit=1` (abrir a gaveta de edição) | editar | Mais ações › Editar | — | — | — | — | adaptado: links com `edit=1` abrem o detalhe; a edição fica a um toque no menu |

## Detalhe do processo (`/app/matters/:id`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Carga única do detalhe (visão geral) | visibilidade | Abrir o processo | `GET /matters/{id}/overview` | `MatterDetailView`, `MattersService.overview` | U `testDecodesOverview`, I `testCreateReadEditActionsAndDelete` | — | implementado |
| "Processo não encontrado" (inexistente, excluído, sem acesso, outro escritório) | — | Tela própria | `404`/`403` | `MatterDetailContent.body` | I `testOtherOfficeGetsNotFoundEverywhere`, `testPrivateMatterIsHiddenFromCollaborator` | — | implementado |
| Cabeçalho: título, Ativo/Encerrado, Importante, CNJ com copiar, link do tribunal, tribunal, vínculo, classe, ficha, cliente principal | todos | Topo da visão geral | `MatterDetail` | `MatterOverviewTab.headerSection` | U `testDecodesMatterDetail` | — | implementado |
| Abas com contadores (andamentos, atividades em aberto, documentos) e `tab=` dos links (`summary`/`history` legados) | todos | Barra de abas horizontal | `?tab=` | `MatterTab(param:)`, `MatterDetailContent.tabBar` | UI `testOpenExistingMatterTabs` | — | implementado |
| Mais ações › Marcar/Desmarcar importante | editar, leitura | Menu ⋯ | `PATCH /matters/{id}/important` | `MatterDetailContent.toggleImportant` | I `testCreateReadEditActionsAndDelete` | — | implementado |
| Mais ações › Encerrar (confirmação) / Ativar | editar, leitura | Menu ⋯ | `POST /matters/{id}/close`, `/reopen` | `MatterDetailContent.perform(.close)` | I `testCreateReadEditActionsAndDelete` | — | implementado |
| Mais ações › Vincular ao tribunal / Tentar novamente (vagas, suspenso, falha) | editar, plano, leitura | Menu ⋯ com confirmação das vagas | `POST /matters/{id}/monitor` (`quota`, `402`) | `MatterDetailContent.perform(.link)` | U `testDecodesLookupJobAndQuota` | — | implementado |
| Mais ações › Desvincular do tribunal | editar, leitura | Menu ⋯ com confirmação | `DELETE /matters/{id}/monitor` | `perform(.unlink)` | — | — | implementado |
| Mais ações › Alterar instância atual | editar (judicial) | Menu ⋯ › folha | `PATCH /matters/{id}/current-instance` | `MatterCurrentInstanceSheet` | I `testCreateReadEditActionsAndDelete` | — | implementado |
| Mais ações › Apensar outro processo a este / este a outro / Desapensar | editar | Menu ⋯ › folha com busca de processo | `POST attach`, `POST attach-to`, `DELETE attach` | `MatterAttachSheet`, `MatterDetailContent.detach` | I `testAttachmentsAndBulkJob` | — | implementado |
| Mais ações › Excluir (confirmação forte; bloqueio por lançamento financeiro) | excluir, leitura | Menu ⋯ › Excluir | `DELETE /matters/{id}` (`409 MATTER_HAS_FINANCIAL_ENTRIES`) | `perform(.delete)` | I `testCreateReadEditActionsAndDelete`, UI `testCreateOpenAddMovementAndDeleteMatter` | — | implementado |
| Relatório do processo (PDF) | todos | Menu ⋯ › Relatório do processo | `GET /matters/{id}/report` | `MatterDetailContent.download(.report)` | — | — | implementado |
| Exportar partes (XLSX) | todos | Menu ⋯ › Exportar partes | `GET /matters/{id}/parties/export` | `download(.parties)` | I `testDemandsCrudRecalculateAndExport` | — | implementado |
| Adicionar › Prazo, Audiência, Tarefa, Evento (colaborador não cria prazo/audiência) | perfil, leitura | Botão + do processo | `POST /activities` (`titleItemId`, `taskListId`) | `MatterActivityFormView` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter`, `testCollaboratorCanReadButNotChangeOthersMatter` | — | implementado |
| Adicionar › Atendimento | todos, leitura | Botão + › Atendimento | `POST /consultations` | `MatterConsultationFormView` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Adicionar › Documento | todos, leitura | Botão + › Documento | `POST /documents` (multipart) | `MatterUploadFormView` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Gerar documento (modelo do escritório) | todos, leitura | Botão + › Gerar documento | `GET /document-templates`, `GET /document-templates/capabilities`, `POST /documents/generated`, `GET /documents/{id}/download` | `MatterGenerateDocumentView` | U `testDecodesLinkedRows` | — | adaptado: título calculado pelo nome do arquivo do modelo (o servidor resolve as variáveis); a edição do HTML antes de gerar fica no módulo Documentos |
| Adicionar › Recurso / Desdobramento ("Buscar no tribunal" ou manual, monitorar ou não) | editar (judicial), leitura | Botão + › Recurso/Desdobramento | `GET/POST /matters/{id}/instances` | `MatterInstanceFormView` | I `testCreateReadEditActionsAndDelete` | — | implementado |

## Visão geral (`tab=data`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Alerta de atividades atrasadas com "Ver atividades atrasadas" | todos | Faixa vermelha que abre a aba Atividades em "Vencidas" | `nextActivities.overdue` | `MatterOverviewTab.overdueSection` | U `testDecodesOverview` | — | implementado |
| Próximas atividades (quando, Vencida/Hoje/Amanhã/Em N dias, responsável), "Ver todas" e adicionar | todos | — | `nextActivities.items` | `MatterOverviewTab.upcomingSection` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | fora do iOS: o bloco saiu da visão geral a pedido do dono do produto (30/11/2026); as atividades seguem na aba Atividades |
| Dados processuais (número, classe, tribunal, juízo, instância, segredo, distribuição com tempo decorrido, tipo, ficha, valor da causa, link, criado em/por, atendimento de origem) | todos | Seção Dados processuais | `MatterDetail` | `MatterOverviewTab.dataSection`, `MatterElapsed` | U `testElapsedAndPercent` | — | implementado |
| Partes e envolvidos por polo e qualificação, CPF/CNPJ, cliente principal, "Ver todas as partes" | todos | Seção Partes | `GET /contacts?ids=&limit=200` | `MatterOverviewTab.partiesSection` | U `testDecodesLinkedRows`, I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Últimos andamentos (5) com "Ver todos", adicionar e criar atividade | todos | Seção Últimos andamentos | `movements.items` | `MatterMovementRow` | U `testDecodesOverview` | — | implementado |
| Assunto e observações / Descrição | todos | Seção própria com lápis | — | `MatterOverviewTab.notesSection` | — | — | implementado |
| Responsável e acesso | todos | Seção própria com lápis | — | `MatterOverviewTab.accessSection` | — | — | implementado |
| Resumo com IA e Ferramentas de IA (minuta, jurisprudência) | plano `aiAnalysis`, sem segredo de justiça | Seção Análise com IA abre o módulo Análise com IA | módulo AiAnalysis | `MatterOverviewTab.aiSection` | — | — | adaptado: as análises do processo (`POST /ai-analyses` `MATTER_SUMMARY`/`DRAFT`/`CASE_LAW`) pertencem ao grupo de IA; o processo leva até o módulo |
| Processos relacionados: principal, apensos, recursos/desdobramentos com ativar/desativar monitoramento | todos/editar | Seção Processos relacionados | `POST/DELETE /matters/{id}/instances/{iid}/monitor` | `MatterOverviewTab.relatedSection` | U `testDecodesOverview` | — | implementado |
| Atendimentos do processo com adicionar | todos | Seção Atendimentos (20 mais recentes + "Ver todos") | `GET /consultations?matterId=` | `MatterOverviewTab.consultationsSection` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | adaptado: lista paginada do web vira os 20 mais recentes e o atalho para o módulo |
| Banner de honorário (dispensar) | `honoraries.access` + `billing` | — | `PATCH /matters/{id}/honorary-banner` | `MattersService.setHonoraryBanner` | — | — | fora do iOS: o web atual não exibe o banner (o endpoint existe e está no serviço) |

## Andamentos (`tab=events`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lista do mais recente ao mais antigo com data, movimento (nome, complemento), "Movimentado por", Registro manual, Compartilhado, instância | todos | Aba Andamentos | `GET /matters/{id}/movements` | `MatterMovementsTab`, `MatterMovementRow`, `MatterMovementText` | U `testDecodesMovementAndParsesCourtText`, I `testMovementsPositionAndGlobalList` | — | implementado |
| Selo por tipo (Audiência, Intimação, Prazo, Decisão) | todos | Selo antes do nome do movimento | — | `MatterMovementKind.classify` | U `testMovementParsingAndKinds` | — | implementado |
| "Ler mais" em textos longos | todos | Botão Ler mais/Ler menos | — | `MatterExpandableText` | — | — | implementado |
| Filtro de instância (todas, principal, cada recurso) | todos | Seletor Instância | `instanceId` (`ROOT`) | `MatterMovementsTab` | U `testMovementsQueryAndExportFilters`, I `testMovementsPositionAndGlobalList` | — | implementado |
| Realce do andamento vindo da notificação (`movementId`) | todos | Link/push abre a aba, carrega até a posição e destaca | `GET /matters/{id}/movements/{mid}/position` | `MatterMovementsTab.reload` | I `testMovementsPositionAndGlobalList` | — | implementado |
| Adicionar andamento manual (texto, responsável, data, hora, compartilhar com o cliente) | todos; compartilhar exige editar | Aba Andamentos › + | `POST /matters/{id}/movements` | `MatterMovementFormView` | I `testMovementsPositionAndGlobalList`, `testCollaboratorCanReadButNotChangeOthersMatter`, UI `testCreateOpenAddMovementAndDeleteMatter` | — | implementado |
| Editar andamento manual | `permissions.canEdit` | Deslizar/menu › Editar | `PUT /matters/{id}/movements/{mid}` | `MatterMovementFormView(movement:)` | I `testMovementsPositionAndGlobalList` | — | adaptado: editor de texto simples (parágrafos e quebras); a formatação rica gravada pelo web é avisada e vira texto simples ao salvar pelo app |
| Excluir andamento manual (confirmação) | `permissions.canDelete` | Deslizar/menu › Excluir | `DELETE /matters/{id}/movements/{mid}` | `MatterMovementRow.delete` | I `testMovementsPositionAndGlobalList` | — | implementado |
| Criar prazo, audiência ou tarefa a partir do andamento | perfil | Menu de contexto do andamento | `POST /activities` com `sourceMovementId` | `MatterActivityFormView(movementId:)` | — | — | implementado |
| Audiências criadas a partir do andamento | todos | Links abaixo do andamento | `linkedActivities` | `MatterMovementRow` | U `testDecodesMovementAndParsesCourtText` | — | implementado |
| Sugestões de audiência: criar (formulário preenchido) | perfil, leitura | Chip da sugestão | `GET /matters/{id}/hearing-suggestions`, `POST /activities` | `MatterMovementRow.apply`, `MatterActivityFormView.applySuggestion` | U `testDecodesLinkedRows`, I `testMovementsPositionAndGlobalList` | — | implementado |
| Sugestões de audiência: cancelar a audiência ativa | perfil, leitura | Chip › confirmação | `POST /activities/{id}/cancel` (`sourceMovementId`) | `MatterMovementRow.cancelHearing` | — | — | implementado |
| Sugestões de audiência: redesignar | perfil, leitura | Chip abre a audiência ativa no módulo Atividades | `PUT /activities/{id}` (módulo Atividades) | `MatterMovementRow.apply` | — | — | adaptado: a edição da audiência existente é feita na tela do módulo Atividades |
| Sugestões de audiência: votar correta/incorreta e desfazer (liberado em somente leitura) | todos | Polegares no chip | `POST/DELETE /matters/{id}/hearing-suggestions/{mid}/feedback` | `MatterMovementRow.vote` | — | — | implementado |
| Explicar ao cliente com IA | plano `aiAnalysis` | — | módulo AiAnalysis (`MOVEMENT_CLIENT`) | — | — | — | fora do iOS: pertence ao grupo de IA (inventário D, `MovementExplainModal`) |
| Atualização em tempo real ao chegar andamento (SSE `alert.created`) | todos | Puxar para atualizar, push que abre o andamento e recarga ao voltar | `GET /events/stream` | — | — | — | adaptado: o app não mantém EventSource; usa o push do APNs e a recarga das telas |

## Atividades, documentos e financeiro do processo

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Atividades do processo (inclui registros) com busca, situação, tipo, prioridade, período e ordenação | todos | Aba Atividades | `GET /activities?matterId=&status=&types=&priority=&from=&to=&q=&sort=` | `MatterActivitiesTab` | U `testDecodesLinkedRows`, I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Abrir a atividade | todos | Toque na linha | rota de atividade | `NavigationLink(value: AppRoute.activity(id:))` | — | — | implementado |
| Adicionar tarefa, evento, prazo, audiência ou registro | perfil, leitura | Aba Atividades › + | `POST /activities`, `POST /activities/records`, `GET/POST /activity-title-items/{type}`, `GET /task-lists` | `MatterActivityFormView`, `MatterRecordFormView` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | adaptado: formulário essencial (título tabelado, data, responsável, prioridade, lista, local da audiência, descrição); envolvidos, aviso antecipado, recorrência e e-mails externos ficam na edição pelo módulo Atividades |
| Documentos do processo com busca e tipo | todos | Aba Documentos | `GET /documents?matterId=&q=&kind=` | `MatterDocumentsTab` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Abrir/pré-visualizar/baixar documento (link abre a URL) | todos | Toque na linha (Quick Look com compartilhar e salvar) | `GET /documents/{id}/download` | `MatterDocumentsTab.openDocument` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Editar documento | `canEdit` | Menu de contexto › Detalhes e edição (módulo Documentos) | `PUT /documents/{id}` (módulo Documentos) | `router.push(.document(id:))` | — | — | adaptado: a edição de descrição, vínculos e arquivo é a tela do módulo Documentos |
| Excluir documento (individual e em lote) | `canEdit`, leitura | Deslizar / Selecionar › Excluir | `DELETE /documents/{id}` | `MatterDocumentsTab.delete` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Baixar documentos em lote | todos | Abrir cada documento (Quick Look › Salvar em Arquivos) | `GET /documents/{id}/download` | — | — | — | adaptado: o iOS não baixa vários arquivos de uma vez para uma pasta; cada um abre no Quick Look |
| Adicionar documento: Arquivo, Gerar documento, Link | todos, leitura | Aba Documentos › + | `POST /documents`, `POST /documents/generated`, `POST /documents/link` | `MatterUploadFormView`, `MatterGenerateDocumentView`, `MatterLinkFormView` | I `testActivitiesDocumentsAndConsultationsLinkedToMatter` | — | implementado |
| Financeiro › Valores cadastrais (judicial) com edição | editar | Aba Financeiro › Cadastrais | `PUT /matters/{id}` (grupo `values`) | `MatterFinancialTab` | U `testEditGroupMergeKeepsOtherFields` | — | implementado |
| Financeiro › Valores do processo (embutido) | todos/editar | Aba Financeiro › Valores | `GET /matters/{id}/demands` | `MatterValuesContent(embedded:)` | I `testDemandsCrudRecalculateAndExport` | — | implementado |
| Financeiro › Lançamentos do escritório: honorários e despesas do processo | `honoraries.access` + plano `billing` | Aba Financeiro › Lançamentos | `GET /honoraries?matterId=`, `GET /expenses?matterId=` | `MatterBillingRecords` | U `testDecodesLinkedRows`, I `testHonorariesAndExpensesOfMatter` | — | implementado |
| Adicionar honorário (fixo ou % no êxito) e despesa/adiantamento | idem, leitura | Lançamentos › + | `POST /honoraries`, `POST /expenses` | `MatterHonoraryFormView`, `MatterExpenseFormView` | I `testHonorariesAndExpensesOfMatter` | — | adaptado: uma linha por envio (com "Repetir mensalmente"); várias linhas e anexos da despesa ficam no módulo Financeiro |
| Editar lançamento a faturar/aguardando êxito/a reembolsar/adiantado | idem | Toque no lançamento | `PUT /honoraries/{id}`, `PUT /expenses/{id}` | idem | I `testHonorariesAndExpensesOfMatter` | — | implementado |
| Excluir lançamento não faturado | idem | Deslizar › Excluir | `DELETE /honoraries/{id}`, `DELETE /expenses/{id}` | `MatterBillingRecords` | I `testHonorariesAndExpensesOfMatter` | — | implementado |

## Valores do processo (`/app/matters/:id/values`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Página própria com totais (original, corrigido ou "Atualização pendente", provisão) e data da última atualização | todos | Mais ações › Valores do processo | `GET /matters/{id}/demands` | `MatterValuesView` | U `testDecodesDemandsAndReferenceTypes` | — | implementado |
| Matérias: data base, índice, juros, multa, risco, original, corrigido, provisão e provisão corrigida; "Índice indisponível" | todos | Linhas da seção Matérias | `DemandRow` | `MatterValuesContent.demandRow` | U `testDecodesDemandsAndReferenceTypes` | — | implementado |
| Aviso de índice sem série histórica | todos | Faixa de aviso | `indexMissing` | `MatterValuesContent` | — | — | implementado |
| Atualizar valores (recalcular) | editar | Botão Atualizar valores | `POST /matters/{id}/demands/recalculate` | `MatterValuesContent.recalc` | I `testDemandsCrudRecalculateAndExport` | — | implementado |
| Adicionar e editar valor (matéria, valor, data base, índice, juros e base, multa e base, risco, provisão) | editar | + / deslizar › Editar | `POST/PUT /matters/{id}/demands`, `GET /reference/demand-types` | `MatterDemandFormView` | U `testMovementDemandAndInstanceBodies`, I `testDemandsCrudRecalculateAndExport` | — | implementado |
| Excluir valor (individual e em lote) | editar | Deslizar › Excluir / Selecionar › Excluir valores | `DELETE /matters/{id}/demands/{did}` | `MatterValuesContent.delete` | I `testDemandsCrudRecalculateAndExport` | — | implementado |
| Exportar valores (XLSX, Relatórios) | todos | ⋯ › Exportar planilha | `GET /matters/{id}/demands/export` | `MatterValuesContent.exportXlsx` | I `testDemandsCrudRecalculateAndExport` | — | implementado |

## Andamentos globais (`/app/matters/history`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lista de andamentos de todos os processos visíveis com o processo de cada um | todos | Processos › ⋯ › Andamentos | `GET /movements` | `MattersHistoryView` | U `testDecodesGlobalMovementWithMatter`, I `testMovementsPositionAndGlobalList` | — | implementado |
| Fonte: Todos, Manuais, Automáticos | todos | Seletor segmentado | `source` | idem | — | — | implementado |
| Pesquisa (Enter) com etiqueta removível e destaque do texto | todos | Busca da barra + etiqueta | `q` | idem | I `testMovementsPositionAndGlobalList` | — | adaptado: o texto encontrado aparece por inteiro (sem marca-texto) |
| Adicionar andamento escolhendo o processo | todos, leitura | + › Processo | `/suggest?type=matter`, `POST /matters/{id}/movements` | `MatterMovementFormView(matter: nil)` | — | — | implementado |
| Editar, excluir (também em lote) e criar atividade a partir do andamento | conforme permissões | Deslizar, menu de contexto e Selecionar › Excluir andamentos | `PUT/DELETE /matters/{id}/movements/{mid}`, `POST /activities` | `MattersHistoryContent` | — | — | implementado |
| Isolamento entre escritórios | — | — | `404` em todas as rotas do processo | — | I `testOtherOfficeGetsNotFoundEverywhere` | — | implementado |

## Fora do grupo

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Séries de índices econômicos (listar e importar CSV) | Super Admin | — | `GET /superadmin/economic-indexes`, `POST /superadmin/economic-indexes/import` | — | — | — | fora do iOS: rotas do Super Admin (grupo E), não do escritório |
| Partes avulsas (`GET/POST/PUT/DELETE /matters/{id}/parties`) | editar | Usadas pelo serviço; a interface edita as partes pelo PUT completo, como o web | `/matters/{id}/parties` | `MattersService.parties/addParty/updateParty/removeParty` | I `testCreateReadEditActionsAndDelete` | — | implementado |
