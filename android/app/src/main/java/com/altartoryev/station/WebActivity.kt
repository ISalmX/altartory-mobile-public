package com.altartoryev.station

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlertDialog
import android.app.DownloadManager
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.util.Base64
import android.view.View
import android.webkit.CookieManager
import android.webkit.GeolocationPermissions
import android.webkit.JavascriptInterface
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.PermissionRequest
import android.webkit.URLUtil
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.EditText
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout

/**
 * Al Tartory EV for Android: the live station site in a full-screen WebView.
 * All business rules stay on the server, so the app always matches the website and the iPhone app.
 */
class WebActivity : AppCompatActivity() {
    private val base = "https://manage.altartoryev.com"
    private val host = "manage.altartoryev.com"
    private lateinit var web: WebView
    private lateinit var refresh: SwipeRefreshLayout
    private var pendingPermission: PermissionRequest? = null
    private var fileCallback: ValueCallback<Array<Uri>>? = null

    private val cameraLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        val request = pendingPermission
        pendingPermission = null
        if (request != null) {
            if (granted) request.grant(request.resources) else request.deny()
        }
    }

    private val fileLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val values = WebChromeClient.FileChooserParams.parseResult(result.resultCode, result.data)
        fileCallback?.onReceiveValue(values)
        fileCallback = null
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        web = findViewById(R.id.web)
        refresh = findViewById(R.id.refresh)

        ViewCompat.setOnApplyWindowInsetsListener(refresh) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }

        val settings = web.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        settings.mediaPlaybackRequiresUserGesture = false
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        settings.userAgentString = settings.userAgentString + " AlTartoryEVApp/Android"
        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, false)

        web.addJavascriptInterface(Bridge(), "AndroidBridge")
        web.webViewClient = client()
        web.webChromeClient = chrome()
        web.setDownloadListener { url, _, disposition, mime, _ -> download(url, disposition, mime) }

        refresh.setOnRefreshListener { web.reload() }
        refresh.setOnChildScrollUpCallback { _, _ -> web.scrollY > 0 }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (web.canGoBack()) web.goBack() else finish()
            }
        })

        CookieManager.getInstance().setCookie(base, "lang147=" + (if (I18n.isEn) "en" else "ar") + "; Path=/; Max-Age=31536000; Secure")
        if (savedInstanceState != null) web.restoreState(savedInstanceState) else web.loadUrl(base)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        web.saveState(outState)
    }

    override fun onResume() {
        super.onResume()
        web.onResume()
    }

    override fun onPause() {
        CookieManager.getInstance().flush()
        web.onPause()
        super.onPause()
    }

    private fun client() = object : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val uri = request.url
            val inside = (uri.scheme == "https" && uri.host == host)
            if (inside) return false
            openOutside(uri)
            return true
        }

        override fun onPageFinished(view: WebView, url: String?) {
            refresh.isRefreshing = false
            CookieManager.getInstance().flush()
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (!request.isForMainFrame) return
            refresh.isRefreshing = false
            val page = "<html dir='rtl'><head><meta name='viewport' content='width=device-width,initial-scale=1'></head>" +
                "<body style='font-family:sans-serif;background:#FBF4EC;text-align:center;padding:48px 24px;color:#2b1d12'>" +
                "<h2>ما في اتصال</h2><p>تأكد من الإنترنت وحاول مرة ثانية.</p>" +
                "<p><a href='$base' style='display:inline-block;background:#B03A00;color:#fff;padding:14px 28px;border-radius:14px;text-decoration:none'>إعادة المحاولة</a></p></body></html>"
            view.loadDataWithBaseURL(null, page, "text/html", "utf-8", null)
        }
    }

    private fun chrome() = object : WebChromeClient() {
        override fun onPermissionRequest(request: PermissionRequest) {
            runOnUiThread {
                val wantsCamera = request.resources.contains(PermissionRequest.RESOURCE_VIDEO_CAPTURE)
                val onlyOurSite = request.origin.host == host
                if (!wantsCamera || !onlyOurSite) {
                    request.deny()
                    return@runOnUiThread
                }
                if (ContextCompat.checkSelfPermission(this@WebActivity, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                    request.grant(arrayOf(PermissionRequest.RESOURCE_VIDEO_CAPTURE))
                } else {
                    pendingPermission?.deny()
                    pendingPermission = request
                    cameraLauncher.launch(Manifest.permission.CAMERA)
                }
            }
        }

        override fun onGeolocationPermissionsShowPrompt(origin: String, callback: GeolocationPermissions.Callback) {
            callback.invoke(origin, false, false)
        }

        override fun onShowFileChooser(view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
            fileCallback?.onReceiveValue(null)
            fileCallback = callback
            return try {
                fileLauncher.launch(params.createIntent())
                true
            } catch (e: Exception) {
                fileCallback = null
                callback.onReceiveValue(null)
                false
            }
        }

        override fun onJsAlert(view: WebView, url: String?, message: String?, result: JsResult): Boolean {
            AlertDialog.Builder(this@WebActivity).setMessage(message)
                .setPositiveButton("حسنًا") { _, _ -> result.confirm() }
                .setOnCancelListener { result.cancel() }.show()
            return true
        }

        override fun onJsConfirm(view: WebView, url: String?, message: String?, result: JsResult): Boolean {
            AlertDialog.Builder(this@WebActivity).setMessage(message)
                .setPositiveButton("تأكيد") { _, _ -> result.confirm() }
                .setNegativeButton("إلغاء") { _, _ -> result.cancel() }
                .setOnCancelListener { result.cancel() }.show()
            return true
        }

        override fun onJsPrompt(view: WebView, url: String?, message: String?, defaultValue: String?, result: JsPromptResult): Boolean {
            val input = EditText(this@WebActivity)
            input.setText(defaultValue ?: "")
            AlertDialog.Builder(this@WebActivity).setMessage(message).setView(input)
                .setPositiveButton("موافق") { _, _ -> result.confirm(input.text.toString()) }
                .setNegativeButton("إلغاء") { _, _ -> result.cancel() }
                .setOnCancelListener { result.cancel() }.show()
            return true
        }
    }

    private fun openOutside(uri: Uri) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
        } catch (e: Exception) {
            Toast.makeText(this, "ما في تطبيق يفتح هذا الرابط", Toast.LENGTH_SHORT).show()
        }
    }

    private fun download(url: String, disposition: String?, mime: String?) {
        if (url.startsWith("blob:")) {
            val name = URLUtil.guessFileName(url, disposition, mime).replace("'", "")
            val script = "(function(){var x=new XMLHttpRequest();x.open('GET','" + url + "',true);x.responseType='blob';" +
                "x.onload=function(){var r=new FileReader();r.onloadend=function(){" +
                "AndroidBridge.saveBase64((r.result||'').split(',')[1]||'',x.response.type||'application/octet-stream','" + name + "')};" +
                "r.readAsDataURL(x.response)};x.send()})();"
            web.evaluateJavascript(script, null)
            return
        }
        val uri = Uri.parse(url)
        if (uri.scheme != "https" || uri.host != host) {
            openOutside(uri)
            return
        }
        val name = URLUtil.guessFileName(url, disposition, mime)
        val request = DownloadManager.Request(uri)
        request.setMimeType(mime)
        request.addRequestHeader("Cookie", CookieManager.getInstance().getCookie(url) ?: "")
        request.addRequestHeader("X-EV-Request", "dashboard")
        request.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
        request.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
        (getSystemService(DOWNLOAD_SERVICE) as DownloadManager).enqueue(request)
        Toast.makeText(this, "بدأ التنزيل", Toast.LENGTH_SHORT).show()
    }

    private inner class Bridge {
        @JavascriptInterface
        fun saveBase64(data: String, mime: String, name: String) {
            try {
                val bytes = Base64.decode(data, Base64.DEFAULT)
                val values = ContentValues()
                values.put(MediaStore.Downloads.DISPLAY_NAME, name)
                values.put(MediaStore.Downloads.MIME_TYPE, mime)
                values.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                val target = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (target == null) throw IllegalStateException("no target")
                contentResolver.openOutputStream(target)?.use { it.write(bytes) }
                runOnUiThread { Toast.makeText(this@WebActivity, "انحفظ الملف بالتنزيلات: $name", Toast.LENGTH_LONG).show() }
            } catch (e: Exception) {
                runOnUiThread { Toast.makeText(this@WebActivity, "تعذّر حفظ الملف", Toast.LENGTH_LONG).show() }
            }
        }
    }
}
