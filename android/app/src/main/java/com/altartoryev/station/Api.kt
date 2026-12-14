package com.altartoryev.station

import android.content.Context
import android.webkit.CookieManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.TimeUnit

class ApiError(message: String, val code: Int = 0) : Exception(message)

fun JSONObject.s(key: String, fallback: String = ""): String {
    if (!has(key) || isNull(key)) return fallback
    val v = opt(key)
    return when (v) {
        is Double -> if (v == Math.floor(v) && Math.abs(v) < 1e15) v.toLong().toString() else v.toString()
        else -> v.toString()
    }
}
fun JSONObject.n(key: String): Double? {
    if (!has(key) || isNull(key)) return null
    return when (val v = opt(key)) {
        is Number -> v.toDouble()
        is String -> v.toDoubleOrNull()
        else -> null
    }
}
fun JSONObject.o(key: String): JSONObject? = optJSONObject(key)
fun JSONObject.arr(key: String): List<JSONObject> = optJSONArray(key).objs()
fun JSONArray?.objs(): List<JSONObject> {
    if (this == null) return emptyList()
    val out = ArrayList<JSONObject>()
    for (i in 0 until length()) optJSONObject(i)?.let { out.add(it) }
    return out
}
fun jo(vararg pairs: Pair<String, Any?>): JSONObject {
    val o = JSONObject()
    for ((k, v) in pairs) o.put(k, v ?: JSONObject.NULL)
    return o
}
fun money(v: Double?): String = if (v == null) "—" else String.format(java.util.Locale.US, "%.3f د.أ", v)
fun num(v: Double?, digits: Int = 2): String = if (v == null) "—" else String.format(java.util.Locale.US, "%.${digits}f", v)

object Api {
    private const val BASE = "https://manage.altartoryev.com"
    private lateinit var appContext: Context
    private val cookies: CookieManager by lazy { CookieManager.getInstance() }

    private val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(20, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS).writeTimeout(30, TimeUnit.SECONDS)
            .cookieJar(object : CookieJar {
                override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
                    for (c in cookies) this@Api.cookies.setCookie(url.toString(), c.toString())
                    this@Api.cookies.flush()
                }
                override fun loadForRequest(url: HttpUrl): List<Cookie> {
                    val raw = this@Api.cookies.getCookie(url.toString()) ?: return emptyList()
                    return raw.split("; ").mapNotNull { Cookie.parse(url, it) }
                }
            }).build()
    }

    fun init(context: Context) { appContext = context.applicationContext }

    /** Stable random id for this install; the server hashes it to block duplicate gift accounts. */
    val deviceId: String by lazy {
        val prefs = appContext.getSharedPreferences("station", Context.MODE_PRIVATE)
        prefs.getString("device147", null) ?: UUID.randomUUID().toString().also { prefs.edit().putString("device147", it).apply() }
    }

    fun clearSession() {
        cookies.removeAllCookies(null)
        cookies.flush()
    }

    suspend fun call(path: String, method: String = "GET", body: JSONObject? = null): Any? = withContext(Dispatchers.IO) {
        require(path.startsWith("/") && !path.startsWith("//"))
        val builder = Request.Builder().url(BASE + path)
            .header("Accept", "application/json")
            .header("X-EV-Request", "dashboard")
            .header("X-EV-Device", deviceId)
        if (method == "GET") builder.get()
        else builder.method(method, (body ?: JSONObject()).toString().toRequestBody("application/json".toMediaType()))
        try {
            client.newCall(builder.build()).execute().use { resp ->
                val text = resp.body?.string() ?: ""
                if (!resp.isSuccessful) {
                    var detail = ""
                    try {
                        val p = JSONObject(text)
                        detail = when (val d = p.opt("detail")) {
                            is String -> d
                            is JSONArray -> d.objs().joinToString("\n") { it.s("msg") }
                            else -> p.s("message")
                        }
                    } catch (_: Exception) {}
                    val msg = when {
                        detail.isNotBlank() -> detail
                        resp.code == 401 -> "انتهت الجلسة، سجّل الدخول من جديد"
                        resp.code == 403 -> "غير مسموح لهذا الحساب"
                        resp.code == 429 -> "محاولات كثيرة، انتظر قليلًا ثم أعد المحاولة"
                        resp.code >= 500 -> "الخادم مشغول، أعد المحاولة بعد قليل"
                        else -> "تعذّر تنفيذ الطلب (${resp.code})"
                    }
                    throw ApiError(msg, resp.code)
                }
                val t = text.trim()
                when {
                    t.isEmpty() -> JSONObject()
                    t.startsWith("[") -> JSONArray(t)
                    t.startsWith("{") -> JSONObject(t)
                    else -> null
                }
            }
        } catch (e: ApiError) { throw e }
        catch (e: java.io.IOException) { throw ApiError("لا يوجد اتصال بالخادم، تأكد من الإنترنت") }
    }
    /** Downloads a file into the phone's Downloads folder; returns the saved file name. */
    suspend fun download(path: String): String = withContext(Dispatchers.IO) {
        val req = Request.Builder().url(BASE + path).header("X-EV-Request", "dashboard").header("X-EV-Device", deviceId).get().build()
        try {
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) throw ApiError("تعذّر تجهيز الملف (${resp.code})", resp.code)
                val disp = resp.header("Content-Disposition").orEmpty()
                val fromHeader = Regex("filename\\*?=(?:UTF-8'')?\"?([^\";]+)").find(disp)?.groupValues?.get(1)
                val type = resp.header("Content-Type")?.substringBefore(";") ?: "application/octet-stream"
                val ext = when { type.contains("csv") -> "csv"; type.contains("pdf") -> "pdf"; type.contains("html") -> "html"; type.contains("json") -> "json"; else -> "bin" }
                val name = java.net.URLDecoder.decode(fromHeader ?: "altartory-${System.currentTimeMillis()}.$ext", "UTF-8")
                val values = android.content.ContentValues().apply {
                    put(android.provider.MediaStore.Downloads.DISPLAY_NAME, name)
                    put(android.provider.MediaStore.Downloads.MIME_TYPE, type)
                }
                val uri = appContext.contentResolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: throw ApiError("تعذّر حفظ الملف")
                appContext.contentResolver.openOutputStream(uri)?.use { it.write(resp.body!!.bytes()) }
                name
            }
        } catch (e: ApiError) { throw e } catch (e: java.io.IOException) { throw ApiError("لا يوجد اتصال بالخادم، تأكد من الإنترنت") }
    }
    suspend fun obj(path: String, method: String = "GET", body: JSONObject? = null): JSONObject = call(path, method, body) as? JSONObject ?: JSONObject()
    suspend fun list(path: String): List<JSONObject> = when (val r = call(path)) {
        is JSONArray -> r.objs()
        is JSONObject -> r.arr("items")
        else -> emptyList()
    }
}
