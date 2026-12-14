package com.altartoryev.station

import android.content.Context
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.Color
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

class Fld(
    val name: String, val label: String, val kind: String, val required: Boolean, val location: String?,
    val choices: List<String>, val children: List<Fld>, val initial: String?,
    val ge: Double?, val gt: Double?, val le: Double?, val lt: Double?, val minLen: Int?, val maxLen: Int?
)

class Svc(val id: String, val title: String, val group: String, val path: String, val method: String, val roles: List<String>,
          val parameters: List<Fld>, val fields: List<Fld>, val file: Boolean) {
    val isWrite get() = method != "GET"
}

val GROUP_ORDER = listOf("الحسابات وطلبات البيانات", "المحافظ والأرصدة", "السيارات والشواصي", "الشركات والأساطيل", "الجلسات والتقارير والفواتير",
    "الموظفون والبطاقات والشفتات", "الدور", "الحجوزات", "النقاط والعروض", "الأحمال والطوارئ", "الماكينات والمنافذ", "الصيانة والأعطال", "الإعلانات والخدمات", "إعدادات المحطة والسجلات")
private val CUSTOMER_HIDDEN = setOf("accounting_api.portal", "accounting_api.customer_invoice", "enterprise_api.customer_invoice_print", "qr_api.stop", "qr_api.status",
    "queue22.public", "enterprise_api.booking_capacity", "loyalty25.points", "loyalty25.request_reward")

private fun parseField(o: JSONObject): Fld {
    val ch = o.optJSONArray("choices"); val kids = o.optJSONArray("children")
    return Fld(o.s("name"), o.s("label", o.s("name")), o.s("kind", "text"), o.optBoolean("required"), o.optString("location").ifBlank { null },
        (0 until (ch?.length() ?: 0)).map { ch!!.get(it).toString() }, kids.objs().map { parseField(it) },
        if (o.has("initial") && !o.isNull("initial")) o.s("initial") else null,
        o.n("ge"), o.n("gt"), o.n("le"), o.n("lt"), o.n("min_length")?.toInt(), o.n("max_length")?.toInt())
}

object Catalog {
    var all: List<Svc> = emptyList()
    fun load(ctx: Context) {
        if (all.isNotEmpty()) return
        val arr = JSONArray(ctx.assets.open("catalog.json").bufferedReader().use { it.readText() })
        all = arr.objs().map { o ->
            val roles = o.optJSONArray("roles"); 
            Svc(o.s("id"), o.s("title"), o.s("group"), o.s("path"), o.s("method", "GET"), (0 until (roles?.length() ?: 0)).map { roles!!.getString(it) },
                o.optJSONArray("parameters").objs().map { parseField(it) }, o.optJSONArray("fields").objs().map { parseField(it) }, o.optBoolean("file"))
        }
    }
    fun visible(role: String, hasFleet: Boolean = true): List<Svc> = all.filter { s ->
        role in s.roles && !(role.startsWith("customer") && s.id in CUSTOMER_HIDDEN) && !(role.startsWith("customer") && s.group == "الشركات والأساطيل" && !hasFleet)
    }
}

val CHOICE_AR = mapOf("true" to "نعم", "false" to "لا", "add" to "إضافة", "deduct" to "خصم", "driver" to "سائق", "manager" to "مدير", "customer" to "زبون",
    "customer_vip" to "زبون مميز", "owner" to "مالك", "accountant" to "محاسب", "attendant" to "موظف ساحة", "low" to "منخفضة", "normal" to "عادية", "high" to "عالية")

class FormState {
    val values = mutableStateMapOf<String, String>()
    val counts = mutableStateMapOf<String, Int>()
    var lockedPayload: JSONObject? = null
    var lockedPath: String? = null

    fun init(fields: List<Fld>, prefix: String = "", body: Boolean = false) {
        for (f in fields) {
            val key = prefix + f.name
            when {
                f.kind == "array" -> counts[key] = 0
                f.kind == "object" -> init(f.children, "$key.", body)
                body && f.kind == "uuid" -> values[key] = UUID.randomUUID().toString()
                f.kind == "bool" || f.name in setOf("confirmed", "physically_verified", "exclusive_control", "verified_manually", "verified_vehicle", "allow_transfer", "auto_handover") -> values[key] = f.initial ?: "false"
                else -> values[key] = f.initial ?: ""
            }
        }
    }

    fun digits(t: String): String = buildString { for (c in t) { val d = Character.digit(c, 10); when { d >= 0 -> append(d); c == '٫' || c == ',' -> append('.'); else -> append(c) } } }

    fun payload(fields: List<Fld>, prefix: String = ""): JSONObject {
        val out = JSONObject()
        for (f in fields) {
            val key = prefix + f.name
            if (f.kind == "array") {
                val count = counts[key] ?: 0
                if (f.minLen != null && count < f.minLen) throw ApiError("${f.label}: أضف ${f.minLen} بنود على الأقل")
                if (count == 0 && !f.required) continue
                val child = f.children.firstOrNull() ?: continue
                val arr = JSONArray()
                for (i in 0 until count) {
                    val rp = "$key.$i."
                    if (child.kind == "object") arr.put(payload(child.children, rp))
                    else payload(listOf(Fld("item", child.label, child.kind, child.required, null, child.choices, emptyList(), null, child.ge, child.gt, child.le, child.lt, child.minLen, child.maxLen)), rp).opt("item")?.let { arr.put(it) }
                }
                out.put(f.name, arr); continue
            }
            if (f.kind == "object") { out.put(f.name, payload(f.children, "$key.")); continue }
            val entered = values[key].orEmpty()
            val raw = if (f.name.contains("password") || f.name == "confirmation") entered else entered.trim()
            if (raw.isEmpty()) { if (f.required) throw ApiError("أكمل حقل ${f.label}"); continue }
            if (f.kind == "bool") { out.put(f.name, raw == "true"); continue }
            if (f.kind in listOf("integer", "number", "decimal")) {
                val d = digits(raw); val n = d.toDoubleOrNull() ?: throw ApiError("${f.label}: أدخل رقمًا صحيحًا")
                if (f.ge != null && n < f.ge) throw ApiError("${f.label}: الحد الأدنى ${f.ge}")
                if (f.gt != null && n <= f.gt) throw ApiError("${f.label}: يجب أن تزيد القيمة عن ${f.gt}")
                if (f.le != null && n > f.le) throw ApiError("${f.label}: الحد الأعلى ${f.le}")
                if (f.lt != null && n >= f.lt) throw ApiError("${f.label}: يجب أن تقل القيمة عن ${f.lt}")
                when (f.kind) { "integer" -> out.put(f.name, d.toLongOrNull() ?: throw ApiError("${f.label}: أدخل عددًا صحيحًا")); "decimal" -> out.put(f.name, d); else -> out.put(f.name, n) }
            } else {
                if (f.minLen != null && raw.length < f.minLen) throw ApiError("${f.label}: أدخل ${f.minLen} أحرف على الأقل")
                if (f.maxLen != null && raw.length > f.maxLen) throw ApiError("${f.label}: الحد الأعلى ${f.maxLen} حرف")
                if (f.kind == "choice" && f.choices.isNotEmpty() && raw !in f.choices) throw ApiError("اختر قيمة صالحة لحقل ${f.label}")
                out.put(f.name, if (f.name.endsWith("_jod")) digits(raw) else raw)
            }
        }
        return out
    }
}

// ---------- UI ----------
@Composable
fun FieldEditor(form: FormState, f: Fld, prefix: String = "") {
    val key = prefix + f.name
    val label = f.label + if (f.required) " *" else ""
    when (f.kind) {
        "bool" -> Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
            Text(f.label, Modifier.weight(1f)); Switch(form.values[key] == "true", { form.values[key] = if (it) "true" else "false" })
        }
        "choice" -> Dropdown(label, listOf("" to "—") + f.choices.map { it to (CHOICE_AR[it] ?: it) }, form.values[key].orEmpty()) { form.values[key] = it }
        "uuid" -> if (f.location != null) Field(label, form.values[key].orEmpty(), { form.values[key] = it })
        "object" -> Card { H(f.label); f.children.forEach { FieldEditor(form, it, "$key.") } }
        "array" -> Card {
            H(f.label)
            val n = form.counts[key] ?: 0
            val child = f.children.firstOrNull()
            for (i in 0 until n) {
                Card {
                    Sub("بند ${i + 1}")
                    if (child?.kind == "object") child.children.forEach { FieldEditor(form, it, "$key.$i.") }
                    else if (child != null) FieldEditor(form, Fld("item", child.label, child.kind, child.required, null, child.choices, emptyList(), null, null, null, null, null, null, null), "$key.$i.")
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton({
                    form.counts[key] = n + 1
                    if (child != null) { if (child.kind == "object") form.init(child.children, "$key.$n.", true) else form.values["$key.$n.item"] = "" }
                }) { Text("إضافة بند") }
                if (n > 0) OutlinedButton({ form.counts[key] = n - 1 }) { Text("حذف الأخير") }
            }
        }
        "integer", "number", "decimal" -> Field(label, form.values[key].orEmpty(), { form.values[key] = it }, numeric = true)
        "date" -> Field("$label (YYYY-MM-DD)", form.values[key].orEmpty(), { form.values[key] = it })
        "datetime" -> Field("$label (YYYY-MM-DDTHH:MM)", form.values[key].orEmpty(), { form.values[key] = it })
        else -> Field(label, form.values[key].orEmpty(), { form.values[key] = it }, password = f.name.contains("password") || f.name == "confirmation")
    }
}

@Composable
fun ServicesHome(m: AppModel, initialGroup: String? = null) {
    val ctx = LocalContext.current
    LaunchedEffect(Unit) { Catalog.load(ctx) }
    val hasFleet = m.fleet?.o("fleet") != null
    val services = remember(m.role, hasFleet, Catalog.all.size) { Catalog.visible(m.role, hasFleet) }
    var query by remember { mutableStateOf("") }
    var group by remember { mutableStateOf(initialGroup) }
    var service by remember { mutableStateOf<Svc?>(null) }
    androidx.activity.compose.BackHandler(enabled = service != null || group != null) { if (service != null) service = null else group = null }
    when {
        service != null -> ServiceScreen(m, service!!)
        else -> Screen {
            Field("ابحث عن خدمة…", query, { query = it })
            val groups = (GROUP_ORDER + services.map { it.group }.distinct().filter { it !in GROUP_ORDER }).filter { g -> services.any { it.group == g } }
            if (query.isNotBlank()) {
                services.filter { it.title.contains(query) || it.group.contains(query) }.forEach { s -> Card(onClick = { service = s }) { H(s.title); Sub(s.group) } }
            } else if (group == null) {
                groups.forEach { g -> Card(onClick = { group = g }) { H(g); Sub("${services.count { it.group == g }} خدمة") } }
            } else {
                Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) { TextButton({ group = null }) { Text("رجوع") }; H(group!!) }
                services.filter { it.group == group }.forEach { s -> Card(onClick = { service = s }) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { H(s.title); Pill(if (s.isWrite) "إجراء" else if (s.file) "ملف" else "عرض", if (s.isWrite) Orange else Blue) }
                } }
            }
        }
    }
}

@Composable
fun ServiceScreen(m: AppModel, s: Svc) {
    val form = remember(s.id) { FormState().also { it.init(s.parameters); it.init(s.fields, "", true) } }
    var result by remember(s.id) { mutableStateOf<Any?>(null) }
    var error by remember(s.id) { mutableStateOf<String?>(null) }
    var working by remember(s.id) { mutableStateOf(false) }
    var done by remember(s.id) { mutableStateOf(false) }
    var confirm by remember(s.id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val params = s.parameters.filter { it.name !in listOf("export", "offset", "limit") }

    fun requestPath(export: Boolean = false): String {
        val values = form.payload(s.parameters)
        var path = s.path; val q = mutableListOf<String>()
        for (f in s.parameters) {
            val v = values.opt(f.name) ?: continue
            val t = v.toString()
            if (f.location == "path") path = path.replace("{${f.name}}", java.net.URLEncoder.encode(t, "UTF-8"))
            else if (f.name != "export") q.add(f.name + "=" + java.net.URLEncoder.encode(t, "UTF-8"))
        }
        if (export) q.add("export=true")
        return if (q.isEmpty()) path else path + "?" + q.joinToString("&")
    }
    fun run(export: Boolean = false) {
        if (working || done) return
        scope.launch {
            working = true; error = null
            try {
                val path = form.lockedPath ?: requestPath(export)
                val body = form.lockedPayload ?: form.payload(s.fields)
                if (s.isWrite) { form.lockedPath = path; form.lockedPayload = body }
                if (s.file || export) { val name = Api.download(path); m.message = "انحفظ الملف بالتنزيلات: $name" }
                else {
                    result = Api.call(path, s.method, if (s.isWrite) body else null)
                    if (s.isWrite) { done = true; m.refresh() }
                }
            } catch (e: Exception) {
                error = e.message
                if (e is ApiError && e.code in listOf(400, 401, 403, 404, 422, 429)) { form.lockedPath = null; form.lockedPayload = null }
            }
            working = false
        }
    }
    LaunchedEffect(s.id) { if (!s.isWrite && !s.file && params.none { it.required }) run() }
    Screen {
        H(s.title)
        if (params.isNotEmpty()) Card { H(if (s.isWrite) "اختيار السجل" else "البحث والفترة"); params.forEach { FieldEditor(form, it) } }
        if (s.fields.isNotEmpty()) Card { H("البيانات"); s.fields.forEach { FieldEditor(form, it) } }
        error?.let { Text(it, color = Color.Red, fontSize = 13.sp) }
        if (done) Card { Text("تم حفظ العملية واستلام رد الخادم", color = Green, fontWeight = FontWeight.Bold) }
        Primary(if (s.isWrite) "مراجعة وتنفيذ" else if (s.file) "تجهيز الملف" else "عرض", enabled = !done, loading = working) {
            if (s.isWrite) { try { form.payload(s.fields); requestPath(); error = null; confirm = true } catch (e: Exception) { error = e.message } } else run()
        }
        result?.let { r ->
            ResultView(r)
            if (!s.isWrite && s.parameters.any { it.name == "export" }) OutlinedButton({ run(true) }, Modifier.fillMaxWidth()) { Text("تنزيل الكشف") }
            if (!s.isWrite && s.parameters.any { it.name == "offset" }) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                val size = form.values["limit"]?.toIntOrNull() ?: 50
                fun move(d: Int) { form.values["offset"] = maxOf(0, (form.values["offset"]?.toIntOrNull() ?: 0) + d * size).toString(); run() }
                TextButton({ move(-1) }, enabled = (form.values["offset"]?.toIntOrNull() ?: 0) > 0 && !working) { Text("السابق") }
                TextButton({ move(1) }, enabled = !working) { Text("التالي") }
            }
        }
    }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false }, title = { Text("تأكيد: ${s.title}") },
        text = { Text("سيُنفذ الطلب على حساب المحطة الحالي.") },
        confirmButton = { TextButton({ confirm = false; run() }) { Text("تأكيد التنفيذ", color = Color.Red) } },
        dismissButton = { TextButton({ confirm = false }) { Text("رجوع") } }
    )
}

private fun scalar(v: Any?): String? = when (v) {
    null, JSONObject.NULL -> null
    is Boolean -> if (v) "نعم" else "لا"
    is Double -> if (v == Math.floor(v) && Math.abs(v) < 1e15) v.toLong().toString() else String.format(java.util.Locale.US, "%.3f", v).trimEnd('0').trimEnd('.')
    is JSONObject, is JSONArray -> null
    else -> v.toString().replace('T', ' ').take(160)
}

@Composable
fun ObjCard(o: JSONObject, title: String? = null) {
    Card {
        title?.let { H(it) }
        var shown = 0
        val it = o.keys()
        while (it.hasNext() && shown < 16) {
            val k = it.next(); val v = o.opt(k)
            val t = scalar(v)
            if (t != null) { Line(k, t); shown++ }
            else if (v is JSONObject) { val inner = v.keys().asSequence().mapNotNull { kk -> scalar(v.opt(kk))?.let { "$kk=$it" } }.take(6).joinToString(" · "); if (inner.isNotBlank()) { Line(k, inner); shown++ } }
            else if (v is JSONArray && v.length() > 0) { Line(k, "${v.length()} عنصر"); shown++ }
        }
    }
}

@Composable
fun ResultView(v: Any?) {
    when (v) {
        is JSONArray -> { if (v.length() == 0) Card { Text("لا توجد نتائج") }; for (i in 0 until v.length()) { val e = v.opt(i); if (e is JSONObject) ObjCard(e) else Card { Text(e.toString()) } } }
        is JSONObject -> {
            val top = JSONObject(); val lists = mutableListOf<Pair<String, JSONArray>>()
            val keys = v.keys()
            while (keys.hasNext()) { val k = keys.next(); val x = v.opt(k); if (x is JSONArray && x.length() > 0 && x.opt(0) is JSONObject) lists.add(k to x) else top.put(k, x) }
            if (top.length() > 0) ObjCard(top)
            for ((k, arr) in lists) { H(k); ResultView(arr) }
            if (top.length() == 0 && lists.isEmpty()) Card { Text("لا توجد بيانات") }
        }
        else -> Card { Text(v?.toString() ?: "تم") }
    }
}
