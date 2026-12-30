package com.atlanyuey.aenht.core

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.atlanyuey.aenht.shared.site.Site
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/** A saved login of a site; [values] are its credentials (kept in the Keystore). */
@Serializable
data class SavedAccount(
    val id: String,
    val site: String,
    val name: String,
    val avatar: String? = null,
    val values: Map<String, String>,
)

/**
 * Several accounts per site: each login is saved here, and switching puts
 * an account's credentials back as the active login.
 */
object AccountBook {
    private val store = SecureStore("aenht.accounts")
    private val json = Json { ignoreUnknownKeys = true }

    var accounts by mutableStateOf(emptyList<SavedAccount>())
        private set

    fun init(context: Context) {
        store.init(context, "accounts")
        accounts = store["list"]?.let { runCatching { json.decodeFromString(ListSerializer(SavedAccount.serializer()), it) }.getOrNull() } ?: emptyList()
    }

    /** The list changes only when it was saved (what shows is what a restart finds). */
    private fun save(list: List<SavedAccount>) {
        if (store.putAll(mapOf("list" to json.encodeToString(ListSerializer(SavedAccount.serializer()), list)))) accounts = list
    }

    /** Accounts removed from this device: a sync doesn't bring them back. */
    private var removed: Set<String>
        get() = store["removed"]?.split("\n")?.toSet() ?: emptySet()
        set(value) { store["removed"] = value.joinToString("\n") }

    fun allowRemoved() { removed = emptySet() }

    /** Adds [others], accounts from the user's other devices; a site without a login uses the first of its. */
    suspend fun receive(others: List<SavedAccount>) {
        val gone = removed
        val new = others.filter { other -> other.id !in gone && accounts.none { it.id == other.id } }
        if (new.isEmpty()) return
        save(accounts + new)
        new.firstOrNull { it.site == Site.NHENTAI.key }?.let { if (Auth.accessToken.isNullOrEmpty()) switchTo(it) }
        new.firstOrNull { it.site == Site.EHENTAI.key }?.let { if (!EhSession.isLoggedIn) switchTo(it) }
    }

    fun accounts(site: Site) = accounts.filter { it.site == site.key }

    fun isActive(account: SavedAccount): Boolean = when (account.site) {
        Site.NHENTAI.key -> account.values["access"] == Auth.accessToken
        else -> account.values["member"] == EhAuth.memberId
    }

    /** The nhentai login was renewed: its saved account keeps up, or switching back to it would use dead tokens. */
    fun tokensRenewed(previousAccess: String, access: String, refresh: String?) {
        if (accounts.none { it.site == Site.NHENTAI.key && it.values["access"] == previousAccess }) return
        save(accounts.map { account ->
            if (account.site == Site.NHENTAI.key && account.values["access"] == previousAccess) {
                account.copy(values = buildMap { put("access", access); refresh?.let { put("refresh", it) } })
            } else {
                account
            }
        })
    }

    private fun upsert(account: SavedAccount) {
        save(accounts.filter { it.id != account.id } + account)
        if (account.id in removed) removed = removed - account.id
    }

    /** Saves the active nhentai login (after logging in or reloading the user). */
    fun rememberNh() {
        val access = Auth.accessToken ?: return
        val user = Session.user
        val id = "nh:" + (user?.id?.toString() ?: access.hashCode().toString())
        val values = buildMap {
            put("access", access)
            Auth.refreshToken?.let { put("refresh", it) }
        }
        upsert(SavedAccount(id, Site.NHENTAI.key, user?.username ?: "nhentai", user?.avatar, values))
    }

    /** Saves the active E-Hentai login. */
    fun rememberEh() {
        val member = EhAuth.memberId ?: return
        val hash = EhAuth.passHash ?: return
        val values = buildMap {
            put("member", member)
            put("hash", hash)
            EhAuth.igneous?.let { put("igneous", it) }
        }
        upsert(SavedAccount("eh:$member", Site.EHENTAI.key, "ID $member", null, values))
    }

    /** Makes [account] the active login of its site; false when it couldn't be saved (the login there was stays). */
    suspend fun switchTo(account: SavedAccount): Boolean {
        when (account.site) {
            Site.NHENTAI.key -> {
                return Session.login(account.values["access"] ?: return false, account.values["refresh"])
            }
            else -> {
                if (!EhAuth.store(account.values["member"] ?: return false, account.values["hash"] ?: return false, account.values["igneous"])) return false
                EhSession.loginReplaced()
                EhSession.refresh()
                com.atlanyuey.aenht.screens.EhFolders.reset()
                com.atlanyuey.aenht.screens.EhFolders.load()
            }
        }
        // nhentai's login above already told the favorites copy.
        if (account.site != Site.NHENTAI.key) FavoritesStore.accountChanged(Site.EHENTAI)
        return true
    }

    fun forget(account: SavedAccount) = forget { it.id == account.id }

    private fun forget(which: (SavedAccount) -> Boolean) {
        val (gone, kept) = accounts.partition(which)
        if (gone.isEmpty()) return
        removed = removed + gone.map { it.id }
        save(kept)
    }

    /** Forgets the active account of [site] (logging out). */
    fun forgetActive(site: Site) = forget { it.site == site.key && isActive(it) }
}
