package io.atomic.atomic_sdk_flutter.utils

object MeasureUtils {

  fun pxToDp(density: Float, px: Int): Int {
    return ((px / density) + 0.5).toInt()
  }
}