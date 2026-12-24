package com.flox.app.flox

import android.app.Activity
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.LoadControl
import androidx.media3.exoplayer.analytics.PlayerId
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.TrackGroupArray
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.exoplayer.trackselection.ExoTrackSelection
import androidx.media3.exoplayer.upstream.Allocator
import androidx.media3.exoplayer.upstream.DefaultAllocator
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry.SurfaceProducer
import java.lang.ref.WeakReference
import kotlin.math.max
import kotlin.math.min

@OptIn(UnstableApi::class)
private class FloxAdaptiveLoadControl : LoadControl {
    private val sharedAllocator = DefaultAllocator(true, C.DEFAULT_BUFFER_SEGMENT_SIZE)

    private val liveControl = DefaultLoadControl.Builder()
        .setAllocator(sharedAllocator)
        .setBufferDurationsMs(
            12_000,  // minBufferMs (absorbs live sports HLS/TS segment jitter on 1.5-2GB Fire TV)
            28_000,  // maxBufferMs
            2_500,   // bufferForPlaybackMs
            4_500,   // bufferForPlaybackAfterRebufferMs
        )
        .setTargetBufferBytes(32 * 1024 * 1024)
        .setPrioritizeTimeOverSizeThresholds(true)
        .setBackBuffer(5_000, false)
        .build()

    private val vodControl = DefaultLoadControl.Builder()
        .setAllocator(sharedAllocator)
        .setBufferDurationsMs(
            15_000,  // minBufferMs (bounded VOD buffer for 1.5-2GB Fire TV)
            45_000,  // maxBufferMs
            2_000,   // bufferForPlaybackMs
            4_000,   // bufferForPlaybackAfterRebufferMs
        )
        .setTargetBufferBytes(48 * 1024 * 1024)
        .setPrioritizeTimeOverSizeThresholds(false)
        .setBackBuffer(10_000, false)
        .build()

    @Volatile
    var isLiveProfile: Boolean = false

    private val active: DefaultLoadControl
        get() = if (isLiveProfile) liveControl else vodControl

    override fun onPrepared(playerId: PlayerId) {
        active.onPrepared(playerId)
    }

    override fun onTracksSelected(
        parameters: LoadControl.Parameters,
        trackGroups: TrackGroupArray,
        trackSelections: Array<ExoTrackSelection>
    ) {
        active.onTracksSelected(parameters, trackGroups, trackSelections)
    }

    override fun onStopped(playerId: PlayerId) {
        active.onStopped(playerId)
    }

    override fun onReleased(playerId: PlayerId) {
        active.onReleased(playerId)
    }

    override fun getAllocator(playerId: PlayerId): Allocator = sharedAllocator

    override fun getBackBufferDurationUs(playerId: PlayerId): Long =
        active.getBackBufferDurationUs(playerId)

    override fun retainBackBufferFromKeyframe(playerId: PlayerId): Boolean =
        active.retainBackBufferFromKeyframe(playerId)

    override fun shouldContinueLoading(parameters: LoadControl.Parameters): Boolean =
        active.shouldContinueLoading(parameters)

    override fun shouldStartPlayback(parameters: LoadControl.Parameters): Boolean =
        active.shouldStartPlayback(parameters)

    override fun shouldContinuePreloading(
        playerId: PlayerId,
        timeline: Timeline,
        mediaPeriodId: MediaSource.MediaPeriodId,
        bufferedDurationUs: Long
    ): Boolean = active.shouldContinuePreloading(playerId, timeline, mediaPeriodId, bufferedDurationUs)
}

@OptIn(UnstableApi::class)
object FloxExoPlayerBridge : SurfaceProducer.Callback, Player.Listener {
    private const val TAG = "FloxExoPlayerBridge"
    private const val METHOD_CHANNEL = "com.flox.app.flox/player"
    private const val EVENT_CHANNEL = "com.flox.app.flox/player_events"
    private const val DEFAULT_USER_AGENT = "VLC/3.0.20 LibVLC/3.0.20"
    private const val MAX_RECONNECT_ATTEMPTS = 3
    private const val MAX_LIVE_RECONNECT_ATTEMPTS = 1
    private const val STALL_TIMEOUT_MS = 18_000L
    private const val VOD_STALL_TIMEOUT_MS = 20_000L

    private val mainHandler = Handler(Looper.getMainLooper())
    private var appContext: Context? = null
    private var activityRef: WeakReference<Activity>? = null
    private var flutterEngineRef: WeakReference<FlutterEngine>? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null

    private var surfaceProducer: SurfaceProducer? = null
    private var exoPlayer: ExoPlayer? = null
    private var trackSelector: DefaultTrackSelector? = null
    private var adaptiveLoadControl: FloxAdaptiveLoadControl? = null

    private var currentUrl: String = ""
    private var currentHeaders: Map<String, String> = emptyMap()
    private var currentIsLive: Boolean = false
    private var currentSubtitleUrl: String? = null
    private var currentSubtitleMime: String? = null
    private var currentSubtitleLabel: String? = null
    private var currentAudioCompatMode: String = "auto"
    private var containerCompatRetried: Boolean = false
    private var audioTrackAuditSessionId: Long = -1L
    private var reconnectAttempts: Int = 0
    private var hasActiveMedia: Boolean = false
    private var lastStallCheckTime: Long = 0L
    @Volatile
    private var isAttached: Boolean = false
    private var mediaSessionId: Long = 0L

    private val positionTicker = object : Runnable {
        override fun run() {
            if (!isAttached || !hasActiveMedia || exoPlayer == null) return
            emitPositionSnapshot()
            mainHandler.postDelayed(this, 500L)
        }
    }

    private val stallWatchdog = Runnable {
        val player = exoPlayer ?: return@Runnable
        if (!isAttached || !hasActiveMedia || player.playbackState != Player.STATE_BUFFERING || !player.playWhenReady) {
            return@Runnable
        }
        val reason = when {
            currentIsLive -> "Live stream stalled (>18s buffering)"
            player.currentPosition > 500L -> "Stream stalled mid-playback (network timeout)"
            else -> "Stream stalled at 00:00 (codec or server timeout)"
        }
        if (!triggerAutoReconnect(reason)) {
            updateKeepScreenOn(false)
            emitError("STREAM_STALLED", "$reason. Try Switch Source or Open in External Player.")
        }
    }

    private val pendingReconnectRunnable = Runnable {
        val player = exoPlayer ?: return@Runnable
        if (!isAttached || !hasActiveMedia || currentUrl.isEmpty()) return@Runnable
        Log.i(TAG, "Executing reconnect prepare() attempt #$reconnectAttempts for $currentUrl")
        try {
            if (currentIsLive) {
                player.seekToDefaultPosition()
            }
            val posMs = if (!currentIsLive) max(0L, player.currentPosition) else C.TIME_UNSET
            loadCurrentSource(posMs, autoPlay = true)
        } catch (e: Exception) {
            Log.e(TAG, "Reconnect failed: ${e.message}", e)
            emitError("RECONNECT_ERROR", e.message ?: "Reconnect failed")
        }
    }

    fun attach(activity: Activity, flutterEngine: FlutterEngine) {
        isAttached = true
        appContext = activity.applicationContext
        activityRef = WeakReference(activity)
        flutterEngineRef = WeakReference(flutterEngine)

        methodChannel?.setMethodCallHandler(null)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL).apply {
            setMethodCallHandler(::onMethodCall)
        }

        eventChannel?.setStreamHandler(null)
        eventChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL).apply {
            setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    emitStateSnapshot()
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
        }
    }

    fun onActivityPaused() {
        updateKeepScreenOn(false)
    }

    fun detach() {
        isAttached = false
        mainHandler.removeCallbacksAndMessages(null)
        updateKeepScreenOn(false)
        eventSink = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        releasePlayerInternal()
        activityRef = null
        flutterEngineRef = null
    }

    private fun ensurePlayer(): Pair<ExoPlayer, Long> {
        val existingPlayer = exoPlayer
        val existingProducer = surfaceProducer
        if (existingPlayer != null && existingProducer != null) {
            return Pair(existingPlayer, existingProducer.id())
        }

        val ctx = appContext ?: throw IllegalStateException("Application context unavailable")
        val engine = flutterEngineRef?.get()
            ?: throw IllegalStateException("FlutterEngine unavailable")

        val producer = engine.renderer.createSurfaceProducer()
        producer.setCallback(this)

        val selector = DefaultTrackSelector(ctx)
        // Prefer reliable MediaCodec + PCM/extension decoder fallback for AC-3/EAC-3/HEVC/TS
        // without audio-offload stalls at 00:00 on tablets and Fire TV.
        val selectorParams = selector.buildUponParameters()
            .setAudioOffloadPreferences(
                TrackSelectionParameters.AudioOffloadPreferences.Builder()
                    .setAudioOffloadMode(
                        TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED
                    )
                    .setIsGaplessSupportRequired(false)
                    .build()
            )
            .setExceedRendererCapabilitiesIfNecessary(true)
            .setAllowVideoMixedMimeTypeAdaptiveness(true)
            .setAllowAudioMixedMimeTypeAdaptiveness(true)
            .setAllowAudioMixedChannelCountAdaptiveness(true)
            .setPreferredTextLanguages("en", "eng")
            .setSelectUndeterminedTextLanguage(true)
            .build()
        selector.setParameters(selectorParams)

        val loadControl = FloxAdaptiveLoadControl()
        val renderersFactory = DefaultRenderersFactory(ctx)
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
            .setEnableDecoderFallback(true)

        val player = ExoPlayer.Builder(ctx, renderersFactory)
            .setTrackSelector(selector)
            .setLoadControl(loadControl)
            .build()

        player.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build(),
            true
        )
        player.setVideoSurface(producer.surface)
        player.addListener(this)

        surfaceProducer = producer
        trackSelector = selector
        adaptiveLoadControl = loadControl
        exoPlayer = player

        return Pair(player, producer.id())
    }

    private fun releasePlayerInternal() {
        mediaSessionId++
        hasActiveMedia = false
        mainHandler.removeCallbacks(positionTicker)
        mainHandler.removeCallbacks(stallWatchdog)
        mainHandler.removeCallbacks(pendingReconnectRunnable)
        emitEvent(mapOf("type" to "cues", "lines" to emptyList<String>()))
        try {
            exoPlayer?.removeListener(this)
            exoPlayer?.setVideoSurface(null)
            exoPlayer?.stop()
            exoPlayer?.release()
        } catch (e: Exception) {
            Log.w(TAG, "Error releasing ExoPlayer: ${e.message}")
        } finally {
            exoPlayer = null
            trackSelector = null
            adaptiveLoadControl = null
        }
        try {
            surfaceProducer?.setCallback(null)
            surfaceProducer?.release()
        } catch (e: Exception) {
            Log.w(TAG, "Error releasing SurfaceProducer: ${e.message}")
        } finally {
            surfaceProducer = null
        }
    }

    override fun onSurfaceAvailable() {
        val surface = surfaceProducer?.surface ?: return
        exoPlayer?.setVideoSurface(surface)
    }

    override fun onSurfaceCleanup() {
        exoPlayer?.setVideoSurface(null)
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> {
                try {
                    val (_, texId) = ensurePlayer()
                    result.success(mapOf("textureId" to texId))
                } catch (e: Exception) {
                    result.error("INIT_FAILED", e.message, null)
                }
            }

            "open" -> {
                val url = (call.argument<String>("url") ?: "").trim()
                if (url.isEmpty()) {
                    result.error("INVALID_URL", "Empty stream URL", null)
                    return
                }
                val rawHeaders = call.argument<Map<String, Any?>>("headers") ?: emptyMap()
                val headers = rawHeaders.entries.associate {
                    it.key to (it.value?.toString() ?: "")
                }.filterValues { it.isNotEmpty() }

                val isLive = call.argument<Boolean>("isLive") ?: false
                val autoPlay = call.argument<Boolean>("autoPlay") ?: true
                val positionMs = (call.argument<Number>("positionMs")?.toLong()) ?: 0L
                val subtitleUrl = call.argument<String>("subtitleUrl")?.trim()?.takeIf { it.isNotEmpty() }
                val subtitleMime = call.argument<String>("subtitleMimeType")?.trim()?.takeIf { it.isNotEmpty() }
                val subtitleLabel = call.argument<String>("subtitleLabel")?.trim()?.takeIf { it.isNotEmpty() }
                val initialVolume = (call.argument<Number>("volume")?.toDouble()) ?: 1.0
                val audioCompatMode = (call.argument<String>("audioCompatMode") ?: "auto").trim().lowercase()

                try {
                    val (player, texId) = ensurePlayer()
                    mediaSessionId++
                    mainHandler.removeCallbacks(stallWatchdog)
                    mainHandler.removeCallbacks(pendingReconnectRunnable)

                    currentUrl = url
                    currentHeaders = headers
                    currentIsLive = isLive
                    currentSubtitleUrl = subtitleUrl
                    currentSubtitleMime = subtitleMime
                    currentSubtitleLabel = subtitleLabel
                    currentAudioCompatMode = audioCompatMode
                    containerCompatRetried = false
                    audioTrackAuditSessionId = -1L
                    reconnectAttempts = 0
                    hasActiveMedia = true
                    emitEvent(mapOf("type" to "cues", "lines" to emptyList<String>()))

                    // Always restore requested volume (default 1.0) and bypass 1.0x audio resampling
                    player.volume = min(1.0, max(0.0, initialVolume)).toFloat()
                    player.playbackParameters = PlaybackParameters.DEFAULT

                    adaptiveLoadControl?.isLiveProfile = isLive
                    // Clear previous track overrides cleanly and apply Audio Compatibility Mode
                    trackSelector?.let { ts ->
                        val builder = ts.buildUponParameters()
                            .clearOverrides()
                            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false)
                        applyAudioCompatParams(builder, audioCompatMode)
                        ts.setParameters(builder.build())
                    }

                    loadCurrentSource(
                        startPositionMs = if (!isLive && positionMs > 0L) positionMs else C.TIME_UNSET,
                        autoPlay = autoPlay
                    )

                    mainHandler.removeCallbacks(positionTicker)
                    mainHandler.post(positionTicker)
                    result.success(mapOf("textureId" to texId))
                } catch (e: Exception) {
                    Log.e(TAG, "open failed for $url: ${e.message}", e)
                    result.error("OPEN_FAILED", e.message, null)
                }
            }

            "play" -> {
                try {
                    exoPlayer?.playWhenReady = true
                    exoPlayer?.play()
                    result.success(true)
                } catch (e: Exception) {
                    result.error("PLAY_FAILED", e.message, null)
                }
            }

            "pause" -> {
                try {
                    exoPlayer?.pause()
                    result.success(true)
                } catch (e: Exception) {
                    result.error("PAUSE_FAILED", e.message, null)
                }
            }

            "stop" -> {
                try {
                    mediaSessionId++
                    hasActiveMedia = false
                    currentUrl = ""
                    mainHandler.removeCallbacks(positionTicker)
                    mainHandler.removeCallbacks(stallWatchdog)
                    mainHandler.removeCallbacks(pendingReconnectRunnable)
                    exoPlayer?.pause()
                    exoPlayer?.stop()
                    exoPlayer?.clearMediaItems()
                    updateKeepScreenOn(false)
                    emitEvent(mapOf("type" to "cues", "lines" to emptyList<String>()))
                    emitStateSnapshot()
                    result.success(true)
                } catch (e: Exception) {
                    result.error("STOP_FAILED", e.message, null)
                }
            }

            "seekTo" -> {
                try {
                    val positionMs = (call.argument<Number>("positionMs")?.toLong()) ?: 0L
                    exoPlayer?.seekTo(max(0L, positionMs))
                    emitPositionSnapshot()
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SEEK_FAILED", e.message, null)
                }
            }

            "setVolume" -> {
                val vol = (call.argument<Number>("volume")?.toDouble()) ?: 1.0
                exoPlayer?.volume = min(1.0, max(0.0, vol)).toFloat()
                result.success(true)
            }

            "setPlaybackSpeed" -> {
                val speed = (call.argument<Number>("speed")?.toDouble()) ?: 1.0
                val clamped = speed.toFloat().coerceIn(0.25f, 4.0f)
                exoPlayer?.playbackParameters =
                    if (kotlin.math.abs(clamped - 1.0f) < 0.01f) PlaybackParameters.DEFAULT
                    else PlaybackParameters(clamped)
                result.success(true)
            }

            "setAudioCompatibilityMode" -> {
                val mode = (call.argument<String>("mode") ?: "auto").trim().lowercase()
                currentAudioCompatMode = mode
                trackSelector?.let { ts ->
                    val builder = ts.buildUponParameters()
                    applyAudioCompatParams(builder, mode)
                    ts.setParameters(builder.build())
                }
                result.success(true)
            }

            "setExternalSubtitle" -> {
                val subUrl = call.argument<String>("subtitleUrl")?.trim()?.takeIf { it.isNotEmpty() }
                val subMime = call.argument<String>("subtitleMimeType")?.trim()?.takeIf { it.isNotEmpty() }
                val subLabel = call.argument<String>("subtitleLabel")?.trim()?.takeIf { it.isNotEmpty() }
                currentSubtitleUrl = subUrl
                currentSubtitleMime = subMime
                currentSubtitleLabel = subLabel
                val player = exoPlayer
                if (player != null && hasActiveMedia && currentUrl.isNotEmpty()) {
                    val posMs = if (!currentIsLive) max(0L, player.currentPosition) else C.TIME_UNSET
                    val wasPlaying = player.playWhenReady
                    loadCurrentSource(posMs, autoPlay = wasPlaying)
                }
                result.success(true)
            }

            "getTracks" -> {
                result.success(buildTracksPayload())
            }

            "selectAudioTrack" -> {
                val groupIndex = call.argument<Int>("groupIndex") ?: -1
                val trackIndex = call.argument<Int>("trackIndex") ?: 0
                selectTrack(C.TRACK_TYPE_AUDIO, groupIndex, trackIndex)
                result.success(true)
            }

            "selectSubtitleTrack" -> {
                val groupIndex = call.argument<Int>("groupIndex") ?: -1
                val trackIndex = call.argument<Int>("trackIndex") ?: 0
                selectTrack(C.TRACK_TYPE_TEXT, groupIndex, trackIndex)
                result.success(true)
            }

            "getState" -> {
                result.success(buildStateMap())
            }

            "dispose" -> {
                releasePlayerInternal()
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun loadCurrentSource(
        startPositionMs: Long,
        autoPlay: Boolean,
        forceMatroskaHint: Boolean = false
    ) {
        val ctx = appContext ?: return
        val player = exoPlayer ?: return

        val resolvedUa = currentHeaders.entries
            .firstOrNull { it.key.equals("user-agent", ignoreCase = true) }
            ?.value
            ?.takeIf { it.isNotBlank() }
            ?: DEFAULT_USER_AGENT

        val filteredHeaders = currentHeaders.filterKeys { !it.equals("user-agent", ignoreCase = true) }

        val httpFactory = DefaultHttpDataSource.Factory()
            .setUserAgent(resolvedUa)
            .setAllowCrossProtocolRedirects(true)
            .setKeepPostFor302Redirects(true)
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(20_000)
        if (filteredHeaders.isNotEmpty()) {
            httpFactory.setDefaultRequestProperties(filteredHeaders)
        }

        val dataSourceFactory = DefaultDataSource.Factory(ctx, httpFactory)
        val extractorsFactory = DefaultExtractorsFactory()
            .setConstantBitrateSeekingEnabled(true)
            .setTsExtractorFlags(
                DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES or
                    DefaultTsPayloadReaderFactory.FLAG_DETECT_ACCESS_UNITS
            )
        val loadErrorPolicy = object : DefaultLoadErrorHandlingPolicy(5) {
            override fun getRetryDelayMsFor(
                loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo
            ): Long {
                val delay = super.getRetryDelayMsFor(loadErrorInfo)
                return if (delay == C.TIME_UNSET) C.TIME_UNSET else min(delay, 5_000L)
            }
        }
        val mediaSourceFactory = DefaultMediaSourceFactory(ctx, extractorsFactory)
            .setDataSourceFactory(dataSourceFactory)
            .setLoadErrorHandlingPolicy(loadErrorPolicy)

        val mediaItemBuilder = MediaItem.Builder().setUri(currentUrl)
        val lower = currentUrl.lowercase()
        when {
            lower.contains(".m3u8") -> mediaItemBuilder.setMimeType(MimeTypes.APPLICATION_M3U8)
            lower.contains(".mpd") -> mediaItemBuilder.setMimeType(MimeTypes.APPLICATION_MPD)
            lower.contains(".ism") -> mediaItemBuilder.setMimeType(MimeTypes.APPLICATION_SS)
            forceMatroskaHint || lower.contains(".mkv") ->
                mediaItemBuilder.setMimeType(MimeTypes.VIDEO_MATROSKA)
        }

        val subUrl = currentSubtitleUrl
        if (!subUrl.isNullOrEmpty()) {
            val inferredMime = currentSubtitleMime ?: inferSubtitleMime(subUrl)
            val subConfig = MediaItem.SubtitleConfiguration.Builder(Uri.parse(subUrl))
                .setMimeType(inferredMime)
                .setLanguage("en")
                .setLabel(currentSubtitleLabel ?: "External Subtitle")
                .setSelectionFlags(C.SELECTION_FLAG_DEFAULT)
                .build()
            mediaItemBuilder.setSubtitleConfigurations(listOf(subConfig))
        }

        val mediaItem = mediaItemBuilder.build()
        val mediaSource = mediaSourceFactory.createMediaSource(mediaItem)

        if (surfaceProducer?.surface != null) {
            player.setVideoSurface(surfaceProducer?.surface)
        }
        player.setMediaSource(mediaSource, startPositionMs)
        player.playWhenReady = autoPlay
        player.prepare()
    }

    private fun inferSubtitleMime(url: String): String {
        val clean = url.lowercase().substringBefore('?')
        return when {
            clean.endsWith(".vtt") -> MimeTypes.TEXT_VTT
            clean.endsWith(".ass") || clean.endsWith(".ssa") -> MimeTypes.TEXT_SSA
            clean.endsWith(".ttml") || clean.endsWith(".xml") -> MimeTypes.APPLICATION_TTML
            else -> MimeTypes.APPLICATION_SUBRIP
        }
    }

    private fun selectTrack(trackType: Int, groupIndex: Int, trackIndex: Int) {
        val player = exoPlayer ?: return
        val selector = trackSelector ?: return
        val builder = selector.buildUponParameters()
        if (groupIndex < 0) {
            builder.clearOverridesOfType(trackType)
            if (trackType == C.TRACK_TYPE_TEXT) {
                builder.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                emitEvent(mapOf("type" to "cues", "lines" to emptyList<String>()))
            } else {
                builder.setTrackTypeDisabled(trackType, false)
            }
            selector.setParameters(builder.build())
            emitTracksPayload()
            return
        }

        val groups = player.currentTracks.groups
        if (groupIndex >= groups.size) return
        val group = groups[groupIndex]
        if (group.type != trackType || trackIndex < 0 || trackIndex >= group.length) return

        builder.setTrackTypeDisabled(trackType, false)
        builder.setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, trackIndex))
        selector.setParameters(builder.build())
        emitTracksPayload()
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        mainHandler.removeCallbacks(stallWatchdog)
        when (playbackState) {
            Player.STATE_BUFFERING -> {
                if (hasActiveMedia) {
                    lastStallCheckTime = System.currentTimeMillis()
                    val timeoutMs = if (currentIsLive) STALL_TIMEOUT_MS else VOD_STALL_TIMEOUT_MS
                    mainHandler.postDelayed(stallWatchdog, timeoutMs)
                }
            }
            Player.STATE_READY -> {
                reconnectAttempts = 0
                auditAndEnsurePlayableAudioTrack()
                emitStateSnapshot()
                emitTracksPayload()
            }
            Player.STATE_ENDED -> {
                updateKeepScreenOn(false)
                emitEvent(mapOf("type" to "completed"))
            }
            Player.STATE_IDLE -> Unit
        }
        emitPositionSnapshot()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        updateKeepScreenOn(isPlaying && hasActiveMedia)
        emitPositionSnapshot()
    }

    override fun onVideoSizeChanged(videoSize: VideoSize) {
        emitPositionSnapshot()
    }

    override fun onTracksChanged(tracks: Tracks) {
        auditAndEnsurePlayableAudioTrack()
        emitTracksPayload()
    }

    override fun onCues(cueGroup: CueGroup) {
        if (!isAttached || !hasActiveMedia) return
        val textDisabled = trackSelector?.parameters?.disabledTrackTypes?.contains(C.TRACK_TYPE_TEXT) == true
        if (textDisabled) {
            emitEvent(mapOf("type" to "cues", "lines" to emptyList<String>()))
            return
        }
        val lines = cueGroup.cues.mapNotNull { cue ->
            cue.text?.toString()?.trim()?.takeIf { it.isNotEmpty() }
        }
        emitEvent(mapOf("type" to "cues", "lines" to lines))
    }

    override fun onPlayerError(error: PlaybackException) {
        mainHandler.removeCallbacks(stallWatchdog)
        Log.e(TAG, "ExoPlayer error (${error.errorCodeName}): ${error.message}", error)
        if (!isAttached || !hasActiveMedia) return

        if (error.errorCode == PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW) {
            try {
                exoPlayer?.seekToDefaultPosition()
                exoPlayer?.prepare()
                exoPlayer?.play()
                return
            } catch (e: Exception) {
                Log.e(TAG, "Behind live window recovery failed: ${e.message}", e)
            }
        }

        if (error.errorCode == PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED &&
            !containerCompatRetried &&
            currentUrl.isNotEmpty()
        ) {
            containerCompatRetried = true
            try {
                val player = exoPlayer
                val lower = currentUrl.lowercase()
                val isAdaptive = lower.contains(".m3u8") || lower.contains(".mpd") || lower.contains(".ism")
                val posMs = if (!currentIsLive && player != null) max(0L, player.currentPosition) else C.TIME_UNSET
                val wasPlaying = player?.playWhenReady ?: true
                currentAudioCompatMode = "pcm"
                trackSelector?.let { ts ->
                    val builder = ts.buildUponParameters()
                    applyAudioCompatParams(builder, "pcm")
                    ts.setParameters(builder.build())
                }
                Log.w(TAG, "Container unsupported — retrying once in compatible PCM/MKV mode for $currentUrl")
                loadCurrentSource(
                    startPositionMs = posMs,
                    autoPlay = wasPlaying,
                    forceMatroskaHint = !isAdaptive
                )
                return
            } catch (e: Exception) {
                Log.e(TAG, "Container compatibility retry failed: ${e.message}", e)
            }
        }

        val transientNetwork = currentIsLive || isTransientPlaybackError(error)
        if (transientNetwork && triggerAutoReconnect(error.message ?: error.errorCodeName)) {
            return
        }

        updateKeepScreenOn(false)
        val detail = error.localizedMessage ?: error.message ?: "Unsupported codec or unreachable stream"
        emitError(error.errorCodeName, "Playback error (${error.errorCodeName}): $detail")
    }

    private fun isTransientPlaybackError(error: PlaybackException): Boolean {
        return when (error.errorCode) {
            PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED,
            PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
            PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE,
            PlaybackException.ERROR_CODE_IO_UNSPECIFIED,
            PlaybackException.ERROR_CODE_TIMEOUT -> true
            else -> false
        }
    }

    private fun triggerAutoReconnect(reason: String): Boolean {
        if (!hasActiveMedia || currentUrl.isEmpty()) return false
        val maxAttempts = if (currentIsLive) MAX_LIVE_RECONNECT_ATTEMPTS else MAX_RECONNECT_ATTEMPTS
        if (reconnectAttempts >= maxAttempts) {
            return false
        }
        reconnectAttempts += 1
        val delayMs = when (reconnectAttempts) {
            1 -> 1_200L
            2 -> 2_500L
            else -> 4_500L
        }
        Log.w(TAG, "Scheduling reconnect #$reconnectAttempts/$MAX_RECONNECT_ATTEMPTS ($reason) in ${delayMs}ms")
        emitEvent(
            mapOf(
                "type" to "reconnecting",
                "attempt" to reconnectAttempts,
                "maxAttempts" to MAX_RECONNECT_ATTEMPTS,
                "reason" to reason
            )
        )
        mainHandler.removeCallbacks(pendingReconnectRunnable)
        mainHandler.postDelayed(pendingReconnectRunnable, delayMs)
        return true
    }

    private fun updateKeepScreenOn(keepOn: Boolean) {
        mainHandler.post {
            val win = activityRef?.get()?.window ?: return@post
            if (keepOn) {
                win.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                win.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    private fun buildStateMap(): Map<String, Any?> {
        val p = exoPlayer
        val width = p?.videoSize?.width ?: 0
        val height = p?.videoSize?.height ?: 0
        val rawDur = p?.duration ?: C.TIME_UNSET
        val durationMs = if (rawDur == C.TIME_UNSET || rawDur < 0L) 0L else rawDur
        return mapOf(
            "textureId" to (surfaceProducer?.id() ?: -1L),
            "url" to currentUrl,
            "isLive" to currentIsLive,
            "isPlaying" to (p?.isPlaying == true),
            "isBuffering" to (p?.playbackState == Player.STATE_BUFFERING),
            "positionMs" to max(0L, p?.currentPosition ?: 0L),
            "bufferedMs" to max(0L, p?.bufferedPosition ?: 0L),
            "durationMs" to durationMs,
            "videoWidth" to width,
            "videoHeight" to height,
            "speed" to (p?.playbackParameters?.speed?.toDouble() ?: 1.0)
        )
    }

    private fun applyAudioCompatParams(
        builder: DefaultTrackSelector.Parameters.Builder,
        mode: String
    ) {
        builder.setAudioOffloadPreferences(
            TrackSelectionParameters.AudioOffloadPreferences.Builder()
                .setAudioOffloadMode(
                    TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED
                )
                .setIsGaplessSupportRequired(false)
                .build()
        )
        when (mode) {
            "stereo_pcm", "software" -> {
                builder
                    .setMaxAudioChannelCount(2)
                    .setAllowAudioMixedChannelCountAdaptiveness(false)
                    .setExceedRendererCapabilitiesIfNecessary(true)
            }
            else -> {
                builder
                    .setMaxAudioChannelCount(Int.MAX_VALUE)
                    .setAllowAudioMixedChannelCountAdaptiveness(true)
                    .setExceedRendererCapabilitiesIfNecessary(true)
            }
        }
    }

    private fun auditAndEnsurePlayableAudioTrack() {
        val player = exoPlayer ?: return
        val selector = trackSelector ?: return
        val tracks = player.currentTracks
        val audioGroups = tracks.groups.mapIndexedNotNull { idx, g ->
            if (g.type == C.TRACK_TYPE_AUDIO) idx to g else null
        }
        if (audioGroups.isEmpty()) return

        var hasSelectedSupported = false
        var firstSupported: Pair<androidx.media3.common.TrackGroup, Int>? = null
        var firstStereoSupported: Pair<androidx.media3.common.TrackGroup, Int>? = null

        val shouldLog = audioTrackAuditSessionId != mediaSessionId
        if (shouldLog) {
            audioTrackAuditSessionId = mediaSessionId
        }

        for ((groupIndex, group) in audioGroups) {
            for (i in 0 until group.length) {
                val fmt = group.getTrackFormat(i)
                val supported = group.isTrackSupported(i)
                val selected = group.isTrackSelected(i)
                if (shouldLog) {
                    Log.i(
                        TAG,
                        "[AudioTrack] g=$groupIndex t=$i mime=${fmt.sampleMimeType} codecs=${fmt.codecs} " +
                            "ch=${fmt.channelCount} hz=${fmt.sampleRate} lang=${fmt.language} " +
                            "supported=$supported selected=$selected mode=$currentAudioCompatMode"
                    )
                }
                if (selected && supported) {
                    hasSelectedSupported = true
                }
                if (supported) {
                    if (firstSupported == null) {
                        firstSupported = group.mediaTrackGroup to i
                    }
                    if (firstStereoSupported == null && fmt.channelCount in 1..2) {
                        firstStereoSupported = group.mediaTrackGroup to i
                    }
                }
            }
        }

        if (!hasSelectedSupported) {
            val pick = if (currentAudioCompatMode == "stereo_pcm" || currentAudioCompatMode == "software") {
                firstStereoSupported ?: firstSupported
            } else {
                firstSupported
            }
            if (pick != null) {
                Log.i(TAG, "[AudioTrack] Auto-selecting first playable audio track index=${pick.second}")
                val builder = selector.buildUponParameters()
                builder.clearOverridesOfType(C.TRACK_TYPE_AUDIO)
                builder.setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false)
                builder.setOverrideForType(TrackSelectionOverride(pick.first, pick.second))
                selector.setParameters(builder.build())
            }
        }
    }

    private fun buildTracksPayload(): Map<String, Any?> {
        val audioList = mutableListOf<Map<String, Any?>>()
        val subList = mutableListOf<Map<String, Any?>>()
        val tracks = exoPlayer?.currentTracks
        tracks?.groups?.forEachIndexed { groupIndex, group ->
            when (group.type) {
                C.TRACK_TYPE_AUDIO -> {
                    for (i in 0 until group.length) {
                        val fmt = group.getTrackFormat(i)
                        audioList.add(
                            mapOf(
                                "groupIndex" to groupIndex,
                                "trackIndex" to i,
                                "id" to "${groupIndex}_$i",
                                "label" to (fmt.label ?: ""),
                                "language" to (fmt.language ?: ""),
                                "codecs" to (fmt.codecs ?: fmt.sampleMimeType ?: ""),
                                "mimeType" to (fmt.sampleMimeType ?: ""),
                                "channelCount" to fmt.channelCount,
                                "bitrate" to fmt.bitrate,
                                "supported" to group.isTrackSupported(i),
                                "selected" to group.isTrackSelected(i)
                            )
                        )
                    }
                }
                C.TRACK_TYPE_TEXT -> {
                    for (i in 0 until group.length) {
                        val fmt = group.getTrackFormat(i)
                        subList.add(
                            mapOf(
                                "groupIndex" to groupIndex,
                                "trackIndex" to i,
                                "id" to "${groupIndex}_$i",
                                "label" to (fmt.label ?: ""),
                                "language" to (fmt.language ?: ""),
                                "mimeType" to (fmt.sampleMimeType ?: ""),
                                "selected" to group.isTrackSelected(i)
                            )
                        )
                    }
                }
            }
        }
        return mapOf("audio" to audioList, "subtitles" to subList)
    }

    private fun emitPositionSnapshot() {
        val payload = HashMap(buildStateMap())
        payload["type"] = "position"
        emitEvent(payload)
    }

    private fun emitStateSnapshot() {
        val payload = HashMap(buildStateMap())
        payload["type"] = "state"
        emitEvent(payload)
    }

    private fun emitTracksPayload() {
        val payload = HashMap(buildTracksPayload())
        payload["type"] = "tracks"
        emitEvent(payload)
    }

    private fun emitError(code: String, message: String) {
        emitEvent(
            mapOf(
                "type" to "error",
                "code" to code,
                "message" to message
            )
        )
    }

    private fun emitEvent(event: Map<String, Any?>) {
        if (!isAttached) return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            if (!isAttached) return
            try {
                eventSink?.success(event)
            } catch (e: Exception) {
                Log.w(TAG, "emitEvent failed: ${e.message}")
            }
        } else {
            mainHandler.post {
                if (!isAttached) return@post
                try {
                    eventSink?.success(event)
                } catch (e: Exception) {
                    Log.w(TAG, "emitEvent failed: ${e.message}")
                }
            }
        }
    }
}
