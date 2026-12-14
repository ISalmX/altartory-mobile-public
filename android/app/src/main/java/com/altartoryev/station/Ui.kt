package com.altartoryev.station

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.layout
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// Same palette as the iPhone app (StationStyle).
val Brand = Color(0xFFAD3D00)
val BrandDeep = Color(0xFFD15205)
val Gold = Color(0xFFFFE000)
val Green = Color(0xFF087857)
val Orange = Color(0xFFCF5A0A)
val Ink = Color(0xFF141417)
val Muted = Color(0xFF6E6B67)
val Blue = Brand
val Bg = Color(0xFFFCF8F1)
val BgBrush = Brush.linearGradient(listOf(Color(0xFFFAF0E0), Color(0xFFFCFAF5), Color(0xFFF5F0E8)))
val CardBorder = Brush.linearGradient(listOf(Color.White, Color(0x8CFFFFFF), Color(0x1AAD3D00)))

fun Modifier.negTop(d: Dp) = layout { m, c ->
    val p = m.measure(c); val px = d.roundToPx()
    layout(p.width, (p.height - px).coerceAtLeast(0)) { p.place(0, -px) }
}

class Header(val title: String?, val onBack: (() -> Unit)?)
val LocalHeader = compositionLocalOf { Header(null, null) }

@Composable
fun Screen(title: String? = null, onBack: (() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    val head = LocalHeader.current
    val title = title ?: head.title
    val onBack = onBack ?: head.onBack
    Column(
        Modifier.fillMaxSize().background(BgBrush).verticalScroll(rememberScrollState()).padding(horizontal = 18.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        if (onBack != null) TextButton(onBack, contentPadding = PaddingValues(0.dp)) {
            Icon(if (I18n.isEn) Icons.Filled.ChevronLeft else Icons.Filled.ChevronRight, null, tint = Brand); Text("رجوع", color = Brand, fontWeight = FontWeight.SemiBold)
        }
        if (title != null) {
            Text("الترتوري EV · عمّان", fontSize = 11.sp, color = Muted)
            Text(title, fontSize = 25.sp, fontWeight = FontWeight.Bold, color = Ink)
        }
        content()
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
fun Card(modifier: Modifier = Modifier, onClick: (() -> Unit)? = null, radius: Dp = 22.dp, content: @Composable ColumnScope.() -> Unit) {
    val m = modifier.fillMaxWidth().let { if (onClick != null) it.clip(RoundedCornerShape(radius)).clickable { onClick() } else it }
    Surface(m, shape = RoundedCornerShape(radius), color = Color.White, border = BorderStroke(1.dp, CardBorder), shadowElevation = 0.dp) {
        Column(Modifier.padding(15.dp), verticalArrangement = Arrangement.spacedBy(8.dp), content = content)
    }
}

@Composable fun H(text: String) = Text(text, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = Ink)
@Composable fun Sub(text: String) = Text(text, fontSize = 12.sp, color = Muted)

@Composable
fun Line(title: String, value: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.Top) {
        Text(title, fontSize = 13.sp, color = Muted, modifier = Modifier.weight(1f, fill = false))
        Spacer(Modifier.width(12.dp))
        Text(value, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Ink)
    }
}

@Composable
fun Pill(text: String, color: Color) {
    Surface(shape = CircleShape, color = color.copy(alpha = 0.10f)) {
        Text(text, Modifier.padding(horizontal = 10.dp, vertical = 6.dp), fontSize = 11.sp, color = color, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun Primary(text: String, enabled: Boolean = true, loading: Boolean = false, onClick: () -> Unit) {
    Button(onClick, Modifier.fillMaxWidth().height(53.dp), enabled = enabled && !loading, shape = RoundedCornerShape(16.dp),
        colors = ButtonDefaults.buttonColors(containerColor = Brand, disabledContainerColor = Brand.copy(alpha = 0.42f), disabledContentColor = Color.White)) {
        if (loading) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = Color.White)
        else { Text(text, fontSize = 16.sp, fontWeight = FontWeight.SemiBold); Spacer(Modifier.width(8.dp)); Icon(if (I18n.isEn) Icons.Filled.ArrowForward else Icons.Filled.ArrowBack, null, Modifier.size(16.dp)) }
    }
}

@Composable
fun Secondary(text: String, icon: ImageVector? = null, color: Color = Brand, enabled: Boolean = true, onClick: () -> Unit) {
    Button(onClick, Modifier.fillMaxWidth().heightIn(min = 46.dp), enabled = enabled, shape = RoundedCornerShape(16.dp),
        colors = ButtonDefaults.buttonColors(containerColor = color.copy(alpha = 0.07f), contentColor = color, disabledContainerColor = color.copy(alpha = 0.04f), disabledContentColor = color.copy(alpha = 0.4f))) {
        if (icon != null) { Icon(icon, null, Modifier.size(18.dp)); Spacer(Modifier.width(8.dp)) }
        Text(text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun Field(label: String, value: String, onChange: (String) -> Unit, password: Boolean = false, numeric: Boolean = false) {
    OutlinedTextField(
        value, onChange, Modifier.fillMaxWidth(), label = { Text(label) }, singleLine = true, shape = RoundedCornerShape(15.dp),
        colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = Brand, unfocusedBorderColor = Color(0x2EAD3D00), focusedLabelColor = Brand, cursorColor = Brand,
            focusedContainerColor = Color(0xB8FFFFFF), unfocusedContainerColor = Color(0xB8FFFFFF)),
        visualTransformation = if (password) androidx.compose.ui.text.input.PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
            keyboardType = if (password) androidx.compose.ui.text.input.KeyboardType.Password else if (numeric) androidx.compose.ui.text.input.KeyboardType.Number else androidx.compose.ui.text.input.KeyboardType.Text
        )
    )
}

@Composable
fun Dropdown(label: String, options: List<Pair<String, String>>, selected: String, onSelect: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val current = options.firstOrNull { it.first == selected }?.second ?: "اختر"
    Box {
        OutlinedButton({ open = true }, Modifier.fillMaxWidth().heightIn(min = 48.dp), shape = RoundedCornerShape(15.dp), border = BorderStroke(1.dp, Color(0x2EAD3D00)),
            colors = ButtonDefaults.outlinedButtonColors(containerColor = Color(0xB8FFFFFF))) {
            Text("$label: $current", color = Ink, maxLines = 1, fontSize = 14.sp)
        }
        DropdownMenu(open, { open = false }) {
            options.forEach { (k, v) -> DropdownMenuItem(text = { Text(v) }, onClick = { onSelect(k); open = false }) }
        }
    }
}

@Composable
fun ServiceTile(title: String, detail: String, icon: ImageVector, color: Color = Brand, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Card(modifier, onClick = onClick, radius = 19.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Box(Modifier.size(40.dp).clip(RoundedCornerShape(13.dp)).background(color.copy(alpha = 0.10f)), contentAlignment = Alignment.Center) { Icon(icon, null, tint = color, modifier = Modifier.size(22.dp)) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(title, fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Ink)
                Text(detail, fontSize = 11.sp, color = Ink.copy(alpha = 0.74f), maxLines = 2)
            }
            Icon(Icons.Filled.ChevronLeft, null, tint = color, modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
fun BrandMark(size: Dp) {
    androidx.compose.foundation.Image(androidx.compose.ui.res.painterResource(R.drawable.station_logo), "شعار الترتوري",
        Modifier.size(size).background(Color(0xF2FFFFFF), CircleShape).padding(4.dp).clip(CircleShape))
}

@Composable
fun GlassTabBar(items: List<Triple<Int, String, ImageVector>>, selected: Int, onSelect: (Int) -> Unit) {
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp), shape = RoundedCornerShape(26.dp), color = Color.White, border = BorderStroke(1.dp, CardBorder), shadowElevation = 3.dp) {
        Row(Modifier.padding(6.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            items.forEach { (id, label, icon) ->
                val on = id == selected
                Column(Modifier.weight(1f).heightIn(min = 52.dp).clip(RoundedCornerShape(18.dp)).background(if (on) Brand.copy(alpha = 0.11f) else Color.Transparent).clickable { onSelect(id) }.padding(vertical = 6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Icon(icon, label, tint = if (on) Brand else Ink.copy(alpha = 0.72f), modifier = Modifier.size(22.dp))
                    Text(label, fontSize = 10.sp, fontWeight = if (on) FontWeight.Bold else FontWeight.Medium, color = if (on) Brand else Ink.copy(alpha = 0.72f), maxLines = 1)
                }
            }
        }
    }
}

@Composable
fun AppTopBar(greeting: String, subtitle: String, onBell: (() -> Unit)?, onRefresh: () -> Unit, onSignOut: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        BrandMark(35.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(greeting, fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Ink, maxLines = 1)
            Text(subtitle, fontSize = 11.sp, color = Ink.copy(alpha = 0.65f), maxLines = 1)
        }
        if (onBell != null) Surface(Modifier.size(42.dp).clip(CircleShape).clickable { onBell() }, shape = CircleShape, color = Color.White, border = BorderStroke(1.dp, CardBorder)) {
            Box(contentAlignment = Alignment.Center) { Icon(Icons.Filled.Notifications, "الإشعارات", tint = Ink) }
        }
        Box {
            Surface(Modifier.size(42.dp).clip(CircleShape).clickable { menu = true }, shape = CircleShape, color = Color.White, border = BorderStroke(1.dp, CardBorder)) {
                Box(contentAlignment = Alignment.Center) { Icon(Icons.Filled.MoreVert, "المزيد", tint = Ink) }
            }
            DropdownMenu(menu, { menu = false }) {
                DropdownMenuItem(text = { Text("تحديث البيانات") }, onClick = { menu = false; onRefresh() })
                DropdownMenuItem(text = { Text("تسجيل الخروج", color = Color.Red) }, onClick = { menu = false; onSignOut() })
            }
        }
    }
}

fun statusAr(s: String) = when (s) {
    "active" -> "قيد الشحن"; "completed" -> "مكتملة"; "needs_review" -> "تحتاج مراجعة"
    "Available" -> "متاح"; "Charging" -> "يشحن"; "Preparing" -> "جاهز"; "Faulted" -> "عطل"; "Unavailable" -> "غير متاح"
    else -> s
}

fun vehicleLabel(v: JSONObject2): String = v.s("plate_number") + " · " + v.s("vehicle_type")
typealias JSONObject2 = org.json.JSONObject
