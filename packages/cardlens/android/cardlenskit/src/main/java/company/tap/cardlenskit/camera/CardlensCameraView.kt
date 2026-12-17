// A live back-camera preview that reads the text in front of it.
//
// CameraX gives a preview and an analysis stream at the same aspect ratio;
// ML Kit's on-device recognizer reads the analysis frames. Each frame is cut
// to the part the user can see before it is read: the preview fills the view
// (FILL_CENTER), so the camera sees more than the view shows, and a line
// outside the view is a line the user did not point at.
//
// Focus is the other half of a clean read: the camera zooms until a card
// held to the frame is beyond its closest focus (zoomToFocus), and its
// continuous autofocus is metered on the centre, where the card is
// (focusOnCentre).
//
// It knows nothing about cards: it hands over the lines it read, in reading
// order — on every frame it reads, with none when it saw no text. The caller
// decides what they mean (CardScanner, or cardlens-core in a React Native
// app). With detectsDigits on (the default), each frame also carries the digits a
// card-trained model found in it (CardDigitDetector), for cards whose raised
// digits ML Kit misreads.
//
// The camera is bound while the view is attached, to its activity's
// lifecycle (or the one set in lifecycleOwner): leaving the screen stops it,
// and coming back starts it again. Permission is the caller's: show this once camera access
// is granted. Call release() when the view is done with for good.
//
// Every way it can fail to read is logged under the `Cardlens` tag — no
// lifecycle to bind to, the camera refusing the use cases, ML Kit failing a
// frame — so `adb logcat -s Cardlens` says why a card is not read.
// Debuggable builds also log each frame's line count (never the text: it is
// a card number).
//
// A plain Android view, with no React Native in it. The React Native
// CardlensView hosts one and passes its frames on to JavaScript.

package company.tap.cardlenskit.camera

import android.content.Context
import android.content.ContextWrapper
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.RectF
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.params.MeteringRectangle
import android.util.AttributeSet
import android.util.Log
import android.util.Size
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.UseCase
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import company.tap.cardlenskit.scan.DigitBox
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private const val TAG = "Cardlens"

/** ISO/IEC 7810 ID-1: every payment card is this wide. */
private const val CARD_WIDTH_MM = 85.6f
/** How far beyond the closest focus a card that fills the view should sit. */
private const val FOCUS_MARGIN = 1.5f
/** Past this the preview reads as zoomed and the card has to be held at arm's length. */
private const val MAX_ZOOM = 3f
/** How much of the visible band's height the crop adds on each side, for lines that straddle its edge. */
private const val CROP_MARGIN = 0.1f

class CardlensCameraView @JvmOverloads constructor(
  context: Context,
  attrs: AttributeSet? = null,
) : FrameLayout(context, attrs) {

  /** Called on the main thread with what each frame read. */
  var onFrameRead: ((CardlensFrame) -> Unit)? = null

  /**
   * False keeps the preview live but stops reading frames — for the moment
   * between a result and leaving the screen. Defaults to true.
   */
  @Volatile
  var active = true

  /**
   * The back camera's torch, for a card in poor light or with low-contrast
   * embossing. Kept on across the camera stopping and starting while another
   * screen covers this one. Ignored on a camera with no flash unit. Defaults
   * to false. Main thread only.
   */
  var torch = false
    set(value) {
      field = value
      applyTorch()
    }

  /**
   * The lifecycle the camera follows. Left null, it is the activity the view
   * was made in. A fragment passes its viewLifecycleOwner. Read when the view
   * is attached.
   */
  var lifecycleOwner: LifecycleOwner? = null

  /**
   * Also runs a model trained on payment cards (Stripe's SSD-OCR, MIT) over
   * the visible band of every frame, and hands the digits it found to the
   * caller with the frame (CardScanner reads them). Raised (embossed) digits
   * are what ML Kit misreads most, and what this model reads well. Costs about
   * 1.7 MB in the app and some time on every frame. Defaults to true: turn it
   * off only to compare, or to debug.
   */
  @Volatile
  var detectsDigits = true

  /**
   * Loaded on the analysis thread the first time digits are wanted, and
   * closed there by release(). Stays null if it failed to load, which leaves
   * ML Kit reading alone. Analysis thread only.
   */
  private var digitDetector: CardDigitDetector? = null
  private var digitDetectorTried = false

  /** Set once release() has closed the recognizer; frames after it are dropped. */
  @Volatile
  private var released = false

  // TextureView-backed: it clips to rounded corners like any other view.
  // The default SurfaceView punches through them.
  private val previewView = PreviewView(context).apply {
    implementationMode = PreviewView.ImplementationMode.COMPATIBLE
    scaleType = PreviewView.ScaleType.FILL_CENTER
  }

  private val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
  private val debuggable = context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
  private val analysisExecutor: ExecutorService = Executors.newSingleThreadExecutor()

  private var cameraProvider: ProcessCameraProvider? = null
  private var boundUseCases: Array<UseCase> = emptyArray()
  /** The bound camera, for the torch. Main thread only. */
  private var camera: Camera? = null

  /** The view's size, for the analysis thread. */
  @Volatile
  private var viewSize = Size(0, 0)

  init {
    // React Native lays out only the views it created. PreviewView adds its
    // TextureView later, natively, so lay that out by hand when it arrives —
    // the same fix expo-camera's view carries. A plain Android screen lays it
    // out anyway; doing it again costs nothing.
    previewView.setOnHierarchyChangeListener(object : OnHierarchyChangeListener {
      override fun onChildViewRemoved(parent: View?, child: View?) = Unit
      override fun onChildViewAdded(parent: View?, child: View?) {
        parent?.measure(
          MeasureSpec.makeMeasureSpec(measuredWidth, MeasureSpec.EXACTLY),
          MeasureSpec.makeMeasureSpec(measuredHeight, MeasureSpec.EXACTLY)
        )
        parent?.layout(0, 0, parent.measuredWidth, parent.measuredHeight)
      }
    })
    addView(
      previewView,
      LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    )
  }

  override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
    val width = right - left
    val height = bottom - top
    previewView.measure(
      MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
      MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY)
    )
    previewView.layout(0, 0, width, height)
    viewSize = Size(width, height)
  }

  override fun onAttachedToWindow() {
    super.onAttachedToWindow()
    if (!released) bind()
  }

  override fun onDetachedFromWindow() {
    unbind()
    super.onDetachedFromWindow()
  }

  /**
   * Stops the camera and frees the text recognizer, for good. Call it when the
   * screen holding the view is destroyed; the view reads nothing afterwards.
   */
  fun release() {
    if (released) return
    released = true
    unbind()
    recognizer.close()
    // Closed on the thread that uses it, after any frame still being read.
    analysisExecutor.execute {
      digitDetector?.close()
      digitDetector = null
    }
    analysisExecutor.shutdown()
  }

  /** The torch as the caller wants it. A camera with no flash unit is left alone. */
  private fun applyTorch() {
    val camera = camera ?: return
    if (camera.cameraInfo.hasFlashUnit()) camera.cameraControl.enableTorch(torch)
  }

  // ---- Camera

  /**
   * The caller's lifecycle, else the activity the view was made in. Not the
   * view tree's owner: that lookup is a Kotlin extension only from lifecycle
   * 2.6, and the kit stays on the lifecycle an app already has.
   */
  private fun findLifecycleOwner(): LifecycleOwner? {
    lifecycleOwner?.let { return it }
    var context: Context? = context
    while (context != null) {
      if (context is LifecycleOwner) return context
      context = (context as? ContextWrapper)?.baseContext
    }
    return null
  }

  private fun bind() {
    val owner = findLifecycleOwner()
    if (owner == null) {
      Log.w(TAG, "No LifecycleOwner to bind the camera to")
      return
    }
    val future = ProcessCameraProvider.getInstance(context)

    future.addListener({
      // Detached or released while the provider was coming up: nothing to bind to.
      if (!isAttachedToWindow || released) return@addListener
      val provider = runCatching { future.get() }
        .onFailure { Log.e(TAG, "Camera provider unavailable", it) }
        .getOrNull() ?: return@addListener
      cameraProvider = provider

      // Preview and analysis at the SAME aspect ratio, so the band of the
      // analysis frame the view shows is the band of the preview it shows.
      //
      // 4:3, the sensor's own shape. A 16:9 stream is cut from a 4:3 sensor
      // by dropping a strip off its short side — which, with the phone held
      // upright, is the side across the screen. That narrowed the picture by
      // a quarter and read as a 1.33× zoom. 4:3 keeps the whole width.
      val aspect = AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY

      val previewBuilder = Preview.Builder()
        .setResolutionSelector(ResolutionSelector.Builder().setAspectRatioStrategy(aspect).build())
      focusOnCentre(provider, previewBuilder)
      val preview = previewBuilder.build()
        .also { it.setSurfaceProvider(previewView.surfaceProvider) }

      // Unbind only what this view bound. unbindAll() would also stop any
      // other camera the app has open.
      provider.unbind(*boundUseCases)

      // Analysis at 1440×1080 first: 1080 pixels across the upright frame.
      // ML Kit wants about 16px of character height, and at 720 across, a
      // card half the frame's width gives its digits about that; 1080 leaves
      // room for a card held smaller than the frame. (A card held TO the
      // frame is made focusable by zoomToFocus, below.)
      //
      // A device that cannot stream that beside the preview refuses the pair
      // outright, and a camera that never binds reads nothing — so fall back
      // to CameraX's own analysis size rather than give up.
      for (analysisSize in listOf(Size(1440, 1080), null)) {
        val analysis = analysisUseCase(aspect, analysisSize)
        val bound = runCatching {
          provider.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis)
        }
        val camera = bound.getOrNull()
        if (camera != null) {
          boundUseCases = arrayOf(preview, analysis)
          this.camera = camera
          Log.i(TAG, "Camera bound, analysis at ${analysis.resolutionInfo?.resolution}")
          zoomToFocus(camera)
          applyTorch()
          return@addListener
        }
        Log.w(TAG, "Camera refused analysis at ${analysisSize ?: "default size"}", bound.exceptionOrNull())
        provider.unbind(preview, analysis)
      }
      boundUseCases = emptyArray()
    }, ContextCompat.getMainExecutor(context))
  }

  /**
   * Zoom in until a card that fills the view sits beyond the lens's closest
   * focus, so lining the card up with the frame never means holding it closer
   * than the camera can focus.
   *
   * The view shows the whole width of the upright frame (4:3 stream, a wider
   * view, FILL_CENTER), which is the sensor's SHORT side. A card fills it at
   *
   *   distance = card width × focal length ÷ sensor short side
   *
   * and zoom z moves that distance out z times. On a Redmi 8 (4.07mm lens,
   * 3.79mm short side, 10cm closest focus) a card fills the view at 9.2cm —
   * inside focus range, so every frame was soft and ML Kit misread the
   * embossed digits. FOCUS_MARGIN puts it at 1.5× the closest focus, where
   * autofocus locks without hunting.
   *
   * Digital zoom costs nothing here: the analysis stream is ~1080 across and
   * a phone's main sensor is ~3000, so cropping 1.5× still downscales — the
   * card simply gets more of the stream's pixels.
   *
   * A fixed-focus lens (closest focus 0) or a camera that does not report
   * these is left at 1×.
   */
  @OptIn(ExperimentalCamera2Interop::class)
  private fun zoomToFocus(camera: Camera) {
    val info = Camera2CameraInfo.from(camera.cameraInfo)
    val diopters = info.getCameraCharacteristic(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE)
    val focal = info.getCameraCharacteristic(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull()
    val sensor = info.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
    if (diopters == null || diopters <= 0f || focal == null || sensor == null) {
      Log.i(TAG, "No focus range reported; staying at 1x")
      return
    }

    val closestFocusMm = 1000f / diopters
    val fillDistanceMm = CARD_WIDTH_MM * focal / min(sensor.width, sensor.height)
    val maxZoom = camera.cameraInfo.zoomState.value?.maxZoomRatio ?: 1f
    val zoom = (closestFocusMm * FOCUS_MARGIN / fillDistanceMm).coerceIn(1f, min(MAX_ZOOM, maxZoom))

    Log.i(
      TAG,
      "Closest focus ${closestFocusMm.toInt()}mm, card fills the view at ${fillDistanceMm.toInt()}mm; " +
        "zoom ${"%.2f".format(zoom)}x puts it at ${(fillDistanceMm * zoom).toInt()}mm"
    )
    if (zoom > 1f) camera.cameraControl.setZoomRatio(zoom)
  }

  /**
   * Continuous autofocus, metered on the middle of the frame — where the card
   * is held — instead of the whole scene.
   *
   * With no region the lens focuses on whatever dominates the picture, and
   * behind a card held up to a phone that is the room: a table, a wall, a
   * face. The card is then the soft thing in a sharp frame. A centre region
   * keeps continuous AF (it still follows the card in and out) but tells it
   * what to follow.
   *
   * Set through Camera2 interop, as a repeating-request option, because
   * CameraX's own FocusMeteringAction is a one-shot scan: it locks focus where
   * it lands, or, with auto-cancel, drops the region again after a few
   * seconds.
   *
   * The region is the middle half of the sensor each way. It is centred, so
   * it stays centred under zoomToFocus's zoom, which also crops about the
   * centre. A camera that takes no AF regions is left on its own continuous AF.
   */
  @OptIn(ExperimentalCamera2Interop::class)
  private fun focusOnCentre(provider: ProcessCameraProvider, builder: Preview.Builder) {
    val info = CameraSelector.DEFAULT_BACK_CAMERA.filter(provider.availableCameraInfos).firstOrNull()
      ?: return
    val camera2 = Camera2CameraInfo.from(info)
    val maxRegions = camera2.getCameraCharacteristic(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
    val sensor = camera2.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
    if (maxRegions < 1 || sensor == null) {
      Log.i(TAG, "No AF regions on this camera; leaving continuous AF unmetered")
      return
    }

    val centre = MeteringRectangle(
      sensor.width() / 4,
      sensor.height() / 4,
      sensor.width() / 2,
      sensor.height() / 2,
      MeteringRectangle.METERING_WEIGHT_MAX
    )
    Camera2Interop.Extender(builder)
      .setCaptureRequestOption(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
      .setCaptureRequestOption(CaptureRequest.CONTROL_AF_REGIONS, arrayOf(centre))
    Log.i(TAG, "Continuous AF metered on the centre of a ${sensor.width()}x${sensor.height()} sensor")
  }

  private fun analysisUseCase(aspect: AspectRatioStrategy, size: Size?): ImageAnalysis {
    val selector = ResolutionSelector.Builder().setAspectRatioStrategy(aspect)
    if (size != null) {
      selector.setResolutionStrategy(
        ResolutionStrategy(size, ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)
      )
    }
    return ImageAnalysis.Builder()
      .setResolutionSelector(selector.build())
      .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
      // RGBA, not the default YUV: every frame becomes a bitmap to be cropped
      // (see analyze), and CameraX's own conversion is faster than toBitmap's
      // from YUV.
      .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
      .build()
      .also { it.setAnalyzer(analysisExecutor, ::analyze) }
  }

  private fun unbind() {
    cameraProvider?.unbind(*boundUseCases)
    boundUseCases = emptyArray()
    camera = null
  }

  // ---- Frames

  /**
   * One frame: cut to the part the view shows, turned upright, and read.
   *
   * Cropped BEFORE recognition, not filtered after it. The view shows a
   * card-shaped band of a 3:4 frame — about half of it — and ML Kit's time
   * grows with the pixels it is given, so reading the whole frame spent half
   * of every frame on text the user cannot see. On a Redmi 8 a frame took
   * ~220ms; every millisecond saved is another chance at a clean read.
   *
   * The crop is the visible band plus CROP_MARGIN on each side, so a line
   * straddling the view's edge is still read whole, and the centre-inside
   * filter in readingOrder still decides whether it counts.
   */
  private fun analyze(proxy: ImageProxy) {
    if (!active || released) {
      proxy.close()
      return
    }

    val rotation = proxy.imageInfo.rotationDegrees
    val upright = if (rotation % 180 == 0) {
      Size(proxy.width, proxy.height)
    } else {
      Size(proxy.height, proxy.width)
    }
    val visible = visibleRegion(upright, viewSize)
    val crop = cropRegion(visible, upright)

    // RGBA frames (see analysisUseCase), so this is a copy, not a YUV
    // conversion. The crop and the rotation happen in one pass; ML Kit then
    // gets an upright image and needs no rotation of its own.
    val bitmap = runCatching { uprightCrop(proxy.toBitmap(), rotation, crop) }
      .onFailure { Log.w(TAG, "Could not crop a frame", it) }
      .getOrNull()
    if (bitmap == null) {
      proxy.close()
      return
    }

    // The visible band, in the cropped image's pixels: what readingOrder keeps.
    val visibleInCrop = RectF(visible).apply { offset(-crop.left.toFloat(), -crop.top.toFloat()) }

    // The digit model's extra work, here on the analysis thread before ML
    // Kit is handed the frame.
    val digits = if (detectsDigits) detectDigits(bitmap, visibleInCrop) else emptyList()

    recognizer.process(InputImage.fromBitmap(bitmap, 0))
      .addOnSuccessListener { text ->
        // A frame that finishes after the screen has gone has no one to tell.
        // (Task listeners run on the main thread, where attachment changes.)
        if (!isAttachedToWindow || released) return@addOnSuccessListener
        val lines = readingOrder(text, visibleInCrop)
        if (debuggable) {
          val all = text.textBlocks.sumOf { it.lines.size }
          Log.d(
            TAG,
            "Frame ${upright.width}x${upright.height}, read ${bitmap.width}x${bitmap.height}: " +
              "$all lines read, ${lines.size} inside the frame"
          )
        }
        // Sent even when empty: a frame with nothing in it is how the caller
        // learns the card has left the view.
        onFrameRead?.invoke(CardlensFrame(lines, digits))
      }
      .addOnFailureListener {
        // release() closes the recognizer under a frame still being read; that
        // frame failing is expected, not worth a warning.
        if (!released) Log.w(TAG, "Text recognition failed on a frame", it)
      }
      // Closing the frame is what lets the next one in; do it however the
      // read ended. Holding it until then keeps one frame in ML Kit at a time.
      .addOnCompleteListener {
        bitmap.recycle()
        proxy.close()
      }
  }

  /**
   * The card digit model's candidates in the visible band of `frame`: the
   * card-shaped part the user lined the card up with. Analysis thread only.
   */
  private fun detectDigits(frame: Bitmap, visible: RectF): List<DigitBox> {
    if (!digitDetectorTried) {
      digitDetectorTried = true
      digitDetector = CardDigitDetector.create(context)
      Log.i(TAG, if (digitDetector != null) "Card digit model loaded" else "Card digit model unavailable")
    }
    val detector = digitDetector ?: return emptyList()

    val x = visible.left.roundToInt().coerceIn(0, frame.width - 1)
    val y = visible.top.roundToInt().coerceIn(0, frame.height - 1)
    val width = visible.width().roundToInt().coerceIn(1, frame.width - x)
    val height = visible.height().roundToInt().coerceIn(1, frame.height - y)
    val card = Bitmap.createBitmap(frame, x, y, width, height)
    val candidates = detector.detect(card)
    if (card !== frame) card.recycle()
    if (debuggable) Log.d(TAG, "Card digit model: ${candidates.size} candidates")
    return candidates
  }

  /** The visible band grown by CROP_MARGIN of its height on every side, kept inside the image. */
  private fun cropRegion(visible: RectF, image: Size): Rect {
    val margin = visible.height() * CROP_MARGIN
    return Rect(
      (visible.left - margin).toInt().coerceAtLeast(0),
      (visible.top - margin).toInt().coerceAtLeast(0),
      ceil(visible.right + margin).toInt().coerceAtMost(image.width),
      ceil(visible.bottom + margin).toInt().coerceAtMost(image.height)
    )
  }

  /**
   * `crop` (in UPRIGHT pixels) cut out of the sensor-oriented `frame` and
   * turned upright, in one createBitmap. The full frame is recycled once the
   * crop is copied out of it.
   */
  private fun uprightCrop(frame: Bitmap, rotation: Int, crop: Rect): Bitmap {
    // Sensor pixels → upright pixels: rotate, then shift back into view.
    val toUpright = Matrix().apply {
      postRotate(rotation.toFloat())
      val bounds = RectF(0f, 0f, frame.width.toFloat(), frame.height.toFloat())
      mapRect(bounds)
      postTranslate(-bounds.left, -bounds.top)
    }
    // The crop, back in sensor pixels.
    val source = RectF(crop).also { Matrix().apply { toUpright.invert(this) }.mapRect(it) }
    val x = source.left.roundToInt().coerceIn(0, frame.width - 1)
    val y = source.top.roundToInt().coerceIn(0, frame.height - 1)
    val width = source.width().roundToInt().coerceIn(1, frame.width - x)
    val height = source.height().roundToInt().coerceIn(1, frame.height - y)

    val rotate = Matrix().apply { postRotate(rotation.toFloat()) }
    val cropped = Bitmap.createBitmap(frame, x, y, width, height, rotate, false)
    if (cropped !== frame) frame.recycle()
    return cropped
  }

  /** The part of the image a FILL_CENTER view shows, in image pixels. */
  private fun visibleRegion(image: Size, view: Size): RectF {
    val width = image.width.toFloat()
    val height = image.height.toFloat()
    if (view.width == 0 || view.height == 0) return RectF(0f, 0f, width, height)

    val scale = max(view.width / width, view.height / height)
    val visibleWidth = min(width, view.width / scale)
    val visibleHeight = min(height, view.height / scale)
    return RectF(
      (width - visibleWidth) / 2,
      (height - visibleHeight) / 2,
      (width + visibleWidth) / 2,
      (height + visibleHeight) / 2
    )
  }

  /**
   * Top to bottom, and left to right within a row. A row is every line whose
   * centre is within half a line height of the row's first. Grouped rather
   * than sorted with a tolerance comparator: that comparator is not
   * transitive, and the JDK's sort throws on one that is not.
   */
  private fun readingOrder(text: Text, visible: RectF): List<String> {
    val lines = text.textBlocks
      .flatMap { it.lines }
      .mapNotNull { line -> line.boundingBox?.let { box -> line to box } }
      .filter { (_, box) -> visible.contains(box.exactCenterX(), box.exactCenterY()) }
      .sortedBy { (_, box) -> box.exactCenterY() }

    val rows = mutableListOf<MutableList<Pair<Text.Line, Rect>>>()
    for (entry in lines) {
      val first = rows.lastOrNull()?.firstOrNull()?.second
      if (first != null && entry.second.exactCenterY() - first.exactCenterY() < first.height() / 2f) {
        rows.last().add(entry)
      } else {
        rows.add(mutableListOf(entry))
      }
    }

    return rows.flatMap { row -> row.sortedBy { it.second.left }.map { it.first.text } }
  }
}
