// The React Native face of CardlensKit's CardlensCameraView.
//
// The camera, the text recognizer and when they run are all the camera
// view's (cardlenskit/…/camera). This only hosts one, passes the props on, and
// sends each frame to JavaScript as `onFrameRead` — the lines it read and,
// when `detectsDigits` is on, the candidate digit boxes the kit's card-trained
// model found in the same frame. The caller (cardlens-core) decides what
// either means.
//
// CardlensKit is compiled into this module (build.gradle adds its sources),
// so the frame's `internal` digit candidates are this module's to send.

package expo.modules.cardlens

import android.annotation.SuppressLint
import android.content.Context
import androidx.lifecycle.LifecycleOwner
import company.tap.cardlenskit.camera.CardlensCameraView
import expo.modules.kotlin.AppContext
import expo.modules.kotlin.viewevent.EventDispatcher
import expo.modules.kotlin.views.ExpoView

@SuppressLint("ViewConstructor")
class CardlensView(context: Context, appContext: AppContext) : ExpoView(context, appContext) {
  private val onFrameRead by EventDispatcher()

  private val camera = CardlensCameraView(context).apply {
    // The activity React Native runs in, as before the camera moved to the kit.
    lifecycleOwner = appContext.currentActivity as? LifecycleOwner
  }

  var active: Boolean
    get() = camera.active
    set(value) {
      camera.active = value
    }

  var torch: Boolean
    get() = camera.torch
    set(value) {
      camera.torch = value
    }

  var detectsDigits: Boolean
    get() = camera.detectsDigits
    set(value) {
      camera.detectsDigits = value
    }

  init {
    camera.onFrameRead = { frame ->
      val digits = frame.digitCandidates.map {
        mapOf(
          "digit" to it.digit,
          "confidence" to it.confidence,
          "left" to it.left,
          "top" to it.top,
          "right" to it.right,
          "bottom" to it.bottom,
        )
      }
      onFrameRead(mapOf("lines" to frame.lines, "digits" to digits))
    }
    addView(camera, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
  }

  // React Native lays out only the views it created: size the camera by hand.
  override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
    val width = right - left
    val height = bottom - top
    camera.measure(
      MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
      MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY)
    )
    camera.layout(0, 0, width, height)
  }

  fun release() = camera.release()
}
