package com.eslam.ghbuilder

import android.content.pm.PackageInstaller
import org.junit.Assert.assertEquals
import org.junit.Test

class InstallStatusMapTest {
    @Test
    fun mapsEveryKnownStatus() {
        assertEquals("success", InstallStatusMap.statusString(PackageInstaller.STATUS_SUCCESS))
        assertEquals(
            "pending_user_action",
            InstallStatusMap.statusString(PackageInstaller.STATUS_PENDING_USER_ACTION)
        )
        assertEquals(
            "failure_aborted",
            InstallStatusMap.statusString(PackageInstaller.STATUS_FAILURE_ABORTED)
        )
        assertEquals(
            "failure_blocked",
            InstallStatusMap.statusString(PackageInstaller.STATUS_FAILURE_BLOCKED)
        )
        assertEquals(
            "failure_conflict",
            InstallStatusMap.statusString(PackageInstaller.STATUS_FAILURE_CONFLICT)
        )
        assertEquals(
            "failure_incompatible",
            InstallStatusMap.statusString(PackageInstaller.STATUS_FAILURE_INCOMPATIBLE)
        )
        assertEquals(
            "failure_invalid",
            InstallStatusMap.statusString(PackageInstaller.STATUS_FAILURE_INVALID)
        )
        assertEquals(
            "failure_storage",
            InstallStatusMap.statusString(PackageInstaller.STATUS_FAILURE_STORAGE)
        )
    }

    @Test
    fun genericFailureAndUnknownCodesMapToUnknown() {
        assertEquals(
            "failure_unknown",
            InstallStatusMap.statusString(PackageInstaller.STATUS_FAILURE)
        )
        assertEquals("failure_unknown", InstallStatusMap.statusString(9999))
    }
}
