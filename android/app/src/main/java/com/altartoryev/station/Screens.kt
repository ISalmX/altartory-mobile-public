package com.altartoryev.station

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.Color
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.time.LocalDate

// ---------- Register ----------
@Composable
fun RegisterScreen(m: AppModel, onBack: () -> Unit) {
    var name by remember { mutableStateOf("") }; var phone by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }; var plate by remember { mutableStateOf("") }
    var vehicle by remember { mutableStateOf("") }; var pw by remember { mutableStateOf("") }; var pw2 by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }; var done by remember { mutableStateOf(false) }
    var sending by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    Screen {
        H("إنشاء حساب جديد")
        if (done) {
            Card {
                Text("تم إرسال طلب التسجيل", color = Green, fontWeight = FontWeight.Bold)
                Text("حسابك بانتظار موافقة إدارة المحطة. بعد التفعيل بتقدر تدخل بنفس رقم الهاتف وكلمة المرور.")
            }
            Primary("العودة لتسجيل الدخول") { onBack() }
        } else {
            Field("الاسم الكامل", name, { name = it })
            Field("رقم الهاتف (0791234567)", phone, { phone = it }, numeric = true)
            Field("ترميز اللوحة", code, { code = it }, numeric = true)
            Field("رقم اللوحة", plate, { plate = it }, numeric = true)
            Field("نوع السيارة (الشركة والموديل)", vehicle, { vehicle = it })
            Field("كلمة المرور", pw, { pw = it }, password = true)
            Field("تأكيد كلمة المرور", pw2, { pw2 = it }, password = true)
            Sub("8 خانات على الأقل: حروف وأرقام ورمز مثل ! أو @")
            error?.let { Text(it, color = Color.Red, fontSize = 13.sp) }
            Primary("إرسال طلب التسجيل", loading = sending) {
                val p = phone.filter { it.isDigit() || it == '+' }
                error = when {
                    name.trim().length < 3 -> "اكتب اسمك الكامل"
                    !Regex("^07[0-9]{8}$|^\\+9627[0-9]{8}$|^009627[0-9]{8}$").matches(p) -> "أدخل رقم هاتف أردني مثل 0791234567"
                    code.isNotEmpty() && !Regex("^[0-9]{1,3}$").matches(code) -> "ترميز اللوحة من خانة إلى ثلاث خانات"
                    !Regex("^[0-9]{1,25}$").matches(plate) -> "أدخل أرقام لوحة السيارة فقط"
                    vehicle.trim().length < 2 -> "أدخل نوع السيارة"
                    pw.length < 8 || pw.none { it.isLetter() } || pw.none { it.isDigit() } || pw.all { it.isLetterOrDigit() } -> "كلمة المرور: 8 خانات على الأقل بحروف وأرقام ورمز"
                    pw != pw2 -> "كلمتا المرور غير متطابقتين"
                    else -> null
                }
                if (error == null) {
                    sending = true
                    scope.launch {
                        try {
                            val r = Api.obj("/auth/register", "POST", jo("full_name" to name.trim(), "phone" to p, "plate_code" to code, "plate_number" to plate,
                                "vehicle_type" to vehicle.trim(), "password" to pw, "password_confirmation" to pw2))
                            if (r.s("status") == "pending") done = true else error = "لم يصل تأكيد التسجيل. راجع المحطة قبل المحاولة مجددًا."
                        } catch (e: Exception) { error = e.message }
                        sending = false
                    }
                }
            }
            TextButton(onBack, Modifier.fillMaxWidth()) { Text("رجوع") }
        }
    }
}

// ---------- Manual charger ----------
@Composable
fun ManualScreen(m: AppModel, done: () -> Unit) {
    var port by remember { mutableStateOf("") }
    var vehicle by remember { mutableStateOf(m.selectedVehicle) }
    var profiles by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var showAll by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { try { profiles = Api.list("/customer/mobile/vehicle-connectors") } catch (_: Exception) {} }
    val expected = profiles.firstOrNull { it.s("vehicle_id") == vehicle }?.s("connector_type")
    val ports = m.portal.arr("chargers").filter { (it.n("connector_id") ?: 0.0) > 0 && (showAll || expected == null || it.s("type") == expected) }
    fun code(p: JSONObject) = p.s("charger_id") + p.s("connector_id")
    var confirm by remember { mutableStateOf(false) }
    Screen {
        Card {
            H("تأكد أنك واقف عند الشاحن والفرد المختار قبل الإرسال")
            Dropdown("الشاحن", ports.map { code(it) to "${it.s("display_name")} · الفرد ${it.s("connector_id")} · ${it.s("type")}" }, port) { port = it }
            Dropdown("سيارتك", m.vehicles.map { it.s("id") to vehicleLabel(it) }, vehicle) { vehicle = it; port = "" }
            ports.firstOrNull { code(it) == port }?.let { Line("حالة الموصل", statusAr(it.s("status"))) }
            Row(verticalAlignment = Alignment.CenterVertically) { Switch(showAll, { showAll = it; port = "" }); Spacer(Modifier.width(8.dp)); Text("عرض جميع الموصلات", fontSize = 13.sp) }
            Primary("مراجعة وإرسال طلب الشحن", enabled = port.isNotBlank() && vehicle.isNotBlank() && !m.busy) { confirm = true }
        }
    }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false }, title = { Text("تأكيد السيارة والموصل") },
        text = { Text("لن يبدأ الشحن إلا بعد قبول الطلب من النظام والشاحن. تأكد من توصيل الفرد الصحيح بسيارتك.") },
        confirmButton = { TextButton({ confirm = false; m.selectedVehicle = vehicle; m.scan(port); done() }) { Text("تأكيد") } },
        dismissButton = { TextButton({ confirm = false }) { Text("إلغاء") } }
    )
}

// ---------- Wallet ----------
@Composable
fun WalletScreen(m: AppModel) {
    var resp by remember { mutableStateOf(JSONObject()) }
    var offset by remember { mutableIntStateOf(0) }
    var issue by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(offset) { try { resp = Api.obj("/customer/wallet-topups?limit=25&offset=$offset"); issue = null } catch (e: Exception) { issue = e.message } }
    val sum = resp.o("summary"); val items = resp.arr("items")
    Screen {
        Card { Sub("الرصيد المتاح الآن"); Text(money(resp.n("available_jod") ?: m.available), fontSize = 28.sp, fontWeight = FontWeight.Bold, color = Blue); Sub("بعد حجز الجلسات الجارية") }
        Card {
            Line("مجموع الرصيد المشحون", money(sum?.n("topped_up_jod"))); Line("الكاش باك", money(sum?.n("cashback_jod")))
            Line("هدايا الترحيب", money(sum?.n("welcome_bonus_jod"))); Line("المحجوز حاليًا", money(resp.n("held_jod")))
        }
        Sub("إضافة الرصيد لدى موظف المحطة بالنقد أو Visa أو CliQ. الرصيد يتحدث بعد تسجيل العملية.")
        issue?.let { Text(it, color = Color.Red) }
        if (items.isEmpty() && issue == null) Card { Text("لا توجد إضافات رصيد مسجلة") }
        items.forEach { r ->
            Card {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Column { H(mapOf("topup" to "شحن رصيد", "cashback" to "كاش باك", "welcome_bonus" to "هدية ترحيبية")[r.s("kind")] ?: "إضافة رصيد"); Sub(r.s("created_at").take(16).replace('T', ' ')) }
                    Text("+ " + money(r.n("amount_jod")), color = Green, fontWeight = FontWeight.Bold)
                }
            }
        }
        val count = (sum?.n("count") ?: 0.0).toInt()
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            TextButton({ offset = maxOf(0, offset - 25) }, enabled = offset > 0) { Text("السابق") }
            Text("${offset + items.size} / $count", fontSize = 12.sp)
            TextButton({ offset += 25 }, enabled = offset + items.size < count) { Text("التالي") }
        }
    }
}

// ---------- Sessions ----------
@Composable
fun SessionsTab() {
    var resp by remember { mutableStateOf(JSONObject()) }
    var offset by remember { mutableIntStateOf(0) }
    var status by remember { mutableStateOf("") }
    var issue by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(false) }
    LaunchedEffect(offset, status) {
        loading = true
        try {
            val from = LocalDate.now().minusMonths(3); val to = LocalDate.now()
            resp = Api.obj("/customer/mobile/sessions?date_from=$from&date_to=$to&limit=25&offset=$offset" + if (status.isNotBlank()) "&status=$status" else ""); issue = null
        } catch (e: Exception) { issue = e.message }
        loading = false
    }
    val sum = resp.o("summary"); val items = resp.arr("items")
    Screen {
        Sub("آخر 3 شهور")
        Dropdown("الحالة", listOf("" to "الكل", "active" to "نشطة", "completed" to "مكتملة", "needs_review" to "تحتاج مراجعة"), status) { status = it; offset = 0 }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Card(Modifier.weight(1f)) { Sub("الطاقة (kWh)"); H(num(sum?.n("energy_kwh"))) }
            Card(Modifier.weight(1f)) { Sub("المجموع (د.أ)"); H(num(sum?.n("amount_jod"), 3)) }
        }
        if (loading) LinearProgressIndicator(Modifier.fillMaxWidth())
        issue?.let { Text(it, color = Color.Red) }
        if (!loading && items.isEmpty() && issue == null) Card { Text("لا توجد جلسات ضمن الفترة") }
        items.forEach { r ->
            val active = r.s("status") == "active"
            Card {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    H(r.s("charger_name", r.s("display_name", r.s("charger_id")))); Pill(statusAr(r.s("status")), if (active) Green else Blue)
                }
                Sub("جلسة #${r.s("id")} · الفرد ${r.s("connector_id")} · ${r.s("started_at", r.s("start_time")).take(16).replace('T', ' ')}")
                Line("الطاقة", r.n("delivered_kwh")?.let { num(it, 3) + " kWh" } ?: "—")
                Line("المبلغ", r.o("billing")?.n("amount_jod")?.let { money(it) } ?: money(r.n("amount_jod")))
            }
        }
        val count = (sum?.n("count") ?: 0.0).toInt()
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            TextButton({ offset = maxOf(0, offset - 25) }, enabled = offset > 0 && !loading) { Text("السابق") }
            Text("${offset + items.size} / $count", fontSize = 12.sp)
            TextButton({ offset += 25 }, enabled = offset + items.size < count && !loading) { Text("التالي") }
        }
    }
}

// ---------- Queue ----------
@Composable
fun QueueTab(m: AppModel) {
    val types = listOf("GBT", "CCS1", "CCS2", "NACS", "Type2")
    var type by remember { mutableStateOf("GBT") }
    var vehicle by remember { mutableStateOf(if (m.vehicles.size == 1) m.vehicles[0].s("id") else m.selectedVehicle) }
    var profiles by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var requestId by remember { mutableStateOf(java.util.UUID.randomUUID().toString()) }
    LaunchedEffect(Unit) { try { profiles = Api.list("/customer/mobile/vehicle-connectors") } catch (_: Exception) {} }
    LaunchedEffect(vehicle, profiles) { profiles.firstOrNull { it.s("vehicle_id") == vehicle }?.s("connector_type")?.takeIf { it in types }?.let { type = it } }
    val rows = m.queue.arr("items")
    val groups = m.queueSummary.o("groups")
    Screen {
        Card {
            H("احجز دورًا للشحن")
            Dropdown("السيارة", m.vehicles.map { it.s("id") to vehicleLabel(it) }, vehicle) { vehicle = it; requestId = java.util.UUID.randomUUID().toString() }
            Dropdown("نوع المنفذ", types.map { it to it }, type) { type = it; requestId = java.util.UUID.randomUUID().toString() }
            Sub("تأكد من نوع مدخل سيارتك الفعلي. الدور للنداء فقط. بعد النداء أكد حضورك ضمن المهلة، أو أجّل دورك.")
            Primary("تأكيد السيارة والمنفذ وحجز الدور", enabled = vehicle.isNotBlank() && !m.busy) {
                m.post("/customer/mobile/queue", jo("request_id" to requestId, "vehicle_id" to vehicle.toIntOrNull(), "connector_type" to type, "confirmed" to true), "تم حجز دور سيارتك للمنفذ $type.")
                requestId = java.util.UUID.randomUUID().toString()
            }
        }
        if (rows.isEmpty()) Card { Text("ما عندك دور حاليًا", color = Color(0xFF6B7280)) }
        rows.forEach { r ->
            val state = r.s("state")
            Card {
                H("دور ${r.s("ticket_number", r.s("id"))}")
                if (r.s("plate_number").isNotBlank()) Text("السيارة: " + r.s("plate_number"))
                r.o("wait_estimate")?.let { Sub("انتظار تقديري: ${it.s("low_minutes")}–${it.s("high_minutes")} دقيقة") }
                Sub("${r.s("connector_type")} · $state · أمامك ${r.s("ahead")}")
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (state == "called") Button({ m.post("/customer/mobile/queue/${r.s("id")}/accept", JSONObject(), "تم تأكيد حضورك") }) { Text("أنا حاضر") }
                    if (state == "paused") OutlinedButton({ m.post("/customer/mobile/queue/${r.s("id")}/resume", JSONObject(), "رجعت للدور") }) { Text("العودة للدور") }
                    else OutlinedButton({ m.post("/customer/mobile/queue/${r.s("id")}/pause", JSONObject(), "تم تأجيل دورك") }) { Text("تأجيل") }
                    OutlinedButton({ m.post("/customer/queue/${r.s("id")}/cancel", JSONObject(), "تم إلغاء الدور") }) { Text("إلغاء", color = Color.Red) }
                }
            }
        }
        H("الانتظار الحالي")
        types.forEach { t -> val g = groups?.o(t); Card { Line(t, "${g?.s("waiting", "—") ?: "—"} بالانتظار · ${g?.s("available", "—") ?: "—"} متاح") } }
    }
}

// ---------- Points ----------
@Composable
fun PointsScreen(m: AppModel) {
    Screen {
        Card { Sub("رصيد النقاط"); Text(num(m.points.n("balance")), fontSize = 30.sp, fontWeight = FontWeight.Bold, color = Orange); Sub("المتاح ${m.points.s("available", "0")} · المحجوز ${m.points.s("held", "0")}") }
        H("المكافآت المتاحة")
        m.points.arr("rewards").forEach { r ->
            Card {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) { H(r.s("name")); Sub("التكلفة: ${r.s("cost")} نقطة") }
                    Button({ m.post("/customer/points/requests", jo("request_id" to java.util.UUID.randomUUID().toString(), "reward_id" to (r.n("id")?.toInt() ?: 0), "expected_cost" to (r.n("cost")?.toInt() ?: 0), "expected_version" to (r.n("version")?.toInt() ?: 1)), "تم إرسال طلب المكافأة للمراجعة.") }, enabled = !m.busy) { Text("طلب") }
                }
            }
        }
        H("سجل النقاط")
        m.points.arr("ledger").forEach { r ->
            val p = r.n("points") ?: 0.0
            Card { Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Column { Text(r.s("reason"), fontWeight = FontWeight.SemiBold); Sub(r.s("at").take(16).replace('T', ' ')) }
                Text((if (p > 0) "+" else "") + num(p), color = if (p < 0) Color.Red else Green, fontWeight = FontWeight.Bold)
            } }
        }
    }
}

// ---------- Account ----------
@Composable
fun AccountTab(m: AppModel, onSub: (String) -> Unit) {
    val ctx = LocalContext.current
    fun open(url: String) = ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    Screen {
        Card { H(m.name); Sub(m.person?.s("phone").orEmpty().ifBlank { m.person?.s("username").orEmpty() }) }
        Card(onClick = { onSub("wallet") }) { Sub("رصيد المحفظة المتاح"); H(money(m.available)) }
        Card(onClick = { onSub("points") }) { Sub("نقاطي"); H(num(m.points.n("balance"))) }
        if (m.vehicles.isNotEmpty()) Card { H("سياراتي"); m.vehicles.forEach { Text(vehicleLabel(it)) } }
        OutlinedButton({ open("https://manage.altartoryev.com/privacy") }, Modifier.fillMaxWidth()) { Text("سياسة الخصوصية") }
        OutlinedButton({ open("https://manage.altartoryev.com/support") }, Modifier.fillMaxWidth()) { Text("الدعم") }
        OutlinedButton({ I18n.toggle() }, Modifier.fillMaxWidth()) { Text(if (I18n.isEn) "العربية (Arabic)" else "English (الإنجليزية)") }
        OutlinedButton({ m.signOut() }, Modifier.fillMaxWidth()) { Text("تسجيل الخروج") }
        TextButton({ onSub("delete") }, Modifier.fillMaxWidth()) { Text("طلب حذف حسابي", color = Color.Red) }
    }
}

@Composable
fun DeleteScreen(m: AppModel) {
    var pending by remember { mutableStateOf(false) }
    var pw by remember { mutableStateOf("") }
    var confirm by remember { mutableStateOf(false) }
    var issue by remember { mutableStateOf<String?>(null) }
    var working by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) { try { pending = Api.obj("/customer/account/deletion-status").o("request") != null } catch (_: Exception) {} }
    Screen {
        if (pending) {
            Card { H("طلب الحذف قيد المراجعة"); Text("إدارة المحطة بتراجع الطلب خلال يومين. بتقدر تلغيه قبل الموافقة.") }
            issue?.let { Text(it, color = Color.Red) }
            Primary("إلغاء طلب الحذف", loading = working) {
                working = true
                scope.launch {
                    try { Api.call("/customer/account/deletion-cancel", "POST", JSONObject()); pending = false; issue = null } catch (e: Exception) { issue = e.message }
                    working = false
                }
            }
        } else {
            Card {
                H("طلب حذف الحساب")
                Text("بعد موافقة الإدارة يُحذف حسابك. لازم يكون رصيد المحفظة صفر ولا توجد جلسة نشطة.", fontSize = 13.sp)
                Field("كلمة المرور", pw, { pw = it }, password = true)
            }
            issue?.let { Text(it, color = Color.Red) }
            Primary("إرسال طلب الحذف", enabled = pw.isNotBlank(), loading = working) { confirm = true }
        }
    }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false }, title = { Text("تأكيد طلب الحذف؟") }, text = { Text("سيُرسل الطلب للإدارة للموافقة.") },
        confirmButton = { TextButton({
            confirm = false; working = true
            scope.launch {
                try { Api.call("/customer/account/delete", "POST", jo("password" to pw, "confirmed" to true)); pending = true; pw = ""; issue = null } catch (e: Exception) { issue = e.message }
                working = false
            }
        }) { Text("إرسال", color = Color.Red) } },
        dismissButton = { TextButton({ confirm = false }) { Text("تراجع") } }
    )
}
