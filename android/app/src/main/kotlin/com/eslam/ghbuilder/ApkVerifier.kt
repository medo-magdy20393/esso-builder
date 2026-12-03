package com.eslam.ghbuilder

import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File

/**
 * Reads an APK archive's package name and signer certificate via
 * PackageManager — inspects the file only; never installs anything.
 */
object ApkVerifier {
    fun verify(path: String, pm: PackageManager): Map<String, Any?> {
        val file = File(path)
        if (!file.exists()) throw IllegalArgumentException("APK not found: $path")

        // getPackageArchiveInfo is a Java platform method returning PackageInfo!;
        // the trailing ?: cannot bind to the whole if/else chain (Elvis binds
        // only to the last else-branch), so capture the chain then null-check.
        val info: PackageInfo? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageArchiveInfo(
                path,
                PackageManager.PackageInfoFlags.of(
                    PackageManager.GET_SIGNING_CERTIFICATES.toLong()
                )
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            @Suppress("DEPRECATION")
            pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNATURES)
        }
        if (info == null) throw IllegalArgumentException("Could not parse APK: $path")

        val packageName = info.packageName
        val versionCode: Long = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }

        var singleSigner = false
        var certSha256: String? = null

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo
            if (signingInfo != null) {
                singleSigner = !signingInfo.hasMultipleSigners()
                val signers = signingInfo.apkContentsSigners
                if (signers.size == 1) {
                    certSha256 = CertDigest.sha256Hex(signers[0].toByteArray())
                }
            }
        } else {
            @Suppress("DEPRECATION")
            val signatures = info.signatures
            if (signatures != null) {
                singleSigner = signatures.size == 1
                if (signatures.size == 1) {
                    certSha256 = CertDigest.sha256Hex(signatures[0].toByteArray())
                }
            }
        }

        return mapOf(
            "packageName" to packageName,
            "certSha256" to (certSha256 ?: ""),
            "singleSigner" to singleSigner,
            "versionCode" to versionCode
        )
    }
}
