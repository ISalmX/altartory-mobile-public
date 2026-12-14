package com.altartoryev.station

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

fun dt(raw: String): String = try {
    if (raw.isBlank()) "—" else DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss").withZone(ZoneId.of("Asia/Amman")).format(Instant.parse(raw))
} catch (_: Exception) { raw.take(19).replace('T', ' ') }

fun hms(sec: Long): String { val s = if (sec < 0) 0 else sec; return String.format(java.util.Locale.US, "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }

// ---------- Sign in (same layout as the iPhone app) ----------
@Composable
fun GlassField(label: String, icon: androidx.compose.ui.graphics.vector.ImageVector, value: String, onChange: (String) -> Unit, hint: String, password: Boolean = false, visible: Boolean = false, onToggle: (() -> Unit)? = null) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = Ink)
        Surface(shape = RoundedCornerShape(15.dp), color = Color(0xB8FFFFFF), border = BorderStroke(1.dp, Brand.copy(alpha = 0.18f))) {
            Row(Modifier.fillMaxWidth().heightIn(min = 51.dp).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Icon(icon, null, tint = Brand, modifier = Modifier.size(20.dp))
                BasicTextField(value, onChange, Modifier.weight(1f), singleLine = true, textStyle = androidx.compose.ui.text.TextStyle(fontSize = 15.sp, color = Ink),
                    cursorBrush = SolidColor(Brand),
                    visualTransformation = if (password && !visible) PasswordVisualTransformation() else VisualTransformation.None,
                    keyboardOptions = KeyboardOptions(keyboardType = if (password) KeyboardType.Password else KeyboardType.Phone),
                    decorationBox = { inner -> Box { if (value.isEmpty()) Text(hint, fontSize = 15.sp, color = Muted.copy(alpha = 0.6f)); inner() } })
                if (onToggle != null) IconButton(onToggle) { Icon(if (visible) Icons.Filled.VisibilityOff else Icons.Filled.Visibility, if (visible) "إخفاء كلمة المرور" else "إظهار كلمة المرور", tint = Brand) }
            }
        }
    }
}

@Composable
fun LoginScreen(m: AppModel, onRegister: () -> Unit) {
    var id by remember { mutableStateOf("") }
    var pw by remember { mutableStateOf("") }
    var remember by remember { mutableStateOf(true) }
    var visible by remember { mutableStateOf(false) }
    var recovery by remember { mutableStateOf(false) }
    val can = !m.busy && id.trim().isNotEmpty() && pw.isNotEmpty()
    Box(Modifier.fillMaxSize().background(BgBrush)) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Box(Modifier.fillMaxWidth().height(170.dp)) {
            Image(painterResource(R.drawable.station_hero), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            Box(Modifier.fillMaxWidth().height(60.dp).align(Alignment.BottomCenter).background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xC7FFFFFF)))))
        }
        Surface(Modifier.padding(horizontal = 16.dp).negTop(8.dp).widthIn(max = 520.dp).fillMaxWidth().align(Alignment.CenterHorizontally), shape = RoundedCornerShape(30.dp), color = Color.White, border = BorderStroke(1.dp, CardBorder)) {
            Column(Modifier.padding(start = 22.dp, end = 22.dp, bottom = 20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.negTop(36.dp)) { BrandMark(72.dp) }
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("الترتوري", fontSize = 23.sp, fontWeight = FontWeight.ExtraBold, color = Ink)
                    Text("أهلًا بعودتك", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = Ink)
                    Text("اشحن بثقة، وتابع كل تفاصيلك", fontSize = 13.sp, color = Muted)
                }
                Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
                    GlassField("رقم الهاتف أو اسم المستخدم", Icons.Filled.Phone, id, { id = it }, "0791234567")
                    GlassField("كلمة المرور", Icons.Filled.Lock, pw, { pw = it }, "أدخل كلمة المرور", password = true, visible = visible, onToggle = { visible = !visible })
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Switch(remember, { remember = it }, Modifier.height(28.dp), colors = SwitchDefaults.colors(checkedTrackColor = Brand))
                            Spacer(Modifier.width(8.dp)); Text("ابقني مسجلًا", fontSize = 12.sp)
                        }
                        TextButton({ recovery = true }) { Text("نسيت كلمة المرور؟", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Brand) }
                    }
                    m.message?.let { Text(it, color = Color.Red, fontSize = 13.sp) }
                    Primary("تسجيل الدخول", enabled = can, loading = m.busy) { m.signIn(id, pw) }
                    Secondary("إنشاء حساب جديد", Icons.Filled.PersonAdd, enabled = !m.busy) { onRegister() }
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Icon(Icons.Filled.VerifiedUser, null, tint = Brand, modifier = Modifier.size(15.dp)); Text("حسابك بأمان", fontSize = 12.sp, color = Brand)
                }
            }
        }
        Spacer(Modifier.height(16.dp))
    }
    LangButton(Modifier.align(Alignment.TopEnd).systemBarsPadding().padding(6.dp))
    }
    if (recovery) AlertDialog(onDismissRequest = { recovery = false }, title = { Text("استعادة كلمة المرور") },
        text = { Text("تقدر إدارة المحطة تصدرلك كلمة مرور مؤقتة بعد التحقق من حسابك. ادخل فيها ثم غيّرها من شاشة الدخول.") },
        confirmButton = { TextButton({ recovery = false }) { Text("العودة لتسجيل الدخول", color = Brand) } })
}

// ---------- Live charging card ----------
@Composable
fun LiveLoop(m: AppModel) {
    val owner = LocalContext.current as? LifecycleOwner
    LaunchedEffect(owner) {
        owner?.lifecycle?.repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { delay(5000); m.pollLive() } }
    }
}

@Composable
fun LiveCard(m: AppModel, s: JSONObject) {
    val tel = s.o("telemetry"); val bill = s.o("billing")
    fun t(k: String) = tel?.o(k)?.n("value")
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) { while (true) { delay(1000); now = System.currentTimeMillis() } }
    val base = s.n("elapsed_seconds")
    val elapsed = base?.let { (it + (now - m.liveAt) / 1000.0).toLong() }
    val id = s.s("id")
    val charger = m.portal.arr("chargers").firstOrNull { it.s("charger_id") == s.s("charger_id") && it.n("connector_id") == s.n("connector_id") }
    val name = charger?.s("display_name").orEmpty().ifBlank { s.s("charger_name", s.s("display_name", s.s("charger_id", "شحن مباشر"))) }
    val pending = id in m.stopPending
    var details by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf(false) }
    Card {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Text(name, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = Ink, modifier = Modifier.weight(1f)); Pill("قيد الشحن", Green)
        }
        Sub("جلسة #$id · الفرد ${s.s("connector_id")}")
        if (s.s("vehicle_plate").isNotBlank()) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Icon(Icons.Filled.DirectionsCar, null, Modifier.size(16.dp), tint = Ink); Text(s.s("vehicle_plate"), fontSize = 12.sp)
        }
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Orange.copy(alpha = 0.07f)).padding(14.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Sub("نسبة البطارية")
            Text(t("soc_percent")?.let { num(it, 0) + "%" } ?: "—", fontSize = 30.sp, fontWeight = FontWeight.Bold, color = Orange)
            t("soc_percent")?.let { LinearProgressIndicator(progress = { (it / 100).toFloat().coerceIn(0f, 1f) }, Modifier.fillMaxWidth(), color = Orange) }
        }
        val items = listOf(
            "الطاقة المسلّمة" to (s.n("delivered_kwh")?.let { num(it, 3) + " kWh" } ?: "غير متاحة"),
            "المبلغ الجاري" to (bill?.n("amount_jod")?.let { money(it) } ?: "بانتظار التسعير"),
            "قدرة الشحن" to (t("power_kw")?.let { num(it, 1) + " kW" } ?: "—"),
            "التيار" to (t("current_a")?.let { num(it, 1) + " A" } ?: "—"),
            "الجهد" to (t("voltage_v")?.let { num(it, 1) + " V" } ?: "—"),
            "مدة الجلسة" to (elapsed?.let { hms(it) } ?: "—")
        )
        items.chunked(2).forEach { pair ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                pair.forEach { (k, v) -> Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Sub(k); Text(v, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = Ink, textAlign = TextAlign.Center)
                } }
            }
        }
        val last = tel?.o("energy_wh")?.s("sampled_at").orEmpty().ifBlank { bill?.s("through").orEmpty() }
        Sub("آخر قراءة: " + dt(last))
        if (s.optBoolean("energy_stale")) Text("قراءة الطاقة قديمة؛ المعروض آخر قيمة مستلمة", fontSize = 12.sp, color = Orange)
        Text(if (m.liveError) "تعذر تحديث القراءات؛ المعروض آخر بيانات مستلمة." else "تحديث تلقائي كل 5 ثوانٍ · المبلغ الجاري غير نهائي", fontSize = 11.sp, color = Muted)
        if (details) {
            Divider(color = Brand.copy(alpha = 0.12f))
            Line("رقم الجلسة", "#$id"); Line("الشاحن", name); Line("الموصل", s.s("connector_id")); Line("السيارة", s.s("vehicle_plate", "غير محددة"))
            Line("رقم الشاصي", s.s("vehicle_chassis", "—")); Line("بدأ الشحن", dt(s.s("started_at"))); Line("مدة الشحن", elapsed?.let { hms(it) } ?: "—")
            Line("الطاقة المسلّمة", s.n("delivered_kwh")?.let { num(it, 3) + " kWh" } ?: "—"); Line("المبلغ الجاري", bill?.n("amount_jod")?.let { money(it) } ?: "بانتظار التسعير")
            Line("آخر قراءة", dt(last)); Line("قدرة الشحن", t("power_kw")?.let { num(it, 2) + " kW" } ?: "—"); Line("نسبة البطارية", t("soc_percent")?.let { num(it, 0) + "%" } ?: "—")
            Line("التيار", t("current_a")?.let { num(it, 1) + " A" } ?: "—"); Line("الجهد", t("voltage_v")?.let { num(it, 1) + " V" } ?: "—")
        }
        val temps = s.o("temperature97")?.arr("readings").orEmpty().filter { it.n("value_c") != null }
        if (temps.isNotEmpty()) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) { Icon(Icons.Filled.Thermostat, null, Modifier.size(16.dp), tint = Ink); Text("قراءات الحرارة", fontSize = 14.sp, fontWeight = FontWeight.Bold) }
            temps.forEach { Line(it.s("label"), num(it.n("value_c"), 1) + " °C" + if (it.optBoolean("stale")) " · قديمة" else "") }
            Sub("حرارة المخرج ليست بالضرورة حرارة بطارية السيارة.")
        }
        if (m.role in listOf("customer", "customer_vip", "owner", "manager", "attendant"))
            Secondary(if (pending) "طلب الإيقاف مسجل · بانتظار الشاحن" else "إيقاف الشحن", color = Color.Red, enabled = !m.busy && !pending) { confirm = true }
        TextButton({ details = !details }, Modifier.fillMaxWidth()) { Text(if (details) "إخفاء التفاصيل" else "تفاصيل الشحن", color = Brand) }
    }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false }, title = { Text("إيقاف جلسة #$id · الفرد ${s.s("connector_id")}؟") },
        text = { Text("انتظر تأكيد الشاحن وانتهاء الجلسة. قبول الطلب لا يعني أن الشحن توقف.") },
        confirmButton = { TextButton({ confirm = false; m.stop(id) }) { Text("إرسال طلب الإيقاف", color = Color.Red) } },
        dismissButton = { TextButton({ confirm = false }) { Text("إلغاء") } }
    )
}

// ---------- Customer shell ----------
@Composable
fun CustomerApp(m: AppModel) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var sub by remember { mutableStateOf<String?>(null) }
    val snack = remember { SnackbarHostState() }
    LaunchedEffect(m.message) { m.message?.let { snack.showSnackbar(tr(it)); m.message = null } }
    LiveLoop(m)
    BackHandler(enabled = sub != null) { sub = null }
    val subTitles = mapOf("wallet" to "المحفظة", "points" to "نقاطي", "manual" to "اختيار الشاحن يدويًا", "delete" to "حذف الحساب", "help" to "طلب مساعدة من المحطة",
        "coupons" to "كوبوناتي", "services" to "كل خدماتي", "fleet" to "حساب الشركة والأسطول", "offers" to "العروض", "notices" to "الإشعارات والإعلانات")
    val tabTitles = listOf(null, "جلساتي", "الدور", "النقاط والمكافآت", "حسابي")
    val tabs = listOf(Triple(0, "الرئيسية", Icons.Filled.Home), Triple(1, "جلساتي", Icons.Filled.ReceiptLong), Triple(2, "الدور", Icons.Filled.Groups), Triple(3, "المكافآت", Icons.Filled.Stars), Triple(4, "حسابي", Icons.Filled.AccountCircle))
    Box(Modifier.fillMaxSize().background(BgBrush)) {
        Column(Modifier.fillMaxSize().systemBarsPadding()) {
            if (sub == null) AppTopBar("أهلًا " + m.name.split(" ").firstOrNull().orEmpty(), "معك في كل رحلة كهربائية", { sub = "notices" }, { m.refresh() }, { m.signOut() })
            Box(Modifier.weight(1f)) {
                CompositionLocalProvider(LocalHeader provides Header(if (sub != null) subTitles[sub] else tabTitles[tab], if (sub != null) ({ sub = null }) else null)) {
                    when (sub) {
                        "wallet" -> WalletScreen(m)
                        "points" -> PointsScreen(m)
                        "manual" -> ManualScreen(m) { sub = null }
                        "delete" -> DeleteScreen(m)
                        "help" -> HelpScreen(m)
                        "coupons" -> CouponsScreen(m)
                        "services" -> ServicesHome(m)
                        "fleet" -> ServicesHome(m, "الشركات والأسطول")
                        "offers" -> ServicesHome(m, "النقاط والعروض")
                        "notices" -> NoticesScreen()
                        else -> when (tab) {
                            0 -> HomeTab(m, onSub = { sub = it }, onTab = { tab = it })
                            1 -> SessionsTab()
                            2 -> QueueTab(m)
                            3 -> RewardsTab(m, onSub = { sub = it })
                            else -> AccountTab(m, onSub = { sub = it })
                        }
                    }
                }
                if (m.busy) LinearProgressIndicator(Modifier.fillMaxWidth().align(Alignment.TopCenter), color = Brand)
            }
            if (sub == null) GlassTabBar(tabs, tab) { tab = it }
        }
        SnackbarHost(snack, Modifier.align(Alignment.BottomCenter).systemBarsPadding().padding(bottom = 80.dp))
    }
    m.pendingOutlet?.let { o ->
        AlertDialog(
            onDismissRequest = { m.pendingOutlet = null },
            title = { Text("اختَر السيارة لطلب الشحن") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("${o.s("display_name", o.s("charger_id"))} · الفرد ${o.s("connector_id")}")
                    Text("لن يبدأ الشحن إلا بعد تأكيد السيارة وإرسال الطلب.", fontSize = 12.sp)
                    val sel = m.vehicles.filter { it.s("id") == m.selectedVehicle } + m.vehicles.filter { it.s("id") != m.selectedVehicle }
                    sel.forEach { v -> Button({ v.s("id").toIntOrNull()?.let { m.startCharge(it) } }, Modifier.fillMaxWidth(), enabled = !m.busy, colors = ButtonDefaults.buttonColors(containerColor = Brand)) { Text(vehicleLabel(v)) } }
                }
            },
            confirmButton = {}, dismissButton = { TextButton({ m.pendingOutlet = null }) { Text("إلغاء") } }
        )
    }
}

@Composable
fun scanLauncher(onCode: (String) -> Unit): () -> Unit {
    val launcher = androidx.activity.compose.rememberLauncherForActivityResult(ScanContract()) { r -> r.contents?.let(onCode) }
    return { launcher.launch(ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE).setPrompt("وجّه الكاميرا نحو رمز QR على الشاحن").setBeepEnabled(false).setOrientationLocked(false)) }
}

// ---------- Home ----------
@Composable
fun HomeTab(m: AppModel, onSub: (String) -> Unit, onTab: (Int) -> Unit) {
    val scan = scanLauncher { code -> m.scan(code) }
    var vmenu by remember { mutableStateOf(false) }
    val car = m.vehicles.firstOrNull { it.s("id") == m.selectedVehicle } ?: m.vehicles.firstOrNull()
    val groups = m.queueSummary.o("groups")
    val availableText = groups?.let { g -> val v = listOf("GBT", "CCS1", "CCS2", "NACS", "Type2").mapNotNull { g.o(it)?.n("available") }; if (v.isEmpty()) null else "${v.sum().toInt()} متاح" } ?: "غير متوفر حاليًا"
    val queueText = m.queue.arr("items").firstOrNull()?.let { r ->
        when (r.s("state")) { "called" -> "حان دورك · أكّد حضورك"; "admitted" -> "تم تأكيد حضورك"; "paused" -> "دورك مؤجّل"; "waiting" -> if ((r.n("ahead") ?: 0.0) > 0) "أمامك ${r.s("ahead")}" else "بانتظار النداء"; else -> "احجز دورك" }
    } ?: "احجز دورك"
    Screen {
        Image(painterResource(R.drawable.station_hero), "محطة الترتوري", Modifier.fillMaxWidth().height(150.dp).clip(RoundedCornerShape(24.dp)), contentScale = ContentScale.Crop)
        Card(onClick = null) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).clickable { onSub("wallet") }.padding(2.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                    Icon(Icons.Filled.AccountBalanceWallet, null, tint = Brand, modifier = Modifier.size(26.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text("رصيدك", fontSize = 12.sp, color = Ink.copy(alpha = 0.7f)); Text(money(m.available), fontSize = 16.sp, fontWeight = FontWeight.Bold, color = Ink) }
                }
                Box(Modifier.padding(horizontal = 13.dp).width(1.dp).height(39.dp).background(Brand.copy(alpha = 0.18f)))
                Row(Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).clickable { onSub("points") }.padding(2.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Filled.Stars, null, tint = Color(0xFFEB9E0D), modifier = Modifier.size(28.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text("نقاطك", fontSize = 12.sp, color = Ink.copy(alpha = 0.7f)); Text(num(m.points.n("available") ?: m.points.n("balance")), fontSize = 16.sp, fontWeight = FontWeight.Bold, color = Ink) }
                }
            }
        }
        Box {
            Card(onClick = { if (m.vehicles.isNotEmpty()) vmenu = true }, radius = 20.dp) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.size(37.dp).clip(CircleShape).background(Brand.copy(alpha = 0.08f)), contentAlignment = Alignment.Center) { Icon(Icons.Filled.DirectionsCar, null, tint = Brand, modifier = Modifier.size(23.dp)) }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) { Text("سيارتي", fontSize = 12.sp, color = Ink.copy(alpha = 0.7f)); Text(car?.let { vehicleLabel(it) } ?: "لا توجد سيارة", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Ink) }
                    Icon(Icons.Filled.ExpandMore, null, tint = Brand)
                }
            }
            DropdownMenu(vmenu, { vmenu = false }) { m.vehicles.forEach { v -> DropdownMenuItem(text = { Text(vehicleLabel(v)) }, onClick = { m.selectedVehicle = v.s("id"); vmenu = false }) } }
        }
        if (m.fleet?.o("fleet") != null) ServiceTile("حساب الشركة والأسطول", "السيارات والشحنات والفواتير", Icons.Filled.Apartment) { onSub("fleet") }
        Column(Modifier.fillMaxWidth().clickable(enabled = !m.busy) { scan() }.padding(vertical = 4.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Box(Modifier.size(132.dp).clip(CircleShape).background(Brush.linearGradient(listOf(BrandDeep, Brand))).padding(3.dp).clip(CircleShape).background(Color.Transparent)
                .then(Modifier), contentAlignment = Alignment.Center) {
                Surface(Modifier.fillMaxSize(), shape = CircleShape, color = Color.Transparent, border = BorderStroke(2.dp, Color(0xF2FFFFFF))) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                        Icon(Icons.Filled.QrCodeScanner, null, tint = Color.White, modifier = Modifier.size(38.dp)); Spacer(Modifier.height(5.dp))
                        Text("امسح QR", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Color.White); Text("وابدأ الشحن", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = Color.White)
                    }
                }
            }
            Text("اختر الفرد وأكد طلب الشحن", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = Brand)
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ServiceTile("المنافذ المتاحة", availableText, Icons.Filled.ElectricalServices, Green, Modifier.weight(1f)) { onSub("manual") }
            ServiceTile("الدور", queueText, Icons.Filled.Groups, Brand, Modifier.weight(1f)) { onTab(2) }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ServiceTile("المساعدة", "تواصل مع موظفي المحطة", Icons.Filled.SupportAgent, Brand, Modifier.weight(1f)) { onSub("help") }
            ServiceTile("الكوبونات", "عروضك ومكافآتك", Icons.Filled.ConfirmationNumber, Color(0xFFD67A05), Modifier.weight(1f)) { onSub("coupons") }
        }
        TextButton({ onSub("manual") }, Modifier.fillMaxWidth().heightIn(min = 44.dp)) { Text("الرمز تالف؟ اختر الشاحن يدويًا", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = Ink) }
        m.qrRequests.firstOrNull()?.let { r -> Card { H("آخر طلب تشغيل"); Line("الحالة", statusAr(r.s("status", r.s("state")))); Sub(r.s("message", r.s("detail"))) } }
        if (m.active.isNotEmpty()) Text("شحنك الآن", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Ink)
        m.active.forEach { s -> key(s.s("id")) { LiveCard(m, s) } }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ServiceTile("كل خدماتي", "العروض والكشوفات والطلبات", Icons.Filled.GridView, Brand, Modifier.weight(1f)) { onSub("services") }
            ServiceTile("مساعدة المحطة", "أرسل المشكلة وتابع الرد", Icons.Filled.SupportAgent, Brand, Modifier.weight(1f)) { onSub("help") }
        }
        if (m.active.isEmpty()) Card { Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) { Icon(Icons.Filled.PowerOff, null, tint = Muted); Text("ما عندك جلسة شحن نشطة", color = Muted, fontSize = 14.sp) } }
        if (m.vehicles.size > 1) Card { H("سياراتك"); m.vehicles.forEach { Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) { Icon(Icons.Filled.DirectionsCar, null, Modifier.size(18.dp)); Text(vehicleLabel(it), fontSize = 14.sp) } } }
        if (groups != null) Card {
            H("التوفّر حسب الموصل")
            listOf("GBT", "CCS1", "CCS2", "NACS", "Type2").forEach { t -> groups.o(t)?.let { g -> Line(t, "${g.s("available", "0")} متاح · ${g.s("waiting", "0")} بالانتظار") } }
        }
    }
}

// ---------- Rewards tab ----------
@Composable
fun RewardsTab(m: AppModel, onSub: (String) -> Unit) {
    Screen {
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Brush.linearGradient(listOf(Color(0xFFD15205), Brand))).padding(20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { Text("نقاط المكافآت", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = Color.White.copy(alpha = 0.9f)); Icon(Icons.Filled.Stars, null, tint = Color.White.copy(alpha = 0.8f)) }
            Text(num(m.points.n("available") ?: m.points.n("balance")), fontSize = 34.sp, fontWeight = FontWeight.Bold, color = Color.White)
            Text("الرصيد حسب سياسة المكافآت", fontSize = 11.sp, color = Color.White.copy(alpha = 0.88f))
        }
        ServiceTile("النقاط وسجل الحركات", "رصيدك وطلبات استبدال المكافآت", Icons.Filled.Stars, Color(0xFFD67A05)) { onSub("points") }
        ServiceTile("كوبوناتي", "الكوبونات المتاحة وسجل استخدامها", Icons.Filled.ConfirmationNumber, Brand) { onSub("coupons") }
        ServiceTile("العروض", "الشروط والعروض المتاحة لحسابك", Icons.Filled.Redeem, Brand) { onSub("offers") }
    }
}

// ---------- Notices ----------
@Composable
fun NoticesScreen() {
    var rows by remember { mutableStateOf<List<JSONObject>?>(null) }
    var issue by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { try { rows = Api.list("/customer/announcements") } catch (e: Exception) { issue = e.message } }
    Screen {
        issue?.let { Text(it, color = Color.Red) }
        if (rows?.isEmpty() == true) Card { Text("لا توجد إشعارات") }
        rows?.forEach { a -> Card { H(a.s("title", "إعلان")); Text(a.s("body", a.s("message")), fontSize = 13.sp); Sub(dt(a.s("created_at"))) } }
    }
}

// ---------- Help ----------
@Composable
fun HelpScreen(m: AppModel) {
    var message by remember { mutableStateOf("") }
    var sessionId by remember { mutableStateOf("") }
    var requestId by remember { mutableStateOf(java.util.UUID.randomUUID().toString()) }
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var issue by remember { mutableStateOf<String?>(null) }
    var sending by remember { mutableStateOf(false) }
    var tick by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tick) { try { rows = Api.list("/customer/mobile/requests") } catch (_: Exception) {} }
    Screen {
        Card {
            H("اكتب مشكلتك أو سؤالك")
            Field("رقم الجلسة إن وُجد", sessionId, { sessionId = it }, numeric = true)
            OutlinedTextField(message, { message = it }, Modifier.fillMaxWidth().heightIn(min = 120.dp), label = { Text("الرسالة") }, shape = RoundedCornerShape(15.dp),
                colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = Brand, focusedLabelColor = Brand, cursorColor = Brand))
            issue?.let { Text(it, color = Color.Red, fontSize = 13.sp) }
            Primary("إرسال الطلب", enabled = message.trim().length >= 3, loading = sending) {
                sending = true; issue = null
                scope.launch {
                    try {
                        val body = jo("request_id" to requestId, "kind" to "help", "message" to message.trim())
                        sessionId.trim().toIntOrNull()?.let { body.put("session_id", it) }
                        Api.call("/customer/mobile/requests", "POST", body)
                        requestId = java.util.UUID.randomUUID().toString(); message = ""; tick++; m.message = "تم تسجيل الطلب. تابع رد المحطة هنا"
                    } catch (e: Exception) { issue = e.message }
                    sending = false
                }
            }
        }
        if (rows.isNotEmpty()) H("طلباتي")
        rows.forEach { ObjCard(it) }
    }
}

// ---------- Coupons ----------
fun qrBitmap(text: String, size: Int = 512): android.graphics.Bitmap {
    val matrix = com.google.zxing.qrcode.QRCodeWriter().encode(text, com.google.zxing.BarcodeFormat.QR_CODE, size, size)
    val bmp = android.graphics.Bitmap.createBitmap(size, size, android.graphics.Bitmap.Config.ARGB_8888)
    for (x in 0 until size) for (y in 0 until size) bmp.setPixel(x, y, if (matrix.get(x, y)) android.graphics.Color.BLACK else android.graphics.Color.WHITE)
    return bmp
}

@Composable
fun CouponsScreen(m: AppModel) {
    var rows by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var issue by remember { mutableStateOf<String?>(null) }
    var sessionId by remember { mutableStateOf("") }
    var claiming by remember { mutableStateOf(false) }
    var tick by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tick) { try { rows = Api.list("/customer/mobile/coupons"); issue = null } catch (e: Exception) { issue = e.message } }
    Screen {
        Card {
            H("استلام كوبون")
            Sub("اكتب رقم جلسة شحن مؤهلة لاستلام كوبون المشروب.")
            Field("رقم الجلسة", sessionId, { sessionId = it }, numeric = true)
            Primary("استلام الكوبون", enabled = sessionId.trim().toIntOrNull() != null, loading = claiming) {
                claiming = true
                scope.launch {
                    try { Api.call("/customer/mobile/coupons/claim", "POST", jo("session_id" to sessionId.trim().toInt())); tick++; issue = null } catch (e: Exception) { issue = e.message }
                    claiming = false
                }
            }
        }
        issue?.let { Text(it, color = Color.Red) }
        if (rows.isEmpty() && issue == null) Card { Text("لا توجد كوبونات") }
        rows.forEach { r ->
            Card {
                H(r.s("title", "كوبون"))
                val choices = r.optJSONArray("choices"); if (choices != null) Sub("الخيارات: " + (0 until choices.length()).joinToString("، ") { choices.optString(it) })
                if (r.isNull("used_at") || r.s("used_at").isBlank()) {
                    val bmp = remember(r.s("id")) { qrBitmap("tartory-coupon:" + r.s("id")) }
                    Image(bmp.asImageBitmap(), "رمز الكوبون", Modifier.size(190.dp).background(Color.White).padding(8.dp).align(Alignment.CenterHorizontally))
                    Sub(r.s("id")); Text("اعرض الرمز للموظف عند استلام المشروب", fontSize = 12.sp, color = Muted)
                } else Pill("مستخدم", Muted)
                Sub("الصلاحية: " + dt(r.s("expires_at")))
            }
        }
    }
}
