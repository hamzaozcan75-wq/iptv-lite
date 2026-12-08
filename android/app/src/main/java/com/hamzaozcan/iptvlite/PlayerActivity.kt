package com.hamzaozcan.iptvlite

import androidx.appcompat.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import org.videolan.libvlc.LibVLC
import org.videolan.libvlc.Media
import org.videolan.libvlc.MediaPlayer
import org.videolan.libvlc.util.VLCVideoLayout

/**
 * IPTV playback. ExoPlayer is the first engine; when it cannot open a stream
 * (MKV, AVI, some MPEG-TS feeds) the embedded libVLC engine takes over. Only
 * one engine is ever active and starting IPTV playback pauses YouTube.
 */
class PlayerActivity : AppCompatActivity() {
    private lateinit var url: String
    private var altUrl: String = ""
    private lateinit var title: String
    private lateinit var kind: MediaKind
    private lateinit var mediaKey: String
    private var startMs: Long = 0

    private lateinit var root: FrameLayout
    private lateinit var stage: FrameLayout
    private lateinit var topBar: LinearLayout
    private lateinit var statusView: TextView
    private lateinit var controls: LinearLayout
    private lateinit var seekBar: SeekBar
    private lateinit var playButton: TextView
    private lateinit var timeLabel: TextView
    private lateinit var durationLabel: TextView

    private var playerView: PlayerView? = null
    private var exoPlayer: ExoPlayer? = null
    private var libVlc: LibVLC? = null
    private var vlcPlayer: MediaPlayer? = null
    private var vlcLayout: VLCVideoLayout? = null

    private var usingVlc = false
    private var switchingToVlc = false
    private var triedAltUrl = false
    private var vlcReconnectAttempt = 0
    private var vlcReconnectRunnable: Runnable? = null
    private var didApplyStart = false
    private var isPlaying = false
    private var isSeeking = false
    private var controlsVisible = true
    private var lastSavedAt = 0L

    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null
    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { change ->
        if (change == AudioManager.AUDIOFOCUS_LOSS ||
            change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
        ) {
            runOnUiThread { pausePlayback() }
        }
    }

    private val hideControlsRunnable = Runnable {
        if (isPlaying && !isSeeking) setControlsVisible(false)
    }

    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable {
        override fun run() {
            updateProgress()
            saveProgressIfNeeded()
            handler.postDelayed(this, 1000L)
        }
    }

    private val isLive: Boolean get() = kind == MediaKind.LIVE

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        App.init(this)
        url = intent.getStringExtra("url").orEmpty()
        altUrl = intent.getStringExtra("altUrl").orEmpty()
        title = intent.getStringExtra("title") ?: "Oynatıcı"
        kind = MediaKind.from(intent.getStringExtra("kind"))
        mediaKey = intent.getStringExtra("mediaKey") ?: url
        startMs = intent.getLongExtra("startMs", 0L)
        if (url.isEmpty()) {
            finish()
            return
        }
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        buildUi()
        startExo()
        handler.postDelayed(ticker, 1000L)
    }

    private fun buildUi() {
        root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        stage = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        root.addView(stage, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))

        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(0xB3000000.toInt())
            setPadding(Ui.dp(this@PlayerActivity, 8f), Ui.dp(this@PlayerActivity, 8f),
                Ui.dp(this@PlayerActivity, 12f), Ui.dp(this@PlayerActivity, 8f))
        }
        topBar = top
        stage.setOnClickListener { toggleControlsVisibility() }
        val back = Ui.text(this, "‹", 26f, Ui.text, bold = true).apply {
            gravity = Gravity.CENTER
            setPadding(Ui.dp(this@PlayerActivity, 10f), 0,
                Ui.dp(this@PlayerActivity, 12f), Ui.dp(this@PlayerActivity, 2f))
            setOnClickListener { finish() }
        }
        top.addView(back)
        top.addView(Ui.text(this, title, 14f, Ui.text, bold = true).apply {
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        root.addView(top, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP))

        statusView = Ui.text(this, "Yükleniyor…", 15f, Ui.text).apply {
            gravity = Gravity.CENTER
        }
        stage.addView(statusView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER))

        controls = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xC9000000.toInt())
            setPadding(Ui.dp(this@PlayerActivity, 12f), Ui.dp(this@PlayerActivity, 10f),
                Ui.dp(this@PlayerActivity, 12f), Ui.dp(this@PlayerActivity, 10f))
        }

        val times = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        timeLabel = Ui.text(this, "0:00", 12f, Ui.textSecondary)
        durationLabel = Ui.text(this, if (isLive) "CANLI" else "0:00", 12f,
            if (isLive) Ui.live else Ui.textSecondary).apply {
            gravity = Gravity.END
        }
        times.addView(timeLabel, LinearLayout.LayoutParams(0,
            ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        times.addView(durationLabel)
        controls.addView(times)

        seekBar = SeekBar(this).apply {
            max = 1000
            progress = 0
            visibility = if (isLive) View.GONE else View.VISIBLE
        }
        seekBar.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar?, progress: Int, fromUser: Boolean) {
                if (fromUser) {
                    timeLabel.text = format(progress.toLong())
                }
            }
            override fun onStartTrackingTouch(bar: SeekBar?) {
                isSeeking = true
            }
            override fun onStopTrackingTouch(bar: SeekBar?) {
                isSeeking = false
                seekTo(bar?.progress?.toLong() ?: 0L)
            }
        })
        controls.addView(seekBar, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))

        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        playButton = Ui.button(this, "❚❚", small = true).apply {
            setOnClickListener { togglePlay() }
        }
        row.addView(playButton, LinearLayout.LayoutParams(
            Ui.dp(this@PlayerActivity, 54f), ViewGroup.LayoutParams.WRAP_CONTENT))
        val rewind = Ui.button(this, "-10 sn", small = true).apply {
            setOnClickListener { seekBy(-10_000L) }
        }
        row.addView(rewind, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = Ui.dp(this@PlayerActivity, 6f)
        })
        val forward = Ui.button(this, "+10 sn", small = true).apply {
            setOnClickListener { seekBy(10_000L) }
        }
        row.addView(forward, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = Ui.dp(this@PlayerActivity, 6f)
        })
        val tracksButton = Ui.button(this, "Ses / Altyazı", small = true).apply {
            setOnClickListener { showTracks() }
        }
        row.addView(tracksButton, LinearLayout.LayoutParams(0,
            ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = Ui.dp(this@PlayerActivity, 6f)
        })
        val rotate = Ui.button(this, "Döndür", small = true).apply {
            setOnClickListener { toggleOrientation() }
        }
        row.addView(rotate, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = Ui.dp(this@PlayerActivity, 6f)
        })
        controls.addView(row, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(this@PlayerActivity, 8f)
        })
        if (isLive) seekBar.visibility = View.GONE

        root.addView(controls, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM))
        setContentView(root)
        scheduleHideControls()
    }

    private fun toggleControlsVisibility() {
        setControlsVisible(!controlsVisible)
    }

    private fun setControlsVisible(visible: Boolean) {
        controlsVisible = visible
        val vis = if (visible) View.VISIBLE else View.GONE
        topBar.visibility = vis
        controls.visibility = vis
        handler.removeCallbacks(hideControlsRunnable)
        if (visible && isPlaying) {
            scheduleHideControls()
        }
    }

    private fun scheduleHideControls() {
        handler.removeCallbacks(hideControlsRunnable)
        if (isPlaying && !isSeeking) {
            handler.postDelayed(hideControlsRunnable, 4_000L)
        }
    }

    @Suppress("DEPRECATION")
    private fun requestVlcAudioFocus() {
        val am = audioManager ?: (getSystemService(Context.AUDIO_SERVICE) as? AudioManager)
            ?.also { audioManager = it } ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setOnAudioFocusChangeListener(audioFocusListener)
                .build()
            focusRequest = req
            am.requestAudioFocus(req)
        } else {
            am.requestAudioFocus(audioFocusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
    }

    @Suppress("DEPRECATION")
    private fun abandonVlcAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            am.abandonAudioFocus(audioFocusListener)
        }
    }

    // ------------------------------------------------------------- ExoPlayer

    private fun startExo() {
        usingVlc = false
        switchingToVlc = false
        statusView.visibility = View.VISIBLE
        statusView.text = "Yükleniyor…"

        val dataSource = DefaultHttpDataSource.Factory()
            .setUserAgent("IPTVLite/1.0")
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(20_000)
            .setReadTimeoutMs(20_000)

        val player = ExoPlayer.Builder(this).build()
        player.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build(),
            true)

        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_READY) {
                    statusView.visibility = View.GONE
                    if (!didApplyStart && !isLive && startMs > 0) {
                        didApplyStart = true
                        player.seekTo(startMs)
                    }
                    updateProgress()
                }
                if (state == Player.STATE_ENDED) {
                    saveProgress(force = true)
                    finish()
                }
            }

            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing
                updatePlayButton()
                if (playing) PlaybackBus.iptvStarted()
            }

            override fun onPlayerError(error: PlaybackException) {
                if (!switchingToVlc) startVlc()
            }

            override fun onTracksChanged(tracks: Tracks) {}
        })

        val source = DefaultMediaSourceFactory(dataSource)
            .createMediaSource(MediaItem.fromUri(url))
        player.setMediaSource(source)
        player.prepare()
        player.playWhenReady = true
        exoPlayer = player

        val view = PlayerView(this).apply {
            useController = false
            this.player = player
        }
        playerView = view
        stage.addView(view, 0, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
    }

    private fun releaseExo() {
        playerView?.player = null
        playerView?.let { stage.removeView(it) }
        playerView = null
        exoPlayer?.release()
        exoPlayer = null
    }

    // ------------------------------------------------------------------ VLC

    private fun startVlc() {
        if (usingVlc) return
        switchingToVlc = true
        releaseExo()
        usingVlc = true
        startedVlcPlayback(url)
    }

    private fun startedVlcPlayback(streamUrl: String) {
        statusView.visibility = View.VISIBLE
        statusView.text = "Dahili oynatıcıya geçiliyor…"

        if (libVlc == null) {
            val options = arrayListOf(
                "--network-caching=1500",
                "--no-drop-late-frames",
                "--no-skip-frames"
            )
            libVlc = LibVLC(this, options)
        }
        val player = MediaPlayer(libVlc!!)
        vlcPlayer = player

        val layout = VLCVideoLayout(this)
        vlcLayout = layout
        stage.addView(layout, 0, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        player.attachViews(layout, null, true, false)

        player.setEventListener { event ->
            when (event.type) {
                MediaPlayer.Event.Playing -> runOnUiThread {
                    switchingToVlc = false
                    vlcReconnectAttempt = 0
                    if (!isLive && startMs > 0 && !didApplyStart) {
                        player.setTime(startMs)
                        didApplyStart = true
                    }
                    statusView.visibility = View.GONE
                    isPlaying = true
                    updatePlayButton()
                    updateProgress()
                    scheduleHideControls()
                    PlaybackBus.iptvStarted()
                }
                MediaPlayer.Event.Paused -> runOnUiThread {
                    isPlaying = false
                    updatePlayButton()
                    setControlsVisible(true)
                }
                MediaPlayer.Event.EndReached -> runOnUiThread {
                    if (isLive && vlcReconnectAttempt < 3) {
                        scheduleVlcReconnect(streamUrl)
                    } else {
                        saveProgress(force = true)
                        finish()
                    }
                }
                MediaPlayer.Event.EncounteredError -> runOnUiThread {
                    if (!triedAltUrl && altUrl.isNotEmpty()) {
                        triedAltUrl = true
                        player.stop()
                        startAlternativeVlc(altUrl)
                    } else if (isLive && vlcReconnectAttempt < 3) {
                        scheduleVlcReconnect(streamUrl)
                    } else {
                        switchingToVlc = false
                        statusView.visibility = View.VISIBLE
                        statusView.text = "Yayın açılamadı."
                        setControlsVisible(true)
                    }
                }
                MediaPlayer.Event.TimeChanged, MediaPlayer.Event.LengthChanged ->
                    runOnUiThread { updateProgress() }
            }
        }

        requestVlcAudioFocus()
        val media = Media(libVlc, Uri.parse(streamUrl)).apply {
            setHWDecoderEnabled(true, false)
            addOption(":network-caching=1500")
        }
        player.setMedia(media)
        media.release()
        player.play()
    }

    private fun scheduleVlcReconnect(streamUrl: String) {
        if (vlcReconnectRunnable != null || isFinishing || isDestroyed) return
        vlcReconnectAttempt += 1
        val delayMs = (1000L shl vlcReconnectAttempt).coerceAtMost(8_000L)
        statusView.visibility = View.VISIBLE
        statusView.text = "Bağlantı kesildi, yeniden deneniyor ($vlcReconnectAttempt/3)…"
        val runnable = Runnable {
            vlcReconnectRunnable = null
            if (!isFinishing && !isDestroyed && usingVlc) {
                startAlternativeVlc(streamUrl)
            }
        }
        vlcReconnectRunnable = runnable
        handler.postDelayed(runnable, delayMs)
    }

    private fun startAlternativeVlc(nextUrl: String) {
        val old = vlcPlayer
        old?.setEventListener(null)
        old?.stop()
        old?.detachViews()
        old?.release()
        vlcPlayer = null
        vlcLayout?.let { stage.removeView(it) }
        vlcLayout = null
        startedVlcPlayback(nextUrl)
    }

    private fun releaseVlc() {
        vlcReconnectRunnable?.let { handler.removeCallbacks(it) }
        vlcReconnectRunnable = null
        abandonVlcAudioFocus()
        vlcPlayer?.setEventListener(null)
        vlcPlayer?.stop()
        vlcPlayer?.detachViews()
        vlcPlayer?.release()
        vlcPlayer = null
        vlcLayout?.let { stage.removeView(it) }
        vlcLayout = null
        libVlc?.release()
        libVlc = null
    }

    // ------------------------------------------------------------- controls

    private fun togglePlay() {
        if (usingVlc) {
            val player = vlcPlayer ?: return
            if (player.isPlaying) player.pause() else player.play()
        } else {
            val player = exoPlayer ?: return
            if (player.isPlaying) player.pause() else player.play()
        }
        updatePlayButton()
    }

    private fun pausePlayback() {
        if (usingVlc) {
            vlcPlayer?.pause()
        } else {
            exoPlayer?.pause()
        }
        isPlaying = false
        updatePlayButton()
    }

    private fun seekBy(deltaMs: Long) {
        val duration = currentDuration()
        var target = currentPosition() + deltaMs
        if (target < 0) target = 0
        if (duration > 0 && target > duration) target = duration
        seekTo(target)
    }

    private fun seekTo(positionMs: Long) {
        if (usingVlc) {
            vlcPlayer?.setTime(positionMs)
        } else {
            exoPlayer?.seekTo(positionMs)
        }
        timeLabel.text = format(positionMs)
    }

    private fun updatePlayButton() {
        playButton.text = if (isPlaying) "❚❚" else "▶"
    }

    private fun currentPosition(): Long {
        return if (usingVlc) {
            vlcPlayer?.time?.coerceAtLeast(0L) ?: 0L
        } else {
            exoPlayer?.currentPosition?.coerceAtLeast(0L) ?: 0L
        }
    }

    private fun currentDuration(): Long {
        return if (usingVlc) {
            vlcPlayer?.length?.coerceAtLeast(0L) ?: 0L
        } else {
            val value = exoPlayer?.duration ?: 0L
            if (value == C.TIME_UNSET) 0L else value.coerceAtLeast(0L)
        }
    }

    private fun updateProgress() {
        if (isLive) {
            timeLabel.text = "CANLI"
            durationLabel.text = if (usingVlc) "VLC" else "ExoPlayer"
            return
        }
        val position = currentPosition()
        val duration = currentDuration()
        if (!isSeeking && duration > 0) {
            seekBar.max = duration.toInt().coerceAtLeast(1)
            seekBar.progress = position.toInt().coerceIn(0, seekBar.max)
        }
        timeLabel.text = format(position)
        durationLabel.text = format(duration)
        isPlaying = if (usingVlc) vlcPlayer?.isPlaying == true
        else exoPlayer?.isPlaying == true
        updatePlayButton()
    }

    private fun saveProgressIfNeeded() {
        if (isLive) return
        val now = System.currentTimeMillis()
        if (now - lastSavedAt < 5_000L) return
        lastSavedAt = now
        saveProgress(force = false)
    }

    private fun saveProgress(force: Boolean) {
        if (isLive) return
        val position = currentPosition()
        val duration = currentDuration()
        if (duration <= 0) return
        if (!force && position < 15_000) return
        App.store.saveResume(mediaKey, title, url, kind, position, duration)
    }

    private fun toggleOrientation() {
        requestedOrientation =
            if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE) {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            } else {
                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            }
    }

    // --------------------------------------------------------------- tracks

    private fun showTracks() {
        if (usingVlc) showVlcTracks() else showExoTracks()
    }

    private fun showExoTracks() {
        val player = exoPlayer ?: return
        val groups = player.currentTracks.groups.filter {
            it.type == C.TRACK_TYPE_AUDIO || it.type == C.TRACK_TYPE_TEXT
        }
        if (groups.isEmpty()) {
            Ui.toast(this, "Ses veya altyazı parçası henüz hazır değil.")
            return
        }
        val labels = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()
        for (group in groups) {
            for (index in 0 until group.length) {
                val format = group.getTrackFormat(index)
                val language = format.language.orEmpty()
                val prefix = if (group.type == C.TRACK_TYPE_AUDIO) "Ses" else "Altyazı"
                val selected = group.isTrackSelected(index)
                val label = "$prefix · " +
                    (if (language.isNotEmpty()) language else "Parça ${index + 1}")
                labels.add((if (selected) "✓ " else "") + label)
                actions.add {
                    player.trackSelectionParameters = player.trackSelectionParameters
                        .buildUpon()
                        .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, index))
                        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                        .build()
                }
            }
        }
        val hasText = groups.any { it.type == C.TRACK_TYPE_TEXT }
        if (hasText) {
            labels.add("Altyazıyı kapat")
            actions.add {
                player.trackSelectionParameters = player.trackSelectionParameters
                    .buildUpon()
                    .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                    .build()
            }
        }
        showChoiceDialog("Ses / Altyazı", labels, actions)
    }

    private fun showVlcTracks() {
        val player = vlcPlayer ?: return
        val audioTracks = runCatching { player.audioTracks }.getOrNull()
            ?: emptyArray()
        if (audioTracks.isEmpty()) {
            Ui.toast(this, "Ses parçası bulunamadı.")
            return
        }
        val labels = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()
        val current = runCatching { player.audioTrack }.getOrDefault(-1)
        audioTracks.forEach { track ->
            val name = track.name ?: "Ses ${track.id}"
            labels.add((if (track.id == current) "✓ " else "") + name)
            actions.add { player.setAudioTrack(track.id) }
        }
        val subtitles = runCatching { player.spuTracks }.getOrNull() ?: emptyArray()
        if (subtitles.isNotEmpty()) {
            val currentSpu = runCatching { player.spuTrack }.getOrDefault(-1)
            subtitles.forEach { track ->
                labels.add((if (track.id == currentSpu) "✓ " else "") +
                    ("Altyazı · " + (track.name ?: "Parça ${track.id}")))
                actions.add { runCatching { player.setSpuTrack(track.id) } }
            }
            labels.add("Altyazıyı kapat")
            actions.add { runCatching { player.setSpuTrack(-1) } }
        }
        showChoiceDialog("Ses / Altyazı", labels, actions)
    }

    private fun showChoiceDialog(titleText: String, labels: List<String>,
                                 actions: List<() -> Unit>) {
        AlertDialog.Builder(this)
            .setTitle(titleText)
            .setItems(labels.toTypedArray()) { _, which ->
                actions.getOrNull(which)?.invoke()
            }
            .setNegativeButton("Kapat", null)
            .show()
    }

    // -------------------------------------------------------------- lifecycle

    override fun onResume() {
        super.onResume()
        PlaybackBus.pauseIptv = { runOnUiThread { pausePlayback() } }
    }

    override fun onPause() {
        super.onPause()
        saveProgress(force = true)
        pausePlayback()
    }

    override fun onDestroy() {
        super.onDestroy()
        if (PlaybackBus.pauseIptv != null) PlaybackBus.pauseIptv = null
        handler.removeCallbacksAndMessages(null)
        saveProgress(force = true)
        releaseExo()
        releaseVlc()
    }

    private fun format(ms: Long): String {
        val total = (ms / 1000L).coerceAtLeast(0L)
        val hours = total / 3600
        val minutes = (total % 3600) / 60
        val seconds = total % 60
        return if (hours > 0) {
            String.format("%d:%02d:%02d", hours, minutes, seconds)
        } else {
            String.format("%d:%02d", minutes, seconds)
        }
    }
}

