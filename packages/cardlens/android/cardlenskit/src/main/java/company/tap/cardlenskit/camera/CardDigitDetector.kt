// Finds the digits of a card number in a camera frame, with a model trained
// on payment cards (models/ssd_ocr.tflite — Stripe's SSD-OCR, MIT; see
// models/README.md for its contract). ML Kit alone misreads raised
// (embossed) digits; this model was trained on them.
//
// This half only does the tensor work: size the card to what the model was
// trained on, run it, and turn its raw outputs into candidate digit boxes.
// Which candidates make a card number — overlap suppression, layout, Luhn —
// is decided in CardDigits.kt (and cardlens-core's digits.ts in a React Native
// app), where it is tested. iOS's CardDigitDetector.swift is the same
// decoding, line for line.
//
// Not thread-safe: one instance, used only on the camera's analysis thread.

package company.tap.cardlenskit.camera

import android.content.Context
import android.graphics.Bitmap
import android.util.Log
import company.tap.cardlenskit.scan.DigitBox
import org.tensorflow.lite.Interpreter
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import kotlin.math.exp
import kotlin.math.sqrt

private const val TAG = "Cardlens"
private const val MODEL_ASSET = "ssd_ocr.tflite"

internal class CardDigitDetector private constructor(private val interpreter: Interpreter) {

  private val pixels = IntArray(INPUT_WIDTH * INPUT_HEIGHT)
  private val input: ByteBuffer = ByteBuffer
    .allocateDirect(INPUT_WIDTH * INPUT_HEIGHT * 3 * 4)
    .order(ByteOrder.nativeOrder())

  /** Told apart by size, not index: class scores are 11 per prior, boxes 4. */
  private val outputs: Map<Int, Array<FloatArray>>
  private val scoresIndex: Int
  private val boxesIndex: Int

  init {
    val first = interpreter.getOutputTensor(0).numElements()
    scoresIndex = if (first == PRIORS.size * CLASS_COUNT) 0 else 1
    boxesIndex = 1 - scoresIndex
    outputs = mapOf(
      scoresIndex to arrayOf(FloatArray(PRIORS.size * CLASS_COUNT)),
      boxesIndex to arrayOf(FloatArray(PRIORS.size * COORDINATE_COUNT)),
    )
  }

  /** Candidates for a card image of any size: stretched to 600 × 375 first. */
  fun detect(card: Bitmap): List<DigitBox> {
    val scaled = Bitmap.createScaledBitmap(card, INPUT_WIDTH, INPUT_HEIGHT, true)
    scaled.getPixels(pixels, 0, INPUT_WIDTH, 0, 0, INPUT_WIDTH, INPUT_HEIGHT)
    if (scaled !== card) scaled.recycle()

    input.rewind()
    for (pixel in pixels) {
      input.putFloat(((pixel shr 16 and 0xFF) - IMAGE_MEAN) / IMAGE_STD)
      input.putFloat(((pixel shr 8 and 0xFF) - IMAGE_MEAN) / IMAGE_STD)
      input.putFloat(((pixel and 0xFF) - IMAGE_MEAN) / IMAGE_STD)
    }
    input.rewind()

    return runCatching {
      @Suppress("UNCHECKED_CAST")
      interpreter.runForMultipleInputsOutputs(arrayOf<Any>(input), outputs as Map<Int, Any>)
      decode(outputs.getValue(scoresIndex)[0], outputs.getValue(boxesIndex)[0])
    }
      .onFailure { Log.w(TAG, "Card digit model failed on a frame", it) }
      .getOrDefault(emptyList())
  }

  fun close() = interpreter.close()

  companion object {
    /** What the model was trained on: a card, 600 × 375. */
    const val INPUT_WIDTH = 600
    const val INPUT_HEIGHT = 375

    private const val IMAGE_MEAN = 127.5f
    private const val IMAGE_STD = 128.5f
    /** Background, then digits 1–9, then 0. */
    private const val CLASS_COUNT = 11
    private const val COORDINATE_COUNT = 4
    private const val PRIORS_PER_CELL = 3
    /** Below this a class is not worth sending: Stripe's own threshold. */
    private const val MINIMUM_CONFIDENCE = 0.5f
    private const val CENTER_VARIANCE = 0.1f
    private const val SIZE_VARIANCE = 0.2f

    /** The two feature maps the model predicts from, as (width, height). */
    private val FEATURE_MAPS = listOf(38 to 24, 19 to 12)
    private val PRIORS = makePriors()

    /** Null when the model is missing from the APK or the runtime refuses it. */
    fun create(context: Context): CardDigitDetector? = runCatching {
      CardDigitDetector(Interpreter(loadModel(context), Interpreter.Options().setNumThreads(2)))
    }
      .onFailure { Log.w(TAG, "Card digit model failed to load", it) }
      .getOrNull()

    /**
     * The model, memory-mapped from the APK when the app stored it
     * uncompressed (the Expo module asks for that; a library cannot ask for
     * it on an app's behalf), and read into memory when it did not — the APK
     * then holds it compressed, and openFd refuses a compressed asset.
     */
    private fun loadModel(context: Context): ByteBuffer = runCatching {
      context.assets.openFd(MODEL_ASSET).use { fd ->
        FileInputStream(fd.fileDescriptor).channel.use { channel ->
          channel.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
        }
      }
    }.getOrElse {
      val bytes = context.assets.open(MODEL_ASSET).use { it.readBytes() }
      ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder()).put(bytes).apply { rewind() }
    }

    /**
     * Raw outputs → every (prior, digit) the model gives at least
     * MINIMUM_CONFIDENCE, with its box. Mirrors Stripe's SSDOcr.kt up to,
     * not including, non-maximum suppression.
     */
    private fun decode(rawScores: FloatArray, rawBoxes: FloatArray): List<DigitBox> {
      val scores = rearrange(rawScores, CLASS_COUNT)
      val boxes = rearrange(rawBoxes, COORDINATE_COUNT)
      val candidates = mutableListOf<DigitBox>()
      val probabilities = FloatArray(CLASS_COUNT)

      for (prior in PRIORS.indices) {
        val base = prior * CLASS_COUNT
        // Softmax over this prior's classes.
        var sum = 0f
        for (c in 0 until CLASS_COUNT) {
          probabilities[c] = exp(scores[base + c])
          sum += probabilities[c]
        }

        var box: FloatArray? = null
        for (c in 1 until CLASS_COUNT) {
          val confidence = probabilities[c] / sum
          if (confidence < MINIMUM_CONFIDENCE) continue
          val b = box ?: decodeBox(boxes, prior).also { box = it }
          candidates.add(
            DigitBox(if (c == 10) 0 else c, confidence, b[0], b[1], b[2], b[3])
          )
        }
      }
      return candidates
    }

    /** The prior's offsets applied to the prior, in corner form: left, top, right, bottom. */
    private fun decodeBox(boxes: FloatArray, prior: Int): FloatArray {
      val p = PRIORS[prior]
      val o = prior * COORDINATE_COUNT
      val centerX = boxes[o] * CENTER_VARIANCE * p[2] + p[0]
      val centerY = boxes[o + 1] * CENTER_VARIANCE * p[3] + p[1]
      val width = exp(boxes[o + 2] * SIZE_VARIANCE) * p[2]
      val height = exp(boxes[o + 3] * SIZE_VARIANCE) * p[3]
      return floatArrayOf(centerX - width / 2, centerY - height / 2, centerX + width / 2, centerY + height / 2)
    }

    /**
     * The model writes each feature map row-fastest; the priors are listed
     * cell by cell. Within each map, value k of row `step` moves from
     * `k * height + step` to `step * (count / height) + k`. (Stripe's
     * rearrangeOCRArray.)
     */
    private fun rearrange(values: FloatArray, valuesPerPrior: Int): FloatArray {
      val out = FloatArray(values.size)
      var offset = 0
      for ((width, height) in FEATURE_MAPS) {
        val count = width * height * PRIORS_PER_CELL * valuesPerPrior
        val perRow = count / height
        for (step in 0 until height) {
          for (k in 0 until perRow) {
            out[offset + step * perRow + k] = values[offset + k * height + step]
          }
        }
        offset += count
      }
      return out
    }

    /** The 3,420 SSD priors the model was trained with: centre x, centre y, width, height. */
    private fun makePriors(): List<FloatArray> {
      data class Layer(val width: Int, val height: Int, val shrinkage: Float, val minSize: Float, val maxSize: Float)
      val layers = listOf(Layer(38, 24, 16f, 14f, 30f), Layer(19, 12, 31f, 30f, 45f))
      val ratio = sqrt(3f)
      val imageWidth = INPUT_WIDTH.toFloat()
      val imageHeight = INPUT_HEIGHT.toFloat()
      fun clamp(value: Float) = value.coerceIn(0f, 1f)

      return layers.flatMap { layer ->
        val scaleWidth = imageWidth / layer.shrinkage
        val scaleHeight = imageHeight / layer.shrinkage
        (0 until layer.width * layer.height * PRIORS_PER_CELL).map { index ->
          val row = index / PRIORS_PER_CELL / layer.width
          val column = (index / PRIORS_PER_CELL) % layer.width
          val (size, aspect) = when (index % PRIORS_PER_CELL) {
            0 -> layer.minSize to 1f
            1 -> sqrt(layer.maxSize * layer.minSize) to ratio
            else -> layer.minSize to ratio
          }
          floatArrayOf(
            clamp((column + 0.5f) / scaleWidth),
            clamp((row + 0.5f) / scaleHeight),
            clamp(size / imageWidth),
            clamp(size / imageHeight * aspect),
          )
        }
      }
    }
  }
}
