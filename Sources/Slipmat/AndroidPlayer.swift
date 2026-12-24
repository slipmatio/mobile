#if os(Android)
import SwiftUI

/// The picture of the stream. The sound does not need it.
struct LiveVideo: View {
    let stream: StreamPlayer

    var body: some View {
        ComposeView { VideoComposer(stream: stream) }
    }
}
#endif

#if SKIP
import SwiftUI
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.keepScreenOn
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsManifest
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.ui.compose.ContentFrame
import androidx.media3.ui.compose.SURFACE_TYPE_TEXTURE_VIEW

/// The stream on Android. `PlaybackService` keeps it on while the app is in the background.
final class StreamPlayer {
    // SKIP @nobridge
    static var current: StreamPlayer?

    // SKIP @nobridge
    let player: ExoPlayer
    private let onChange: (Bool, Bool) -> Void
    private let retries = Handler(Looper.getMainLooper())
    private let deadline = Handler(Looper.getMainLooper())
    private var isWaiting = false
    /// The stream ends soon. Loading it again would repeat its last seconds.
    var isOver = false
    var isMuted = false {
        didSet { player.volume = isMuted ? Float(0) : Float(1) }
    }

    private var context: Context { ProcessInfo.processInfo.androidContext }
    private var service: Intent { Intent(context, PlaybackService.self.java) }

    /// `onChange` gets whether the stream plays, and whether it waits for data.
    init(onChange: @escaping (Bool, Bool) -> Void) {
        self.onChange = onChange
        let context = ProcessInfo.processInfo.androidContext
        // An error ends the wake lock of the player, and then the phone can sleep before the next try. So the player
        // itself tries again without an end.
        let sources = DefaultMediaSourceFactory(context)
            .setLoadErrorHandlingPolicy(DefaultLoadErrorHandlingPolicy(Int.max))
        let audio = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        player = ExoPlayer.Builder(context, sources)
            .setAudioAttributes(audio, true)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        StreamPlayer.current = self
        player.addListener(StreamListener())
    }

    /// Loads the stream, or only changes the texts and the photo if it is already open.
    func open(_ address: String, title: String, artist: String, artwork: String?) {
        let metadata = MediaMetadata.Builder().setTitle(title).setArtist(artist)
        if let artwork { metadata.setArtworkUri(Uri.parse(artwork)) }
        let item = MediaItem.Builder().setUri(address).setMediaMetadata(metadata.build()).build()
        if player.currentMediaItem?.localConfiguration?.uri?.toString() == address {
            player.replaceMediaItem(0, item)
        } else {
            player.setMediaItem(item)
        }
    }

    func play() {
        context.startService(service)
        player.prepare()
        player.play()
    }

    func pause() {
        player.pause()
    }

    func close() {
        player.pause()
        player.stop()
        player.clearMediaItems()
        context.stopService(service)
    }

    /// The name of each segment is the time when it started, in Unix milliseconds.
    func delay() -> Double? {
        guard let playlist = (player.currentManifest as? HlsManifest)?.mediaPlaylist else { return nil }
        let position = player.currentPosition * Int64(1000)
        guard let segment = playlist.segments.lastOrNull({ $0.relativeStartTimeUs <= position }),
              let start = segment.url.substringAfterLast("/").substringBefore(".").toLongOrNull()
        else { return nil }
        let played = (position - segment.relativeStartTimeUs) / Int64(1000)
        return Double(System.currentTimeMillis() - start - played) / 1000.0
    }

    // SKIP @nobridge
    func update() {
        // The player waits without `isPlaying` also while another app has the sound, for example a phone call.
        let isSuppressed = player.playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE
        let isWaiting = player.playWhenReady && !player.isPlaying && !isSuppressed
        if isWaiting != self.isWaiting {
            self.isWaiting = isWaiting
            deadline.removeCallbacksAndMessages(nil)
            // Five minutes, as on the web page.
            if isWaiting { deadline.postDelayed({ player.pause() }, Int64(300_000)) }
        }
        onChange(player.isPlaying, isWaiting)
    }

    // SKIP @nobridge
    func retry(after milliseconds: Int64) {
        retries.removeCallbacksAndMessages(nil)
        retries.postDelayed({ goLive() }, milliseconds)
    }

    // SKIP @nobridge
    func goLive() {
        guard player.playWhenReady, !isOver else { return }
        player.seekToDefaultPosition()
        player.prepare()
    }
}

// SKIP @nobridge
final class StreamListener: Player.Listener {
    override func onEvents(player: Player, events: Player.Events) {
        StreamPlayer.current?.update()
    }

    /// The controls on the lock screen also come here.
    override func onPlayWhenReadyChanged(playWhenReady: Bool, reason: Int) {
        // Listeners hear what is on air now, not what was on when they paused.
        if playWhenReady { StreamPlayer.current?.goLive() }
    }

    override func onPlayerError(error: PlaybackException) {
        android.util.Log.w("Slipmat", "The stream stopped", error)
        let isTooLate = error.errorCode == PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW
        StreamPlayer.current?.retry(after: isTooLate ? Int64(0) : Int64(3000))
    }
}

/// Keeps the sound on in the background, and shows the controls on the lock screen.
// SKIP @nobridge
public final class PlaybackService: MediaSessionService {
    private var session: MediaSession?

    public init() {
        super.init()
    }

    override func onCreate() {
        super.onCreate()
        // Android can start the service again after it has ended the app.
        guard let stream = StreamPlayer.current else {
            stopSelf()
            return
        }
        let notification = DefaultMediaNotificationProvider(self)
        notification.setSmallIcon(resources.getIdentifier("ic_notification", "drawable", packageName))
        setMediaNotificationProvider(notification)
        let app = PendingIntent.getActivity(
            self, 0, packageManager.getLaunchIntentForPackage(packageName)!, PendingIntent.FLAG_IMMUTABLE)
        let session = MediaSession.Builder(self, stream.player)
            .setSessionActivity(app)
            .setCallback(SessionCallback())
            .build()
        self.session = session
        addSession(session)
    }

    override func onGetSession(controllerInfo: MediaSession.ControllerInfo) -> MediaSession? {
        return session
    }

    override func onDestroy() {
        session?.release()
        session = nil
        super.onDestroy()
    }
}

// SKIP @nobridge
final class SessionCallback: MediaSession.Callback {
    /// Without this, the lock screen has buttons and a time line that make no sense for a live stream.
    override func onConnect(
        session: MediaSession, controller: MediaSession.ControllerInfo
    ) -> MediaSession.ConnectionResult {
        let commands = MediaSession.ConnectionResult.DEFAULT_PLAYER_COMMANDS.buildUpon()
            .removeAll(
                Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
                Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, Player.COMMAND_SEEK_BACK,
                Player.COMMAND_SEEK_FORWARD, Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)
            .build()
        return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
            .setAvailablePlayerCommands(commands)
            .build()
    }
}

struct VideoComposer: ContentComposer {
    let stream: StreamPlayer

    @Composable func Compose(context: ComposeContext) {
        // A texture, because a surface does not move with the page while it opens.
        ContentFrame(
            player: stream.player, modifier: context.modifier.fillMaxSize().keepScreenOn(),
            surfaceType: SURFACE_TYPE_TEXTURE_VIEW)
    }
}

/// Hides the bars of the system. `statusBarHidden` cannot do it on a full-screen cover, which is a window of its own.
struct SystemBars: ContentComposer {
    let isHidden: Bool

    @Composable func Compose(context: ComposeContext) {
        let view = LocalView.current
        DisposableEffect(isHidden) {
            if let window = (view.parent as? DialogWindowProvider)?.window {
                let bars = WindowCompat.getInsetsController(window, view)
                bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                // The full name, because Skip reads `Type` as the type of a Swift type.
                let all = androidx.core.view.WindowInsetsCompat.Type.systemBars()
                if isHidden { bars.hide(all) } else { bars.show(all) }
            }
            onDispose {}
        }
    }
}
#endif
