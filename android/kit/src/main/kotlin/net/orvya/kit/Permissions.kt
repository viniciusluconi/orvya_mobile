package net.orvya.kit

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Matriz de permissões do escritório, igual a `Permissions` de `@orvya/shared` (o servidor confere de novo cada ação; aqui só
 * se escondem ou desabilitam os botões).
 */
enum class OfficeAction { ADMIN_ACCESS, FINANCIAL_ACCESS, HONORARIES_ACCESS, PUBLICATIONS_ACCESS, ACTIVITY_CREATE_LEGAL, RECORDS_CREATE, RECORDS_EDIT_OTHERS, PLAN_MANAGE }

@Serializable
enum class ActivityType(val raw: String, val label: String) {
    @SerialName("TASK") TASK("TASK", "Tarefa"),
    @SerialName("EVENT") EVENT("EVENT", "Evento"),
    @SerialName("DEADLINE") DEADLINE("DEADLINE", "Prazo"),
    @SerialName("HEARING") HEARING("HEARING", "Audiência"),
    @SerialName("RECORD") RECORD("RECORD", "Registro");

    val isLegal: Boolean get() = this == DEADLINE || this == HEARING

    companion object {
        /** Tipos agendáveis (sem o Registro, que só existe na aba Atividades do processo). */
        val scheduled = listOf(TASK, EVENT, DEADLINE, HEARING)
        fun from(raw: String?): ActivityType? = entries.firstOrNull { it.raw == raw }
    }
}

data class ActivityRef(
    val type: ActivityType,
    val createdById: String,
    val responsibleId: String?,
    val responsibleTeamId: String? = null,
    val participantIds: List<String> = emptyList(),
)

data class MatterRef(
    val createdById: String,
    val responsibleId: String,
    val visibility: String,
    val teamId: String?,
    val participantIds: List<String>,
)

private val MemberContext.isCoordinator get() = profile == AccessProfile.COORDINATOR

private fun MemberContext.isResponsible(a: ActivityRef): Boolean =
    a.responsibleId == userId || (a.responsibleTeamId?.let { (teamIds ?: emptyList()).contains(it) } ?: false)

fun MemberContext.can(action: OfficeAction): Boolean = when (action) {
    OfficeAction.ADMIN_ACCESS -> isAdmin
    OfficeAction.FINANCIAL_ACCESS -> canAccessFinancial
    OfficeAction.HONORARIES_ACCESS -> canAccessHonoraries || canAccessFinancial
    OfficeAction.PUBLICATIONS_ACCESS -> profile != AccessProfile.COLLABORATOR
    OfficeAction.ACTIVITY_CREATE_LEGAL -> profile != AccessProfile.COLLABORATOR
    OfficeAction.RECORDS_CREATE -> true
    OfficeAction.RECORDS_EDIT_OTHERS -> isCoordinator
    OfficeAction.PLAN_MANAGE -> isAdmin
}

fun MemberContext.canCreateActivity(type: ActivityType): Boolean =
    if (type.isLegal) profile != AccessProfile.COLLABORATOR else true

fun MemberContext.canEditActivity(a: ActivityRef): Boolean {
    if (isCoordinator) return true
    if (a.type.isLegal) {
        if (profile == AccessProfile.COLLABORATOR) return false
        if (profile == AccessProfile.SUPERVISED_LAWYER) return a.createdById == userId
        return isResponsible(a) || a.createdById == userId
    }
    if (profile == AccessProfile.AUTONOMOUS_LAWYER) return a.createdById == userId || isResponsible(a)
    return a.createdById == userId
}

fun MemberContext.canCompleteActivity(a: ActivityRef): Boolean {
    if (a.type == ActivityType.RECORD) return false
    if (isCoordinator) return true
    val involved = isResponsible(a) || a.participantIds.contains(userId)
    if (a.type.isLegal) {
        if (profile == AccessProfile.COLLABORATOR) return false
        if (profile == AccessProfile.SUPERVISED_LAWYER) return a.createdById == userId
        return isResponsible(a)
    }
    if (profile == AccessProfile.COLLABORATOR) return isResponsible(a)
    return involved
}

fun MemberContext.canDeleteActivity(a: ActivityRef): Boolean {
    if (isCoordinator) return true
    if (a.type.isLegal && profile == AccessProfile.COLLABORATOR) return false
    return a.createdById == userId
}

fun MemberContext.canViewMatter(m: MatterRef): Boolean {
    if (m.visibility == "PUBLIC") return true
    if (isCoordinator && isAdmin) return true
    val own = m.createdById == userId || m.responsibleId == userId || m.participantIds.contains(userId)
    if (m.visibility == "PRIVATE") return own
    return own || (m.teamId?.let { (teamIds ?: emptyList()).contains(it) } ?: false)
}

fun MemberContext.canEditRecord(createdById: String, responsibleId: String?): Boolean {
    if (isCoordinator) return true
    if (profile == AccessProfile.COLLABORATOR) return createdById == userId
    return createdById == userId || responsibleId == userId
}

fun MemberContext.canDeleteRecord(createdById: String): Boolean = isCoordinator || createdById == userId

/** Áreas e papéis da plataforma (Super Admin), como `hasPlatformPermission` do shared. */
enum class PlatformArea(val raw: String, val label: String) {
    CLIENTS("CLIENTS", "Clientes"),
    BILLING("BILLING", "Cobrança"),
    PLATFORM("PLATFORM", "Plataforma"),
    OPERATIONS("OPERATIONS", "Operação"),
}
