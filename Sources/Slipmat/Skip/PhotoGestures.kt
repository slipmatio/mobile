package slipmat.module

import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.center
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlin.math.abs

@Composable
fun PhotoGestures(modifier: Modifier, dismiss: () -> Unit, content: @Composable () -> Unit) {
    val scope = rememberCoroutineScope()
    val close by rememberUpdatedState(dismiss)
    var animation by remember { mutableStateOf<Job?>(null) }
    var photo by remember { mutableStateOf(IntSize.Zero) }
    var zoom by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }

    fun move(viewport: IntSize, anchor: Offset, pan: Offset, scale: Float) {
        val point = anchor - viewport.toSize().center
        val next = point + (offset - point) * (scale / zoom) + pan
        val x = ((photo.width * scale - viewport.width) / 2).coerceAtLeast(0f)
        val y = ((photo.height * scale - viewport.height) / 2).coerceAtLeast(0f)
        offset = Offset(next.x.coerceIn(-x, x), next.y.coerceIn(-y, y))
        zoom = scale
    }

    val gestures = modifier.fillMaxSize()
        .pointerInput(Unit) {
            detectTapGestures(onDoubleTap = { point ->
                animation = scope.launch {
                    animate(zoom, if (zoom == 1f) 3f else 1f, animationSpec = tween(220)) { scale, _ ->
                        move(size, point, Offset.Zero, scale)
                    }
                }
            })
        }
        .pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                animation?.cancel()
                var swiping = zoom == 1f
                var moved = false
                do {
                    val event = awaitPointerEvent()
                    if (event.changes.size > 1) swiping = false
                    val distance = (event.changes.first().position - down.position).getDistance()
                    if (event.changes.size > 1 || distance > viewConfiguration.touchSlop) moved = true
                    if (moved) event.changes.forEach { it.consume() }
                    if (swiping && !moved) continue
                    val pan = event.calculatePan()
                    val factor = event.calculateZoom()
                    if (pan != Offset.Zero || factor != 1f) {
                        if (swiping) {
                            offset += Offset(0f, pan.y)
                        } else {
                            move(size, event.calculateCentroid(useCurrent = false), pan, (zoom * factor).coerceIn(1f, 6f))
                        }
                    }
                } while (event.changes.any { it.pressed })
                if (swiping && abs(offset.y) > 120.dp.toPx()) {
                    close()
                } else if (zoom == 1f && offset != Offset.Zero) {
                    animation = scope.launch {
                        animate(offset.y, 0f, animationSpec = tween(180)) { y, _ ->
                            offset = Offset(0f, y)
                        }
                    }
                }
            }
        }
    Box(gestures, contentAlignment = Alignment.Center) {
        Box(Modifier.onSizeChanged {
            photo = it
            animation?.cancel()
            zoom = 1f
            offset = Offset.Zero
        }.graphicsLayer {
            scaleX = zoom
            scaleY = zoom
            translationX = offset.x
            translationY = offset.y
        }) { content() }
    }
}
