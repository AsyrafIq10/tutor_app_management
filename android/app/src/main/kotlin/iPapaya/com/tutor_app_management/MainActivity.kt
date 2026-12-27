package iPapaya.com.tutor_app_management

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // FR-17, FR-18: high importance, so alerts pop up on the screen.
        // Making a channel that already exists does nothing.
        val channel = NotificationChannel(
            getString(R.string.notification_channel_id),
            "Class reminders and payment alerts",
            NotificationManager.IMPORTANCE_HIGH,
        )
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
