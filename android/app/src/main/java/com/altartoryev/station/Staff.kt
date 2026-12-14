package com.altartoryev.station

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import org.json.JSONObject

val ROLE_AR = mapOf("owner" to "مالك", "manager" to "مدير", "accountant" to "محاسب", "attendant" to "موظف ساحة")

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StaffApp(m: AppModel) {
    var tab by remember { mutableIntStateOf(0) }
    var sub by remember { mutableStateOf<String?>(null) }
    val snack = remember { SnackbarHostState() }
    LaunchedEffect(m.message) { m.message?.let { snack.showSnackbar(tr(it)); m.message = null } }
    androidx.activity.compose.BackHandler(enabled = sub != null) { sub = null }
    LiveLoop(m)
    val tabs = listOf(Triple(0, "الرئيسية", Icons.Filled.Home), Triple(1, "الخدمات", Icons.Filled.GridView), Triple(2, "حسابي", Icons.Filled.AccountCircle))
    val titles = listOf(null, "الخدمات", "حسابي")
    Box(Modifier.fillMaxSize().background(BgBrush)) {
        Column(Modifier.fillMaxSize().systemBarsPadding()) {
            if (sub == null) AppTopBar("أهلًا " + m.name.split(" ").firstOrNull().orEmpty(), ROLE_AR[m.role] ?: m.role, {}, { m.refresh() }, { m.signOut() })
            Box(Modifier.weight(1f)) {
                CompositionLocalProvider(LocalHeader provides Header(if (sub == "deletion") "حذف الحسابات" else titles[tab], if (sub != null) ({ sub = null }) else null)) {
                    when {
                        sub == "deletion" -> DeletionQueue(m)
                        tab == 0 -> StaffHome(m)
                        tab == 1 -> ServicesHome(m)
                        else -> StaffAccount(m) { sub = it }
                    }
                }
                if (m.busy) LinearProgressIndicator(Modifier.fillMaxWidth().align(Alignment.TopCenter), color = Brand)
            }
            if (sub == null) GlassTabBar(tabs, tab) { tab = it }
        }
        SnackbarHost(snack, Modifier.align(Alignment.BottomCenter).systemBarsPadding().padding(bottom = 80.dp))
    }
}

@Composable
fun StaffHome(m: AppModel) {
    val active = m.live
    Screen {
        Text("أهلًا ${m.name} · ${ROLE_AR[m.role] ?: m.role}", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Ink)
        H("الجلسات النشطة (${active.size})")
        if (active.isEmpty()) Card { Text("لا توجد جلسات نشطة", color = Color(0xFF6B7280)) }
        active.forEach { s -> key(s.s("id")) { LiveCard(m, s) } }
        if (m.overview.length() > 0) { H("نظرة عامة"); ResultView(m.overview) }
        val rest = JSONObject(); val keys = m.dash.keys()
        while (keys.hasNext()) { val k = keys.next(); if (k != "active") rest.put(k, m.dash.opt(k)) }
        if (rest.length() > 0) { H("ملخص اللوحة"); ResultView(rest) }
    }
}

@Composable
fun StaffAccount(m: AppModel, onSub: (String) -> Unit) {
    val ctx = LocalContext.current
    Screen {
        Card { H(m.name); Sub(ROLE_AR[m.role] ?: m.role) }
        if (m.role == "owner" || m.role == "manager") OutlinedButton({ onSub("deletion") }, Modifier.fillMaxWidth()) { Text("طلبات حذف الحسابات") }
        OutlinedButton({ ctx.startActivity(Intent(ctx, WebActivity::class.java)) }, Modifier.fillMaxWidth()) { Text("لوحة الموقع الكاملة (الرواتب وغيرها)") }
        OutlinedButton({ I18n.toggle() }, Modifier.fillMaxWidth()) { Text(if (I18n.isEn) "العربية (Arabic)" else "English (الإنجليزية)") }
        OutlinedButton({ m.signOut() }, Modifier.fillMaxWidth()) { Text("تسجيل الخروج") }
    }
}

@Composable
fun DeletionQueue(m: AppModel) {
    var status by remember { mutableStateOf("pending") }
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var issue by remember { mutableStateOf<String?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    var rejecting by remember { mutableStateOf<JSONObject?>(null) }
    var note by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()
    LaunchedEffect(status, tick) { try { rows = Api.list("/staff/deletion147?status=$status"); issue = null } catch (e: Exception) { issue = e.message } }
    fun act(id: String, what: String, body: JSONObject, ok: String) {
        scope.launch { try { Api.call("/staff/deletion147/$id/$what", "POST", body); m.message = ok; tick++ } catch (e: Exception) { m.message = e.message } }
    }
    Screen {
        Dropdown("الحالة", listOf("pending" to "قيد المراجعة", "approved" to "موافق عليها", "rejected" to "مرفوضة"), status) { status = it }
        issue?.let { Text(it, color = Color.Red) }
        if (rows.isEmpty() && issue == null) Card { Text("لا توجد طلبات") }
        rows.forEach { r ->
            ObjCard(r)
            if (status == "pending") Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button({ act(r.s("id"), "approve", JSONObject(), "تمت الموافقة وحذف الحساب") }) { Text("موافقة") }
                OutlinedButton({ rejecting = r; note = "" }) { Text("رفض", color = Color.Red) }
            }
        }
    }
    rejecting?.let { r ->
        AlertDialog(onDismissRequest = { rejecting = null }, title = { Text("سبب الرفض") },
            text = { Field("سبب الرفض (3 أحرف على الأقل)", note, { note = it }) },
            confirmButton = { TextButton({ val id = r.s("id"); rejecting = null; act(id, "reject", jo("note" to note.trim()), "تم رفض الطلب") }, enabled = note.trim().length >= 3) { Text("رفض") } },
            dismissButton = { TextButton({ rejecting = null }) { Text("تراجع") } })
    }
}
