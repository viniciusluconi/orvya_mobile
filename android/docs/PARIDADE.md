# Paridade com o app iOS

O app Android porta todos os grupos de telas do app iOS (pasta `ios/` deste repositório, `ios/Orvya/Features`), com o mesmo
layout, os mesmos textos, a mesma ordem de botões e a mesma navegação (abas com pilhas próprias, registros e módulos em
folha sobre as abas, formulários em folha com o X à esquerda e a ação principal fixa embaixo, pesquisa em tela inteira).

| Grupo iOS | Módulo Android | Telas | Testes |
| --- | --- | --- | --- |
| Auth, Shell | `:app` | Tela inicial (boas-vindas), criar conta (nome e e-mail, carteira, celular, senha e código por e-mail), entrar (e-mail e senha, Google), recuperar senha, convite, barra de abas, Menu, rotas, bloqueio, push | interface (emulador) |
| Activities | `:feature:activities` | Agenda (lista e mês), detalhe, formulários de atividade e registro, ações, Notificações, sugestões de audiência, comentários recentes | unidade e integração |
| Matters | `:feature:matters` | Lista, filtros, formulário completo e por grupo, detalhe com Visão geral, Andamentos, Atividades, Documentos e Financeiro | unidade e integração |
| Contacts | `:feature:contacts` | Contatos (lista, detalhe com abas, formulário, mescla, importação CSV), Documentos (lista, detalhe, envio, modelos), Atendimentos | unidade e integração |
| Publications | `:feature:publications` | Publicações (lista, detalhe, conclusão, atividade, importação, configurações), Monitor de buscas | unidade e integração |
| Financial | `:feature:financial` | Lançamentos, fluxo de caixa, faturas, configurações, cobranças (Asaas/Efí), honorários e despesas | unidade e integração |
| Calculations | `:feature:calculations` | Cálculos (débitos, memória, RGPS e utilidades), Relatórios, Painéis | unidade e integração |
| Account, AccountDeletion | `:feature:account` | Conta (perfil, notificações, fuso, segurança, privacidade), Configurações do escritório, Pesquisa global, Plano, Suporte, Fatura, Excluir conta | unidade e integração |
| Captain | `:feature:captain` (chat), `:kit` (`CaptainService`, eventos SSE, Markdown, créditos), `:core` (`CaptainAccess`, marca, emblema, brilho e o bloco roxo) | Conversa nova direto do botão da barra e dos detalhes, "Conversas" numa folha, resposta em tempo real, habilidades, @, Análise profunda, áudio (o microfone ao lado de enviar: a fala vira texto pelo reconhecimento de voz do aparelho, em pt-BR, e vai como mensagem; o áudio não é enviado), créditos do mês, cartões de confirmação e propostas; triagem nas Publicações, "Resumir processo" e "Perguntar ao Captain" nos detalhes | unidade |
| Platform | `:feature:platform` | Portal do Cliente (abas próprias), Assinaturas eletrônicas (ODSign) | unidade e integração |

Os testes de integração rodam contra um backend de testes com seed sintético (`scripts/check.sh <módulo> it`, padrão
`http://127.0.0.1:28088`) e pulam sem ele; os de unidade e os de interface rodam no GitHub Actions a cada push.

## Adaptações de plataforma

| iOS | Android |
| --- | --- |
| Deslizar na linha e menu de contexto | Toque longo abre as mesmas ações num menu |
| `confirmationDialog` / `alert` | Diálogo do Android com os mesmos botões (destrutivo em vermelho, "Cancelar" por último) |
| Seletores compactos de data e hora | Calendário e relógio do sistema |
| Quick Look, folha de compartilhar | Visualizador do aparelho (`ACTION_VIEW`) e folha de compartilhar do Android |
| Fotos, Arquivos, digitalização pela câmera | Seletor de fotos, seletor de documentos e câmera do Android |
| Iniciar sessão com a Apple | Não existe no Android: o vínculo existente aparece em Conta › Segurança e pode ser desconectado |
| Entrar com o Google (`ASWebAuthenticationSession`, cliente iOS) | Custom Tab pelo servidor do Orvya (`/auth/google/start?app=android`) com PKCE e troca em `/auth/google/app/exchange` |
| Conectar o Google em Conta › Segurança | Abre o navegador (o backend guarda o estado do fluxo num cookie) |
| Face ID / Touch ID | Biometria ou bloqueio de tela (BiometricPrompt) |
| APNs | Firebase Cloud Messaging (com a configuração do projeto no build; sem ela, o push fica desligado) |
| Contador no ícone do app | Só o contador da aba Notificações |
| Liquid Glass (iOS 26) | Barras opacas brancas com a divisória de 3 dp (o layout do iOS anterior ao 26) |
| SF Pro | Fonte do sistema (Roboto), nos tamanhos dos estilos de texto do iOS |
| Conteúdo do Captain escondido na troca de apps | `FLAG_SECURE` nas telas do Captain (sem captura de tela nem prévia nos recentes) |

## Captain

O Captain entra só pelo botão do emblema na barra inferior, antes do Menu (sem o nome, no degradê roxo do Captain e sempre
roxo; no iPhone com iOS 26, o círculo ao lado da cápsula), e pelos atalhos dos detalhes de processo e publicação. Desde a
revisão 3 (11/12/2026) saíram o botão do topo das abas e o item "Experimente o Captain" do Menu. Todas as entradas abrem
direto uma conversa nova, em branco; "Perguntar ao Captain" e "Explicar ao cliente" já trazem o item citado (e a
habilidade), sem enviar. Aparece com `GET /captain/status` disponível e liberado para a pessoa, e também quando os
créditos do mês acabaram (`credits.blocked`, com `canUse` falso): aí o chat mostra o aviso e o campo fica travado.

Layout revisto em 11/12/2026 (iOS e Android iguais), no padrão dos componentes de IA do chat do web (AI Elements), e
alinhado ao web 2.6.0 na revisão 3:

- **Topo:** uma barra só, com os botões padrão do app: o voltar, "Conversas" (as guardadas, numa folha, com busca, Fixar,
  Renomear e Excluir, os créditos do mês para todos e "Configurar o Captain no computador" para administradores) e "Nova
  conversa" (quando há o que recomeçar). No centro, o logotipo com o selo Beta na conversa nova e o título na guardada (o
  título automático chega pelo evento `chat`, depois do `done` da primeira resposta).
- **Créditos (web 2.6.0):** `captain/status` traz `credits {total, used, left, low, blocked}`, com fração ("12", "3,5",
  arredondando para baixo). No chat, aviso amarelo com poucos créditos e vermelho, com o motivo do servidor, quando
  acabaram; na folha Conversas, "X de Y créditos usados neste mês" com a barra (roxa, amarela no fim, vermelha sem créditos).
- **Conversa vazia:** o emblema animado, o convite com o primeiro nome e a explicação no meio; as sugestões numa fileira de
  cartões logo acima do campo, a última "Ver todas" (a folha das habilidades, agrupadas, com ícone e descrição, e a
  Análise profunda em cima).
- **Campo (PromptInput) em linha única:** uma moldura de cantos 24 com o "+", o texto (cresce até 6 linhas) e o enviar
  numa linha só, os botões embaixo quando o texto cresce; as pílulas (habilidade, Análise profunda e itens citados) numa
  fileira em cima, só quando existem. O "+" tem "Citar um item", "Usar uma habilidade" e "Análise profunda" (com o check
  quando ligada; `"deep": true` no envio, desliga depois); "/analisar" no começo do texto também liga. "@" e "/" digitados
  abrem as escolhas. O enviar vira parar enquanto a resposta chega.
- **Mensagens:** a da pessoa num balão cinza à direita, com as pílulas dentro; a do Captain sem balão, com a marca, o nome
  e a hora, as consultas no ponto em que aconteceram (recolhidas, com os passos ligados por uma linha), o cursor "▍"
  enquanto o texto chega, o cartão de progresso (borda roxa clara, emblema, etapa atual com brilho, tempo e a pausa que
  para) e, concluída, as ações só com ícones (copiar, compartilhar e, na última, gerar de novo). Títulos com serifa, menores
  e em peso médio; negrito no máximo médio; tabelas compactas (letra 12, células numa linha, moldura cinza suave);
  cartões de itens (```orvya) e propostas compactos, como no web. A conversa só desce sozinha enquanto a pessoa está no
  fim; se ela sobe, só a seta (sem fundo, cinza a 60%) leva ao fim.
- **Roxo do Captain** no conteúdo do chat, no lugar do azul: enviar, links, foco do campo, pílulas, "Ver todas" e os botões
  dos cartões (Confirmar fica vermelho quando exclui). Os botões da barra do topo continuam os do app.

Blocos do Captain com fundo roxo suave (fundo #EEF2FF, borda #C7D2FE, cantos 14; no escuro #272840 e #4F5377): na página
da publicação, um bloco só com a triagem guardada (lida sem gastar créditos), as sugestões em cartões brancos com o
vencimento em destaque e "Adicionar prazo", e "Perguntar ao Captain" e "Explicar ao cliente" em pílulas brancas com texto
roxo; na lista das Publicações, o resumo numa caixinha roxa suave; no "Resumir processo", cada parte num bloco.
"Resumir e sugerir prazo", "Resumir processo", cada mensagem e "Gerar de novo" usam créditos do Captain do mês, e o app
diz isso antes. Uma resposta por vez, nada é reenviado sozinho e, sem internet, nada fica guardado para enviar depois. O
app não vende créditos (a 2.6.0 do web também não: o administrador só define um teto, no web); acabados os do mês, o
Captain volta no dia 1º. Processo em segredo de justiça não mostra os botões.

## Telas que o iOS mantém no código sem entrada

Seguem fora do app Android pelo mesmo motivo (o dono do produto retirou as entradas no iOS em 29 e 30/11/2026), com os
serviços portados: lixeira e seleção em lote da Agenda, assinatura iCal, seleção em lote e andamentos globais de Processos,
configurações e seleção em lote do ODSign, filtros do Financeiro, Equipes/Tabelas/Feriados nas Configurações.

## Diferenças aprovadas

A tela inicial (boas-vindas) foi aprovada pelo dono do produto em 30/11/2026 primeiro no Android: fundo no azul primário com
as linhas do destaque de orvya.net, fonte Inter, a agenda do dia como ilustração e os botões "Começar agora" e "Já tenho uma
conta". A entrada passou a ter o X que volta a ela. O iOS recebeu a especificação para seguir o mesmo layout.

Criar conta também existe só no Android (o iOS deixa o cadastro na web): as mesmas etapas e regras do `SignupPage` do web
e a mesma API (`POST /auth/signup`, `/auth/signup/verify` e `/auth/signup/resend`); o escritório nasce na confirmação do
código, que já abre a sessão. O cadastro pelo Google e a configuração inicial (`/boas-vindas` do web) seguem na web.
