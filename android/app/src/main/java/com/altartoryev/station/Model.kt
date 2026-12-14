package com.altartoryev.station

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.util.UUID

class AppModel : ViewModel() {
    var restoring by mutableStateOf(true)
    var person by mutableStateOf<JSONObject?>(null)
    var busy by mutableStateOf(false)
    var message by mutableStateOf<String?>(null)
    var portal by mutableStateOf(JSONObject())
    var points by mutableStateOf(JSONObject())
    var queue by mutableStateOf(JSONObject())
    var queueSummary by mutableStateOf(JSONObject())
    var announcements by mutableStateOf<List<JSONObject>>(emptyList())
    var qrRequests by mutableStateOf<List<JSONObject>>(emptyList())
    var pendingOutlet by mutableStateOf<JSONObject?>(null)
    var selectedVehicle by mutableStateOf("")
    var fleet by mutableStateOf<JSONObject?>(null)
    /** Active charging sessions; refreshed on their own every few seconds so only the charging cards redraw. */
    var live by mutableStateOf<List<JSONObject>>(emptyList())
    var liveAt by mutableLongStateOf(0L)
    var liveError by mutableStateOf(false)
    val stopPending = mutableStateListOf<String>()
    private var polling = false
    var dash by mutableStateOf(JSONObject())
    var overview by mutableStateOf(JSONObject())

    val role: String get() = person?.s("role", "customer") ?: "customer"
    val isCustomer: Boolean get() = role == "customer" || role == "customer_vip"
    val name: String get() = person?.s("full_name").orEmpty().ifBlank { person?.s("username").orEmpty() }
    val vehicles: List<JSONObject> get() = portal.arr("vehicles")
    val wallets: List<JSONObject> get() = portal.arr("wallets")
    val active: List<JSONObject> get() = live
    val available: Double? get() = wallets.firstOrNull()?.n("available_jod")

    fun resume() {
        viewModelScope.launch {
            try {
                person = Api.obj("/staff/me")
                refreshNow()
            } catch (_: Exception) { person = null }
            restoring = false
        }
    }

    fun signIn(identifier: String, password: String) {
        if (busy) return
        viewModelScope.launch {
            busy = true; message = null
            try {
                val r = Api.obj("/auth/sign-in", "POST", jo("identifier" to identifier.trim(), "password" to password, "remember" to true))
                if (r.optBoolean("password_reset_required")) {
                    message = "لازم تغيّر كلمة المرور أولًا من الموقع manage.altartoryev.com ثم ارجع هون"
                } else {
                    person = Api.obj("/staff/me")
                    refreshNow()
                }
            } catch (e: Exception) { message = e.message }
            busy = false
        }
    }

    fun signOut() {
        viewModelScope.launch {
            try { Api.call("/auth/logout", "POST", JSONObject()) } catch (_: Exception) {}
            Api.clearSession()
            person = null; live = emptyList(); portal = JSONObject(); points = JSONObject(); queue = JSONObject(); pendingOutlet = null
        }
    }

    private fun applyLive(rows: List<JSONObject>) {
        live = rows; liveAt = System.currentTimeMillis(); liveError = false
        val ids = rows.map { it.s("id") }
        stopPending.removeAll { it !in ids }
    }

    /** Light refresh of the charging sessions only (like the website's 10 s poll). */
    fun pollLive() {
        if (polling || person == null) return
        polling = true
        viewModelScope.launch {
            try {
                val rows = if (isCustomer) Api.obj("/customer/portal").arr("active") else Api.obj("/staff/dashboard").arr("active")
                val before = live.map { it.s("id") }.sorted()
                val after = rows.map { it.s("id") }.sorted()
                if (before != after) refreshNow() else applyLive(rows)
            } catch (e: ApiError) { if (e.code == 401) person = null else liveError = true }
            catch (_: Exception) { liveError = true }
            polling = false
        }
    }

    fun refresh() { viewModelScope.launch { refreshNow() } }

    private suspend fun refreshNow() {
        if (!isCustomer) {
            try { dash = Api.obj("/staff/dashboard"); applyLive(dash.arr("active")) } catch (e: ApiError) { if (e.code == 401) { person = null; return }; message = e.message } catch (_: Exception) {}
            if (role == "owner" || role == "manager") try { overview = Api.obj("/api/overview") } catch (_: Exception) {}
            return
        }
        try {
            portal = Api.obj("/customer/portal")
            applyLive(portal.arr("active"))
            if (selectedVehicle.isBlank() || vehicles.none { it.s("id") == selectedVehicle }) selectedVehicle = vehicles.firstOrNull()?.s("id").orEmpty()
        } catch (e: ApiError) {
            if (e.code == 401) { person = null; return }
            message = e.message
        } catch (e: Exception) { message = e.message }
        try { points = Api.obj("/customer/points") } catch (_: Exception) {}
        try { queue = Api.obj("/customer/mobile/queue") } catch (_: Exception) { try { queue = Api.obj("/customer/queue") } catch (_: Exception) {} }
        try { queueSummary = Api.obj("/public/queue") } catch (_: Exception) {}
        try { announcements = Api.list("/customer/announcements") } catch (_: Exception) {}
        try { qrRequests = Api.list("/customer/qr-requests") } catch (_: Exception) {}
        try { fleet = Api.obj("/customer/fleet") } catch (_: Exception) {}
    }

    fun scan(code: String) {
        viewModelScope.launch {
            busy = true; message = null
            try {
                val token = Api.obj("/customer/qr-scan", "POST", jo("code" to code)).s("token")
                if (token.isBlank()) throw ApiError("لم يرجع الخادم رمز منفذ صالحًا")
                val outlet = Api.obj("/customer/qr/$token")
                outlet.put("token", token)
                pendingOutlet = outlet
            } catch (e: Exception) { message = e.message }
            busy = false
        }
    }

    fun startCharge(vehicleId: Int) {
        val token = pendingOutlet?.s("token").orEmpty()
        if (token.isBlank()) return
        viewModelScope.launch {
            busy = true; message = null
            try {
                Api.call("/customer/qr/$token/start", "POST", jo("request_id" to UUID.randomUUID().toString(), "vehicle_id" to vehicleId, "confirmed" to true))
                pendingOutlet = null
                message = "أُرسل طلب التشغيل. انتظر تأكيد الشاحن وظهور الجلسة."
                refreshNow()
            } catch (e: Exception) { message = e.message }
            busy = false
        }
    }

    fun stop(id: String) {
        viewModelScope.launch {
            busy = true; message = null
            try {
                if (isCustomer) Api.call("/customer/sessions/$id/stop", "POST", jo("command_id" to UUID.randomUUID().toString()))
                else Api.call("/staff/orders/$id/stop", "POST", jo("request_id" to UUID.randomUUID().toString()))
                if (id !in stopPending) stopPending.add(id)
                message = "أُرسل طلب الإيقاف. انتظر تأكيد الشاحن."
                refreshNow()
            } catch (e: Exception) { message = e.message }
            busy = false
        }
    }

    fun post(path: String, body: JSONObject, done: String, after: (suspend () -> Unit)? = null) {
        viewModelScope.launch {
            busy = true; message = null
            try {
                Api.call(path, "POST", body)
                message = done
                after?.invoke()
                refreshNow()
            } catch (e: Exception) { message = e.message }
            busy = false
        }
    }
}
