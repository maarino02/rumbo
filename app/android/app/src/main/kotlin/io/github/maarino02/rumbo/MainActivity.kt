package io.github.maarino02.rumbo

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createEventsChannel()
    }

    /** Runs before any Dart code, so the channel is ready when Dart calls it. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TripNotification.CHANNEL)
            .setMethodCallHandler(TripNotification(applicationContext))
    }

    /**
     * The channel of the push notifications: the group the user can mute or change in the
     * settings. Without it, Firebase uses one of its own with a generic name.
     *
     * Creating it again does not duplicate it, so it runs on every start. High importance shows
     * the notification on top of the screen for a moment; once created, only the user can raise it.
     */
    private fun createEventsChannel() {
        // Older versions have no channels.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            getString(R.string.events_channel_id),
            getString(R.string.events_channel_name),
            NotificationManager.IMPORTANCE_HIGH,
        )
        channel.description = getString(R.string.events_channel_description)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
