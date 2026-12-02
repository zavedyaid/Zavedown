package id.zavedya.zavedown

import android.content.Context

/**
 * Hands Dart the path of the APK this build was installed from.
 *
 * The delta itself is applied in Dart (`lib/services/bs_patch.dart`): pure
 * bspatch, no native code and testable on the host.
 */
object ApkPatch {
    fun installedApk(context: Context): String = context.applicationInfo.sourceDir
}
