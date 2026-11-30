package net.orvya.kit

import kotlinx.serialization.Serializable

/** Opção dos autocompletes (`GET /suggest?type=&q=&limit=`). */
@Serializable
data class SuggestOption(
    val id: String,
    val label: String = "",
    val sublabel: String? = null,
    val kind: String? = null,
    val isClient: Boolean? = null,
    val oppositeId: String? = null,
    val code: String? = null,
)

/** Tipos aceitos por `/suggest` (SuggestService do backend). */
enum class SuggestType(val raw: String) {
    CONTACT("contact"), CLIENT("client"), MATTER("matter"), LAWSUIT("lawsuit"), CONSULTATION("consultation"),
    MATTER_OR_CONSULTATION("matter-or-consultation"), USER("user"), RESPONSIBLE("responsible"), TEAM("team"),
    STAKEHOLDER_ROLE("stakeholder-role"), COURT("court"), FOLDER("folder"), ACTION_TYPE("action-type"),
}

@Serializable
data class MemberLookup(
    val userId: String,
    val name: String = "",
    val email: String? = null,
    val profile: AccessProfile? = null,
    val isAdmin: Boolean? = null,
    val status: String? = null,
) {
    val id: String get() = userId
}

@Serializable
data class TeamLookup(val id: String, val name: String = "", val memberIds: List<String> = emptyList())

/** Consultas de apoio compartilhadas pelos módulos (módulo Search do backend). */
class LookupService(val client: ApiClient) {
    suspend fun suggest(type: SuggestType, query: String, limit: Int = 10): List<SuggestOption> =
        client.send(Endpoint.get("/suggest", query { add("type", type.raw); add("q", query); add("limit", limit) }))

    suspend fun members(): List<MemberLookup> = client.send(Endpoint.get("/lookups/members"))

    suspend fun teams(): List<TeamLookup> = client.send(Endpoint.get("/lookups/teams"))

    /** Cria um papel de parte (ex. "Assistente técnico") pelo autocomplete. */
    suspend fun createStakeholderRole(name: String): SuggestOption =
        client.send(Endpoint.post("/stakeholder-roles", jsonObjectOf("name" to name)))
}
