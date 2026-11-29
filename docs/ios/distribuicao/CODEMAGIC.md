# Envio ao TestFlight pelo Codemagic

O Codemagic compila o app num Mac da nuvem dele, assina com certificado e perfil obtidos pela API do App Store Connect e envia ao TestFlight, no grupo "Orvya Interno". Não precisa de Mac nem de minutos do GitHub Actions. A camada grátis da conta pessoal dá cerca de 500 minutos por mês em Mac mini M2; confira os valores atuais no site. A configuração fica em `codemagic.yaml`, na raiz do repositório.

## Configuração única (cerca de 10 minutos, pelo navegador)

1. **Conta e repositório.** Entre em [codemagic.io](https://codemagic.io) com a conta do GitHub. Em **Add application**, escolha GitHub › `viniciusluconi/orvya`; ao autorizar o app do Codemagic no GitHub, marque só esse repositório. Em tipo de projeto, escolha **iOS App** e depois **codemagic.yaml**.
2. **Chave da API da Apple.** Em Teams › **Integrations** › **Developer Portal** › Connect, preencha:
   - **API key name:** `Orvya ASC` (exatamente assim, é o nome usado no `codemagic.yaml`)
   - **Issuer ID:** `f4d45ea1-8355-483f-9ffe-9a49620b4a8a`
   - **Key ID:** `SQ37FASYY2`
   - **API key:** o arquivo `AuthKey_SQ37FASYY2.p8`, o mesmo que você já enviou antes.
3. **Chave do certificado.** No seu computador, gere uma chave só para o Codemagic:
   ```bash
   ssh-keygen -t rsa -b 2048 -m PEM -f orvya_codemagic_cert_key -q -N ""
   ```
   No app do Orvya no Codemagic, vá em **Environment variables** e crie a variável `CERTIFICATE_PRIVATE_KEY` no grupo `orvya_ios`, marcada como **Secure**. O valor é o conteúdo do arquivo `orvya_codemagic_cert_key`, o que não termina em `.pub`. Guarde esse arquivo num lugar seguro. No primeiro build, o Codemagic cria com ele um certificado Apple Distribution novo na equipe e um perfil App Store do `net.orvya.ios` com push e Sign in with Apple. O certificado atual não é alterado.
4. **Primeiro build.** Clique em **Start new build**, branch `feat/ios-app` (ou `main` depois do merge), workflow **iOS – TestFlight**.

## Uso no dia a dia

- **Nova versão:** suba `MARKETING_VERSION` em `ios/Config/Base.xcconfig`, faça o commit e crie a tag. Por exemplo:
  ```bash
  git tag -a ios-v1.0.3 -m "Orvya para iPhone 1.0.3" && git push origin ios-v1.0.3
  ```
  O número do build é o último do TestFlight nessa versão mais um.
- **Acompanhar:** pelo painel do Codemagic, ou no App Store Connect › TestFlight. A Apple ainda processa a build por alguns minutos depois do envio.
- **Revisão da App Store:** continua manual, só com autorização do dono.

## Observações

- O projeto `ios/Orvya.xcodeproj` é regenerado pelo `project.yml` no início do build (`ios/ci_scripts/ci_post_clone.sh`). Os entitlements de push e de Sign in with Apple estão declarados no `project.yml`.
- O workflow "iOS release" do GitHub continua como alternativa manual. O guia do Xcode Cloud (`XCODE-CLOUD.md`) serve se um dia houver um Mac para o passo inicial.
