package net.orvya.kit

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Cadastro por e-mail: regras do formulário (as mesmas do web) e as chamadas `/auth/signup`, `/verify` e `/resend`. */
class SignupTest {
    private lateinit var server: MockWebServer
    private val routes = mutableMapOf<String, (RecordedRequest) -> MockResponse>()

    @Before
    fun setUp() {
        server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.requestUrl!!.encodedPath.removePrefix("/api/v1")
                return routes["${request.method} $path"]?.invoke(request) ?: MockResponse().setResponseCode(404)
            }
        }
        server.start()
        routes["GET /auth/csrf"] = { json(200, """{"csrfToken":"tok"}""", "Set-Cookie" to "orvya_csrf=tok; path=/") }
    }

    @After
    fun tearDown() = server.shutdown()

    private fun json(status: Int, body: String, vararg headers: Pair<String, String>) =
        MockResponse().setResponseCode(status).setBody(body).apply { headers.forEach { addHeader(it.first, it.second) } }

    private fun auth(store: MemoryCredentialStore = MemoryCredentialStore()) =
        AuthService(ApiClient(ApiConfiguration(server.url("/").toString()), store))

    @Test
    fun phoneDigitsDropsCountryCodeAndLeadingZero() {
        assertEquals("45999998888", Signup.phoneDigits("(45) 99999-8888"))
        assertEquals("45999998888", Signup.phoneDigits("+55 45 99999-8888"))
        assertEquals("45999998888", Signup.phoneDigits("045999998888"))
    }

    @Test
    fun phoneIsOptionalButNeedsValidDddAndNinthDigitWhenFilled() {
        assertNull(Signup.phoneProblem("(45) 99999-8888"))
        assertNull(Signup.phoneProblem("")) // opcional desde 12/2026
        assertNull(Signup.phoneProblem(" "))
        assertNotNull(Signup.phoneProblem("(45) 3333-4444")) // fixo, sem o nono dígito
        assertNotNull(Signup.phoneProblem("(20) 99999-8888")) // DDD inexistente
    }

    @Test
    fun nameEmailAndPasswordRules() {
        assertEquals("Conte pra gente o seu nome.", Signup.nameProblem(""))
        assertEquals("Escreva o nome completo.", Signup.nameProblem("A"))
        assertNull(Signup.nameProblem("Ana Lima"))
        assertEquals("Informe o e-mail que você vai usar.", Signup.emailProblem(""))
        assertEquals("Confira o e-mail digitado.", Signup.emailProblem("ana@"))
        assertNull(Signup.emailProblem("ana@escritorio.com.br"))
        assertNotNull(Signup.passwordProblem("12345"))
        assertNull(Signup.passwordProblem("123456"))
        assertNotNull(Signup.otherProblem(SignupDraft(source = "OTHER", otherSource = " ")))
        assertNull(Signup.otherProblem(SignupDraft(source = "GOOGLE")))
    }

    @Test
    fun offerLineFollowsTheTrial() {
        assertEquals("Crie sua conta e escolha o plano quando quiser.", Signup.offerLine(null))
        assertEquals("São 7 dias grátis para conhecer tudo.", Signup.offerLine(SignupOffer(true, 7, cardRequiredForTrial = true)))
        assertTrue(Signup.offerLine(SignupOffer(true, 7)).endsWith("sem informar cartão de crédito."))
    }

    @Test
    fun signupSendsTheWebBodyAndReturnsTheChallenge() = runBlocking {
        routes["POST /auth/signup"] = { req ->
            val body = Json.parseToJsonElement(req.body.readUtf8()).jsonObject
            assertEquals("Ana Lima", body["name"]!!.jsonPrimitive.content)
            assertEquals("ana@escritorio.com.br", body["email"]!!.jsonPrimitive.content)
            assertEquals("45999998888", body["phone"]!!.jsonPrimitive.content)
            assertEquals("FROM_51_TO_150", body["processVolume"]!!.jsonPrimitive.content)
            val attribution = body["attribution"]!!.jsonObject
            assertEquals("OTHER", attribution["sources"]!!.jsonArray.single().jsonPrimitive.content)
            assertEquals("Feira", attribution["other"]!!.jsonPrimitive.content)
            json(201, """{"token":"${"t".repeat(40)}","email":"ana@escritorio.com.br","expiresAt":"2026-12-01T10:15:00.000Z","resendAt":"2026-12-01T10:01:00.000Z"}""")
        }
        val pending = auth().signup(
            SignupDraft(
                name = " Ana Lima ", email = "Ana@Escritorio.com.br", processVolume = "FROM_51_TO_150",
                phone = "(45) 99999-8888", source = "OTHER", otherSource = " Feira ", password = "segredo1",
            ),
        )
        assertEquals("ana@escritorio.com.br", pending.email)
        assertNotNull(pending.resendAt)
    }

    @Test
    fun signupWithoutPhoneOmitsTheKey() = runBlocking {
        // Celular opcional (12/2026): a chave ausente é aceita; vazia ou nula, o servidor recusa com 422.
        assertFalse(Signup.body(SignupDraft(name = "Ana", email = "a@b.co", phone = "", password = "123456")).containsKey("phone"))
        assertFalse(Signup.body(SignupDraft(name = "Ana", email = "a@b.co", phone = " ", password = "123456")).containsKey("phone"))
        routes["POST /auth/signup"] = { req ->
            val body = Json.parseToJsonElement(req.body.readUtf8()).jsonObject
            assertFalse("sem celular, a chave não vai", body.containsKey("phone"))
            assertEquals(setOf("name", "email", "password"), body.keys)
            json(201, """{"token":"${"t".repeat(40)}","email":"a@b.co","phone":null,"expiresAt":"2026-12-09T10:15:00.000Z","resendAt":"2026-12-09T10:01:00.000Z"}""")
        }
        val pending = auth().signup(SignupDraft(name = "Ana", email = "a@b.co", password = "123456"))
        assertNull(pending.phone)
    }

    @Test
    fun signupWithoutOptionalAnswersOmitsThem() {
        val body = Signup.body(SignupDraft(name = "Ana", email = "a@b.co", phone = "45999998888", password = "123456"))
        assertFalse(body.containsKey("attribution"))
        assertFalse(body.containsKey("processVolume"))
    }

    @Test
    fun verifyOpensTheSessionFromTheCookie() = runBlocking {
        routes["POST /auth/signup/verify"] = {
            json(200, """{"redirectTo":"/app/workspace"}""", "Set-Cookie" to "orvya_sid=novasessao; path=/; httponly")
        }
        val store = MemoryCredentialStore()
        val result = auth(store).verifySignup("t".repeat(40), "123456")
        assertEquals("/app/workspace", result.redirectTo)
        assertEquals("novasessao", store.load().sessionToken)
    }

    @Test
    fun existingAccountIsRecognizedFromTheFieldError() = runBlocking {
        routes["POST /auth/signup"] = {
            json(422, """{"error":{"code":"VALIDATION_ERROR","message":"Revise os campos indicados","details":{"fieldErrors":[{"path":"email","message":"Este e-mail já possui cadastro. Entre ou recupere a senha."}]}}}""")
        }
        val error = runCatching { auth().signup(SignupDraft(name = "Ana", email = "a@b.co", phone = "45999998888", password = "123456")) }
            .exceptionOrNull() as ApiError
        assertTrue(Signup.isExistingAccount(error.fieldMessages["email"]))
    }

    @Test
    fun publicSettingsDecodeTheOfferFromProduction() = runBlocking {
        // Resposta real de GET /public/settings (30/11/2026): a oferta vem num objeto com mais campos que o app usa.
        routes["GET /public/settings"] = { json(200, PRODUCTION_SETTINGS) }
        val settings = auth().publicSettings()
        assertTrue(settings.signupEnabled)
        assertEquals(true, settings.offer?.trialEnabled)
        assertEquals("São 7 dias grátis para conhecer tudo, sem informar cartão de crédito.", Signup.offerLine(settings.offer))
    }

    private companion object {
        const val PRODUCTION_SETTINGS = "{\"offer\": {\"signupEnabled\": true, \"trialEnabled\": true, \"trialDays\": 7, \"trialPlanCode\": \"PROFISSIONAL\", \"cardRequiredForTrial\": false, \"automaticPaidTrialConversion\": false, \"renewal\": \"AUTOMATIC\", \"paymentMethods\": [\"PIX\", \"BOLETO\", \"CREDIT_CARD\"], \"timezone\": \"America/Sao_Paulo\", \"billingExplanation\": \"Sem cart\\u00e3o no cadastro. A contrata\\u00e7\\u00e3o \\u00e9 feita em Plano de uso. Planos pagos t\\u00eam renova\\u00e7\\u00e3o autom\\u00e1tica mensal ou anual, conforme o ciclo escolhido; o anual \\u00e9 cobrado pelo total anual. Cancele a renova\\u00e7\\u00e3o na assinatura. Os dados de cart\\u00e3o s\\u00e3o informados no Asaas.\"}, \"signupEnabled\": true, \"googleLoginEnabled\": true, \"appleLoginEnabled\": true, \"support\": {\"videos\": [{\"url\": \"https://www.youtube.com/watch?v=VMyqihUu1IM\", \"title\": \"Menos rotina, mais advocacia\"}, {\"url\": \"https://www.youtube.com/shorts/iFIzGHd1io8\", \"title\": \"Processos, prazos, clientes, financeiro...\"}], \"helpCenter\": \"https://orvya.net/ajuda\", \"suggestions\": null}}"
    }
}
