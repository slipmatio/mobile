#if SKIP
import SwiftUI
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileOutputStream

/// The photo picker, the camera and the image decoder of Android.
final class AndroidPhotos {
    /// Gives the content URIs of the photos, in the order in which the user chose them.
    static func pick(limit: Int, onPick: @escaping ([String]) -> Void) {
        guard let registry = UIApplication.shared.androidActivity?.activityResultRegistry else { return }
        let photos = ActivityResultContracts.PickVisualMedia.ImageOnly
        // The picker for several photos does not take a limit of one.
        if limit == 1 {
            let picker = registry.register("photo", ActivityResultContracts.PickVisualMedia()) { uri in
                if let uri { onPick([uri.toString()]) }
            }
            picker.launch(PickVisualMediaRequest(mediaType: photos))
        } else {
            let picker = registry.register("photos", ActivityResultContracts.PickMultipleVisualMedia(limit)) { uris in
                var picked: [String] = []
                for uri in uris { picked.append(uri.toString()) }
                onPick(picked)
            }
            picker.launch(PickVisualMediaRequest(mediaType: photos, maxItems: limit, isOrderedSelection: true))
        }
    }

    /// Gives the content URI of a new photo.
    static func takePhoto(onTake: @escaping (String) -> Void) {
        guard let activity = UIApplication.shared.androidActivity else { return }
        let folder = File(activity.cacheDir, "camera")
        folder.mkdirs()
        // The app has the photo in a file of its own before the user takes the next one.
        let uri = FileProvider.getUriForFile(activity, activity.packageName + ".photos", File(folder, "photo.jpg"))
        let camera = activity.activityResultRegistry.register("camera", ActivityResultContracts.TakePicture()) { isTaken in
            if isTaken { onTake(uri.toString()) }
        }
        do {
            camera.launch(uri)
        } catch {
            android.util.Log.e("Slipmat", "There is no camera app", error as? Throwable)
        }
    }

    static func hasCamera() -> Bool {
        return ProcessInfo.processInfo.androidContext.packageManager
            .hasSystemFeature(android.content.pm.PackageManager.FEATURE_CAMERA_ANY)
    }

    static func isGIF(_ uri: String) -> Bool {
        do {
            return ProcessInfo.processInfo.androidContext.contentResolver.getType(Uri.parse(uri)) == "image/gif"
        } catch {
            // A clipboard URI can expire. Let the decoder report an unreadable photo.
            return false
        }
    }

    /// Returns the width and the height, or nothing if the file is too large.
    static func copy(_ uri: String, to path: String, maxBytes: Int) -> [Int] {
        do {
            let input = ProcessInfo.processInfo.androidContext.contentResolver.openInputStream(Uri.parse(uri))!
            let output = FileOutputStream(path)
            input.copyTo(output)
            input.close()
            output.close()
            guard File(path).length() <= maxBytes.toLong() else { return [] }
            let options = BitmapFactory.Options()
            options.inJustDecodeBounds = true
            BitmapFactory.decodeFile(path, options)
            return [options.outWidth, options.outHeight]
        } catch {
            android.util.Log.e("Slipmat", "Could not copy the photo", error as? Throwable)
            return []
        }
    }

    /// Returns the width and the height, or nothing if Android cannot read the photo.
    static func writeJPEG(_ uri: String, to path: String, maxPixels: Int) -> [Int] {
        do {
            let resolver = ProcessInfo.processInfo.androidContext.contentResolver
            let source = ImageDecoder.createSource(resolver, Uri.parse(uri))
            var bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ in
                let scale = maxPixels.toDouble() / maxOf(info.size.width, info.size.height, maxPixels)
                decoder.setTargetSize(
                    maxOf(1, (info.size.width * scale).toInt()), maxOf(1, (info.size.height * scale).toInt()))
                // The canvas below cannot draw a bitmap in the memory of the GPU.
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            }
            if bitmap.hasAlpha() {
                // JPEG makes transparent parts black, but the thumbnails of Slipmat are white there.
                let opaque = Bitmap.createBitmap(bitmap.width, bitmap.height, Bitmap.Config.ARGB_8888)
                let canvas = Canvas(opaque)
                canvas.drawColor(android.graphics.Color.WHITE)
                canvas.drawBitmap(bitmap, Float(0), Float(0), nil)
                bitmap = opaque
            }
            let output = FileOutputStream(path)
            bitmap.compress(Bitmap.CompressFormat.JPEG, 85, output)
            output.close()
            return [bitmap.width, bitmap.height]
        } catch {
            android.util.Log.e("Slipmat", "Could not read the photo", error as? Throwable)
            return []
        }
    }
}
#endif
