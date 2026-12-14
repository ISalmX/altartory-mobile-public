package com.altartoryev.station

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Api.init(this)
        I18n.init(this)
        if (savedInstanceState == null) model.resume()
        setContent {
            CompositionLocalProvider(LocalLayoutDirection provides (if (I18n.isEn) LayoutDirection.Ltr else LayoutDirection.Rtl)) {
                MaterialTheme(colorScheme = lightColorScheme(primary = Blue, background = Bg, surface = Bg)) {
                    Root(model)
                }
            }
        }
    }
}

@Composable
fun Root(m: AppModel) {
    var registering by remember { mutableStateOf(false) }
    val ctx = androidx.compose.ui.platform.LocalContext.current
    when {
        m.restoring -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        m.person == null -> if (registering) RegisterScreen(m) { registering = false } else LoginScreen(m) { registering = true }
        m.isCustomer -> CustomerApp(m)
        else -> StaffApp(m)
    }
}
