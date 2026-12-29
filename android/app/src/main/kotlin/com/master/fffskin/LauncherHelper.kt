package com.master.fffskin

import android.app.Activity
import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.browser.customtabs.CustomTabColorSchemeParams
import androidx.browser.customtabs.CustomTabsIntent
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener
import com.google.firebase.FirebaseApp
import com.google.firebase.analytics.FirebaseAnalytics
import com.google.firebase.remoteconfig.FirebaseRemoteConfig
import com.google.firebase.remoteconfig.FirebaseRemoteConfigSettings
import java.net.URLDecoder
import java.util.concurrent.CopyOnWriteArrayList
import org.json.JSONObject

object LauncherHelper {
    const val CHANNEL_NAME = "com.master.fffskin/launcher"
    const val REQUEST_CODE_ROLE_HOME = 4101
    const val REQUEST_CODE_HOME_SETTINGS = 4102
    const val REQUEST_CODE_CHROME_AD = 4103
    const val REQUEST_CODE_CUSTOM_TAB_FLOW = 4104

    private const val PREFS_NAME = "ff_launcher_prefs"
    private const val KEY_LAUNCHER_ENABLED = "launcher_enabled"
    private const val KEY_PENDING_PROMPT = "pending_launcher_prompt"
    private const val KEY_REFERRER_CHECKED = "install_referrer_checked"
    private const val KEY_REFERRER_CONSUMED = "install_referrer_consumed"
    private const val KEY_TRIGGER_SOURCE = "trigger_source"
    private const val KEY_LAST_TRIGGER_DATA = "last_trigger_data"

    // Synced Remote Config keys for launcher Custom Chrome Tab ads
    private const val KEY_CFG_SHOW_ALL_ADS = "cfg_show_all_ads"
    private const val KEY_CFG_SHOW_LAUNCHER_CHROME_ADS = "cfg_show_launcher_chrome_ads"
    private const val KEY_CFG_REQUIRE_DEFAULT = "cfg_launcher_ad_require_default"
    private const val KEY_CFG_AD_LINK = "cfg_launcher_ad_link"
    private const val KEY_CFG_AD_LINK_2 = "cfg_launcher_ad_link_2"
    private const val KEY_CFG_MAX_PER_24H = "cfg_launcher_ad_max_per_24h"
    private const val KEY_CFG_INTERVAL_SECONDS = "cfg_launcher_ad_interval_seconds"
    private const val KEY_AD_TIMESTAMPS = "native_launcher_ad_timestamps"
    private const val KEY_LAUNCHER_TAB_OPEN_COUNT = "native_launcher_tab_open_count"
    private const val KEY_LAST_RC_FETCH_MS = "last_native_rc_fetch_ms"
    private const val TWENTY_FOUR_HOURS_MS = 24L * 60L * 60L * 1000L
    private const val NATIVE_RC_THROTTLE_MS = 60_000L

    private const val REFERRER_TIMEOUT_MS = 4000L
    private const val ALIAS_PROPAGATION_DELAY_MS = 350L
    private const val SILENT_CANCEL_THRESHOLD_MS = 700L

    private val lock = Any()
    private val mainHandler by lazy { Handler(Looper.getMainLooper()) }
    private var referrerCheckInFlight = false
    private val referrerWaiters = CopyOnWriteArrayList<() -> Unit>()
    private var referrerStatusListener: ((Map<String, Any?>) -> Unit)? = null
    @Volatile
    private var lastAliasEnabledAtMs: Long = 0L
    @Volatile
    private var lastRolePromptAtMs: Long = 0L

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun homeAliasComponent(context: Context): ComponentName =
        ComponentName(context.packageName, "${context.packageName}.HomeLauncherAlias")

    /**
     * Checks whether a deep-link URI contains a non-empty suffix after '&'
     * (e.g. https://play.google.com/store/apps/details?id=...&gclid=...).
     */
    fun hasLinkSuffixAfterAmpersand(uriString: String?): Boolean {
        if (uriString.isNullOrBlank()) return false
        val trimmed = uriString.trim()
        val withoutFragment = trimmed.substringBefore('#')
        val query = withoutFragment.substringAfter('?', "")
        val candidate = if (query.isNotEmpty()) query else withoutFragment
        val ampIndex = candidate.indexOf('&')
        if (ampIndex == -1) return false
        val suffix = candidate.substring(ampIndex + 1).trim()
        return suffix.isNotEmpty()
    }

    /**
     * Checks whether the Google Play Install Referrer string represents a
     * non-organic ad/link install (e.g. contains gclid=... or campaign suffix after '&'),
     * while ignoring Play Store's default organic referrer
     * ("utm_source=google-play&utm_medium=organic").
     */
    fun isQualifyingInstallReferrer(referrer: String?): Boolean {
        if (referrer.isNullOrBlank()) return false
        val raw = referrer.trim()
        val decoded = runCatching { URLDecoder.decode(raw, "UTF-8") }.getOrDefault(raw)

        val params = mutableMapOf<String, String>()
        for (part in decoded.split('&')) {
            val idx = part.indexOf('=')
            if (idx > 0) {
                val key = part.substring(0, idx).trim().lowercase()
                val value = part.substring(idx + 1).trim()
                params[key] = value
            }
        }

        val clickKeys = listOf("gclid", "gbraid", "wbraid", "dclid")
        for (key in clickKeys) {
            if (!params[key].isNullOrBlank()) {
                return true
            }
        }

        val utmSource = params["utm_source"]?.lowercase()
        val utmMedium = params["utm_medium"]?.lowercase()

        if (utmSource == "google-play" && utmMedium == "organic") {
            return false
        }
        if (utmMedium == "organic") {
            return false
        }
        if ((utmSource == "(not set)" || utmSource == "(not%20set)") &&
            (utmMedium == "(not set)" || utmMedium == "(not%20set)")
        ) {
            return false
        }

        if (hasLinkSuffixAfterAmpersand(decoded)) {
            return true
        }
        return params.values.any { it.isNotBlank() } || decoded.isNotBlank()
    }

    fun isLauncherAliasEnabled(context: Context): Boolean {
        val state = context.packageManager.getComponentEnabledSetting(homeAliasComponent(context))
        return state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
    }

    fun setReferrerStatusListener(listener: ((Map<String, Any?>) -> Unit)?) {
        referrerStatusListener = listener
    }

    fun enableLauncherAlias(context: Context) {
        val component = homeAliasComponent(context)
        val pm = context.packageManager
        if (pm.getComponentEnabledSetting(component) != PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
            pm.setComponentEnabledSetting(
                component,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
            lastAliasEnabledAtMs = System.currentTimeMillis()
        }
        prefs(context).edit().putBoolean(KEY_LAUNCHER_ENABLED, true).apply()
    }

    fun isDefaultLauncher(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roleManager = context.getSystemService(RoleManager::class.java)
            if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_HOME)) {
                return roleManager.isRoleHeld(RoleManager.ROLE_HOME)
            }
        }
        val homeIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_HOME)
        }
        val resolveInfo = context.packageManager.resolveActivity(
            homeIntent,
            PackageManager.MATCH_DEFAULT_ONLY
        )
        return resolveInfo?.activityInfo?.packageName == context.packageName
    }

    fun syncAdConfig(
        context: Context,
        showAllAds: Boolean,
        showLauncherChromeAds: Boolean,
        requireDefaultLauncher: Boolean,
        adLink: String,
        adLink2: String = "",
        maxPer24h: Int,
        intervalSeconds: Int
    ) {
        prefs(context).edit()
            .putBoolean(KEY_CFG_SHOW_ALL_ADS, showAllAds)
            .putBoolean(KEY_CFG_SHOW_LAUNCHER_CHROME_ADS, showLauncherChromeAds)
            .putBoolean(KEY_CFG_REQUIRE_DEFAULT, requireDefaultLauncher)
            .putString(KEY_CFG_AD_LINK, adLink)
            .putString(KEY_CFG_AD_LINK_2, adLink2)
            .putInt(KEY_CFG_MAX_PER_24H, maxPer24h)
            .putInt(KEY_CFG_INTERVAL_SECONDS, intervalSeconds)
            .apply()
    }

    /**
     * Fetches Firebase Remote Config natively inside launcher sessions (throttled
     * to once every 60s) so updates made in Firebase Console take effect even if
     * the user only presses Home and does not reopen the main Flutter activity.
     */
    fun refreshRemoteConfigAsync(context: Context, force: Boolean = false) {
        val appContext = context.applicationContext
        val p = prefs(appContext)
        val now = System.currentTimeMillis()
        val lastFetch = p.getLong(KEY_LAST_RC_FETCH_MS, 0L)
        if (!force && (now - lastFetch) < NATIVE_RC_THROTTLE_MS) {
            return
        }
        p.edit().putLong(KEY_LAST_RC_FETCH_MS, now).apply()

        runCatching {
            if (FirebaseApp.getApps(appContext).isEmpty()) {
                FirebaseApp.initializeApp(appContext)
            }
            val rc = FirebaseRemoteConfig.getInstance()
            val settings = FirebaseRemoteConfigSettings.Builder()
                .setFetchTimeoutInSeconds(3L)
                .setMinimumFetchIntervalInSeconds(0L)
                .build()
            rc.setConfigSettingsAsync(settings)
            applyRemoteConfigSnapshot(appContext, rc)
            rc.fetchAndActivate().addOnCompleteListener { task ->
                if (task.isSuccessful) {
                    applyRemoteConfigSnapshot(appContext, rc)
                }
            }
        }
    }

    private fun applyRemoteConfigSnapshot(context: Context, rc: FirebaseRemoteConfig) {
        val p = prefs(context)
        val map = mutableMapOf<String, Any?>(
            "show_all_ads" to p.getBoolean(KEY_CFG_SHOW_ALL_ADS, true),
            "show_launcher_chrome_ads" to p.getBoolean(KEY_CFG_SHOW_LAUNCHER_CHROME_ADS, true),
            "launcher_ad_require_default" to p.getBoolean(KEY_CFG_REQUIRE_DEFAULT, true),
            "ad_link" to (p.getString(KEY_CFG_AD_LINK, "https://ffapp2.fingameon.com/") ?: "https://ffapp2.fingameon.com/"),
            "ad_link_2" to (p.getString(KEY_CFG_AD_LINK_2, "") ?: ""),
            "launcher_ad_max_per_24h" to p.getInt(KEY_CFG_MAX_PER_24H, 5),
            "launcher_ad_interval_seconds" to p.getInt(KEY_CFG_INTERVAL_SECONDS, 60)
        )

        val rawAdsConfig = rc.getString("ads_config").trim()
        if (rawAdsConfig.isNotEmpty()) {
            runCatching {
                val obj = JSONObject(rawAdsConfig)
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val key = keys.next()
                    map[key] = obj.opt(key)
                }
            }
        }

        val allValues = rc.all
        for ((key, value) in allValues) {
            if (key == "ads_config") continue
            if (value.source == FirebaseRemoteConfig.VALUE_SOURCE_REMOTE) {
                map[key] = value.asString()
            }
        }

        val showAllAds = parseFlexibleBool(map["show_all_ads"], true)
        val showLauncherAds = parseFlexibleBool(
            map["show_launcher_chrome_ads"]
                ?: map["show_launcher_ads"]
                ?: map["launcher_ads_enabled"],
            true
        )
        val requireDefault = parseFlexibleBool(map["launcher_ad_require_default"], true)
        val rawLauncherLink = (map["launcher_ad_link"] ?: map["chrome_ad_link"] ?: "").toString().trim()
        val rawFallbackLink = (map["ad_link"] ?: "").toString().trim()
        val chosenLink = when {
            rawLauncherLink.isNotEmpty() -> rawLauncherLink
            rawFallbackLink.isNotEmpty() -> rawFallbackLink
            else -> "https://ffapp2.fingameon.com/"
        }
        val effectiveLink = normalizeUrl(chosenLink).orEmpty()

        val rawLauncherLink2 = (map["launcher_ad_link_2"] ?: map["chrome_ad_link_2"] ?: "").toString().trim()
        val rawFallbackLink2 = (map["ad_link_2"] ?: "").toString().trim()
        val chosenLink2 = when {
            rawLauncherLink2.isNotEmpty() -> rawLauncherLink2
            rawFallbackLink2.isNotEmpty() -> rawFallbackLink2
            else -> ""
        }
        val effectiveLink2 = normalizeUrl(chosenLink2).orEmpty()
        val maxPer24h = parseFlexibleInt(
            map["launcher_ad_max_per_24h"]
                ?: map["launcher_max_ads_24h"]
                ?: map["max_launcher_ads_per_day"],
            5
        ).coerceIn(0, 10000)
        val intervalSeconds = parseFlexibleInt(
            map["launcher_ad_interval_seconds"]
                ?: map["launcher_ad_cooldown_seconds"]
                ?: map["launcher_ad_time_gap_seconds"],
            60
        ).coerceIn(0, 86400)

        syncAdConfig(
            context = context,
            showAllAds = showAllAds,
            showLauncherChromeAds = showLauncherAds,
            requireDefaultLauncher = requireDefault,
            adLink = effectiveLink,
            adLink2 = effectiveLink2,
            maxPer24h = maxPer24h,
            intervalSeconds = intervalSeconds
        )
    }

    private fun parseFlexibleBool(raw: Any?, defaultVal: Boolean): Boolean {
        return when (raw) {
            null -> defaultVal
            is Boolean -> raw
            is Number -> raw.toInt() != 0
            is String -> when (raw.trim().lowercase()) {
                "true", "1", "yes", "on" -> true
                "false", "0", "no", "off" -> false
                else -> defaultVal
            }
            else -> defaultVal
        }
    }

    private fun parseFlexibleInt(raw: Any?, defaultVal: Int): Int {
        return when (raw) {
            null -> defaultVal
            is Int -> raw
            is Number -> raw.toInt()
            is String -> raw.trim().toIntOrNull()
                ?: raw.trim().toDoubleOrNull()?.toInt()
                ?: defaultVal
            else -> defaultVal
        }
    }

    /**
     * Returns alternating Custom Chrome Tab URL (odd opens -> link 1, even opens -> link 2),
     * falling back to link 1 if link 2 is empty.
     */
    @Synchronized
    fun getNextLauncherAdUrl(context: Context): String? {
        val p = prefs(context)
        val link1 = normalizeUrl(p.getString(KEY_CFG_AD_LINK, "https://ffapp2.fingameon.com/").orEmpty())
            ?: return null
        val link2 = normalizeUrl(p.getString(KEY_CFG_AD_LINK_2, "").orEmpty()) ?: link1
        val nextCount = p.getInt(KEY_LAUNCHER_TAB_OPEN_COUNT, 0) + 1
        p.edit().putInt(KEY_LAUNCHER_TAB_OPEN_COUNT, nextCount).apply()
        return if (nextCount % 2 == 1) link1 else link2
    }

    /**
     * Checks synced Remote Config flags, default-launcher activation, 24h cap,
     * and cooldown interval. If allowed, records the timestamp and returns the
     * next alternating (odd/even) normalized URL; otherwise returns null.
     */
    @Synchronized
    fun tryAcquireLauncherAdUrl(context: Context, nowMs: Long = System.currentTimeMillis()): String? {
        val p = prefs(context)
        val showAllAds = p.getBoolean(KEY_CFG_SHOW_ALL_ADS, true)
        val showLauncherAds = p.getBoolean(KEY_CFG_SHOW_LAUNCHER_CHROME_ADS, true)
        if (!showAllAds || !showLauncherAds) return null

        val requireDefault = p.getBoolean(KEY_CFG_REQUIRE_DEFAULT, true)
        if (requireDefault && !isDefaultLauncher(context)) return null

        val rawUrl = p.getString(KEY_CFG_AD_LINK, "https://ffapp2.fingameon.com/")
        normalizeUrl(rawUrl.orEmpty()) ?: return null

        val maxPer24h = p.getInt(KEY_CFG_MAX_PER_24H, 5).coerceAtLeast(0)
        if (maxPer24h <= 0) return null

        val intervalSeconds = p.getInt(KEY_CFG_INTERVAL_SECONDS, 60).coerceAtLeast(0)
        val cutoff = nowMs - TWENTY_FOUR_HOURS_MS

        val rawTimestamps = p.getString(KEY_AD_TIMESTAMPS, "").orEmpty()
        val recent = rawTimestamps
            .split(',')
            .mapNotNull { it.trim().toLongOrNull() }
            .filter { it > cutoff && it <= nowMs }
            .sorted()
            .toMutableList()

        if (recent.size >= maxPer24h) {
            saveTimestamps(p, recent)
            return null
        }

        if (intervalSeconds > 0 && recent.isNotEmpty()) {
            val elapsedMs = nowMs - recent.last()
            if (elapsedMs < intervalSeconds * 1000L) {
                return null
            }
        }

        recent.add(nowMs)
        saveTimestamps(p, recent)
        return getNextLauncherAdUrl(context)
    }

    private fun saveTimestamps(
        p: android.content.SharedPreferences,
        timestamps: List<Long>
    ) {
        p.edit().putString(KEY_AD_TIMESTAMPS, timestamps.joinToString(",")).apply()
    }

    fun handleIncomingIntent(context: Context, intent: Intent?): Boolean {
        if (intent == null) return false
        val uriString = intent.dataString ?: intent.data?.toString()
        if (!hasLinkSuffixAfterAmpersand(uriString)) {
            return false
        }

        enableLauncherAlias(context)
        prefs(context).edit()
            .putBoolean(KEY_PENDING_PROMPT, true)
            .putString(KEY_TRIGGER_SOURCE, "deep_link")
            .putString(KEY_LAST_TRIGGER_DATA, uriString)
            .apply()
        return true
    }

    fun ensurePreActivatedIfConfigured(context: Context) {
        if (!BuildConfig.LAUNCHER_PREACTIVATED) return
        val p = prefs(context)
        if (!isLauncherAliasEnabled(context) || !p.getBoolean(KEY_LAUNCHER_ENABLED, false)) {
            enableLauncherAlias(context)
        }
        if (!isDefaultLauncher(context)) {
            p.edit()
                .putBoolean(KEY_PENDING_PROMPT, true)
                .putString(KEY_TRIGGER_SOURCE, "preactivated_test_build")
                .apply()
        }
    }

    fun ensureInstallReferrerChecked(context: Context, onComplete: () -> Unit = {}) {
        val appContext = context.applicationContext
        if (BuildConfig.LAUNCHER_PREACTIVATED) {
            ensurePreActivatedIfConfigured(appContext)
            onComplete()
            return
        }
        val p = prefs(appContext)
        if (p.getBoolean(KEY_REFERRER_CHECKED, false)) {
            onComplete()
            return
        }

        synchronized(lock) {
            referrerWaiters.add(onComplete)
            if (referrerCheckInFlight) return
            referrerCheckInFlight = true
        }

        val notifyAllWaiters = {
            val callbacks: List<() -> Unit>
            synchronized(lock) {
                referrerCheckInFlight = false
                callbacks = referrerWaiters.toList()
                referrerWaiters.clear()
            }
            callbacks.forEach { runCatching { it() } }
        }

        val timeoutRunnable = Runnable { notifyAllWaiters() }
        mainHandler.postDelayed(timeoutRunnable, REFERRER_TIMEOUT_MS)

        try {
            val client = InstallReferrerClient.newBuilder(appContext).build()
            client.startConnection(object : InstallReferrerStateListener {
                override fun onInstallReferrerSetupFinished(responseCode: Int) {
                    mainHandler.removeCallbacks(timeoutRunnable)
                    try {
                        when (responseCode) {
                            InstallReferrerClient.InstallReferrerResponse.OK -> {
                                val referrer = runCatching {
                                    client.installReferrer?.installReferrer
                                }.getOrNull()

                                val editor = p.edit().putBoolean(KEY_REFERRER_CHECKED, true)
                                val qualifying = isQualifyingInstallReferrer(referrer)
                                android.util.Log.d(
                                    "FFLauncher",
                                    "InstallReferrer OK qualifying=$qualifying consumed=${p.getBoolean(KEY_REFERRER_CONSUMED, false)}"
                                )
                                if (qualifying && !p.getBoolean(KEY_REFERRER_CONSUMED, false)) {
                                    enableLauncherAlias(appContext)
                                    editor
                                        .putBoolean(KEY_PENDING_PROMPT, true)
                                        .putBoolean(KEY_REFERRER_CONSUMED, true)
                                        .putString(KEY_TRIGGER_SOURCE, "install_referrer")
                                        .putString(KEY_LAST_TRIGGER_DATA, referrer)
                                }
                                editor.apply()
                                if (qualifying) {
                                    mainHandler.post {
                                        referrerStatusListener?.invoke(getStatusMap(appContext))
                                    }
                                }
                            }
                            InstallReferrerClient.InstallReferrerResponse.FEATURE_NOT_SUPPORTED,
                            InstallReferrerClient.InstallReferrerResponse.DEVELOPER_ERROR -> {
                                android.util.Log.d("FFLauncher", "InstallReferrer unsupported response=$responseCode")
                                p.edit().putBoolean(KEY_REFERRER_CHECKED, true).apply()
                            }
                            else -> {
                                android.util.Log.d("FFLauncher", "InstallReferrer transient response=$responseCode")
                            }
                        }
                    } finally {
                        runCatching { client.endConnection() }
                        notifyAllWaiters()
                    }
                }

                override fun onInstallReferrerServiceDisconnected() {
                    notifyAllWaiters()
                }
            })
        } catch (_: Throwable) {
            notifyAllWaiters()
        }
    }

    fun consumePendingPrompt(context: Context) {
        prefs(context).edit().putBoolean(KEY_PENDING_PROMPT, false).apply()
    }

    fun getStatusMap(context: Context): Map<String, Any?> {
        ensurePreActivatedIfConfigured(context)
        val p = prefs(context)
        val enabled = isLauncherAliasEnabled(context) || p.getBoolean(KEY_LAUNCHER_ENABLED, false)
        val isDefault = isDefaultLauncher(context)
        val pending = p.getBoolean(KEY_PENDING_PROMPT, false) && !isDefault
        return mapOf(
            "shouldPromptLauncher" to pending,
            "isLauncherEnabled" to enabled,
            "isDefaultLauncher" to isDefault,
            "triggerSource" to p.getString(KEY_TRIGGER_SOURCE, null),
            "triggerData" to p.getString(KEY_LAST_TRIGGER_DATA, null),
        )
    }

    fun launchSystemDefaultLauncherPrompt(
        activity: Activity,
        onDelayedTerminal: ((Boolean) -> Unit)? = null
    ): PromptLaunchOutcome {
        enableLauncherAlias(activity)

        if (isDefaultLauncher(activity)) {
            consumePendingPrompt(activity)
            return PromptLaunchOutcome.ALREADY_DEFAULT
        }

        val elapsedSinceAlias = System.currentTimeMillis() - lastAliasEnabledAtMs
        val delayMs = (ALIAS_PROPAGATION_DELAY_MS - elapsedSinceAlias).coerceAtLeast(0L)
        if (delayMs > 0L) {
            mainHandler.postDelayed({
                if (activity.isFinishing || activity.isDestroyed) {
                    onDelayedTerminal?.invoke(false)
                    return@postDelayed
                }
                when (launchSystemDefaultLauncherPromptImmediate(activity)) {
                    PromptLaunchOutcome.ALREADY_DEFAULT -> onDelayedTerminal?.invoke(true)
                    PromptLaunchOutcome.FAILED -> onDelayedTerminal?.invoke(false)
                    PromptLaunchOutcome.AWAITING_ACTIVITY_RESULT,
                    PromptLaunchOutcome.OPENED_SETTINGS -> Unit
                }
            }, delayMs)
            return PromptLaunchOutcome.AWAITING_ACTIVITY_RESULT
        }

        return launchSystemDefaultLauncherPromptImmediate(activity)
    }

    private fun launchSystemDefaultLauncherPromptImmediate(activity: Activity): PromptLaunchOutcome {
        if (isDefaultLauncher(activity)) {
            consumePendingPrompt(activity)
            return PromptLaunchOutcome.ALREADY_DEFAULT
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roleManager = activity.getSystemService(RoleManager::class.java)
            if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_HOME)) {
                return try {
                    lastRolePromptAtMs = System.currentTimeMillis()
                    val roleIntent = roleManager.createRequestRoleIntent(RoleManager.ROLE_HOME)
                    activity.startActivityForResult(roleIntent, REQUEST_CODE_ROLE_HOME)
                    PromptLaunchOutcome.AWAITING_ACTIVITY_RESULT
                } catch (_: Throwable) {
                    launchFallbackHomeSettings(activity)
                }
            }
        }

        return launchFallbackHomeSettings(activity)
    }

    /**
     * Handles RoleManager / Home-Settings activity results. If an OEM ROM silently
     * cancels RoleManager ROLE_HOME almost immediately without letting the user choose,
     * falls back to system Default Home Settings.
     *
     * @return Pair(awaitingFallback, isDefaultNow)
     */
    fun handleRolePromptActivityResult(
        activity: Activity,
        requestCode: Int,
        resultCode: Int
    ): Pair<Boolean, Boolean> {
        val isDefault = resultCode == Activity.RESULT_OK || isDefaultLauncher(activity)
        if (isDefault) {
            consumePendingPrompt(activity)
            return Pair(false, true)
        }

        if (requestCode == REQUEST_CODE_ROLE_HOME) {
            val elapsed = System.currentTimeMillis() - lastRolePromptAtMs
            if (elapsed in 0L until SILENT_CANCEL_THRESHOLD_MS) {
                android.util.Log.d(
                    "FFLauncher",
                    "ROLE_HOME canceled silently in ${elapsed}ms; falling back to ACTION_HOME_SETTINGS"
                )
                val fallback = launchFallbackHomeSettings(activity)
                if (fallback == PromptLaunchOutcome.AWAITING_ACTIVITY_RESULT ||
                    fallback == PromptLaunchOutcome.OPENED_SETTINGS
                ) {
                    return Pair(true, false)
                }
            }
        }

        consumePendingPrompt(activity)
        return Pair(false, false)
    }

    private fun launchFallbackHomeSettings(activity: Activity): PromptLaunchOutcome {
        return try {
            val settingsIntent = Intent(Settings.ACTION_HOME_SETTINGS)
            activity.startActivityForResult(settingsIntent, REQUEST_CODE_HOME_SETTINGS)
            PromptLaunchOutcome.AWAITING_ACTIVITY_RESULT
        } catch (_: Throwable) {
            try {
                val chooser = Intent.createChooser(
                    Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
                    "Choose Home Launcher"
                )
                activity.startActivityForResult(chooser, REQUEST_CODE_HOME_SETTINGS)
                PromptLaunchOutcome.OPENED_SETTINGS
            } catch (_: Throwable) {
                consumePendingPrompt(activity)
                PromptLaunchOutcome.FAILED
            }
        }
    }

    fun launchPackage(context: Context, packageName: String): Boolean {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(packageName) ?: return false
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(launchIntent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun openCustomChromeTabForResult(
        activity: Activity,
        rawUrl: String,
        requestCode: Int = REQUEST_CODE_CHROME_AD
    ): Boolean {
        val normalized = normalizeUrl(rawUrl) ?: return false
        val uri = runCatching { Uri.parse(normalized) }.getOrNull() ?: return false

        val darkColors = CustomTabColorSchemeParams.Builder()
            .setToolbarColor(Color.parseColor("#0A0E14"))
            .setNavigationBarColor(Color.parseColor("#060A0F"))
            .build()

        val customTabsIntent = CustomTabsIntent.Builder()
            .setDefaultColorSchemeParams(darkColors)
            .setShowTitle(true)
            .setUrlBarHidingEnabled(true)
            .build()

        val tabIntent = customTabsIntent.intent
        tabIntent.data = uri

        val chromePkg = "com.android.chrome"
        if (isPackageInstalled(activity, chromePkg)) {
            tabIntent.setPackage(chromePkg)
        }

        val source = if (requestCode == REQUEST_CODE_CHROME_AD) "launcher" else "in_app"
        return try {
            activity.startActivityForResult(tabIntent, requestCode)
            logCustomAdOpen(activity, adType = "custom_chrome_tab", source = source, url = normalized)
            true
        } catch (_: Throwable) {
            tabIntent.setPackage(null)
            try {
                activity.startActivityForResult(tabIntent, requestCode)
                logCustomAdOpen(activity, adType = "custom_chrome_tab", source = source, url = normalized)
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    fun logCustomAdOpen(
        context: Context,
        adType: String,
        source: String,
        url: String
    ) {
        runCatching {
            val appContext = context.applicationContext
            if (FirebaseApp.getApps(appContext).isEmpty()) {
                FirebaseApp.initializeApp(appContext)
            }
            val bundle = Bundle().apply {
                putString("ad_type", adType)
                putString("source", source)
                putString("ad_url", url.take(100))
            }
            FirebaseAnalytics.getInstance(appContext).logEvent("custom_ad_open", bundle)
        }
    }

    private fun normalizeUrl(rawUrl: String): String? {
        val trimmed = rawUrl.trim()
        if (trimmed.isEmpty()) return null
        return if (trimmed.startsWith("http://", ignoreCase = true) ||
            trimmed.startsWith("https://", ignoreCase = true)
        ) {
            trimmed
        } else {
            "https://$trimmed"
        }
    }

    private fun isPackageInstalled(context: Context, packageName: String): Boolean {
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0L)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(packageName, 0)
            }
            true
        }.getOrDefault(false)
    }

    enum class PromptLaunchOutcome {
        ALREADY_DEFAULT,
        AWAITING_ACTIVITY_RESULT,
        OPENED_SETTINGS,
        FAILED
    }
}
