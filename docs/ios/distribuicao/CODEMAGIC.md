# Envio ao TestFlight pelo Codemagic

O Codemagic compila o app num Mac da nuvem dele, assina com certificado e perfil obtidos pela API do App Store Connect e envia ao TestFlight, no grupo "Orvya Interno". Não precisa de Mac nem de minutos do GitHub Actions. A camada grátis da conta pessoal dá cerca de 500 minutos por mês em Mac mini M2; confira os valores atuais no site. A configuração fica em `codemagic.yaml`, na raiz do repositório.

## Configuração única (cerca de 10 minutos, pelo navegador)

1. **Conta e repositório.** Entre em [codemagic.io](https://codemagic.io) com a conta do GitHub. Em **Add application**, escolha GitHub › `viniciusluconi/orvya`; ao autorizar o app do Codemagic no GitHub, marque só esse repositório. Em tipo de projeto, escolha **iOS App** e depois **codemagic.yaml**.
2. **Chave da API da Apple.** Em Settings › **Integrations** › **Developer Portal** › Connect, preencha:
   - **API key name:** `Orvya ASC` (exatamente assim, é o nome usado no `codemagic.yaml`)
   - **Issuer ID:** `f4d45ea1-8355-483f-9ffe-9a49620b4a8a`
   - **Key ID:** `SQ37FASYY2`
   - **API key:** o arquivo `AuthKey_SQ37FASYY2.p8`, o mesmo que você já enviou antes.
3. **Chave do certificado.** A equipe já tem o máximo de certificados Apple Distribution: um é o do Orvya (`AYNDD6DXUD`), o outro é o do ODSign e não deve ser revogado. Por isso o Codemagic usa o do Orvya. No terminal da VPS, rode `cat /root/.orvya-ios-signing/dist-rsa.key`. Depois, no app `orvya` do Codemagic › **Environment variables**, crie `CERTIFICATE_PRIVATE_KEY` no grupo `orvya_ios`, marcada como **Secure**, com esse conteúdo inteiro. O build acha o certificado e o perfil "Orvya iOS App Store" pela API.
4. **Primeiro build.** Clique em **Start new build**, branch `feat/ios-app` (ou `main` depois do merge), workflow **iOS – TestFlight**.

## Uso no dia a dia

- **Nova versão:** suba `MARKETING_VERSION` em `ios/Config/Base.xcconfig`, faça o commit e crie a tag. Por exemplo:
  ```bash
  git tag -a ios-v1.0.3 -m "Orvya para iPhone 1.0.3" && git push origin ios-v1.0.3
  ```
  O número do build é o último do TestFlight nessa versão mais um.
- **Acompanhar:** pelo painel do Codemagic, ou no App Store Connect › TestFlight. A Apple ainda processa a build por alguns minutos depois do envio.
- **Revisão da App Store:** workflow **iOS – App Store (revisão)** (`ios-app-store`). Ele faz o mesmo build do TestFlight, envia ao grupo "Orvya Interno" e, quando a Apple termina de processar a build, a anexa à versão do `MARKETING_VERSION` e envia à revisão. Dispare pela tag `ios-store-v<versão>`, que precisa ser igual ao `MARKETING_VERSION`, ou manualmente em Start new build:
  ```bash
  git tag -a ios-store-v1.0.5 -m "Orvya para iPhone 1.0.5 na App Store" && git push origin ios-store-v1.0.5
  ```
  - Antes, a versão precisa estar completa no App Store Connect: descrição, palavras-chave, URLs de suporte e de privacidade, capturas (workflow `ios-screenshots`), classificação etária, privacidade do app, preço e disponibilidade, e contato e conta de demonstração da revisão. O Codemagic só anexa a build e envia; se faltar algo, a Apple recusa o envio e o erro aparece no log do pós-processamento.
  - Se houver um envio anterior ainda em revisão, ele é cancelado e substituído (`cancel_previous_submissions`).
  - Aprovada a revisão, a versão vai para a loja sozinha (`release_type: AFTER_APPROVAL`, decisão do dono do produto em 01/12/2026). Para segurar a publicação e lançar à mão no App Store Connect, troque por `MANUAL`.
  - Em 01/12/2026, a tag `ios-store-v1.0.5` enviada ao GitHub não disparou o build sozinha (o gatilho por tag depende do webhook do GitHub no app do Codemagic). O build foi iniciado à mão em Applications › orvya_ios › Start new build › Build tag (`ios-store-v1.0.5`) › workflow iOS – App Store (revisão). A tag de uma versão já usada existe no remoto: para reenviar a mesma versão, inicie à mão pela `main`.
  - O envio acontece no pós-processamento, depois que o build termina. Ele não gasta minutos e pode levar até 2 horas; acompanhe pelo log do build no Codemagic ou pelos e-mails da Apple.

## Observações

- O projeto `ios/Orvya.xcodeproj` é regenerado pelo `project.yml` no início do build (`ios/ci_scripts/ci_post_clone.sh`). Os entitlements de push e de Sign in with Apple estão declarados no `project.yml`.
- O workflow "iOS release" do GitHub continua como alternativa manual. O guia do Xcode Cloud (`XCODE-CLOUD.md`) serve se um dia houver um Mac para o passo inicial.
