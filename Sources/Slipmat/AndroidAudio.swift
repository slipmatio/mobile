#if SKIP
import SwiftUI
import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.OpenableColumns
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.input.pointer.pointerInput
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.extractor.DefaultExtractorsFactory
import java.io.FileOutputStream

/// The file picker and the downloads of Android.
final class AndroidFiles {
    /// Gives the content URI of the MP3 file that the user chose.
    static func pickAudio(onPick: @escaping (String) -> Void) {
        guard let registry = UIApplication.shared.androidActivity?.activityResultRegistry else { return }
        let picker = registry.register("audio", ActivityResultContracts.OpenDocument()) { uri in
            if let uri { onPick(uri.toString()) }
        }
        picker.launch(kotlin.arrayOf("audio/mpeg"))
    }

    /// Returns the name of the file, or `nil` if Android cannot read it. Stops soon after `maxBytes`, because the user
    /// can choose a very large file.
    static func copy(_ uri: String, to path: String, maxBytes: Int) -> String? {
        do {
            let resolver = ProcessInfo.processInfo.androidContext.contentResolver
            var name = "audio.mp3"
            if let cursor = resolver.query(Uri.parse(uri), nil, nil, nil, nil) {
                let column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if column >= 0, cursor.moveToFirst() { name = cursor.getString(column) ?? name }
                cursor.close()
            }
            let input = resolver.openInputStream(Uri.parse(uri))!
            let output = FileOutputStream(path)
            let buffer = ByteArray(65536)
            var total = 0
            var count = input.read(buffer)
            while count >= 0 && total <= maxBytes {
                output.write(buffer, 0, count)
                total += count
                count = input.read(buffer)
            }
            input.close()
            output.close()
            return name
        } catch {
            android.util.Log.e("Slipmat", "Could not copy the file", error as? Throwable)
            return nil
        }
    }

    /// Saves a file in the Downloads folder. Android shows the progress in a notification. Returns `false` if the app
    /// cannot do it.
    static func download(_ address: String, name: String) -> Bool {
        // Older versions need a permission for the folder.
        guard Build.VERSION.SDK_INT >= 29 else { return false }
        do {
            let context = ProcessInfo.processInfo.androidContext
            let request = DownloadManager.Request(Uri.parse(address))
                .setTitle(name)
                .setMimeType("audio/mpeg")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
            (context.getSystemService(Context.DOWNLOAD_SERVICE) as! DownloadManager).enqueue(request)
            Toast.makeText(context, "Saving to Downloads", Toast.LENGTH_SHORT).show()
            return true
        } catch {
            android.util.Log.e("Slipmat", "Could not download the file", error as? Throwable)
            return false
        }
    }
}

final class SoundPlayer {
    private let player: ExoPlayer

    /// `onChange` gets the name of an `AudioPlayer.State`.
    init(onChange: @escaping (String) -> Void) {
        let context = ProcessInfo.processInfo.androidContext
        // Without this, the user cannot seek in many MP3 files.
        let extractors = DefaultExtractorsFactory().setConstantBitrateSeekingEnabled(true)
        let audio = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        player = ExoPlayer.Builder(context, DefaultMediaSourceFactory(context, extractors))
            .setAudioAttributes(audio, true)
            .setHandleAudioBecomingNoisy(true)
            .build()
        player.addListener(SoundListener(onChange: onChange))
    }

    func open(_ address: String, at seconds: Double) {
        player.setMediaItem(MediaItem.fromUri(address), Int64(seconds * 1000.0))
        player.prepare()
    }

    func play() {
        player.play()
    }

    func pause() {
        player.pause()
    }

    func stop() {
        player.pause()
        player.stop()
        player.clearMediaItems()
    }

    func seek(to seconds: Double) {
        player.seekTo(Int64(seconds * 1000.0))
    }

    func position() -> Double? {
        return Double(player.currentPosition) / 1000.0
    }
}

// SKIP @nobridge
final class SoundListener: Player.Listener {
    let onChange: (String) -> Void

    init(onChange: @escaping (String) -> Void) {
        self.onChange = onChange
    }

    override func onEvents(player: Player, events: Player.Events) {
        if player.playerError != nil {
            onChange("failed")
        } else if player.playbackState == Player.STATE_ENDED {
            onChange("ended")
        } else if player.isPlaying {
            onChange("playing")
        } else if player.playWhenReady && player.playbackState == Player.STATE_BUFFERING {
            onChange("loading")
        } else {
            onChange("paused")
        }
    }
}

/// Reports taps and sideways drags, as a part of the width from 0 to 1. An upward drag still scrolls the list.
struct SeekModifier: ContentModifier {
    let onMove: (Double) -> Void
    let onEnd: (_ isCancelled: Bool) -> Void

    // For the reason, see "passing non-escaping parameter" in `learnings.md`.
    init(onMove: @escaping (Double) -> Void, onEnd: @escaping (_ isCancelled: Bool) -> Void) {
        self.onMove = onMove
        self.onEnd = onEnd
    }

    func modify(view: any View) -> any View {
        ComposeView { context in
            let currentMove = rememberUpdatedState(onMove)
            let currentEnd = rememberUpdatedState(onEnd)
            let modifier = context.modifier
                .pointerInput(true) {
                    detectTapGestures(onTap: { place in
                        currentMove.value(Double(place.x / size.width))
                        currentEnd.value(false)
                    })
                }
                .pointerInput(true) {
                    detectHorizontalDragGestures(
                        onDragStart: { place in currentMove.value(Double(place.x / size.width)) },
                        onDragEnd: { currentEnd.value(false) },
                        onDragCancel: { currentEnd.value(true) },
                        onHorizontalDrag: { change, _ in currentMove.value(Double(change.position.x / size.width)) })
                }
            view.Compose(context: context.content(modifier: modifier))
        }
    }
}
#endif
