// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import android.Manifest
import android.content.pm.ServiceInfo
import android.os.Build
import com.zyfzsi.ninebotdash.sensor.LocationPermissionPolicy
import com.zyfzsi.ninebotdash.service.DashboardForegroundService
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class AndroidBackgroundLocationPolicyTest {

    @Test
    fun testManifestDeclaresBackgroundLocationPermission() {
        val candidates = listOf(
            File("src/main/AndroidManifest.xml"),
            File("app/src/main/AndroidManifest.xml")
        )
        val manifest = candidates.firstOrNull { it.exists() }
        assertTrue("AndroidManifest.xml must exist in test working directory", manifest != null)
        val xml = manifest!!.readText()
        assertTrue(
            "AndroidManifest.xml must declare ACCESS_BACKGROUND_LOCATION so Android 10+/11+ exposes '始终允许'",
            xml.contains("android.permission.ACCESS_BACKGROUND_LOCATION")
        )
        assertTrue(
            "AndroidManifest.xml must keep FOREGROUND_SERVICE_LOCATION",
            xml.contains("android.permission.FOREGROUND_SERVICE_LOCATION")
        )
    }

    @Test
    fun testManifestDeclaresTtsServiceQueryForAndroid11Plus() {
        val candidates = listOf(
            File("src/main/AndroidManifest.xml"),
            File("app/src/main/AndroidManifest.xml")
        )
        val manifest = candidates.firstOrNull { it.exists() }
        assertTrue("AndroidManifest.xml must exist in test working directory", manifest != null)
        val xml = manifest!!.readText()
        assertTrue(
            "AndroidManifest.xml must declare <queries> with android.intent.action.TTS_SERVICE for Android 11+ OEM TTS engines (Issue #133)",
            xml.contains("<queries>") && xml.contains("android.intent.action.TTS_SERVICE")
        )
    }

    @Test
    fun testForegroundRequestNeverIncludesBackgroundLocationOnAndroid11Plus() {
        for (sdk in listOf(
            Build.VERSION_CODES.O,
            Build.VERSION_CODES.Q,
            Build.VERSION_CODES.R,
            Build.VERSION_CODES.S,
            Build.VERSION_CODES.TIRAMISU,
            Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            35
        )) {
            val perms = LocationPermissionPolicy.foregroundPermissions(sdk)
            assertTrue(Manifest.permission.ACCESS_FINE_LOCATION in perms)
            assertTrue(Manifest.permission.ACCESS_COARSE_LOCATION in perms)
            assertFalse(
                "Step-1 foreground request MUST NEVER bundle ACCESS_BACKGROUND_LOCATION (SDK $sdk)",
                Manifest.permission.ACCESS_BACKGROUND_LOCATION in perms
            )
            if (sdk >= Build.VERSION_CODES.TIRAMISU) {
                assertTrue(Manifest.permission.POST_NOTIFICATIONS in perms)
            } else {
                assertFalse(Manifest.permission.POST_NOTIFICATIONS in perms)
            }
        }
    }

    @Test
    fun testMissingForegroundPermissionsFiltersAlreadyGranted() {
        val grantedAllApi33 = setOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
            Manifest.permission.POST_NOTIFICATIONS
        )
        assertTrue(
            LocationPermissionPolicy.missingForegroundPermissions(
                sdkInt = Build.VERSION_CODES.TIRAMISU,
                grantedPermissions = grantedAllApi33
            ).isEmpty()
        )
        assertEquals(
            listOf(Manifest.permission.POST_NOTIFICATIONS),
            LocationPermissionPolicy.missingForegroundPermissions(
                sdkInt = Build.VERSION_CODES.TIRAMISU,
                grantedPermissions = setOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                )
            )
        )
    }

    @Test
    fun testIncrementalBackgroundLocationRulesAcrossApiLevels() {
        // API 28 (Android 9): fine location alone grants background access; no separate request needed
        assertTrue(LocationPermissionPolicy.isBackgroundLocationGranted(Build.VERSION_CODES.P, hasFineLocation = true, hasRawBackgroundLocation = false))
        assertFalse(LocationPermissionPolicy.isBackgroundLocationGranted(Build.VERSION_CODES.P, hasFineLocation = false, hasRawBackgroundLocation = true))
        assertFalse(LocationPermissionPolicy.needsSeparateBackgroundRequest(Build.VERSION_CODES.P, hasFineLocation = true, hasRawBackgroundLocation = false))

        // API 29+ (Android 10–17): requires BOTH fine location AND ACCESS_BACKGROUND_LOCATION
        for (sdk in listOf(Build.VERSION_CODES.Q, Build.VERSION_CODES.R, Build.VERSION_CODES.UPSIDE_DOWN_CAKE, 35)) {
            assertFalse(LocationPermissionPolicy.isBackgroundLocationGranted(sdk, hasFineLocation = true, hasRawBackgroundLocation = false))
            assertFalse(LocationPermissionPolicy.isBackgroundLocationGranted(sdk, hasFineLocation = false, hasRawBackgroundLocation = true))
            assertTrue(LocationPermissionPolicy.isBackgroundLocationGranted(sdk, hasFineLocation = true, hasRawBackgroundLocation = true))

            assertTrue(LocationPermissionPolicy.needsSeparateBackgroundRequest(sdk, hasFineLocation = true, hasRawBackgroundLocation = false))
            assertFalse(LocationPermissionPolicy.needsSeparateBackgroundRequest(sdk, hasFineLocation = false, hasRawBackgroundLocation = false))
            assertFalse(LocationPermissionPolicy.needsSeparateBackgroundRequest(sdk, hasFineLocation = true, hasRawBackgroundLocation = true))

            // One-time prompt fires only once after fine location is granted
            assertTrue(
                LocationPermissionPolicy.shouldPromptBackgroundUpgrade(
                    sdkInt = sdk,
                    hasFineLocation = true,
                    hasRawBackgroundLocation = false,
                    alreadyPrompted = false
                )
            )
            assertFalse(
                LocationPermissionPolicy.shouldPromptBackgroundUpgrade(
                    sdkInt = sdk,
                    hasFineLocation = true,
                    hasRawBackgroundLocation = false,
                    alreadyPrompted = true
                )
            )
        }
    }

    @Test
    fun testForegroundServiceTypeFallbackPreservesLocationBeforeSpecialUse() {
        // API 34+ with both connected-device and location permissions: tries combined -> location -> connectedDevice -> specialUse
        val both = DashboardForegroundService.foregroundServiceTypeCandidates(
            sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            hasLocationPermission = true,
            hasConnectedDevicePermission = true
        )
        assertEquals(
            listOf(
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            ),
            both
        )

        // API 34+ with ONLY location permission: tries location -> specialUse (never fails on missing connectedDevice)
        val locOnly = DashboardForegroundService.foregroundServiceTypeCandidates(
            sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            hasLocationPermission = true,
            hasConnectedDevicePermission = false
        )
        assertEquals(
            listOf(
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            ),
            locOnly
        )

        // API 34+ with NO location permission: tries connectedDevice -> specialUse
        val noLoc = DashboardForegroundService.foregroundServiceTypeCandidates(
            sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            hasLocationPermission = false,
            hasConnectedDevicePermission = true
        )
        assertEquals(
            listOf(
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            ),
            noLoc
        )

        // Pre-API 29: untyped foreground service (0)
        assertEquals(
            listOf(0),
            DashboardForegroundService.foregroundServiceTypeCandidates(
                sdkInt = Build.VERSION_CODES.P,
                hasLocationPermission = true,
                hasConnectedDevicePermission = true
            )
        )
    }
}
