#if os(iOS)
import SwiftUI
import UIKit

struct ZoomablePhoto: View {
    let url: URL
    let dismiss: () -> Void
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { PhotoScrollView(image: image, dismiss: dismiss) }
        }
        .task(id: url) {
            await RemotePhoto.prepare(url, maxPixels: 4096)
            image = RemotePhoto.image(url, maxPixels: 4096)
        }
    }
}

private struct PhotoScrollView: UIViewRepresentable {
    let image: CGImage
    let dismiss: () -> Void

    func makeUIView(context: Context) -> ScrollView {
        let scroll = ScrollView()
        scroll.delegate = scroll
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.maximumZoomScale = 6
        scroll.addSubview(scroll.photo)
        let tap = UITapGestureRecognizer(target: scroll, action: #selector(ScrollView.doubleTap))
        tap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(tap)
        return scroll
    }

    func updateUIView(_ scroll: ScrollView, context: Context) {
        scroll.dismiss = dismiss
        if scroll.photo.image?.cgImage !== image {
            scroll.photo.image = UIImage(cgImage: image)
            scroll.viewport = .zero
            scroll.setNeedsLayout()
        }
    }

    final class ScrollView: UIScrollView, UIScrollViewDelegate {
        let photo = UIImageView()
        var viewport = CGSize.zero
        var dismiss: (() -> Void)?
        private var canDismiss = false

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let size = photo.image?.size, !bounds.isEmpty else { return }
            if viewport != bounds.size {
                viewport = bounds.size
                zoomScale = 1
                let fit = min(bounds.width / size.width, bounds.height / size.height)
                contentSize = CGSize(width: size.width * fit, height: size.height * fit)
                photo.frame = CGRect(origin: .zero, size: contentSize)
                contentOffset = .zero
            }
            photo.center = CGPoint(x: max(bounds.width, contentSize.width) / 2,
                                   y: max(bounds.height, contentSize.height) / 2)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            canDismiss = zoomScale == 1 && !isZooming && panGestureRecognizer.numberOfTouches == 1
        }

        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            canDismiss = false
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            alwaysBounceVertical = zoomScale == 1
        }

        func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                       targetContentOffset: UnsafeMutablePointer<CGPoint>) {
            if canDismiss && abs(panGestureRecognizer.translation(in: self).y) > 120 { dismiss?() }
        }

        @objc func doubleTap(_ tap: UITapGestureRecognizer) {
            guard zoomScale == 1 else {
                setZoomScale(1, animated: true)
                return
            }
            let point = tap.location(in: photo)
            let size = CGSize(width: bounds.width / 3, height: bounds.height / 3)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                            width: size.width, height: size.height), animated: true)
        }
    }
}
#endif
