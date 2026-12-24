package com.example.kazumi

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.BroadcastReceiver
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.app.RemoteAction
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import android.os.Bundle
import android.os.StatFs
import android.net.Uri
import android.app.PictureInPictureParams
import android.graphics.drawable.Icon
import android.util.Rational
import android.util.Log
import android.view.View
import androidx.annotation.NonNull
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServiceActivity
import java.io.File

class MainActivity: AudioServiceActivity() {
    private val CHANNEL = "com.predidit.kazumi/intent"
    private val STORAGE_CHANNEL = "com.predidit.kazumi/storage"
    private val PIP_CHANNEL = "com.predidit.kazumi/pip"
    private var intentChannel: MethodChannel? = null
    private var pipChannel: MethodChannel? = null
    private var downloadDirectoryChannel: MethodChannel? = null
    private var downloadDirectoryHandler: DownloadDirectoryHandler? = null
    private val EXT_PREFS = "ext_player_prefs"
    private val EXT_DEFAULT = "com.picoxr.videoplayer"
    private val EXT_DEFAULT_LABEL = "PICO 系统播放器"
    private val EXT_TAG = "KazumiExt"

    private var pipIsPlaying = false
    private var pipDanmakuEnabled = false
    private var pipActionReceiverRegistered = false
    private var autoEnterPipOnHomeGesture = false
    private var pipInPlayerPage = false
    private var pipAspectWidth = 16
    private var pipAspectHeight = 9
    private var pipSourceRect: Rect? = null
    private var inPipMode = false
    private var systemBarsHidden = false
    private var originalWindowBackground: Drawable? = null
    private var windowBackgroundOverridden = false

    private val actionPipPlayPause = "com.predidit.kazumi.pip.PLAY_PAUSE"
    private val actionPipForward = "com.predidit.kazumi.pip.FORWARD"
    private val actionPipToggleDanmaku = "com.predidit.kazumi.pip.TOGGLE_DANMAKU"

    // Ratios outside [1:2.39, 2.39:1] make enterPictureInPictureMode throw.
    private val maxPipAspectRatio = 2.39f

    private val pipActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: android.content.Context?, intent: Intent?) {
            val action = intent?.action ?: return
            when (action) {
                actionPipPlayPause -> notifyFlutterPipAction("play_pause")
                actionPipForward -> notifyFlutterPipAction("forward")
                actionPipToggleDanmaku -> notifyFlutterPipAction("toggle_danmaku")
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        registerPipActionReceiverIfNeeded()
    }

    override fun onDestroy() {
        downloadDirectoryChannel?.setMethodCallHandler(null)
        downloadDirectoryChannel = null
        downloadDirectoryHandler?.dispose()
        downloadDirectoryHandler = null
        unregisterPipActionReceiverIfNeeded()
        // audio_service stays bound for the whole activity lifetime, so its
        // own stopSelf() never destroys a service started for playback.
        stopService(Intent(this, AudioService::class.java))
        super.onDestroy()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applySystemBarsState()
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        syncPictureInPictureMode()
    }

    @Suppress("DEPRECATION")
    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode)
        syncPictureInPictureMode()
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        downloadDirectoryHandler = DownloadDirectoryHandler(this)
        downloadDirectoryChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, DownloadDirectoryHandler.CHANNEL
        )
        downloadDirectoryChannel?.setMethodCallHandler(downloadDirectoryHandler)
        intentChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        intentChannel?.setMethodCallHandler { call, result ->
            if (call.method == "openWithMime") {
                val url = call.argument<String>("url")
                val mimeType = call.argument<String>("mimeType")
                if (url != null && mimeType != null) {
                    openWithMime(url, mimeType)
                    result.success(null)
                } else {
                    result.error("INVALID_ARGUMENT", "URL and MIME type required", null)
                }
            } else if (call.method == "getAndroidSdkVersion") {
                val sdkVersion = getAndroidSdkVersion()
                result.success(sdkVersion)
            } else if (call.method == "setSystemBarsHidden") {
                systemBarsHidden = call.arguments as? Boolean ?: false
                applySystemBarsState()
                result.success(null)
            } else if (call.method == "getPrefs") {
                result.success(getExtPlayerPrefs())
            } else if (call.method == "setPrefs") {
                setExtPlayerPrefs(call.arguments, result)
            } else if (call.method == "listExternalPlayers") {
                result.success(listExtExternalPlayers())
            } else if (call.method == "launchExternalPlayer") {
                result.success(launchExtExternalPlayer(call.arguments))
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getAvailableStorage") {
                val path = call.argument<String>("path") ?: filesDir.absolutePath
                val availableBytes = getAvailableStorage(path)
                result.success(availableBytes)
            } else {
                result.notImplemented()
            }
        }

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PIP_CHANNEL)
        pipChannel?.setMethodCallHandler { call, result ->
            if (call.method == "isPictureInPictureSupported") {
                result.success(isPictureInPictureSupported())
            } else if (call.method == "enterPictureInPictureMode") {
                pipAspectWidth = call.argument<Int>("width") ?: pipAspectWidth
                pipAspectHeight = call.argument<Int>("height") ?: pipAspectHeight
                val entered = enterPictureInPicture()
                result.success(entered)
            } else if (call.method == "updatePictureInPictureActions") {
                val playing = call.argument<Boolean>("playing") ?: false
                val danmakuEnabled = call.argument<Boolean>("danmakuEnabled") ?: false
                pipAspectWidth = call.argument<Int>("width") ?: pipAspectWidth
                pipAspectHeight = call.argument<Int>("height") ?: pipAspectHeight
                updatePipSourceRect(call)
                updatePictureInPictureActions(playing, danmakuEnabled)
                result.success(true)
            } else if (call.method == "setAndroidAutoEnterPIPEnabled") {
                autoEnterPipOnHomeGesture = call.argument<Boolean>("enabled") ?: false
                refreshPictureInPictureParamsIfNeeded()
                result.success(true)
            } else if (call.method == "setAndroidPIPInPlayerPage") {
                pipInPlayerPage = call.argument<Boolean>("inPlayerPage") ?: false
                if (!pipInPlayerPage) {
                    pipSourceRect = null
                }
                refreshWindowBackground()
                refreshPictureInPictureParamsIfNeeded()
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun openWithMime(url: String, mimeType: String) {
        val intent = Intent()
        intent.action = Intent.ACTION_VIEW
        intent.setDataAndType(Uri.parse(url), mimeType)
        startActivity(intent)
    }

    // ---------------------------------------------------------------------
    // ExtPlayer bridge: hand a resolved video URL directly to PICO's system
    // video player by default, or to a player explicitly picked by the user.
    // ---------------------------------------------------------------------

    private fun extPlayerPrefs(): SharedPreferences =
        getSharedPreferences(EXT_PREFS, Context.MODE_PRIVATE)

    private fun getExtPlayerPrefs(): Map<String, Any> {
        val prefs = extPlayerPrefs()
        val savedPackage = (prefs.getString("target_package", "") ?: "").trim()
        // The PICO player is the built-in default, so selecting it is the same
        // as the automatic preference and is stored as an empty override.
        val savedInstalled = savedPackage.isNotEmpty() && savedPackage != EXT_DEFAULT &&
            isExtPackageInstalled(savedPackage)
        // A player which has since been uninstalled must never leave the UI
        // stuck on its old name: fall back to PICO's built-in player.
        val targetPackage = if (savedInstalled) savedPackage else ""
        val targetLabel = if (savedInstalled) {
            (prefs.getString("target_label", "") ?: "").trim()
        } else {
            ""
        }
        val chooser = savedPackage.isEmpty() && prefs.getBoolean("user_picked_player", false)
        return mapOf(
            "autoLaunch" to prefs.getBoolean("auto_launch", false),
            "targetPackage" to targetPackage,
            "targetLabel" to targetLabel,
            "userPicked" to chooser
        )
    }

    private fun setExtPlayerPrefs(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        if (args == null) {
            result.error("INVALID_ARGUMENT", "prefs map required", null)
            return
        }
        val editor = extPlayerPrefs().edit()
        if (args.containsKey("autoLaunch")) {
            editor.putBoolean("auto_launch", args["autoLaunch"] as? Boolean ?: false)
        }
        if (args.containsKey("targetPackage")) {
            editor.putString("target_package", (args["targetPackage"] as? String ?: "").trim())
        }
        if (args.containsKey("targetLabel")) {
            editor.putString("target_label", (args["targetLabel"] as? String ?: "").trim())
        }
        if (args.containsKey("userPicked")) {
            editor.putBoolean("user_picked_player", args["userPicked"] as? Boolean ?: false)
        }
        editor.apply()
        result.success(null)
    }

    private fun isExtPackageInstalled(pkg: String): Boolean {
        return try {
            packageManager.getApplicationInfo(pkg, 0)
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }
    }

    private fun extPackageLabel(pkg: String): String {
        return try {
            val info = packageManager.getApplicationInfo(pkg, 0)
            val label = packageManager.getApplicationLabel(info).toString().trim()
            if (label.isEmpty()) pkg else label
        } catch (e: Exception) {
            pkg
        }
    }

    private fun listExtExternalPlayers(): List<Map<String, String>> {
        val seen = LinkedHashMap<String, Map<String, String>>()
        try {
            val probe = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(Uri.parse("https://example.com/video.mp4"), "video/mp4")
            }
            val resolved = packageManager.queryIntentActivities(probe, PackageManager.MATCH_DEFAULT_ONLY)
            for (info in resolved) {
                val activityInfo = info.activityInfo ?: continue
                val pkg = activityInfo.packageName ?: continue
                if (pkg == packageName) continue
                if (seen.containsKey(pkg)) continue
                val rawLabel = try {
                    info.loadLabel(packageManager).toString().trim()
                } catch (e: Exception) {
                    ""
                }
                val label = if (pkg == EXT_DEFAULT) EXT_DEFAULT_LABEL else rawLabel.ifEmpty { pkg }
                seen[pkg] = mapOf("packageName" to pkg, "label" to label)
            }
        } catch (e: Exception) {
            Log.w(EXT_TAG, "listExternalPlayers failed", e)
        }
        return seen.values.toList()
    }

    private fun launchExtExternalPlayer(arguments: Any?): Map<String, Any> {
        val args = arguments as? Map<*, *>
            ?: return mapOf("ok" to false, "error" to "无效的外播参数")
        val videoUrl = (args["videoUrl"] as? String)?.trim().orEmpty()
        if (videoUrl.isEmpty()) {
            return mapOf("ok" to false, "error" to "视频地址为空")
        }
        val title = (args["title"] as? String)?.trim().orEmpty()
        val positionMs = (args["positionMs"] as? Number)?.toInt() ?: 0
        val headers = (args["headers"] as? List<*>)?.mapNotNull { item ->
            item?.toString()?.trim()?.takeIf { it.isNotEmpty() }
        } ?: emptyList()
        val forceChooser = args["forceChooser"] as? Boolean ?: false

        val prefs = extPlayerPrefs()
        val userPicked = prefs.getBoolean("user_picked_player", false)
        val explicit = (args["targetPackage"] as? String)?.trim().orEmpty()
        val saved = (prefs.getString("target_package", "") ?: "").trim()
        val savedInstalled = saved.isNotEmpty() && saved != EXT_DEFAULT && isExtPackageInstalled(saved)
        val wantsChooser = userPicked && saved.isEmpty()
        // Old or no-longer-installed saved targets are ignored and fall back to
        // the PICO system player instead of producing a launch error.
        var requested = if (forceChooser) "" else explicit
        if (requested.isEmpty() && !forceChooser && savedInstalled) {
            requested = saved
        }
        if (requested.isNotEmpty() && !isExtPackageInstalled(requested)) {
            return mapOf("ok" to false, "error" to "未安装所选播放器，请重新选择")
        }

        var pkg: String = when {
            forceChooser -> ""
            requested.isNotEmpty() -> requested
            // An explicitly saved "ask every time" preference opens the system
            // chooser. Otherwise PICO's own video player is the default.
            wantsChooser -> ""
            else -> EXT_DEFAULT
        }
        if (pkg == EXT_DEFAULT && !isExtPackageInstalled(EXT_DEFAULT)) {
            if (!userPicked && !forceChooser) {
                return mapOf("ok" to false, "error" to "未找到 PICO 系统播放器")
            }
            // The chooser does not need the preferred player to be present.
            pkg = ""
        }

        val label = when {
            pkg.isEmpty() -> "外部播放器"
            pkg == EXT_DEFAULT -> EXT_DEFAULT_LABEL
            else -> extPackageLabel(pkg)
        }
        Log.i(
            EXT_TAG,
            "launch external player pkg=${pkg.ifEmpty { "system-chooser" }} " +
                "(forceChooser=$forceChooser userPicked=$userPicked headers=${headers.size} posMs=$positionMs)"
        )

        return try {
            val parsed = Uri.parse(videoUrl)
            var dataUri: Uri = parsed
            var isLocal = false
            if (parsed.scheme == "file" || parsed.scheme == "content") {
                isLocal = true
                val path = parsed.path
                if (parsed.scheme == "file" && !path.isNullOrEmpty()) {
                    try {
                        dataUri = FileProvider.getUriForFile(this, "$packageName.fileprovider", File(path))
                    } catch (e: Exception) {
                        Log.w(EXT_TAG, "FileProvider failed for $path", e)
                        dataUri = Uri.fromFile(File(path))
                    }
                }
            }

            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(dataUri, "video/*")
                if (isLocal) addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                if (title.isNotEmpty()) {
                    putExtra("title", title)
                    putExtra(Intent.EXTRA_TITLE, title)
                }
                if (positionMs > 0) putExtra("position", positionMs)
                putExtra("return_result", true)
                putExtra("caller_package", packageName)
                if (headers.isNotEmpty()) putExtra("headers", headers.toTypedArray())
            }

            if (pkg.isNotEmpty()) {
                intent.setPackage(pkg)
                if (intent.resolveActivity(packageManager) == null) {
                    // Some TV players only advertise a concrete file/video
                    // filter. Probe for a launcher activity and address it
                    // explicitly instead of failing the whole launch.
                    val probe = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(Uri.parse("file:///sdcard/video.mp4"), "video/*")
                        setPackage(pkg)
                    }
                    val fallback = packageManager.resolveActivity(probe, PackageManager.MATCH_DEFAULT_ONLY)
                        ?: packageManager.resolveActivity(probe, 0)
                    val activityInfo = fallback?.activityInfo
                    if (activityInfo != null) {
                        intent.setPackage(null)
                        intent.component = ComponentName(activityInfo.packageName, activityInfo.name)
                    } else {
                        return mapOf("ok" to false, "error" to "所选播放器无法处理视频")
                    }
                }
                startActivity(intent)
            } else {
                startActivity(Intent.createChooser(intent, "选择外部播放器"))
            }
            mapOf(
                "ok" to true,
                "targetPackage" to pkg,
                "targetLabel" to label
            )
        } catch (e: Exception) {
            Log.e(EXT_TAG, "launchExternalPlayer failed", e)
            mapOf("ok" to false, "error" to "无法唤起外部播放器：${e.message ?: e.javaClass.simpleName}")
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        downloadDirectoryHandler?.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        downloadDirectoryHandler?.onRequestPermissionsResult(requestCode)
    }

    private fun getAndroidSdkVersion(): Int {
        return Build.VERSION.SDK_INT
    }

    // System bars belong to the full size window; replayed on leaving PiP.
    private fun applySystemBarsState() {
        if (inPipMode) {
            return
        }
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        if (systemBarsHidden) {
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(WindowInsetsCompat.Type.systemBars())
        } else {
            controller.show(WindowInsetsCompat.Type.systemBars())
        }
    }

    // Either PiP callback may arrive first, depending on the device.
    private fun syncPictureInPictureMode() {
        val current = isInPictureInPictureMode
        if (current != inPipMode) {
            inPipMode = current
            pipChannel?.invokeMethod("onModeChanged", mapOf("isInPipMode" to current))
            refreshWindowBackground()
        }
        applySystemBarsState()
    }

    // Cover the surface with black until Flutter renders the resized frame.
    private fun refreshWindowBackground() {
        val blackBackground = inPipMode || pipInPlayerPage
        if (blackBackground == windowBackgroundOverridden) {
            return
        }
        if (blackBackground) {
            originalWindowBackground = window.decorView.background
            window.setBackgroundDrawable(ColorDrawable(Color.BLACK))
        } else {
            window.setBackgroundDrawable(originalWindowBackground)
            originalWindowBackground = null
        }
        windowBackgroundOverridden = blackBackground
    }

    private fun isPictureInPictureSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false
        }
        return packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun enterPictureInPicture(): Boolean {
        if (!isPictureInPictureSupported()) {
            return false
        }
        if (isInPictureInPictureMode) {
            return true
        }
        return try {
            enterPictureInPictureMode(buildPictureInPictureParams())
        } catch (e: Exception) {
            false
        }
    }

    private fun updatePictureInPictureActions(
        playing: Boolean,
        danmakuEnabled: Boolean
    ) {
        if (!isPictureInPictureSupported()) {
            return
        }
        pipIsPlaying = playing
        pipDanmakuEnabled = danmakuEnabled
        refreshPictureInPictureParamsIfNeeded()
    }

    // In picture in picture the rect would describe the small window, so the
    // pre-PiP one is kept as the expand back target.
    private fun updatePipSourceRect(call: MethodCall) {
        if (inPipMode) {
            return
        }
        val left = call.argument<Int>("sourceLeft") ?: return
        val top = call.argument<Int>("sourceTop") ?: return
        val right = call.argument<Int>("sourceRight") ?: return
        val bottom = call.argument<Int>("sourceBottom") ?: return
        if (right <= left || bottom <= top) {
            return
        }
        pipSourceRect = Rect(left, top, right, bottom)
    }

    private fun buildPipSourceRectHint(): Rect? {
        val rect = pipSourceRect ?: return null
        val contentView = window.decorView.findViewById<View>(android.R.id.content) ?: return null
        val contentBounds = Rect()
        if (!contentView.getGlobalVisibleRect(contentBounds)) {
            return null
        }
        val hint = Rect(rect)
        hint.offset(contentBounds.left, contentBounds.top)
        if (!hint.intersect(contentBounds) || hint.isEmpty) {
            return null
        }
        return hint
    }

    private fun buildPipAspectRatio(): Rational {
        val width = if (pipAspectWidth > 0) pipAspectWidth else 16
        val height = if (pipAspectHeight > 0) pipAspectHeight else 9
        val ratio = width.toFloat() / height.toFloat()
        return when {
            ratio > maxPipAspectRatio -> Rational(239, 100)
            ratio < 1f / maxPipAspectRatio -> Rational(100, 239)
            else -> Rational(width, height)
        }
    }

    private fun buildPictureInPictureParams(): PictureInPictureParams {
        val actions = buildPipActions()
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(buildPipAspectRatio())
        buildPipSourceRectHint()?.let { builder.setSourceRectHint(it) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnterPipOnHomeGesture && pipInPlayerPage)
            // The crossfade alternative is driven by a window snapshot, which
            // holds no video surface and fades through an empty window.
            builder.setSeamlessResizeEnabled(true)
        }
        if (actions.isNotEmpty()) {
            builder.setActions(actions)
        }
        return builder.build()
    }

    private fun refreshPictureInPictureParamsIfNeeded() {
        if (!isPictureInPictureSupported()) {
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                setPictureInPictureParams(buildPictureInPictureParams())
            } catch (e: Exception) {
                // The activity can reject params while it is not resumed.
            }
        }
    }

    private fun buildPipActions(): List<RemoteAction> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return emptyList()
        }

        val allActions = mutableListOf<RemoteAction>(
            createPipAction(
                action = actionPipToggleDanmaku,
                requestCode = 1003,
                iconRes = if (pipDanmakuEnabled) R.drawable.ic_pip_danmaku_on else R.drawable.ic_pip_danmaku_off,
                title = if (pipDanmakuEnabled) "Danmaku On" else "Danmaku Off",
                description = if (pipDanmakuEnabled) "Turn off danmaku" else "Turn on danmaku",
                enabled = true
            ),
            createPipAction(
                action = actionPipPlayPause,
                requestCode = 1001,
                iconRes = if (pipIsPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                title = if (pipIsPlaying) "Pause" else "Play",
                description = if (pipIsPlaying) "Pause playback" else "Play playback",
                enabled = true
            ),
            createPipAction(
                action = actionPipForward,
                requestCode = 1002,
                iconRes = R.drawable.ic_pip_forward_80,
                title = "Forward",
                description = "Forward by custom seconds",
                enabled = true
            )
        )

        val maxActions = maxNumPictureInPictureActions
        if (allActions.size > maxActions) {
            allActions.subList(maxActions, allActions.size).clear()
        }
        return allActions
    }

    private fun createPipAction(
        action: String,
        requestCode: Int,
        iconRes: Int,
        title: String,
        description: String,
        enabled: Boolean
    ): RemoteAction {
        val intent = Intent(action).setPackage(packageName)
        val pendingIntent = PendingIntent.getBroadcast(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return RemoteAction(
            Icon.createWithResource(this, iconRes),
            title,
            description,
            pendingIntent
        ).apply {
            setEnabled(enabled)
        }
    }

    private fun notifyFlutterPipAction(action: String) {
        pipChannel?.invokeMethod("onAction", mapOf("action" to action))
    }

    private fun registerPipActionReceiverIfNeeded() {
        if (pipActionReceiverRegistered || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val filter = IntentFilter().apply {
            addAction(actionPipPlayPause)
            addAction(actionPipForward)
            addAction(actionPipToggleDanmaku)
        }
        ContextCompat.registerReceiver(
            this,
            pipActionReceiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        pipActionReceiverRegistered = true
    }

    private fun unregisterPipActionReceiverIfNeeded() {
        if (!pipActionReceiverRegistered) {
            return
        }
        unregisterReceiver(pipActionReceiver)
        pipActionReceiverRegistered = false
    }

    private fun getAvailableStorage(path: String): Long {
        return try {
            val stat = StatFs(path)
            stat.availableBlocksLong * stat.blockSizeLong
        } catch (e: Exception) {
            -1L
        }
    }
}
