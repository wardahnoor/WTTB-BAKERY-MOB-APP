package com.wardatriestobake.wttbapp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.Toast

class BakeryUpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, delivery: Intent) {
        when (delivery.action) {
            CART_ADDED, CART_REMOVED -> {
                val message = if (delivery.action == CART_ADDED) "Added to cart" else "Removed from cart"
                Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
                return
            }
            ORDER_PLACED, ORDER_COMPLETED, ANNOUNCEMENT, UPDATE -> Unit
            else -> return
        }
        val id = delivery.getStringExtra("id") ?: return
        val notifications = context.getSystemService(NotificationManager::class.java)
        if (!notifications.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, "Bakery updates", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL)
        } else {
            Notification.Builder(context)
        }
        val message = delivery.getStringExtra("message").orEmpty()
        builder.setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(delivery.getStringExtra("title") ?: "WTTB update")
            .setContentText(message)
            .setStyle(Notification.BigTextStyle().bigText(message))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
        if (launch != null) builder.setContentIntent(launch)
        notifications.notify(id, 0, builder.build())
    }

    companion object {
        private const val CHANNEL = "wttb_order_updates"
        const val ORDER_PLACED = "com.wardatriestobake.wttbapp.ORDER_PLACED"
        const val ORDER_COMPLETED = "com.wardatriestobake.wttbapp.ORDER_COMPLETED"
        const val ANNOUNCEMENT = "com.wardatriestobake.wttbapp.ANNOUNCEMENT"
        const val UPDATE = "com.wardatriestobake.wttbapp.UPDATE"
        const val CART_ADDED = "com.wardatriestobake.wttbapp.CART_ADDED"
        const val CART_REMOVED = "com.wardatriestobake.wttbapp.CART_REMOVED"
    }
}
