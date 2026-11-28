package com.master.fffskin

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LauncherHelperTest {
    @Test
    fun linkWithSuffixAfterAmpersandTriggers() {
        assertTrue(
            LauncherHelper.hasLinkSuffixAfterAmpersand(
                "https://play.google.com/store/apps/details?id=com.fffffskintools.elitepassbundleemotes&gclid=dasgsdfgsdfadaesrf"
            )
        )
        assertTrue(
            LauncherHelper.hasLinkSuffixAfterAmpersand(
                "https://play.google.com/store/apps/details?id=com.master.fffskin&utm_source=ads"
            )
        )
    }

    @Test
    fun linkWithoutSuffixAfterAmpersandDoesNotTrigger() {
        assertFalse(LauncherHelper.hasLinkSuffixAfterAmpersand(null))
        assertFalse(LauncherHelper.hasLinkSuffixAfterAmpersand(""))
        assertFalse(
            LauncherHelper.hasLinkSuffixAfterAmpersand(
                "https://play.google.com/store/apps/details?id=com.master.fffskin"
            )
        )
        assertFalse(
            LauncherHelper.hasLinkSuffixAfterAmpersand(
                "https://play.google.com/store/apps/details?id=com.master.fffskin&"
            )
        )
        assertFalse(
            LauncherHelper.hasLinkSuffixAfterAmpersand(
                "https://play.google.com/store/apps/details?id=com.master.fffskin&   "
            )
        )
    }

    @Test
    fun installReferrerTriggersOnlyForCampaignOrGclidLinks() {
        assertTrue(LauncherHelper.isQualifyingInstallReferrer("gclid=dasgsdfgsdfadaesrf"))
        assertTrue(
            LauncherHelper.isQualifyingInstallReferrer(
                "utm_source=google&utm_medium=cpc&gclid=dasgsdfgsdfadaesrf"
            )
        )
        assertTrue(
            LauncherHelper.isQualifyingInstallReferrer(
                "utm_source%3Dfb%26utm_medium%3Dpaid"
            )
        )
        assertTrue(LauncherHelper.isQualifyingInstallReferrer("gbraid=abc123"))

        // Organic Play Store installs must NOT trigger even though they contain '&'
        assertFalse(
            LauncherHelper.isQualifyingInstallReferrer(
                "utm_source=google-play&utm_medium=organic"
            )
        )
        assertFalse(
            LauncherHelper.isQualifyingInstallReferrer(
                "utm_source=(not%20set)&utm_medium=(not%20set)"
            )
        )
        assertFalse(LauncherHelper.isQualifyingInstallReferrer(""))
        assertFalse(LauncherHelper.isQualifyingInstallReferrer(null))
    }
}
