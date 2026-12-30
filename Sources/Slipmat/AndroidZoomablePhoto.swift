#if os(Android)
import SwiftUI

struct ZoomablePhoto: View {
    let url: URL
    let dismiss: () -> Void

    var body: some View {
        RemotePhoto(url: url, maxPixels: 4096, contentMode: .fit)
            .composeModifier { PhotoZoomModifier(dismiss: dismiss) }
    }
}
#endif

#if SKIP
import SwiftUI

struct PhotoZoomModifier: ContentModifier {
    let dismiss: () -> Void

    init(dismiss: @escaping () -> Void) {
        self.dismiss = dismiss
    }

    func modify(view: any View) -> any View {
        ComposeView { context in
            PhotoGestures(modifier: context.modifier, dismiss: dismiss) {
                view.Compose(context: context.content())
            }
        }
    }
}
#endif
