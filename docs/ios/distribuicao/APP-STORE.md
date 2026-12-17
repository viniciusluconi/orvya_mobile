# Orvya para iPhone — materiais de submissão (rascunho)

Situação: rascunho preparado sem acesso à conta Apple. Nada aqui foi enviado ao App Store Connect.

## Identificação

| Item | Valor | Origem |
| --- | --- | --- |
| Nome | Orvya | marca |
| Subtítulo (até 30) | Gestão para advocacia | proposta |
| Bundle ID | `net.orvya.ios` | criado em 28/11/2026; o `net.orvya.app` pertence a um registro removido do App Store Connect, que o dono decidiu não restaurar |
| App no App Store Connect | Orvya, ID 6840423268, SKU `orvya-iphone` | criado em 28/11/2026 |
| Equipe | `X23B5MZ5FB` | `APNS_TEAM_ID` padrão do backend (confirmar na conta) |
| Versão / build | 1.0.0 (1) | `ios/Config/Base.xcconfig` |
| Idioma principal | Português (Brasil) | |
| Dispositivos | iPhone e iPad (iOS/iPadOS 17 ou posterior) | `TARGETED_DEVICE_FAMILY = 1,2`; capturas de iPad 13" (2064 x 2752) obrigatórias, geradas no CI (`screenshots-ipad/`) |
| Categoria | Negócios (principal), Produtividade (secundária) | proposta |
| Titular / copyright | © 2026 Orvya Digital Ltda. | rodapé de orvya.net (CNPJ 69.553.603/0001-17) |
| Disponibilidade | Brasil (recomendado na primeira versão) | ver "Modelo comercial" |

## URLs (verificadas em 28/11/2026, HTTP 200)

| Uso | URL |
| --- | --- |
| Site / Marketing | https://orvya.net |
| Suporte | https://orvya.net/contato (e-mail suporte@orvya.net) |
| Central de ajuda | https://orvya.net/ajuda |
| Política de privacidade | https://orvya.net/privacidade |
| Termos de uso (EULA próprio) | https://orvya.net/termos |

## Descrição (proposta, até 4000)

O Orvya é o sistema de gestão do escritório de advocacia, agora nativo no iPhone. Acompanhe processos e publicações monitorados, a agenda de prazos e audiências, clientes e atendimentos, documentos e o financeiro do escritório, com os mesmos dados e permissões da versão web.

- Processos: andamentos capturados dos tribunais, partes, documentos, atividades e honorários de cada processo.
- Publicações: receba, trate e transforme publicações em prazos.
- Agenda e atividades: tarefas, prazos, audiências e eventos, com lembretes e notificações no celular.
- Contatos e atendimentos: clientes, partes e o histórico de cada atendimento.
- Documentos: envie fotos e PDFs digitalizados pela câmera, gere documentos a partir de modelos e compartilhe.
- Financeiro e cobranças: lançamentos, honorários, despesas e cobranças por Pix e boleto aos seus clientes.
- Cálculos, relatórios e análise com IA, conforme o plano do escritório.
- Portal do cliente: os clientes do escritório acompanham processos, documentos e faturas.

O acesso usa a mesma conta do Orvya na web. Cada pessoa vê somente o que o perfil e o plano do escritório permitem.

## Palavras-chave (até 100)

advocacia,advogado,processos,prazos,publicações,jurídico,escritório,agenda,OAB,tribunal

## Classificação etária

Questionário (incluindo os novos descritores de 16/11/2026): nenhum conteúdo sensível, sem interação aberta entre usuários desconhecidos (a comunicação é interna do escritório e com os próprios clientes), sem compras. Resultado esperado: 4+. Confirmar no questionário da conta.

## Criptografia (exportação)

`ITSAppUsesNonExemptEncryption = false` no Info.plist: o app usa apenas HTTPS/TLS do sistema e o Keychain, isentos.

## Privacidade (App Privacy / rótulo nutricional)

Coerente com `ios/Orvya/Resources/PrivacyInfo.xcprivacy`. Sem rastreamento, sem SDK de terceiros, sem publicidade.

| Tipo de dado | Coletado | Vinculado à pessoa | Finalidade |
| --- | --- | --- | --- |
| Nome | sim | sim | Funcionalidade do app |
| E-mail | sim | sim | Funcionalidade do app |
| Telefone | sim | sim | Funcionalidade do app |
| Fotos ou vídeos (anexos enviados) | sim | sim | Funcionalidade do app |
| Outro conteúdo do usuário (processos, documentos, anotações) | sim | sim | Funcionalidade do app |
| ID do usuário | sim | sim | Funcionalidade do app |
| ID do dispositivo (token do APNs) | sim | sim | Funcionalidade do app (notificações) |

APIs com motivo declarado: `UserDefaults` (CA92.1).

## Permissões e textos de finalidade (Info.plist)

| Chave | Texto |
| --- | --- |
| `NSCameraUsageDescription` | O Orvya usa a câmera para fotografar documentos e anexá-los a processos, atividades e contatos. |
| `NSPhotoLibraryAddUsageDescription` | O Orvya salva na sua fototeca as imagens que você baixar dos documentos do escritório. |
| `NSFaceIDUsageDescription` | O Orvya usa o Face ID para desbloquear o app sem digitar a senha. (remover se o desbloqueio por biometria não entrar) |
| Notificações | pedido do sistema ao ativar "Notificações no celular" em Meu perfil |

## Conta e login

- Cadastro de escritório no app (decisão do dono, 30/11/2026, que revoga a de 28/11): por e-mail (com o código enviado ao e-mail), com o Google ou com a Apple, como no web. O cadastro é gratuito e não pede pagamento; as telas não mostram preço, plano nem teste grátis (3.1.1). Exclusão da conta em Meu perfil › Excluir minha conta (5.1.1(v), contrato em `docs/ios/CONTRATOS-BACKEND.md`).
- Login de terceiros: a folha Entrar (o "Já tenho uma conta", único botão das boas-vindas) oferece "Continuar com o Google" (pedido do dono, 28/11/2026) e, ao lado e no mesmo tamanho, o botão oficial "Continuar com a Apple" (diretriz 4.8, também no cadastro), com capability `Sign in with Apple` no App ID `net.orvya.ios`, perfil "Orvya iOS App Store" refeito com o entitlement e chave do Sign in with Apple `8XC3A7PF3G` para revogar o acesso na exclusão da conta (5.1.1(v)). Para a revisão, a conta de demonstração entra com e-mail e senha; a pessoa da revisão pode conectar o ID Apple em Meu perfil › Segurança.

## Modelo comercial e regras de pagamento

Fatos do código (`docs/ios/inventario/A-conta-plano.md`, `D-financeiro-calculos-ia-admin.md`):

1. **Assinatura do Orvya (SaaS)**: o escritório contrata plano mensal ou anual, cobrado pelo Asaas na conta da plataforma (Pix, boleto ou cartão). O cadastro abre um teste grátis sem pagamento; ao fim do teste sem assinatura, o escritório fica em somente leitura.
2. **Créditos da análise com IA**: pacotes comprados pelo administrador e faturados pelo Asaas.
3. **Cobranças do escritório aos clientes dele** (Asaas/Efí, Pix e boleto): pagamento de serviços jurídicos prestados fora do app.

Decisão para a primeira versão:

- Itens 1 e 2 são serviços digitais consumidos no app. Pela diretriz 3.1.1, vendê-los no iPhone exigiria compra dentro do app. O app do iPhone **não vende nada**: não mostra preços, botões de contratar, checkout, cartão, Pix ou links de pagamento da assinatura e dos créditos. Mostra o plano atual, os limites, o uso e a situação da assinatura; o administrador regulariza ou contrata pelo canal em que já contratou. O enquadramento pretendido é o de serviço vendido diretamente a escritórios (organizações) para uso das suas equipes (3.1.3(c)), com o acesso de assinantes existentes preservado. Risco: o revisor pode entender o advogado autônomo como venda individual; se isso ocorrer, a alternativa é oferecer os planos por compra dentro do app (exige backend novo para validar recibos do StoreKit), decisão do dono.
- Item 3 é permitido (3.1.5: bens e serviços consumidos fora do app) e está implementado.
- Na vitrine dos EUA, links para compra externa são permitidos sem entitlement; como o produto atende escritórios brasileiros, a recomendação é distribuir só no Brasil na primeira versão.

## Notas para a revisão (rascunho)

O Orvya é um sistema de gestão para escritórios de advocacia (B2B). A conta de demonstração abaixo pertence a um escritório fictício, com dados sintéticos. Não há compras no app: a assinatura do escritório é contratada diretamente com a empresa. As cobranças por Pix e boleto que aparecem no Financeiro são do escritório aos próprios clientes, por serviços jurídicos. A exclusão da conta fica em Mais › (perfil) › Excluir minha conta. As notificações push avisam novos andamentos, prazos e menções.

Conta de demonstração: **pendente** (precisa existir na produção, com dados fictícios; ver relação de pendências).

## Capturas de tela

Geradas pelos testes de interface contra o backend efêmero do CI (seed sintético), no iPhone 17 Pro Max (6,9"). Ver `docs/ios/distribuicao/capturas/` depois da execução final.
