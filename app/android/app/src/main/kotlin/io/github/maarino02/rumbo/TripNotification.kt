package io.github.maarino02.rumbo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The trip of the user in the notification of the service that shares the position (ADR-0007).
 * Dart decides what it says and when (`ChannelTripStatus`): this only draws it.
 */
class TripNotification(private val context: Context) : MethodChannel.MethodCallHandler {
    private val manager = context.getSystemService(NotificationManager::class.java)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Until the first position is shared, the notification of geolocator is enough:
            // one from here could come before it, and be replaced.
            "start" -> createChannel()
            "update" -> show(call)
            // geolocator already takes it away when its service stops. This is for an update
            // that came later.
            "end" -> manager.cancel(NOTIFICATION_ID)
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    /** Low importance: always there, but without a sound or anything on top of the screen. */
    private fun createChannel() {
        // Older versions have no channels.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            context.getString(R.string.trip_channel_id),
            context.getString(R.string.trip_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        )
        channel.description = context.getString(R.string.trip_channel_description)
        manager.createNotificationChannel(channel)
    }

    private fun show(call: MethodCall) {
        val notification = newBuilder()
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(context.getColor(R.color.notification_accent))
            .setContentTitle(call.argument<String>("title"))
            .setContentText(call.argument<String>("text"))
            // Android shows how long ago that was, and keeps it up to date.
            .setWhen(call.argument<Number>("updatedAt")!!.toLong())
            .setShowWhen(true)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openLink(call.argument<String>("link")!!))
            .build()
        manager.notify(NOTIFICATION_ID, notification)
    }

    private fun newBuilder(): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, context.getString(R.string.trip_channel_id))
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_LOW)
        }

    /** Opens [link] in this app, as if it had been tapped in a message. */
    private fun openLink(link: String): PendingIntent {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(link), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    companion object {
        const val CHANNEL = "io.github.maarino02.rumbo/trip"

        /**
         * The number geolocator gives to the notification of its service (it is not public:
         * `ONGOING_NOTIFICATION_ID` in GeolocatorLocationService). Android replaces a
         * notification by its number, so there is only one.
         */
        private const val NOTIFICATION_ID = 75415
    }
}
