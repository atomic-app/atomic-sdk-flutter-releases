package io.atomic.atomic_sdk_flutter

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import io.atomic.atomic_sdk_flutter.utils.MeasureUtils

/**
 * Measures a platform view's composable content on real layout passes and reports each
 * real size change once, in the display points the wire carries. Used by the views that
 * size themselves to their content; the stream container never does, since it fills
 * whatever bounds it is given.
 */
internal class AACFlutterContentSizeReporter(
  private val report: (widthDp: Int, heightDp: Int) -> Unit
) {

  /**
   * Whether the current composition has measured real content yet. A fresh composition
   * measures zero while the engine loads its theme and feed, and reporting that zero
   * would collapse the host layout on every reload even though content is on its way; a
   * zero measured after content has shown is the feed genuinely emptying, which is
   * reported honestly. One composition per epoch, so remembering it in the composition
   * resets it exactly when a rebuild starts over.
   */
  private class CompositionSizeState {
    var contentSeen = false
  }

  private var reportedWidthDp = -1
  private var reportedHeightDp = -1

  /**
   * The host-owned wrapper is the measured node rather than the engine content, for two
   * reasons. A loading or empty feed composes no engine content at all, and the wrapper
   * still measuring is what keeps the size observation alive through those states. And
   * the unbounded wrap lets the content measure at its natural height instead of being
   * capped by the bounds the host framework computed from the previous report, which
   * would otherwise stop the view from ever growing. Overflow between a growth report
   * and the host's resize clips at the bottom, which the top alignment makes
   * deterministic.
   */
  @Composable
  fun MeasuredContent(content: @Composable () -> Unit) {
    val sizeState = remember { CompositionSizeState() }
    // The composition's density is the scale the measured pixels are in.
    val density = LocalDensity.current.density
    Box(
      modifier = Modifier
        .fillMaxWidth()
        .wrapContentHeight(align = Alignment.Top, unbounded = true)
        .onSizeChanged { size ->
          reportContentSize(size.width, size.height, density, sizeState)
        }
    ) {
      content()
    }
  }

  /**
   * Converts the measured pixels to the display points the wire carries and reports each
   * real change once. Layout passes far outnumber real size changes, so the unchanged
   * case returns without touching the channel.
   */
  private fun reportContentSize(
    widthPx: Int,
    heightPx: Int,
    density: Float,
    sizeState: CompositionSizeState
  ) {
    if (heightPx == 0 && !sizeState.contentSeen) {
      return
    }
    if (heightPx > 0) {
      sizeState.contentSeen = true
    }
    val widthDp = MeasureUtils.pxToDp(density, widthPx)
    val heightDp = MeasureUtils.pxToDp(density, heightPx)
    if (widthDp == reportedWidthDp && heightDp == reportedHeightDp) {
      return
    }
    reportedWidthDp = widthDp
    reportedHeightDp = heightDp
    report(widthDp, heightDp)
  }
}
