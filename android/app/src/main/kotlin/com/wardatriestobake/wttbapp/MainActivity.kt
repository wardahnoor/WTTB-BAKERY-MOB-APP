package com.wardatriestobake.wttbapp

import android.Manifest
import android.animation.ValueAnimator
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.animation.DecelerateInterpolator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val permissionRequest = 718
    private var pendingPermission: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && ValueAnimator.areAnimatorsEnabled()) {
            splashScreen.setOnExitAnimationListener { splash ->
                val easing = DecelerateInterpolator()
                splash.iconView?.animate()?.scaleX(1.07f)?.scaleY(1.07f)
                    ?.setInterpolator(easing)?.setDuration(220)?.start()
                splash.animate().alpha(0f).setInterpolator(easing).setDuration(220)
                    .withEndAction { splash.remove() }.start()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val notifications = getSystemService(NotificationManager::class.java)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wttb/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cart" -> {
                        val message = if (call.argument<Boolean>("added") == true) {
                            "Added to cart"
                        } else {
                            "Removed from cart"
                        }
                        // Shown directly (same Toast as before) instead of via a
                        // broadcast, which some phones deliver seconds late.
                        runOnUiThread {
                            android.widget.Toast.makeText(this, message, android.widget.Toast.LENGTH_SHORT).show()
                        }
                        result.success(true)
                    }
                    "enable" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (pendingPermission != null) {
                                result.success(false)
                            } else {
                                pendingPermission = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), permissionRequest)
                            }
                        } else {
                            result.success(notifications.areNotificationsEnabled())
                        }
                    }
                    "show" -> {
                        if (!notifications.areNotificationsEnabled()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val action = when (call.argument<String>("event")) {
                            "orderPlaced" -> BakeryUpdateReceiver.ORDER_PLACED
                            "orderCompleted" -> BakeryUpdateReceiver.ORDER_COMPLETED
                            "announcement" -> BakeryUpdateReceiver.ANNOUNCEMENT
                            else -> BakeryUpdateReceiver.UPDATE
                        }
                        val update = Intent(this, BakeryUpdateReceiver::class.java)
                            .setAction(action)
                            .putExtra("id", call.argument<String>("id"))
                            .putExtra("title", call.argument<String>("title"))
                            .putExtra("message", call.argument<String>("message"))
                        sendBroadcast(update)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequest) {
            pendingPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingPermission = null
        }
    }
}
