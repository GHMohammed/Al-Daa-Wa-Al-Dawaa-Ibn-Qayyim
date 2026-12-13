package dev.mohammednour.aldaawaldawaa

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.StatFs
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * ما يحتاجه التحميل والبث من الجهاز: نوع الشبكة، والمساحة الحرة، وقفل الواي فاي.
 * يعمل بسياق التطبيق لا النشاط: خدمة الصوت تُبقي المحرّك حياً بعد إغلاق النشاط.
 */
object DeviceChannel {
    private const val NAME = "al_daa_wal_dawaa/device"
    private var wifiLock: WifiManager.WifiLock? = null

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "network" -> result.success(network(app))
                    "freeBytes" -> result.success(StatFs(app.filesDir.path).availableBytes)
                    "wifiLock" -> {
                        setWifiLock(app, call.arguments as Boolean)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** none: بلا إنترنت، unmetered: واي فاي ونحوه، metered: بيانات الجوال */
    private fun network(context: Context): String {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return "none"
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) return "none"
        return if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)) {
            "unmetered"
        } else {
            "metered"
        }
    }

    /** يمنع الواي فاي من النوم أثناء بث درس والشاشة مطفأة */
    @Suppress("DEPRECATION")
    private fun setWifiLock(context: Context, on: Boolean) {
        val lock = wifiLock ?: (context.getSystemService(Context.WIFI_SERVICE) as WifiManager)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "al_daa_wal_dawaa:stream")
            .also {
                it.setReferenceCounted(false)
                wifiLock = it
            }
        if (on && !lock.isHeld) lock.acquire()
        if (!on && lock.isHeld) lock.release()
    }
}
