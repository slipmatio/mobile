#if SKIP
import SwiftUI
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Shader
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import java.net.URL

/// Android starts this for a push, also when the app is closed. Then no screen exists, and nothing has restored the
/// session.
// SKIP @nobridge
public final class PushService: FirebaseMessagingService {
    public init() {
        super.init()
    }

    override func onNewToken(token: String) {
        SlipmatAppDelegate.shared.onPushToken(token)
    }

    override func onMessageReceived(message: RemoteMessage) {
        AndroidPush.show(message.data)
    }
}

/// The notifications of Android.
final class AndroidPush {
    private static var openTag = ""

    private static var context: Context { ProcessInfo.processInfo.androidContext }
    /// Outlives the app, for `PushService`.
    private static var preferences: SharedPreferences {
        context.getSharedPreferences("push", Context.MODE_PRIVATE)
    }

    /// Lets notifications in, and gives the token to `SlipmatAppDelegate`.
    static func start() {
        preferences.edit().putBoolean("isOn", true).apply()
        makeChannels()
        // A build without the Firebase config has no Firebase app.
        guard !FirebaseApp.getApps(context).isEmpty() else {
            android.util.Log.w("Slipmat", "This build has no Firebase config, so it gets no notifications")
            return
        }
        FirebaseMessaging.getInstance().token.addOnCompleteListener { task in
            if task.isSuccessful {
                SlipmatAppDelegate.shared.onPushToken(task.result)
            } else {
                android.util.Log.e("Slipmat", "Could not get a token for notifications", task.exception)
            }
        }
    }

    static func stop() {
        preferences.edit().putBoolean("isOn", false).commit()
        NotificationManagerCompat.from(context).cancelAll()
        ShortcutManagerCompat.removeAllDynamicShortcuts(context)
    }

    /// `tag` is empty when no chat is open.
    static func setOpenTag(_ tag: String) {
        openTag = tag
    }

    /// `readTimes` has the time up to which each chat is read, in Unix milliseconds, by slug.
    static func removeRead(_ readTimes: [String: Double]) {
        let manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as! NotificationManager
        for active in manager.activeNotifications {
            guard let tag = active.tag, tag.startsWith("chat:"), let readAt = readTimes[tag.removePrefix("chat:")]
            else { continue }
            if active.notification.extras.getLong("timestamp").toDouble() <= readAt { manager.cancel(tag, active.id) }
        }
    }

    /// The user can change the sound of each channel in the system settings, or turn it off.
    private static func makeChannels() {
        let manager = NotificationManagerCompat.from(context)
        let high = NotificationManager.IMPORTANCE_HIGH
        manager.createNotificationChannel(NotificationChannel("direct_messages", "Direct messages", high))
        manager.createNotificationChannel(NotificationChannel("mentions", "Mentions", high))
        manager.createNotificationChannel(NotificationChannel("channel_messages", "Channel messages", high))
        manager.createNotificationChannel(NotificationChannel("events", "Events", high))
        manager.createNotificationChannel(
            NotificationChannel("slipmat", "Slipmat", NotificationManager.IMPORTANCE_DEFAULT))
    }

    // SKIP @nobridge
    static func show(_ data: kotlin.collections.Map<String, String>) {
        guard let tag = data["tag"], let title = data["title"], let body = data["body"], let path = data["path"],
              let channel = data["channel"]
        else { return }
        let photo = data["icon"] == nil ? nil : loadPhoto(data["icon"]!)
        // The user can have signed out while the photo loaded, or without a connection to the server.
        guard preferences.getBoolean("isOn", false), tag != openTag else { return }

        let intent = context.packageManager.getLaunchIntentForPackage(context.packageName)!
        intent.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        intent.putExtra("path", path)
        intent.putExtra("tag", tag)
        let tap = PendingIntent.getActivity(
            context, tag.hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE)
        let app = context.packageManager.getApplicationInfo(context.packageName, PackageManager.GET_META_DATA)
        let icon = app.metaData.getInt("com.google.firebase.messaging.default_notification_icon")
        let builder = NotificationCompat.Builder(context, channel)
            .setSmallIcon(icon)
            .setColor(Int(0xFF388BFF))
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(tap)
            .setSilent(data["silent"] != nil)
            .setAutoCancel(true)
        if let timestamp = data["timestamp"]?.toLong() {
            let person = Person.Builder().setName(title).setIcon(photo).build()
            let extras = Bundle()
            extras.putLong("timestamp", timestamp)
            builder.setStyle(chatStyle(tag: tag, adding: body, at: timestamp, from: person))
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setWhen(timestamp)
                .addExtras(extras)
            // Android shows a notification with a shortcut as a conversation, with the photo.
            let shortcut = ShortcutInfoCompat.Builder(context, tag)
                .setShortLabel(title)
                .setLongLived(true)
                .setPerson(person)
                .setIcon(photo ?? IconCompat.createWithResource(context, app.icon))
                .setIntent(intent)
            ShortcutManagerCompat.pushDynamicShortcut(context, shortcut.build())
            builder.setShortcutId(tag)
        } else {
            builder.setStyle(NotificationCompat.BigTextStyle().bigText(body))
        }
        NotificationManagerCompat.from(context).notify(tag, 0, builder.build())
    }

    /// The messages of the chat that are already in its notification, and the new one.
    private static func chatStyle(
        tag: String, adding body: String, at timestamp: Int64, from person: Person
    ) -> NotificationCompat.MessagingStyle {
        let manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as! NotificationManager
        var style = NotificationCompat.MessagingStyle(Person.Builder().setName("You").build())
        for active in manager.activeNotifications {
            if active.tag == tag,
               let shown = NotificationCompat.MessagingStyle
                   .extractMessagingStyleFromNotification(active.notification) {
                style = shown
            }
        }
        // The server can send a message twice.
        if style.messages.none({ $0.timestamp == timestamp }) { style.addMessage(body, timestamp, person) }
        return style
    }

    /// Returns a round photo, or `nil` if it does not load in time.
    private static func loadPhoto(_ url: String) -> IconCompat? {
        do {
            let connection = URL(url).openConnection()
            connection.connectTimeout = 5000
            connection.readTimeout = 5000
            let input = connection.getInputStream()
            defer { input.close() }
            guard let source = BitmapFactory.decodeStream(input) else { return nil }
            let size = 192
            let photo = Bitmap.createScaledBitmap(source, size, size, true)
            let circle = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            let paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.shader = BitmapShader(photo, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            Canvas(circle).drawCircle(size / Float(2), size / Float(2), size / Float(2), paint)
            return IconCompat.createWithBitmap(circle)
        } catch {
            android.util.Log.w("Slipmat", "Could not load the photo of a notification", error as? Throwable)
            return nil
        }
    }
}
#endif
