package com.example.lingual_link

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.location.Address
import android.location.Geocoder
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    // Push notifications arrive on this channel (see AndroidManifest.xml).
    // High importance, so "Partner found" shows on screen while there is
    // still time to accept.
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            "lingualink_updates",
            "Practice and account updates",
            NotificationManager.IMPORTANCE_HIGH,
        )
        channel.description = "Partner found, new missions and changes to your account"
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lingual_link/app_settings")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                } else {
                    try {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)))
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("unavailable", "Open app settings manually.", null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lingual_link/geocoder")
            .setMethodCallHandler { call, result ->
                val lat = call.argument<Double>("lat")
                val lon = call.argument<Double>("lon")
                if (call.method != "areaAt" || lat == null || lon == null) {
                    result.notImplemented()
                } else {
                    areaAt(lat, lon) { area -> runOnUiThread { result.success(area) } }
                }
            }
    }

    // The country and city at a point, in English for every member, or null.
    private fun areaAt(lat: Double, lon: Double, answer: (Map<String, String?>?) -> Unit) {
        fun area(found: List<Address>?): Map<String, String?>? {
            val here = found?.firstOrNull { it.countryCode != null } ?: return null
            return mapOf(
                "code" to here.countryCode,
                "country" to here.countryName,
                "city" to (found.firstNotNullOfOrNull { it.locality }
                    ?: found.firstNotNullOfOrNull { it.subAdminArea }
                    ?: found.firstNotNullOfOrNull { it.adminArea }),
            )
        }
        if (!Geocoder.isPresent()) return answer(null)
        val geocoder = Geocoder(this, Locale.ENGLISH)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            geocoder.getFromLocation(lat, lon, 5, object : Geocoder.GeocodeListener {
                override fun onGeocode(found: MutableList<Address>) = answer(area(found))
                override fun onError(message: String?) = answer(null)
            })
        } else {
            // Older phones wait for the network, which must not stop the app.
            thread {
                @Suppress("DEPRECATION")
                answer(try { area(geocoder.getFromLocation(lat, lon, 5)) } catch (_: Exception) { null })
            }
        }
    }
}
