package com.master.fffskin

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.Editable
import android.text.TextUtils
import android.text.TextWatcher
import android.util.TypedValue
import android.view.GestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.animation.DecelerateInterpolator
import android.view.inputmethod.InputMethodManager
import android.widget.BaseAdapter
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.GridView
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.PopupMenu
import android.widget.TextClock
import android.widget.TextView
import android.widget.Toast
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Rich, native Android-style Home launcher over the user's live system wallpaper:
 * - Multi-page Home workspace with Clock/Date widget, curated app shortcuts,
 *   page indicator dots, Google-style search bar, and frosted Quick Dock.
 * - Swipe up (or tap Search / drawer handle) for the frosted App Drawer with
 *   live search and long-press actions (Add/Remove Home, App Info).
 * - Long-press empty wallpaper space for Wallpaper & Home settings.
 * - Tapping any external app respects Remote Config Custom Chrome Tab ad rules.
 */
class SystemHomeLauncherActivity : Activity() {

    private data class AppEntry(
        val packageName: String,
        val label: String,
        val icon: Drawable
    )

    companion object {
        private const val WORKSPACE_PREFS = "ff_launcher_workspace"
        private const val KEY_HOME_PACKAGES = "home_packages_csv"
        private const val HOME_PAGE_SIZE = 12 // 4x3 clean icons per Home page
    }

    private val bgExecutor = Executors.newSingleThreadExecutor()
    private var allApps: List<AppEntry> = emptyList()
    private var filteredDrawerApps: List<AppEntry> = emptyList()
    private var homePackages: MutableList<String> = mutableListOf()

    private lateinit var rootContainer: FrameLayout
    private lateinit var homeLayer: LinearLayout
    private lateinit var pagerScroll: HorizontalScrollView
    private lateinit var pagesRow: LinearLayout
    private lateinit var dotsContainer: LinearLayout
    private lateinit var dockContainer: LinearLayout

    private lateinit var drawerOverlay: LinearLayout
    private lateinit var drawerSearchInput: EditText
    private lateinit var drawerClearBtn: TextView
    private lateinit var drawerGrid: GridView
    private lateinit var drawerAdapter: DrawerGridAdapter

    private lateinit var homeSwipeDetector: GestureDetector
    private lateinit var drawerSwipeDetector: GestureDetector

    private var isDrawerOpen = false
    private var currentPage = 0
    private var pageWidthPx = 0

    private var pendingLaunchPackage: String? = null
    private var pendingChromeAdUrl: String? = null
    private var remainingChromeAdOpens: Int = 0
    private var activeCustomTabSession: Boolean = false
    private var awaitingCustomTabResume = false
    private var suppressNextUserLeaveAd = false
    private var lastNavAdTriggerMs: Long = 0L

    private val systemNavigationReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            @Suppress("DEPRECATION")
            if (intent?.action != Intent.ACTION_CLOSE_SYSTEM_DIALOGS) return
            val reason = intent.getStringExtra("reason")?.lowercase() ?: return
            if (reason == "homekey" || reason == "recentapps") {
                triggerNavigationChromeAdIfEligible()
            }
        }
    }

    private val packageReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            loadAppsAsync()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setupWindowInsets()
        buildUi()
        registerPackageUpdates()
        registerSystemNavigationReceiver()
        loadAppsAsync()
        LauncherHelper.refreshRemoteConfigAsync(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isDrawerOpen) {
            closeDrawer(animated = true)
        } else {
            scrollToHomePage(0, animated = true)
        }
        if (intent.hasCategory(Intent.CATEGORY_HOME)) {
            triggerNavigationChromeAdIfEligible()
        }
    }

    override fun onDestroy() {
        runCatching { unregisterReceiver(packageReceiver) }
        runCatching { unregisterReceiver(systemNavigationReceiver) }
        bgExecutor.shutdownNow()
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (isDrawerOpen) {
            if (::drawerSearchInput.isInitialized && drawerSearchInput.text.isNotEmpty()) {
                drawerSearchInput.setText("")
            } else {
                closeDrawer(animated = true)
            }
            triggerNavigationChromeAdIfEligible()
            return
        }
        if (currentPage != 0) {
            scrollToHomePage(0, animated = true)
        }
        triggerNavigationChromeAdIfEligible()
        // Home launcher never exits on Back press.
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (suppressNextUserLeaveAd) {
            suppressNextUserLeaveAd = false
            return
        }
        if (!activeCustomTabSession && pendingLaunchPackage == null) {
            triggerNavigationChromeAdIfEligible()
        }
    }

    override fun onPause() {
        if (activeCustomTabSession) {
            awaitingCustomTabResume = true
        }
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        suppressNextUserLeaveAd = false
        LauncherHelper.refreshRemoteConfigAsync(this)
        if (awaitingCustomTabResume && activeCustomTabSession) {
            handleCustomTabClosed()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == LauncherHelper.REQUEST_CODE_CHROME_AD && activeCustomTabSession) {
            handleCustomTabClosed()
        }
    }

    private fun setupWindowInsets() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility =
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
    }

    private fun buildUi() {
        val screenWidth = resources.displayMetrics.widthPixels
        pageWidthPx = (screenWidth - dp(32)).coerceAtLeast(dp(240))

        rootContainer = FrameLayout(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(0x4D000000, 0x1A000000, 0x66000000)
            )
        }

        // ── 1. Home Workspace Layer ─────────────────────────────────────────
        homeLayer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), statusBarHeight() + dp(18), dp(16), navigationBarHeight() + dp(12))
            setOnLongClickListener {
                showHomeWallpaperMenu(it)
                true
            }
        }

        // At-a-Glance Clock & Date Header
        val headerBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(4), dp(8), dp(10))
            setOnLongClickListener {
                showHomeWallpaperMenu(it)
                true
            }
        }
        val clockView = TextClock(this).apply {
            format12Hour = "h:mm"
            format24Hour = "HH:mm"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 48f)
            typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
            setShadowLayer(8f, 0f, 2f, 0x77000000)
        }
        val dateView = TextClock(this).apply {
            format12Hour = "EEEE, d MMMM"
            format24Hour = "EEEE, d MMMM"
            setTextColor(0xEBFFFFFF.toInt())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            setShadowLayer(4f, 0f, 1f, 0x77000000)
        }
        headerBox.addView(clockView)
        headerBox.addView(
            dateView,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(2)
            }
        )
        homeLayer.addView(
            headerBox,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        // Horizontal Paged Home Workspace
        pagesRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        pagerScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            addView(
                pagesRow,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            )
            setOnTouchListener { _, event ->
                if (event.action == MotionEvent.ACTION_UP ||
                    event.action == MotionEvent.ACTION_CANCEL
                ) {
                    post { snapPagerToNearestPage() }
                }
                false
            }
        }
        homeLayer.addView(
            pagerScroll,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        )

        // Page Indicator Dots + Swipe-up Hint Handle
        dotsContainer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, dp(4), 0, dp(6))
        }
        homeLayer.addView(
            dotsContainer,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        val drawerHandle = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, dp(2), 0, dp(8))
            setOnClickListener { openDrawer(focusSearch = false) }
        }
        val chevronPill = TextView(this).apply {
            text = "⌃  All Apps"
            setTextColor(0xD9FFFFFF.toInt())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            setPadding(dp(14), dp(4), dp(14), dp(4))
            background = GradientDrawable().apply {
                setColor(0x4D000000)
                cornerRadius = dp(14).toFloat()
            }
        }
        drawerHandle.addView(
            chevronPill,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )
        homeLayer.addView(
            drawerHandle,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        // Search Pill (tapping opens App Drawer with search ready)
        val homeSearchPill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(0xB31E222B.toInt())
                cornerRadius = dp(26).toFloat()
                setStroke(dp(1), 0x33FFFFFF)
            }
            setPadding(dp(18), dp(11), dp(18), dp(11))
            setOnClickListener { openDrawer(focusSearch = true) }
        }
        val searchIcon = ImageView(this).apply {
            setImageResource(android.R.drawable.ic_menu_search)
            setColorFilter(0xE0FFFFFF.toInt())
        }
        val searchLabel = TextView(this).apply {
            text = "Search apps..."
            setTextColor(0xB8FFFFFF.toInt())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            setPadding(dp(10), 0, 0, 0)
        }
        homeSearchPill.addView(searchIcon, LinearLayout.LayoutParams(dp(20), dp(20)))
        homeSearchPill.addView(searchLabel)
        homeLayer.addView(
            homeSearchPill,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(12)
            }
        )

        // Frosted Quick Dock
        dockContainer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                setColor(0x99161922.toInt())
                cornerRadius = dp(26).toFloat()
                setStroke(dp(1), 0x2EFFFFFF)
            }
            setPadding(dp(10), dp(10), dp(10), dp(10))
        }
        homeLayer.addView(
            dockContainer,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        rootContainer.addView(
            homeLayer,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        // ── 2. Full App Drawer Overlay ──────────────────────────────────────
        drawerOverlay = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xF60C1018.toInt())
            setPadding(dp(16), statusBarHeight() + dp(14), dp(16), navigationBarHeight() + dp(10))
            visibility = View.GONE
        }

        // Top Drawer Handle Bar
        val topIndicator = View(this).apply {
            background = GradientDrawable().apply {
                setColor(0x55FFFFFF)
                cornerRadius = dp(3).toFloat()
            }
        }
        val handleWrap = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            setPadding(0, dp(2), 0, dp(12))
            setOnClickListener { closeDrawer(animated = true) }
            addView(topIndicator, LinearLayout.LayoutParams(dp(42), dp(4)))
        }
        drawerOverlay.addView(handleWrap)

        // Drawer Search Bar
        val drawerSearchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(0xFF1B202C.toInt())
                cornerRadius = dp(24).toFloat()
                setStroke(dp(1), 0x2EFFFFFF)
            }
            setPadding(dp(16), dp(8), dp(14), dp(8))
        }
        drawerSearchInput = EditText(this).apply {
            hint = "Search all apps..."
            setHintTextColor(0x99FFFFFF.toInt())
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            background = null
            isSingleLine = true
            setPadding(0, dp(3), 0, dp(3))
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(s: Editable?) {
                    val q = s?.toString().orEmpty()
                    drawerClearBtn.visibility = if (q.isEmpty()) View.GONE else View.VISIBLE
                    applyDrawerFilter(q)
                }
            })
        }
        drawerClearBtn = TextView(this).apply {
            text = "✕"
            setTextColor(0xCCFFFFFF.toInt())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            setPadding(dp(10), dp(4), dp(4), dp(4))
            visibility = View.GONE
            setOnClickListener { drawerSearchInput.setText("") }
        }
        drawerSearchRow.addView(
            drawerSearchInput,
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        drawerSearchRow.addView(drawerClearBtn)
        drawerOverlay.addView(
            drawerSearchRow,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(12)
            }
        )

        // Drawer Apps Grid
        drawerAdapter = DrawerGridAdapter()
        drawerGrid = GridView(this).apply {
            numColumns = 4
            verticalSpacing = dp(16)
            horizontalSpacing = dp(8)
            stretchMode = GridView.STRETCH_COLUMN_WIDTH
            isVerticalScrollBarEnabled = false
            clipToPadding = false
            setPadding(0, dp(4), 0, dp(16))
            adapter = drawerAdapter
            setOnItemClickListener { _, _, position, _ ->
                filteredDrawerApps.getOrNull(position)?.let { launchAppWithPolicy(it) }
            }
            setOnItemLongClickListener { _, view, position, _ ->
                filteredDrawerApps.getOrNull(position)?.let { showDrawerAppMenu(view, it) }
                true
            }
        }
        drawerOverlay.addView(
            drawerGrid,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        )

        rootContainer.addView(
            drawerOverlay,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        attachSwipeGestures()
        setContentView(rootContainer)
    }

    private fun attachSwipeGestures() {
        homeSwipeDetector = GestureDetector(
            this,
            object : GestureDetector.SimpleOnGestureListener() {
                override fun onFling(
                    e1: MotionEvent?,
                    e2: MotionEvent,
                    velocityX: Float,
                    velocityY: Float
                ): Boolean {
                    if (e1 == null || isDrawerOpen) return false
                    val dy = e2.y - e1.y
                    val dx = e2.x - e1.x
                    if (dy < -dp(55) && abs(dy) > abs(dx) * 1.2f && velocityY < -250f) {
                        openDrawer(focusSearch = false)
                        return true
                    }
                    return false
                }
            }
        )

        drawerSwipeDetector = GestureDetector(
            this,
            object : GestureDetector.SimpleOnGestureListener() {
                override fun onFling(
                    e1: MotionEvent?,
                    e2: MotionEvent,
                    velocityX: Float,
                    velocityY: Float
                ): Boolean {
                    if (e1 == null || !isDrawerOpen) return false
                    val dy = e2.y - e1.y
                    val dx = e2.x - e1.x
                    val atTop = drawerGrid.childCount == 0 ||
                        (drawerGrid.firstVisiblePosition == 0 && drawerGrid.getChildAt(0).top >= 0)
                    if (atTop && dy > dp(65) && abs(dy) > abs(dx) * 1.2f && velocityY > 250f) {
                        closeDrawer(animated = true)
                        return true
                    }
                    return false
                }
            }
        )
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (!isDrawerOpen && ::homeSwipeDetector.isInitialized) {
            if (homeSwipeDetector.onTouchEvent(ev)) {
                val cancelEvent = MotionEvent.obtain(ev).apply {
                    action = MotionEvent.ACTION_CANCEL
                }
                super.dispatchTouchEvent(cancelEvent)
                cancelEvent.recycle()
                return true
            }
        } else if (isDrawerOpen && ::drawerSwipeDetector.isInitialized) {
            if (drawerSwipeDetector.onTouchEvent(ev)) {
                val cancelEvent = MotionEvent.obtain(ev).apply {
                    action = MotionEvent.ACTION_CANCEL
                }
                super.dispatchTouchEvent(cancelEvent)
                cancelEvent.recycle()
                return true
            }
        }
        return super.dispatchTouchEvent(ev)
    }

    private fun openDrawer(focusSearch: Boolean) {
        if (isDrawerOpen) {
            if (focusSearch) focusSearchKeyboard()
            return
        }
        isDrawerOpen = true
        drawerOverlay.visibility = View.VISIBLE
        drawerOverlay.alpha = 0f
        drawerOverlay.translationY = dp(80).toFloat()
        drawerOverlay.animate()
            .alpha(1f)
            .translationY(0f)
            .setDuration(220L)
            .setInterpolator(DecelerateInterpolator())
            .withEndAction {
                if (focusSearch) focusSearchKeyboard()
            }
            .start()
    }

    private fun closeDrawer(animated: Boolean) {
        if (!isDrawerOpen) return
        isDrawerOpen = false
        hideKeyboard()
        if (::drawerSearchInput.isInitialized && drawerSearchInput.text.isNotEmpty()) {
            drawerSearchInput.setText("")
        }
        if (!animated) {
            drawerOverlay.visibility = View.GONE
            return
        }
        drawerOverlay.animate()
            .alpha(0f)
            .translationY(dp(60).toFloat())
            .setDuration(180L)
            .withEndAction {
                drawerOverlay.visibility = View.GONE
                drawerOverlay.translationY = 0f
            }
            .start()
    }

    private fun focusSearchKeyboard() {
        drawerSearchInput.requestFocus()
        val imm = getSystemService(InputMethodManager::class.java)
        imm?.showSoftInput(drawerSearchInput, InputMethodManager.SHOW_IMPLICIT)
    }

    private fun hideKeyboard() {
        val imm = getSystemService(InputMethodManager::class.java)
        imm?.hideSoftInputFromWindow(drawerSearchInput.windowToken, 0)
    }

    private fun snapPagerToNearestPage() {
        if (pageWidthPx <= 0) return
        val totalPages = pagesRow.childCount.coerceAtLeast(1)
        val targetPage = ((pagerScroll.scrollX + pageWidthPx / 2) / pageWidthPx)
            .coerceIn(0, totalPages - 1)
        scrollToHomePage(targetPage, animated = true)
    }

    private fun scrollToHomePage(page: Int, animated: Boolean) {
        val totalPages = pagesRow.childCount.coerceAtLeast(1)
        currentPage = page.coerceIn(0, totalPages - 1)
        val targetX = currentPage * pageWidthPx
        if (animated) {
            pagerScroll.smoothScrollTo(targetX, 0)
        } else {
            pagerScroll.scrollTo(targetX, 0)
        }
        updatePageDots(totalPages)
    }

    private fun updatePageDots(totalPages: Int) {
        dotsContainer.removeAllViews()
        if (totalPages <= 1) return
        for (i in 0 until totalPages) {
            val active = i == currentPage
            val dot = View(this).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(if (active) Color.WHITE else 0x55FFFFFF)
                }
            }
            val size = if (active) dp(7) else dp(5)
            dotsContainer.addView(
                dot,
                LinearLayout.LayoutParams(size, size).apply {
                    marginStart = dp(4)
                    marginEnd = dp(4)
                }
            )
        }
    }

    private fun registerPackageUpdates() {
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REMOVED)
            addAction(Intent.ACTION_PACKAGE_CHANGED)
            addDataScheme("package")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(packageReceiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(packageReceiver, filter)
        }
    }

    private fun registerSystemNavigationReceiver() {
        @Suppress("DEPRECATION")
        val filter = IntentFilter(Intent.ACTION_CLOSE_SYSTEM_DIALOGS)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(systemNavigationReceiver, filter, RECEIVER_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(systemNavigationReceiver, filter)
        }
    }

    private fun loadAppsAsync() {
        bgExecutor.execute {
            val loaded = queryLaunchableApps()
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                allApps = loaded
                ensureHomePackagesInitialized(loaded)
                rebuildHomePages(loaded)
                populateDock(loaded)
                applyDrawerFilter(
                    if (::drawerSearchInput.isInitialized) drawerSearchInput.text.toString() else ""
                )
            }
        }
    }

    private fun queryLaunchableApps(): List<AppEntry> {
        val pm = packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val infos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(mainIntent, PackageManager.ResolveInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(mainIntent, 0)
        }

        val seen = HashSet<String>()
        val list = ArrayList<AppEntry>(infos.size)
        for (info in infos) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (!seen.add(pkg)) continue
            val label = info.loadLabel(pm)?.toString()?.trim().orEmpty()
            if (label.isEmpty()) continue
            val icon = runCatching { info.loadIcon(pm) }.getOrNull() ?: continue
            list.add(AppEntry(pkg, label, icon))
        }
        list.sortBy { it.label.lowercase() }
        return list
    }

    private fun ensureHomePackagesInitialized(apps: List<AppEntry>) {
        val prefs = getSharedPreferences(WORKSPACE_PREFS, Context.MODE_PRIVATE)
        val installedSet = apps.map { it.packageName }.toSet()
        val saved = prefs.getString(KEY_HOME_PACKAGES, null)

        if (saved != null) {
            homePackages = saved
                .split(',')
                .map { it.trim() }
                .filter { it.isNotEmpty() && it in installedSet }
                .distinct()
                .toMutableList()
            return
        }

        // Pre-populate 2 clean pages of popular everyday apps on first activation
        val priorityHints = listOf(
            "vending", "youtube", "whatsapp", "instagram", "facebook",
            "maps", "gm", "photos", "calculator", "calendar",
            "clock", "settings", "files", "docs", "drive",
            "spotify", "chatgpt", "amazon", "flipkart", "notes",
            "music", "weather", "compass", "fffskin"
        )
        val picked = mutableListOf<String>()
        for (hint in priorityHints) {
            if (picked.size >= HOME_PAGE_SIZE * 2) break
            val match = apps.firstOrNull {
                it.packageName.lowercase().contains(hint) && it.packageName !in picked
            }
            if (match != null) {
                picked.add(match.packageName)
            }
        }
        for (app in apps) {
            if (picked.size >= HOME_PAGE_SIZE * 2) break
            if (app.packageName !in picked) {
                picked.add(app.packageName)
            }
        }
        homePackages = picked
        saveHomePackages()
    }

    private fun saveHomePackages() {
        getSharedPreferences(WORKSPACE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_HOME_PACKAGES, homePackages.joinToString(","))
            .apply()
    }

    private fun rebuildHomePages(apps: List<AppEntry>) {
        val byPkg = apps.associateBy { it.packageName }
        val homeEntries = homePackages.mapNotNull { byPkg[it] }
        val chunks = if (homeEntries.isEmpty()) {
            listOf(emptyList())
        } else {
            homeEntries.chunked(HOME_PAGE_SIZE)
        }

        pagesRow.removeAllViews()
        for (pageItems in chunks) {
            val pageContainer = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(0, dp(8), 0, dp(4))
                setOnLongClickListener {
                    showHomeWallpaperMenu(it)
                    true
                }
            }

            val rows = (pageItems.size + 3) / 4
            for (r in 0 until rows) {
                val rowLayout = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.TOP
                }
                for (c in 0 until 4) {
                    val idx = r * 4 + c
                    val entry = pageItems.getOrNull(idx)
                    if (entry != null) {
                        val tile = createAppTileView(entry, onLongClick = { anchor ->
                            showHomeAppMenu(anchor, entry)
                        })
                        rowLayout.addView(
                            tile,
                            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                        )
                    } else {
                        rowLayout.addView(
                            View(this),
                            LinearLayout.LayoutParams(0, dp(1), 1f)
                        )
                    }
                }
                pageContainer.addView(
                    rowLayout,
                    LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT
                    ).apply {
                        bottomMargin = dp(16)
                    }
                )
            }

            pagesRow.addView(
                pageContainer,
                LinearLayout.LayoutParams(pageWidthPx, ViewGroup.LayoutParams.MATCH_PARENT)
            )
        }

        if (currentPage >= chunks.size) {
            currentPage = (chunks.size - 1).coerceAtLeast(0)
        }
        pagerScroll.post { scrollToHomePage(currentPage, animated = false) }
        updatePageDots(chunks.size)
    }

    private fun createAppTileView(
        entry: AppEntry,
        onLongClick: (View) -> Unit
    ): LinearLayout {
        val tile = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(4), dp(4), dp(4), dp(4))
            setOnClickListener { launchAppWithPolicy(entry) }
            setOnLongClickListener {
                onLongClick(this)
                true
            }
        }
        val icon = ImageView(this).apply {
            setImageDrawable(entry.icon)
            scaleType = ImageView.ScaleType.FIT_CENTER
        }
        val label = TextView(this).apply {
            text = entry.label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            gravity = Gravity.CENTER_HORIZONTAL
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setShadowLayer(4f, 0f, 1f, 0xAA000000.toInt())
        }
        tile.addView(icon, LinearLayout.LayoutParams(dp(52), dp(52)))
        tile.addView(
            label,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(6)
            }
        )
        return tile
    }

    private fun applyDrawerFilter(query: String) {
        val q = query.trim().lowercase()
        filteredDrawerApps = if (q.isEmpty()) {
            allApps
        } else {
            allApps.filter { it.label.lowercase().contains(q) }
        }
        drawerAdapter.notifyDataSetChanged()
    }

    private fun populateDock(apps: List<AppEntry>) {
        dockContainer.removeAllViews()
        val preferredGroups = listOf(
            listOf("com.android.dialer", "com.google.android.dialer", "com.oplus.dialer"),
            listOf("com.google.android.apps.messaging", "com.android.mms"),
            listOf("com.android.chrome", "com.heytap.browser", "com.coloros.browser"),
            listOf("com.oplus.camera", "com.android.camera", "com.google.android.GoogleCamera")
        )

        val picked = mutableListOf<AppEntry>()
        for (group in preferredGroups) {
            val match = apps.firstOrNull { it.packageName in group }
                ?: apps.firstOrNull { app ->
                    group.any { hint -> app.packageName.contains(hint.substringAfterLast('.')) }
                }
            if (match != null && picked.none { it.packageName == match.packageName }) {
                picked.add(match)
            }
        }
        for (fallback in apps) {
            if (picked.size >= 4) break
            if (fallback.packageName != packageName &&
                picked.none { it.packageName == fallback.packageName }
            ) {
                picked.add(fallback)
            }
        }

        if (picked.isEmpty()) {
            dockContainer.visibility = View.GONE
            return
        }
        dockContainer.visibility = View.VISIBLE

        for (app in picked) {
            val iconView = ImageView(this).apply {
                setImageDrawable(app.icon)
                scaleType = ImageView.ScaleType.FIT_CENTER
                setPadding(dp(8), dp(2), dp(8), dp(2))
                contentDescription = app.label
                setOnClickListener { launchAppWithPolicy(app) }
                setOnLongClickListener {
                    openAppInfo(app.packageName)
                    true
                }
            }
            dockContainer.addView(
                iconView,
                LinearLayout.LayoutParams(0, dp(50), 1f)
            )
        }
    }

    private fun launchAppWithPolicy(app: AppEntry) {
        if (app.packageName == packageName) {
            suppressNextUserLeaveAd = true
            val appIntent = Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            runCatching { startActivity(appIntent) }
            return
        }

        val adUrl = LauncherHelper.tryAcquireLauncherAdUrl(this)
        if (adUrl != null) {
            if (startTwoStepChromeAd(adUrl, targetPackage = app.packageName)) {
                return
            }
        }

        LauncherHelper.launchPackage(this, app.packageName)
    }

    private fun triggerNavigationChromeAdIfEligible() {
        if (activeCustomTabSession || awaitingCustomTabResume) return
        val now = System.currentTimeMillis()
        if (now - lastNavAdTriggerMs < 1500L) return
        if (!LauncherHelper.isDefaultLauncher(this)) return

        val adUrl = LauncherHelper.tryAcquireLauncherAdUrl(this) ?: return
        lastNavAdTriggerMs = now
        startTwoStepChromeAd(adUrl, targetPackage = null)
    }

    private fun startTwoStepChromeAd(adUrl: String, targetPackage: String? = null): Boolean {
        if (activeCustomTabSession || awaitingCustomTabResume) return false
        pendingLaunchPackage = targetPackage
        pendingChromeAdUrl = adUrl
        remainingChromeAdOpens = 1
        awaitingCustomTabResume = false
        val opened = LauncherHelper.openCustomChromeTabForResult(
            this,
            adUrl,
            LauncherHelper.REQUEST_CODE_CHROME_AD
        )
        if (opened) {
            activeCustomTabSession = true
            return true
        }
        clearPendingChromeAdState()
        return false
    }

    private fun handleCustomTabClosed() {
        awaitingCustomTabResume = false
        if (remainingChromeAdOpens > 0) {
            val nextUrl = LauncherHelper.getNextLauncherAdUrl(this) ?: pendingChromeAdUrl
            if (!nextUrl.isNullOrBlank()) {
                remainingChromeAdOpens -= 1
                val opened = LauncherHelper.openCustomChromeTabForResult(
                    this,
                    nextUrl,
                    LauncherHelper.REQUEST_CODE_CHROME_AD
                )
                if (opened) {
                    activeCustomTabSession = true
                    return
                }
            }
        }

        val pkg = pendingLaunchPackage
        clearPendingChromeAdState()
        if (!pkg.isNullOrBlank()) {
            LauncherHelper.launchPackage(this, pkg)
        }
    }

    private fun clearPendingChromeAdState() {
        pendingLaunchPackage = null
        pendingChromeAdUrl = null
        remainingChromeAdOpens = 0
        activeCustomTabSession = false
        awaitingCustomTabResume = false
    }

    private fun showHomeAppMenu(anchor: View, app: AppEntry) {
        PopupMenu(this, anchor).apply {
            menu.add(0, 1, 0, "Remove from Home")
            menu.add(0, 2, 1, "App Info")
            setOnMenuItemClickListener { item ->
                when (item.itemId) {
                    1 -> {
                        homePackages.remove(app.packageName)
                        saveHomePackages()
                        rebuildHomePages(allApps)
                        true
                    }
                    2 -> {
                        openAppInfo(app.packageName)
                        true
                    }
                    else -> false
                }
            }
            show()
        }
    }

    private fun showDrawerAppMenu(anchor: View, app: AppEntry) {
        PopupMenu(this, anchor).apply {
            val onHome = app.packageName in homePackages
            menu.add(0, 1, 0, if (onHome) "Remove from Home" else "Add to Home")
            menu.add(0, 2, 1, "App Info")
            setOnMenuItemClickListener { item ->
                when (item.itemId) {
                    1 -> {
                        if (onHome) {
                            homePackages.remove(app.packageName)
                        } else {
                            homePackages.add(app.packageName)
                            Toast.makeText(
                                this@SystemHomeLauncherActivity,
                                "Added ${app.label} to Home",
                                Toast.LENGTH_SHORT
                            ).show()
                        }
                        saveHomePackages()
                        rebuildHomePages(allApps)
                        true
                    }
                    2 -> {
                        openAppInfo(app.packageName)
                        true
                    }
                    else -> false
                }
            }
            show()
        }
    }

    private fun showHomeWallpaperMenu(anchor: View) {
        PopupMenu(this, anchor).apply {
            menu.add(0, 1, 0, "Wallpapers")
            menu.add(0, 2, 1, "Open All Apps")
            menu.add(0, 3, 2, "Default Launcher Settings")
            setOnMenuItemClickListener { item ->
                when (item.itemId) {
                    1 -> {
                        suppressNextUserLeaveAd = true
                        runCatching {
                            startActivity(
                                Intent.createChooser(
                                    Intent(Intent.ACTION_SET_WALLPAPER),
                                    "Choose Wallpaper"
                                )
                            )
                        }
                        true
                    }
                    2 -> {
                        openDrawer(focusSearch = false)
                        true
                    }
                    3 -> {
                        suppressNextUserLeaveAd = true
                        runCatching { startActivity(Intent(Settings.ACTION_HOME_SETTINGS)) }
                        true
                    }
                    else -> false
                }
            }
            show()
        }
    }

    private fun openAppInfo(pkg: String) {
        suppressNextUserLeaveAd = true
        runCatching {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$pkg")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            )
        }
    }

    private inner class DrawerGridAdapter : BaseAdapter() {
        override fun getCount(): Int = filteredDrawerApps.size
        override fun getItem(position: Int): AppEntry = filteredDrawerApps[position]
        override fun getItemId(position: Int): Long = position.toLong()

        override fun getView(position: Int, convertView: View?, parent: ViewGroup?): View {
            val holder: ViewHolder
            val view: LinearLayout
            if (convertView == null) {
                view = LinearLayout(this@SystemHomeLauncherActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setPadding(dp(4), dp(6), dp(4), dp(6))
                }
                val icon = ImageView(this@SystemHomeLauncherActivity).apply {
                    scaleType = ImageView.ScaleType.FIT_CENTER
                }
                val label = TextView(this@SystemHomeLauncherActivity).apply {
                    setTextColor(Color.WHITE)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                    gravity = Gravity.CENTER_HORIZONTAL
                    maxLines = 2
                    ellipsize = TextUtils.TruncateAt.END
                }
                view.addView(icon, LinearLayout.LayoutParams(dp(50), dp(50)))
                view.addView(
                    label,
                    LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT
                    ).apply {
                        topMargin = dp(6)
                    }
                )
                holder = ViewHolder(icon, label)
                view.tag = holder
            } else {
                view = convertView as LinearLayout
                holder = view.tag as ViewHolder
            }

            val entry = filteredDrawerApps[position]
            holder.icon.setImageDrawable(entry.icon)
            holder.label.text = entry.label
            return view
        }
    }

    private data class ViewHolder(
        val icon: ImageView,
        val label: TextView
    )

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()

    private fun statusBarHeight(): Int {
        val id = resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (id > 0) resources.getDimensionPixelSize(id) else dp(24)
    }

    private fun navigationBarHeight(): Int {
        val id = resources.getIdentifier("navigation_bar_height", "dimen", "android")
        return if (id > 0) resources.getDimensionPixelSize(id) else dp(24)
    }
}
