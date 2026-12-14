package com.altartoryev.station

import android.content.Context
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.LocalTextStyle
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import org.json.JSONObject

/** Arabic <-> English. Arabic is the source language; English comes from assets/en.json (shared with iPhone and the website). */
object I18n {
    var lang by mutableStateOf("ar")
    val isEn get() = lang == "en"
    private var regex: Regex? = null
    private var dict: Map<String, String> = emptyMap()
    private val cache = HashMap<String, String>()
    private var prefs: android.content.SharedPreferences? = null

    fun init(ctx: Context) {
        prefs = ctx.getSharedPreferences("station", Context.MODE_PRIVATE)
        lang = prefs?.getString("lang147", "ar") ?: "ar"
        try {
            val o = JSONObject(ctx.assets.open("en.json").bufferedReader(Charsets.UTF_8).use { it.readText() })
            val m = HashMap<String, String>(); val it = o.keys()
            while (it.hasNext()) { val k = it.next(); m[k] = o.getString(k) }
            dict = m
            val keys = m.keys.sortedByDescending { it.length }
            val alt = keys.joinToString("|") { Regex.escape(it) }
            regex = Regex("(?<![\\u0600-\\u06FF])(?:$alt)(?![\\u0600-\\u06FF])")
        } catch (_: Exception) {}
    }

    fun set(l: String) { lang = l; prefs?.edit()?.putString("lang147", l)?.apply() }
    fun toggle() = set(if (isEn) "ar" else "en")

    fun tr(s: String): String {
        if (lang != "en" || s.isEmpty()) return s
        if (!s.any { it in '؀'..'ۿ' }) return s
        cache[s]?.let { return it }
        dict[s]?.let { cache[s] = it; return it }
        val r = regex ?: return s
        val out = r.replace(s) { dict[it.value] ?: it.value }.replace('،', ',').replace('؟', '?')
        cache[s] = out
        return out
    }
}

fun tr(s: String) = I18n.tr(s)

/** Same signature as material3 Text, but translates Arabic text when English is selected. */
@Composable
fun Text(
    text: String, modifier: Modifier = Modifier, color: Color = Color.Unspecified, fontSize: TextUnit = TextUnit.Unspecified,
    fontStyle: FontStyle? = null, fontWeight: FontWeight? = null, fontFamily: FontFamily? = null, letterSpacing: TextUnit = TextUnit.Unspecified,
    textDecoration: TextDecoration? = null, textAlign: TextAlign? = null, lineHeight: TextUnit = TextUnit.Unspecified,
    overflow: TextOverflow = TextOverflow.Clip, softWrap: Boolean = true, maxLines: Int = Int.MAX_VALUE, minLines: Int = 1,
    onTextLayout: ((TextLayoutResult) -> Unit)? = null, style: TextStyle = LocalTextStyle.current
) = androidx.compose.material3.Text(
    I18n.tr(text), modifier, color, fontSize, fontStyle, fontWeight, fontFamily, letterSpacing, textDecoration, textAlign, lineHeight,
    overflow, softWrap, maxLines, minLines, onTextLayout, style
)

@Composable
fun LangButton(modifier: Modifier = Modifier) {
    androidx.compose.material3.TextButton({ I18n.toggle() }, modifier) {
        androidx.compose.material3.Text(if (I18n.isEn) "العربية" else "English", color = Brand, fontWeight = FontWeight.Bold)
    }
}
