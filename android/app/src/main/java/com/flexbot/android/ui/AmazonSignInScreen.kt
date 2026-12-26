package com.flexbot.android.ui

import android.annotation.SuppressLint
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import com.flexbot.android.data.AmazonAuthApi

@SuppressLint("SetJavaScriptEnabled")
@Composable
fun AmazonSignInScreen(
    onComplete: (String, String) -> Unit,
    onError: (String) -> Unit,
    onClose: () -> Unit
) {
    var loading by remember { mutableStateOf(true) }
    var completed by remember { mutableStateOf(false) }
    BackHandler(onBack = onClose)

    Box(Modifier.fillMaxSize()) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { context ->
                WebView(context).apply {
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    settings.setSupportMultipleWindows(false)
                    webViewClient = object : WebViewClient() {
                        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                            val uri = request.url
                            val token = registrationToken(uri)
                            if (token != null && !completed) {
                                completed = true
                                val cookies = CookieManager.getInstance()
                                    .getCookie("https://www.amazon.com")
                                    .orEmpty()
                                onComplete(token, cookies)
                                CookieManager.getInstance().removeAllCookies(null)
                                CookieManager.getInstance().flush()
                                return true
                            }
                            if (!isAllowedAmazonHost(uri)) {
                                return true
                            }
                            return false
                        }

                        override fun onPageFinished(view: WebView, url: String) {
                            super.onPageFinished(view, url)
                            loading = false
                        }

                        override fun onReceivedError(
                            view: WebView,
                            request: WebResourceRequest,
                            error: WebResourceError
                        ) {
                            if (request.isForMainFrame) {
                                loading = false
                                onError("Amazon sign-in could not load. Check your network and try again.")
                            }
                        }
                    }
                    loadUrl(AmazonAuthApi.signInUrl())
                }
            }
        )
        if (loading) CircularProgressIndicator(Modifier.align(Alignment.Center))
    }
}

private fun registrationToken(uri: Uri): String? {
    if (uri.host?.lowercase() != "www.amazon.com") return null
    return uri.getQueryParameter("openid.oa2.access_token")
        ?.takeIf(String::isNotBlank)
        ?: Uri.parse(uri.toString().replace('#', '?'))
            .getQueryParameter("openid.oa2.access_token")
            ?.takeIf(String::isNotBlank)
}

private fun isAllowedAmazonHost(uri: Uri): Boolean {
    val scheme = uri.scheme?.lowercase()
    if (scheme != "https") return false
    val host = uri.host?.lowercase() ?: return false
    return host == "amazon.com" || host.endsWith(".amazon.com")
}
