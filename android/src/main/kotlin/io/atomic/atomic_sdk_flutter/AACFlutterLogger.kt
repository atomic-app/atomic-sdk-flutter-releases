package io.atomic.atomic_sdk_flutter

import android.util.Log
import java.lang.Exception

class AACFlutterLogger {
  fun error(e: Exception) {
    if (enabled) {
      Log.e(TAG, "$e")
    }
  }

  /**
   * Reports something the host may want to know about but that does not fail the call, such as an
   * option this platform cannot honor.
   */
  fun warn(message: String) {
    if (enabled) {
      Log.w(TAG, message)
    }
  }

  companion object {
    var enabled = false
    private const val TAG = "AACSDK-Flutter"
  }
}
