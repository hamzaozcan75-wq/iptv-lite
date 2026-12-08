package com.hamzaozcan.iptvlite

import android.app.AlertDialog
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color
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
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.ui.PlayerView
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Native YouTube player used when the web player cannot expose the dubbed
 * audio tracks. Two ExoPlayer instances run side by side: a muted video player
 * and an audio player following the selected language. Their positions are
 * kept in sync and playback continues in the background.
 */
class YouTubeNativeActivity : AppCompatActivity() {

    private lateinit var videoId: String
    private lateinit var title: String
    private var trackId: String = ""
    private var startMs: Long = 0L

    private var info: YTStreamInfo? = null
    private var currentTrack: YTAudioTrack? = null

    private var videoPlayer: ExoPlayer? = null
    private var audioPlayer: ExoPlayer? = null
    private var playerView: PlayerView? = null

    private lateinit var statusView: TextView
    private lateinit var controls: LinearLayout
    private lateinit var seekBar: SeekBar
    private lateinit var playButton: TextView
    private lateinit var timeLabel: TextView
    private lateinit var durationLabel: TextView
    private lateinit var audioButton: TextView

    private var isPlaying = false
    private var isSeeking = false
    private var applyingTrack = false

    private val executor = Executors.newSingleThreadExecutor()
    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable {
        override fun run() {
            syncAndUpdate()
            handler.postDelayed(this, 500L)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        App.init(this)
        videoId = intent.getStringExtra("videoId").orEmpty()
        trackId = intent.getStringExtra("trackId").orEmpty()
        startMs = intent.getLongExtra("startMs", 0L)
        title = intent.getStringExtra("title").orEmpty().ifBlank { "YouTube" }
        if (videoId.isEmpty()) {
            finish()
            return
        }
        buildUi()
        load()
        handler.postDelayed(ticker, 500L)
    }

    private fun buildUi() {
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }

        playerView = PlayerView(this).apply {
            useController = false
            setBackgroundColor(Color.BLACK)
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        root.addView(playerView)

        statusView = Ui.text(this, "YouTube akışı hazırlanıyor…", 15f, Ui.text).apply {
            gravity = Gravity.CENTER
        }
        root.addView(statusView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER))

        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(0xB3000000.toInt())
            setPadding(Ui.dp(this@YouTubeNativeActivity, 8f),
                Ui.dp(this@YouTubeNativeActivity, 8f),
                Ui.dp(this@YouTubeNativeActivity, 10f),
                Ui.dp(this@YouTubeNativeActivity, 8f))
        }
        val back = Ui.text(this, "‹", 26f, Ui.text, bold = true).apply {
            gravity = Gravity.CENTER
            setPadding(Ui.dp(this@YouTubeNativeActivity, 10f), 0,
                Ui.dp(this@YouTubeNativeActivity, 12f), Ui.dp(this@YouTubeNativeActivity, 2f))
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

        controls = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xC9000000.toInt())
            setPadding(Ui.dp(this@YouTubeNativeActivity, 12f),
                Ui.dp(this@YouTubeNativeActivity, 10f),
                Ui.dp(this@YouTubeNativeActivity, 12f),
                Ui.dp(this@YouTubeNativeActivity, 10f))
        }

        val times = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        timeLabel = Ui.text(this, "0:00", 12f, Ui.textSecondary)
        durationLabel = Ui.text(this, "0:00", 12f, Ui.textSecondary).apply {
            gravity = Gravity.END
        }
        times.addView(timeLabel, LinearLayout.LayoutParams(0,
            ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        times.addView(durationLabel)
        controls.addView(times)

        seekBar = SeekBar(this).apply {
            max = 1000
            progress = 0
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar?, progress: Int,
                                               fromUser: Boolean) {
                    if (fromUser) timeLabel.text = format(progress.toLong())
                }
                override fun onStartTrackingTouch(bar: SeekBar?) { isSeeking = true }
                override fun onStopTrackingTouch(bar: SeekBar?) {
                    isSeeking = false
                    seekTo(bar?.progress?.toLong() ?: 0L)
                }
            })
        }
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
            Ui.dp(this@YouTubeNativeActivity, 54f),
            ViewGroup.LayoutParams.WRAP_CONTENT))
        row.addView(Ui.button(this, "-10 sn", small = true).apply {
            setOnClickListener { seekBy(-10_000L) }
        }, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = Ui.dp(this@YouTubeNativeActivity, 6f)
        })
        row.addView(Ui.button(this, "+10 sn", small = true).apply {
            setOnClickListener { seekBy(10_000L) }
        }, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = Ui.dp(this@YouTubeNativeActivity, 6f)
        })
        audioButton = Ui.button(this, "Ses", small = true).apply {
            setOnClickListener { showAudioTracks() }
        }
        row.addView(audioButton, LinearLayout.LayoutParams(0,
            ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = Ui.dp(this@YouTubeNativeActivity, 6f)
        })
        row.addView(Ui.button(this, "Döndür", small = true).apply {
            setOnClickListener { toggleOrientation() }
        }, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = Ui.dp(this@YouTubeNativeActivity, 6f)
        })
        controls.addView(row, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(this@YouTubeNativeActivity, 8f)
        })

        root.addView(controls, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM))
        setContentView(root)
    }

    // -------------------------------------------------------------- loading

    private fun load() {
        executor.execute {
            var loaded: YTStreamInfo? = null
            var error: String? = null
            try {
                loaded = YouTubeStreamService.load(videoId)
            } catch (e: Exception) {
                error = e.message ?: "Akış çözümlenemedi."
            }
            val result = loaded
            val failure = error
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                if (result == null) {
                    statusView.text = "Açılamadı: ${failure ?: "Bilinmeyen hata"}"
                    Ui.toast(this, "YouTube akışı açılamadı.")
                    return@runOnUiThread
                }
                info = result
                val track = result.audioTracks.firstOrNull { it.id == trackId }
                    ?: result.audioTracks.firstOrNull { it.isDefault }
                    ?: result.audioTracks.first()
                currentTrack = track
                startPlayback(result, track)
            }
        }
    }

    private fun dataSource() = DefaultHttpDataSource.Factory()
        .setUserAgent("com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)")
        .setAllowCrossProtocolRedirects(true)
        .setConnectTimeoutMs(20_000)
        .setReadTimeoutMs(20_000)

    private fun buildVideoPlayer(info: YTStreamInfo): ExoPlayer {
        val player = ExoPlayer.Builder(this).build()
        player.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build(),
            false)
        player.volume = 0f
        player.setWakeMode(C.WAKE_MODE_NETWORK)
        player.setMediaSource(
            ProgressiveMediaSource.Factory(dataSource())
                .createMediaSource(MediaItem.fromUri(info.videoUrl)))
        player.prepare()
        return player
    }

    private fun buildAudioPlayer(track: YTAudioTrack): ExoPlayer {
        val player = ExoPlayer.Builder(this).build()
        player.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build(),
            true)
        player.setWakeMode(C.WAKE_MODE_NETWORK)
        player.setMediaSource(
            ProgressiveMediaSource.Factory(dataSource())
                .createMediaSource(MediaItem.fromUri(track.url)))
        player.prepare()
        return player
    }

    private fun startPlayback(info: YTStreamInfo, track: YTAudioTrack) {
        statusView.visibility = View.VISIBLE
        statusView.text = "Yükleniyor…"

        val video = buildVideoPlayer(info)
        val audio = buildAudioPlayer(track)
        videoPlayer = video
        audioPlayer = audio
        playerView?.player = video

        if (startMs > 0) {
            video.seekTo(startMs)
            audio.seekTo(startMs)
        }

        video.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_READY || state == Player.STATE_BUFFERING) {
                    onReadyState()
                }
                if (state == Player.STATE_ENDED && !applyingTrack) {
                    finish()
                }
            }

            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing || audioPlayer?.isPlaying == true
                updatePlayButton()
                if (playing) PlaybackBus.youtubeStarted()
            }

            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                // A single expired URL should not kill the whole screen; the
                // audio player usually survives and the user can reopen it.
                statusView.visibility = View.VISIBLE
                statusView.text = "Görüntü akışı okunamadı, ses devam ediyor."
            }
        })
        audio.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing || videoPlayer?.isPlaying == true
                updatePlayButton()
                if (playing) PlaybackBus.youtubeStarted()
            }

            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                statusView.visibility = View.VISIBLE
                statusView.text = "Ses akışı okunamadı."
            }
        })

        if (startMs > 0) {
            // Seeking before preparation is ignored by some extractors, so the
            // start position is applied again once both players are ready.
            video.seekTo(startMs)
            audio.seekTo(startMs)
        }
        video.playWhenReady = true
        audio.playWhenReady = true
        isPlaying = true
        updatePlayButton()
    }

    private fun onReadyState() {
        if (statusView.visibility == View.VISIBLE &&
            statusView.text == "Yükleniyor…") {
            statusView.visibility = View.GONE
        }
        if (!didApplyStart && startMs > 0) {
            didApplyStart = true
            videoPlayer?.seekTo(startMs)
            audioPlayer?.seekTo(startMs)
        }
        updateProgress()
    }

    private var didApplyStart = false

    // --------------------------------------------------------------- controls

    private fun togglePlay() {
        val video = videoPlayer ?: return
        val audio = audioPlayer ?: return
        if (video.isPlaying || audio.isPlaying) {
            video.pause()
            audio.pause()
            isPlaying = false
        } else {
            video.play()
            audio.play()
            isPlaying = true
            PlaybackBus.youtubeStarted()
        }
        updatePlayButton()
    }

    private fun pausePlayback() {
        videoPlayer?.pause()
        audioPlayer?.pause()
        isPlaying = false
        updatePlayButton()
    }

    private fun seekTo(positionMs: Long) {
        val target = positionMs.coerceAtLeast(0L)
        videoPlayer?.seekTo(target)
        audioPlayer?.seekTo(target)
        timeLabel.text = format(target)
    }

    private fun seekBy(deltaMs: Long) {
        val duration = info?.durationMs ?: 0L
        var target = currentPosition() + deltaMs
        if (target < 0) target = 0
        if (duration > 0 && target > duration) target = duration
        seekTo(target)
    }

    private fun currentPosition(): Long {
        val video = videoPlayer ?: return 0L
        val audio = audioPlayer
        val videoPos = video.currentPosition.coerceAtLeast(0L)
        if (audio == null) return videoPos
        val audioPos = audio.currentPosition.coerceAtLeast(0L)
        return if (video.playbackState == Player.STATE_READY) videoPos else audioPos
    }

    private fun updatePlayButton() {
        playButton.text = if (isPlaying) "❚❚" else "▶"
    }

    private fun syncAndUpdate() {
        val video = videoPlayer ?: return
        val audio = audioPlayer ?: return
        if (!applyingTrack &&
            video.playbackState == Player.STATE_READY &&
            audio.playbackState == Player.STATE_READY) {
            val videoPos = video.currentPosition
            val audioPos = audio.currentPosition
            if (abs(videoPos - audioPos) > 600L) {
                if (videoPos > audioPos) audio.seekTo(videoPos)
                else video.seekTo(audioPos)
            }
        }
        updateProgress()
    }

    private fun updateProgress() {
        val duration = info?.durationMs ?: 0L
        if (duration > 0) {
            durationLabel.text = format(duration)
            seekBar.max = duration.toInt().coerceAtLeast(1)
            val position = currentPosition()
            if (!isSeeking) {
                seekBar.progress = position.toInt().coerceIn(0, seekBar.max)
                timeLabel.text = format(position)
            }
        }
    }

    private fun showAudioTracks() {
        val loaded = info ?: return
        val current = currentTrack
        val labels = loaded.audioTracks.map { track ->
            (if (track.id == current?.id) "✓ " else "") + track.name
        }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle("Ses")
            .setItems(labels) { _, which ->
                val track = loaded.audioTracks.getOrNull(which) ?: return@setItems
                switchTrack(track)
            }
            .setNegativeButton("Kapat", null)
            .show()
    }

    private fun switchTrack(track: YTAudioTrack) {
        val loaded = info ?: return
        val video = videoPlayer ?: return
        val position = video.currentPosition.coerceAtLeast(0L)
        val wasPlaying = video.isPlaying || audioPlayer?.isPlaying == true
        val old = audioPlayer
        applyingTrack = true
        old?.release()
        audioPlayer = null

        val audio = buildAudioPlayer(track)
        audioPlayer = audio
        audio.seekTo(position)
        audio.playWhenReady = wasPlaying
        audio.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing || videoPlayer?.isPlaying == true
                updatePlayButton()
                if (playing) PlaybackBus.youtubeStarted()
            }
        })
        currentTrack = track
        applyingTrack = false
        if (wasPlaying) PlaybackBus.youtubeStarted()
        Ui.toast(this, "Ses: ${track.name}")
    }

    private fun toggleOrientation() {
        requestedOrientation =
            if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE) {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            } else {
                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            }
    }

    // -------------------------------------------------------------- lifecycle

    override fun onResume() {
        super.onResume()
        PlaybackBus.pauseYoutubeNative = { runOnUiThread { pausePlayback() } }
    }

    override fun onPause() {
        // Audio keeps playing in the background; only IPTV starts pause it.
        super.onPause()
    }

    override fun onDestroy() {
        super.onDestroy()
        if (PlaybackBus.pauseYoutubeNative != null) PlaybackBus.pauseYoutubeNative = null
        handler.removeCallbacksAndMessages(null)
        executor.shutdownNow()
        playerView?.player = null
        videoPlayer?.release()
        videoPlayer = null
        audioPlayer?.release()
        audioPlayer = null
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
