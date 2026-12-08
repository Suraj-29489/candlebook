package com.candlebook.candlebook

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Reliable native Android connectivity monitor using ConnectivityManager +
 * NetworkCapabilities (`NET_CAPABILITY_INTERNET` + `NET_CAPABILITY_VALIDATED`)
 * plus a fast HTTPS 204 reachability fallback.
 */
class NetworkMonitor(private val context: Context) : EventChannel.StreamHandler {
    private val connectivityManager =
        context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    private var eventSink: EventChannel.EventSink? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile
    private var lastKnownOnline: Boolean = false

    fun hasNetworkTransport(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val active = connectivityManager.activeNetwork ?: return false
                val caps = connectivityManager.getNetworkCapabilities(active) ?: return false
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                    (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN))
            } else {
                @Suppress("DEPRECATION")
                val info = connectivityManager.activeNetworkInfo
                info != null && info.isConnected
            }
        } catch (_: Exception) {
            false
        }
    }

    fun isValidatedOnlineSync(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val active = connectivityManager.activeNetwork ?: return false
                val caps = connectivityManager.getNetworkCapabilities(active) ?: return false
                val hasInternet = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                val isValidated = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                hasInternet && isValidated
            } else {
                hasNetworkTransport()
            }
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Checks ConnectivityManager first; if transport exists but Android has not yet
     * marked NET_CAPABILITY_VALIDATED (common immediately after toggling airplane/Wi-Fi),
     * performs a quick 2.5s reachability check to Google generate_204.
     */
    fun checkOnlineWithFallback(callback: (Boolean) -> Unit) {
        if (isValidatedOnlineSync()) {
            lastKnownOnline = true
            mainHandler.post { callback(true) }
            return
        }
        if (!hasNetworkTransport()) {
            lastKnownOnline = false
            mainHandler.post { callback(false) }
            return
        }
        executor.execute {
            val reachable = probeGenerate204()
            lastKnownOnline = reachable
            mainHandler.post { callback(reachable) }
        }
    }

    private fun probeGenerate204(): Boolean {
        var conn: HttpURLConnection? = null
        return try {
            val url = URL("https://clients3.google.com/generate_204")
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "HEAD"
                connectTimeout = 2500
                readTimeout = 2500
                useCaches = false
                instanceFollowRedirects = false
            }
            val code = conn.responseCode
            code == 204 || (code in 200..399)
        } catch (_: Exception) {
            false
        } finally {
            conn?.disconnect()
        }
    }

    private fun emitCurrentState() {
        checkOnlineWithFallback { online ->
            eventSink?.success(online)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        lastKnownOnline = isValidatedOnlineSync()
        eventSink?.success(lastKnownOnline)
        emitCurrentState()

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                emitCurrentState()
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities
            ) {
                val hasInternet =
                    networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                val validated =
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                    } else {
                        hasInternet
                    }
                if (hasInternet && validated) {
                    if (!lastKnownOnline) {
                        lastKnownOnline = true
                        mainHandler.post { eventSink?.success(true) }
                    }
                } else {
                    emitCurrentState()
                }
            }

            override fun onLost(network: Network) {
                emitCurrentState()
            }
        }
        networkCallback = cb

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                connectivityManager.registerDefaultNetworkCallback(cb)
            } else {
                val req = NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .build()
                connectivityManager.registerNetworkCallback(req, cb)
            }
        } catch (_: Exception) {
            // Ignore registration edge cases on restricted vendor ROMs
        }
    }

    override fun onCancel(arguments: Any?) {
        val cb = networkCallback
        networkCallback = null
        eventSink = null
        if (cb != null) {
            try {
                connectivityManager.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
            }
        }
    }

    fun dispose() {
        onCancel(null)
        executor.shutdownNow()
    }
}
