package com.master.fffskin

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var launcherChannel: MethodChannel? = null
    private var pendingRoleResult: MethodChannel.Result? = null
    private var pendingCustomTabResult: MethodChannel.Result? = null
    private var awaitingCustomTabResume = false
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        LauncherHelper.ensurePreActivatedIfConfigured(this)
        LauncherHelper.handleIncomingIntent(this, intent)
        LauncherHelper.ensureInstallReferrerChecked(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val triggered = LauncherHelper.handleIncomingIntent(this, intent)
        if (triggered) {
            launcherChannel?.invokeMethod(
                "onDeepLinkLauncherTrigger",
                LauncherHelper.getStatusMap(this)
            )
        } else {
            launcherChannel?.invokeMethod(
                "onLauncherStatusChanged",
                LauncherHelper.getStatusMap(this)
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        launcherChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            LauncherHelper.CHANNEL_NAME
        )
        LauncherHelper.setReferrerStatusListener { status ->
            mainHandler.post {
                launcherChannel?.invokeMethod("onLauncherStatusChanged", status)
            }
        }

        launcherChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkLaunchCondition" -> {
                    LauncherHelper.ensureInstallReferrerChecked(this) {
                        mainHandler.post {
                            result.success(LauncherHelper.getStatusMap(this))
                        }
                    }
                }
                "requestDefaultLauncher" -> {
                    if (pendingRoleResult != null) {
                        result.success(LauncherHelper.isDefaultLauncher(this))
                        return@setMethodCallHandler
                    }
                    when (
                        LauncherHelper.launchSystemDefaultLauncherPrompt(this) { isDefault ->
                            pendingRoleResult?.success(isDefault)
                            pendingRoleResult = null
                        }
                    ) {
                        LauncherHelper.PromptLaunchOutcome.ALREADY_DEFAULT -> result.success(true)
                        LauncherHelper.PromptLaunchOutcome.AWAITING_ACTIVITY_RESULT -> {
                            pendingRoleResult = result
                        }
                        LauncherHelper.PromptLaunchOutcome.OPENED_SETTINGS -> {
                            pendingRoleResult = result
                        }
                        LauncherHelper.PromptLaunchOutcome.FAILED -> result.success(false)
                    }
                }
                "syncAdConfig" -> {
                    LauncherHelper.syncAdConfig(
                        context = this,
                        showAllAds = call.argument<Boolean>("showAllAds") ?: true,
                        showLauncherChromeAds = call.argument<Boolean>("showLauncherChromeAds") ?: true,
                        requireDefaultLauncher = call.argument<Boolean>("requireDefaultLauncher") ?: true,
                        adLink = call.argument<String>("adLink") ?: "",
                        adLink2 = call.argument<String>("adLink2") ?: "",
                        maxPer24h = call.argument<Int>("maxPer24h") ?: 5,
                        intervalSeconds = call.argument<Int>("intervalSeconds") ?: 60
                    )
                    result.success(true)
                }
                "openCustomChromeTab" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank() || pendingCustomTabResult != null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    pendingCustomTabResult = result
                    awaitingCustomTabResume = false
                    val opened = LauncherHelper.openCustomChromeTabForResult(
                        this,
                        url,
                        LauncherHelper.REQUEST_CODE_CUSTOM_TAB_FLOW
                    )
                    if (!opened) {
                        awaitingCustomTabResume = false
                        pendingCustomTabResult = null
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == LauncherHelper.REQUEST_CODE_ROLE_HOME ||
            requestCode == LauncherHelper.REQUEST_CODE_HOME_SETTINGS
        ) {
            val (awaitingFallback, isDefault) = LauncherHelper.handleRolePromptActivityResult(
                this,
                requestCode,
                resultCode
            )
            if (awaitingFallback) {
                return
            }
            pendingRoleResult?.success(isDefault)
            pendingRoleResult = null
            launcherChannel?.invokeMethod(
                "onLauncherStatusChanged",
                LauncherHelper.getStatusMap(this)
            )
        } else if (requestCode == LauncherHelper.REQUEST_CODE_CUSTOM_TAB_FLOW) {
            awaitingCustomTabResume = false
            pendingCustomTabResult?.success(true)
            pendingCustomTabResult = null
        }
    }

    override fun onPause() {
        if (pendingCustomTabResult != null) {
            awaitingCustomTabResume = true
        }
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (awaitingCustomTabResume && pendingCustomTabResult != null) {
            awaitingCustomTabResume = false
            pendingCustomTabResult?.success(true)
            pendingCustomTabResult = null
        }
    }

    override fun onDestroy() {
        LauncherHelper.setReferrerStatusListener(null)
        pendingCustomTabResult?.success(false)
        pendingCustomTabResult = null
        pendingRoleResult?.success(false)
        pendingRoleResult = null
        super.onDestroy()
    }
}
