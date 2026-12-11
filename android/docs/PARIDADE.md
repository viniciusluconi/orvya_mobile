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
| Captain | `:feature:captain` (chat), `:kit` (`CaptainService`, eventos SSE, Markdown), `:core` (`CaptainAccess`) | Conversas, conversa com resposta em tempo real, habilidades, @, cartões de confirmação e propostas; triagem nas Publicações, "Resumir processo" e "Perguntar ao Captain" nos detalhes | unidade |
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

O Captain entra pelo botão do topo das abas (Agenda, Processos, Publicações e Notificações), pelo item do Menu (no lugar da
antiga Análise com IA, que saiu do servidor em 01/12/2026) e pelos detalhes de processo e publicação. Aparece só com
`GET /captain/status` disponível e liberado para a pessoa. A triagem guardada (`captain/publications/triage`) é lida sem
gastar resposta; "Resumir e sugerir prazo", "Resumir processo", cada mensagem e "Gerar de novo" gastam uma resposta, e o app
diz isso antes. Uma resposta por vez, nada é reenviado sozinho e, sem internet, nada fica guardado para enviar depois. A
compra de respostas extras fica no web (regra da Google Play). Processo em segredo de justiça não mostra os botões.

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
