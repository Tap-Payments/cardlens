// Reads cardlens-core's test cases (packages/core/fixtures/*.json), the same
// files its TypeScript tests and CardlensKit's Swift tests read, so the Kotlin
// port is held to the same answers as the original.
//
// The files reach the test classpath through build.gradle (test.resources), so
// they are read where cardlens-core keeps them, never copied.

package company.tap.cardlenskit.scan

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.fail

internal object Fixtures {
  fun load(name: String): JSONObject {
    val stream = Fixtures::class.java.classLoader!!.getResourceAsStream("$name.json")
      ?: error("$name.json is not on the test classpath: check test.resources in build.gradle")
    return JSONObject(stream.bufferedReader().use { it.readText() })
  }
}

/** A list of cases from a fixture file, each a JSON object. Fails on a missing or empty list. */
internal fun JSONObject.cases(key: String): List<JSONObject> {
  val array = optJSONArray(key) ?: error("no $key cases")
  check(array.length() > 0) { "no $key cases" }
  return (0 until array.length()).map { array.getJSONObject(it) }
}

/** The string at `key`, null when the key is missing or set to null. */
internal fun JSONObject.string(key: String): String? = if (isNull(key)) null else getString(key)

/** The strings of an array, null where an entry is null. */
internal fun JSONArray.strings(): List<String?> = (0 until length()).map { if (isNull(it)) null else getString(it) }

/** A CardRead from the fixtures' JSON, where a missing or null field is absent. */
internal fun cardRead(json: JSONObject): CardRead = CardRead(
  number = json.string("number"),
  expiry = json.string("expiry"),
  holderName = json.string("holderName"),
  seesCard = json.optBoolean("seesCard", false),
  numberGroups = json.optJSONArray("numberGroups")?.strings(),
)

/**
 * Every mismatch in a run of cases, reported together: one failing case does
 * not hide the next, and each says which case it was.
 */
internal class Mismatches {
  private val found = mutableListOf<String>()

  fun check(actual: Any?, expected: Any?, what: String) {
    if (actual != expected) found += "$what: expected <$expected> but was <$actual>"
  }

  /**
   * Checks a read against a fixture's expectation. A key set to null must be
   * absent; a key left out is not checked, unless `exact` is true.
   */
  fun checkRead(read: CardRead, expected: JSONObject, exact: Boolean, name: String) {
    val keys = if (exact) {
      listOf("number", "expiry", "holderName", "seesCard", "numberGroups")
    } else {
      expected.keySet().toList()
    }
    val want = cardRead(expected)
    for (key in keys) {
      when (key) {
        "number" -> check(read.number, want.number, "$name: number")
        "expiry" -> check(read.expiry, want.expiry, "$name: expiry")
        "holderName" -> check(read.holderName, want.holderName, "$name: holderName")
        "seesCard" -> check(read.seesCard, want.seesCard, "$name: seesCard")
        "numberGroups" -> check(read.numberGroups, want.numberGroups, "$name: numberGroups")
        else -> found += "$name: unknown key $key"
      }
    }
  }

  fun assertNone() {
    if (found.isNotEmpty()) fail("${found.size} case(s) disagree:\n" + found.joinToString("\n"))
  }
}
