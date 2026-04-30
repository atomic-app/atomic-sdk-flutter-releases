package io.atomic.atomic_sdk_flutter

import android.content.Context
import android.graphics.Rect
import android.view.View
import android.view.ViewGroup
import com.atomic.actioncards.sdk.AACSingleCardView
import com.atomic.actioncards.sdk.AACStreamContainer
import io.atomic.atomic_sdk_flutter.model.AACContainerSettings
import io.atomic.atomic_sdk_flutter.utils.MeasureUtils
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * AACFlutterSingleCardView
 * Flutter view that wraps an AACSingleCardView.
 * */
internal class AACFlutterSingleCardView(
  context: Context,
  settings: AACContainerSettings,
  viewId: Int, binaryMessenger: BinaryMessenger
) : AACFlutterStreamContainer(context, settings, viewId, binaryMessenger) {

  override val channel: MethodChannel = MethodChannel(binaryMessenger,
    "io.atomic.sdk.singleCard/${viewId}")

  override fun buildContainer(): AACStreamContainer =
    AACSingleCardView.create(settings.containerId)

  // The edge-to-edge handler is not applicable to single card views.
  override val applyEdgeToEdgeHandler: Boolean = false

  private var reportedHeightDp: Int = 0
  private var reportedWidthDp: Int = 0

  override fun onChangeSize() {
    val candidateWrappers = mutableListOf<View>()
    collectCardWrappers(view, candidateWrappers)

    if (candidateWrappers.isEmpty()) {
      return
    }

    val activeWrapper = selectActiveWrapper(candidateWrappers)

    val density = activeWrapper.context.resources.displayMetrics.density
    val newHeightDp = MeasureUtils.pxToDp(density, activeWrapper.height)
    val newWidthDp = MeasureUtils.pxToDp(density, activeWrapper.width)

    if (newHeightDp != reportedHeightDp || newWidthDp != reportedWidthDp) {
      val previousHeight = reportedHeightDp
      val previousWidth = reportedWidthDp
      reportedHeightDp = newHeightDp
      reportedWidthDp = newWidthDp
      val payload = mapOf("height" to reportedHeightDp, "width" to reportedWidthDp)
      channel.invokeMethod("sizeChanged", payload)
    }
  }

  private fun selectActiveWrapper(candidates: List<View>): View {
    if (candidates.size == 1) {
      return candidates.first()
    }

    // Prefer wrappers that are mostly visible, falling back to measured height when the visible
    // area ties (higher bits hold the visible height).
    val weighted = candidates.map { candidate ->
      val parent = candidate.parent as? ViewGroup
      val index = parent?.indexOfChild(candidate) ?: -1
      val visibleRect = Rect()
      val visible = if (candidate.getGlobalVisibleRect(visibleRect)) {
        visibleRect.height().coerceAtLeast(0)
      } else {
        0
      }
      val weight = (visible shl 16) + candidate.height.coerceAtLeast(0)
      Triple(candidate, weight, index)
    }

    val best = weighted.maxByOrNull { it.second } ?: return candidates.first()

    return best.first
  }

  private fun collectCardWrappers(node: View?, accumulator: MutableList<View>) {
    if (node == null) return

    if (node.id == com.atomic.actioncards.R.id.aac_cardItemCardView) {
      accumulator.add(node)
    }

    if (node is ViewGroup) {
      for (i in 0 until node.childCount) {
        collectCardWrappers(node.getChildAt(i), accumulator)
      }
    }
  }
}
