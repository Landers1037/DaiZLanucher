package com.daiz.daiz_launcher.network

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.daiz.daiz_launcher.apps.ActivityLaunch
import com.daiz.daiz_launcher.debug.DebugLogger

/**
 * 监听当前是否已连接 WiFi，并提供系统 WiFi 设置页跳转。
 */
class WifiStatusMonitor(context: Context) {
    private val launchContext = context
    private val appContext = context.applicationContext
    private val connectivityManager =
        appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val mainHandler = Handler(Looper.getMainLooper())

    private var listener: ((Boolean) -> Unit)? = null
    private var registered = false

    private val wifiRequest = NetworkRequest.Builder()
        .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
        .build()

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            notifyChanged()
        }

        override fun onLost(network: Network) {
            notifyChanged()
        }

        override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
            notifyChanged()
        }
    }

    fun isWifiConnected(): Boolean {
        return try {
            @Suppress("DEPRECATION")
            connectivityManager.allNetworks.any { network ->
                connectivityManager.getNetworkCapabilities(network)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            }
        } catch (_: Throwable) {
            false
        }
    }

    fun setListener(callback: ((Boolean) -> Unit)?) {
        listener = callback
        if (callback != null) {
            start()
            callback(isWifiConnected())
        } else {
            stop()
        }
    }

    fun start() {
        if (registered) return
        try {
            connectivityManager.registerNetworkCallback(wifiRequest, networkCallback)
            registered = true
        } catch (_: Throwable) {
            registered = false
        }
    }

    fun stop() {
        if (!registered) return
        try {
            connectivityManager.unregisterNetworkCallback(networkCallback)
        } catch (_: Throwable) {
        }
        registered = false
    }

    fun openWifiSettings(): Boolean {
        DebugLogger.i("DaiZWifi", "openWifiSettings begin hostContext=${launchContext.javaClass.simpleName}")
        val intents = listOf(
            Intent(Settings.ACTION_WIFI_SETTINGS),
            Intent().setClassName(
                "com.android.settings",
                "com.android.settings.Settings\$WifiSettingsActivity",
            ),
            Intent().setClassName(
                "com.android.settings",
                "com.android.settings.wifi.WifiSettings",
            ),
            Intent(Settings.ACTION_WIRELESS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
            Intent().setClassName("com.android.settings", "com.android.settings.Settings"),
        )
        if (ActivityLaunch.startFirst(launchContext, intents)) {
            DebugLogger.i("DaiZWifi", "openWifiSettings ok via settings intent")
            return true
        }
        val launched = ActivityLaunch.launchPackage(launchContext, "com.android.settings")
        if (launched) {
            DebugLogger.i("DaiZWifi", "openWifiSettings ok via com.android.settings")
        } else {
            DebugLogger.w("DaiZWifi", "openWifiSettings failed")
        }
        return launched
    }

    private fun notifyChanged() {
        val connected = isWifiConnected()
        mainHandler.post {
            listener?.invoke(connected)
        }
    }
}
