// CardlensKit: payment card scanning for a plain Android app.
//
// Two parts, filled in step by step, as in the Swift CardlensKit:
//
//   camera/   CardlensCameraView, a back-camera preview that reads the text in
//             front of it (moved here from the Expo module's CardlensView)
//   scan/     CardScanner, the rules that turn what the camera read into a
//             card number, expiry and name (cardlens-core, in Kotlin)
//
// No React Native here. A plain Android app builds it from the repository
// root (settings.gradle); a React Native app gets the same files built into
// the Expo module (../build.gradle).

package company.tap.cardlenskit

/** The library's namespace. */
object CardlensKit
