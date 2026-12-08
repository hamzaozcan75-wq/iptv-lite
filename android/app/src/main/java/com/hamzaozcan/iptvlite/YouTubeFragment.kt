package com.hamzaozcan.iptvlite

import android.annotation.SuppressLint
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.fragment.app.Fragment
import org.json.JSONObject
import java.util.concurrent.Executors

/**
 * YouTube tab. The mobile web player is used for normal playback; its own
 * audio-track API drives the "Ses" menu. When the WebView reports only one
 * track and Media Source Extensions are unavailable (old WebView builds), the
 * native Innertube resolver takes over and opens the two-stream player so the
 * dubbed languages can still be selected.
 */
class YouTubeFragment : Fragment() {

    private lateinit var webView: WebView
    private lateinit var audioPill: TextView
    private var lastUrl: String? = null
    private var fetchingNative = false
    private val executor = Executors.newSingleThreadExecutor()
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null
    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { change ->
        if (change == AudioManager.AUDIOFOCUS_LOSS ||
            change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
        ) {
            activity?.runOnUiThread { pausePlayback() }
        }
    }

    private val bridgeScript = """
    (function(){
      if (window.__iptvPlaybackBridge) { return; }
      window.__iptvPlaybackBridge = true;
      window.__iptvUserPaused = false;
      window.__iptvUserMuted = false;
      function isMainMedia(el){
        try {
          if (!el || (el.tagName !== 'VIDEO' && el.tagName !== 'AUDIO')) { return false; }
          return el.offsetWidth > 200;
        } catch (e) { return false; }
      }
      document.addEventListener('play', function(e){
        if (!isMainMedia(e.target)) { return; }
        window.__iptvUserPaused = false;
        if (!window.__iptvUserMuted) {
          try {
            if (e.target.muted) { e.target.muted = false; }
            if (e.target.volume < 0.05) { e.target.volume = 1; }
          } catch (err) {}
        }
        try { window.IPTVNative && window.IPTVNative.onPlay(); } catch (e) {}
      }, true);
      document.addEventListener('pause', function(e){
        if (!isMainMedia(e.target)) { return; }
        if (!document.hidden) { window.__iptvUserPaused = true; }
      }, true);
      document.addEventListener('volumechange', function(e){
        if (!isMainMedia(e.target)) { return; }
        window.__iptvUserMuted = !!e.target.muted;
      }, true);
      window.__iptvResumePlayback = function(){
        if (window.__iptvUserPaused) { return; }
        var best = null;
        var list = document.querySelectorAll('video');
        for (var i = 0; i < list.length; i++) {
          var v = list[i];
          if (!best || v.offsetWidth > best.offsetWidth) { best = v; }
        }
        if (!best || !best.paused) { return; }
        var result = best.play();
        if (result && result.catch) { result.catch(function(){}); }
      };
      window.__iptvPauseAll = function(){
        window.__iptvUserPaused = true;
        var list = document.querySelectorAll('video,audio');
        for (var i = 0; i < list.length; i++) {
          try { list[i].pause(); } catch (e) {}
        }
      };
      document.addEventListener('visibilitychange', function(){
        if (!document.hidden) { return; }
        setTimeout(window.__iptvResumePlayback, 250);
      });
    })();
    """

    private val playerLookupScript = """
      function findPlayer(){
        var direct = [document.getElementById('movie_player'),
                      document.querySelector('.html5-video-player')];
        for (var i = 0; i < direct.length; i++) {
          var c = direct[i];
          if (c && typeof c.getAvailableAudioTracks === 'function') { return c; }
        }
        var hosts = [document.querySelector('ytd-player'),
                     document.querySelector('ytm-player')];
        for (var j = 0; j < hosts.length; j++) {
          var h = hosts[j];
          if (!h) { continue; }
          var p = null;
          try {
            p = (typeof h.getPlayer === 'function') ? h.getPlayer() : (h.player_ || null);
          } catch (e) {}
          if (p && typeof p.getAvailableAudioTracks === 'function') { return p; }
        }
        return null;
      }
      function audioTrackName(t){
        var name = '';
        try { name = t.displayName || t.name || ''; } catch (e) {}
        if (!name) {
          try {
            var info = t.getLanguageInfo();
            if (info && info.name) { name = info.name; }
          } catch (e) {}
        }
        if (!name) { try { name = t.languageCode || t.language || ''; } catch (e) {} }
        return name;
      }
    """

    private val audioTracksScript = """
    (function(){
      $playerLookupScript
      try {
        var p = findPlayer();
        var v = document.querySelector('video');
        var muted = v ? !!v.muted : false;
        var playing = v ? !v.paused : false;
        var mse = false, mseVideo = false, mseAudio = false;
        try {
          mse = (typeof MediaSource !== 'undefined');
          if (mse && MediaSource.isTypeSupported) {
            mseAudio = MediaSource.isTypeSupported('audio/mp4; codecs="mp4a.40.2"');
            mseVideo = MediaSource.isTypeSupported('video/mp4; codecs="avc1.42E01E"');
          }
        } catch (e) {}
        if (p) {
          var tracks = p.getAvailableAudioTracks() || [];
          var current = null;
          try { current = p.getAudioTrack(); } catch (e) {}
          var out = [];
          for (var i = 0; i < tracks.length; i++) {
            var selected = false;
            try {
              selected = !!(current && (current === tracks[i] ||
                         (current.id != null && current.id === tracks[i].id)));
            } catch (e) {}
            out.push({index: i, name: audioTrackName(tracks[i]) || ('Ses ' + (i + 1)),
                      selected: selected});
          }
          return JSON.stringify({mode: 'player', tracks: out, muted: muted, playing: playing,
                                 mse: mse, mseVideo: mseVideo, mseAudio: mseAudio});
        }
        if (v && v.audioTracks && v.audioTracks.length) {
          var native = [];
          for (var j = 0; j < v.audioTracks.length; j++) {
            var t = v.audioTracks[j];
            native.push({index: j, name: t.label || t.language || ('Ses ' + (j + 1)),
                         selected: !!t.enabled});
          }
          return JSON.stringify({mode: 'native', tracks: native, muted: muted, playing: playing,
                                 mse: mse, mseVideo: mseVideo, mseAudio: mseAudio});
        }
        return JSON.stringify({mode: 'none', tracks: [], muted: muted, playing: playing,
                               mse: mse, mseVideo: mseVideo, mseAudio: mseAudio});
      } catch (e) {
        return JSON.stringify({mode: 'error', tracks: [], reason: String(e), mse: false,
                               mseVideo: false, mseAudio: false});
      }
    })();
    """

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreateView(inflater: android.view.LayoutInflater,
                              container: ViewGroup?,
                              savedInstanceState: Bundle?): View {
        val context = requireContext()
        val root = FrameLayout(context).apply {
            setBackgroundColor(Color.BLACK)
        }

        webView = WebView(context).apply {
            setBackgroundColor(Color.BLACK)
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                databaseEnabled = true
                mediaPlaybackRequiresUserGesture = false
                loadWithOverviewMode = true
                useWideViewPort = true
                builtInZoomControls = false
                displayZoomControls = false
                cacheMode = WebSettings.LOAD_DEFAULT
                userAgentString = WebSettings.getDefaultUserAgent(context)
            }
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    if (!url.isNullOrEmpty()) lastUrl = url
                    injectBridge()
                }

                override fun doUpdateVisitedHistory(view: WebView?, url: String?,
                                                    isReload: Boolean) {
                    super.doUpdateVisitedHistory(view, url, isReload)
                    injectBridge()
                }

                override fun shouldOverrideUrlLoading(view: WebView?,
                                                      request: WebResourceRequest?): Boolean {
                    val uri = request?.url ?: return false
                    val host = uri.host.orEmpty().lowercase()
                    val internal = host.endsWith("youtube.com") || host.endsWith("youtu.be") ||
                        host.endsWith("google.com") || host.endsWith("gstatic.com") ||
                        host.endsWith("googlevideo.com") || host.endsWith("ggpht.com") ||
                        host.endsWith("youtube-nocookie.com")
                    if (internal) return false
                    return try {
                        startActivity(Intent(Intent.ACTION_VIEW, uri))
                        true
                    } catch (e: Exception) {
                        false
                    }
                }
            }
            webChromeClient = object : WebChromeClient() {
                override fun onPermissionRequest(request: PermissionRequest?) {
                    val host = request?.origin?.host.orEmpty().lowercase()
                    val trusted = host.endsWith("youtube.com") ||
                        host.endsWith("youtube-nocookie.com") ||
                        host.endsWith("google.com")
                    if (!trusted) {
                        request?.deny()
                        return
                    }
                    val allowed = request?.resources?.filter {
                        it == PermissionRequest.RESOURCE_PROTECTED_MEDIA_ID
                    }?.toTypedArray() ?: emptyArray()
                    if (allowed.isNotEmpty()) request?.grant(allowed) else request?.deny()
                }
            }
        }
        webView.addJavascriptInterface(Bridge(), "IPTVNative")
        android.webkit.CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(webView, true)
        }
        root.addView(webView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))

        root.addView(buildToolbar(context), FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP))

        if (savedInstanceState == null) {
            webView.loadUrl(intentHome())
        } else {
            webView.loadUrl(lastUrl ?: intentHome())
        }
        return root
    }

    private fun intentHome(): String = "https://m.youtube.com/"

    private fun buildToolbar(context: Context): View {
        val bar = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(0x99000000.toInt())
            setPadding(Ui.dp(context, 4f), Ui.dp(context, 2f),
                Ui.dp(context, 4f), Ui.dp(context, 2f))
        }

        fun pill(label: String, size: Float, bold: Boolean = true,
                 onClick: () -> Unit): TextView =
            Ui.text(context, label, size, Ui.text, bold = bold).apply {
                gravity = Gravity.CENTER
                setPadding(Ui.dp(context, 10f), Ui.dp(context, 6f),
                    Ui.dp(context, 10f), Ui.dp(context, 6f))
                background = Ui.rounded(context, 0x66000000, 8f)
                setOnClickListener { onClick() }
            }

        bar.addView(pill("‹", 18f) { if (webView.canGoBack()) webView.goBack() })
        bar.addView(pill("›", 18f) { if (webView.canGoForward()) webView.goForward() })
        bar.addView(pill("⟳", 15f) { webView.reload() })
        bar.addView(View(context), LinearLayout.LayoutParams(0, 1, 1f))
        audioPill = pill("Ses", 13f) { openAudioMenu() }
        bar.addView(audioPill, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginEnd = Ui.dp(context, 4f)
        })
        bar.addView(pill("⋮", 18f) { showPageMenu() })
        return bar
    }

    private fun showPageMenu() {
        val options = arrayOf("Ana sayfa", "Geri", "İleri", "Yenile")
        AlertDialog.Builder(requireContext())
            .setTitle("YouTube")
            .setItems(options) { _, which ->
                when (which) {
                    0 -> webView.loadUrl(intentHome())
                    1 -> if (webView.canGoBack()) webView.goBack()
                    2 -> if (webView.canGoForward()) webView.goForward()
                    3 -> webView.reload()
                }
            }
            .setNegativeButton("Kapat", null)
            .show()
    }

    private fun injectBridge() {
        if (!isAdded) return
        webView.evaluateJavascript(bridgeScript, null)
    }

    fun canGoBack(): Boolean = this::webView.isInitialized && webView.canGoBack()

    fun goBack() {
        if (this::webView.isInitialized && webView.canGoBack()) webView.goBack()
    }

    fun pausePlayback() {
        if (!this::webView.isInitialized) return
        webView.evaluateJavascript(
            "window.__iptvPauseAll && window.__iptvPauseAll();", null)
    }

    private fun resumePlayback() {
        if (!this::webView.isInitialized) return
        webView.evaluateJavascript(
            "window.__iptvResumePlayback && window.__iptvResumePlayback();", null)
    }

    override fun onResume() {
        super.onResume()
        PlaybackBus.pauseYoutubeWeb = { pausePlayback() }
        injectBridge()
        resumePlayback()
    }

    override fun onPause() {
        // YouTube audio is allowed to keep playing while the app is in the
        // background, so the WebView is deliberately not paused here.
        super.onPause()
    }

    override fun onDestroyView() {
        abandonAudioFocus()
        if (PlaybackBus.pauseYoutubeWeb != null) PlaybackBus.pauseYoutubeWeb = null
        try {
            webView.removeJavascriptInterface("IPTVNative")
            webView.stopLoading()
            webView.destroy()
        } catch (e: Exception) {
        }
        super.onDestroyView()
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }

    // ------------------------------------------------------------------ audio

    private fun openAudioMenu() {
        if (!this::webView.isInitialized || webView.url == null) {
            showMessage("Önce bir YouTube videosu açın.")
            return
        }
        webView.evaluateJavascript(audioTracksScript) { raw ->
            val payload = decodeJsPayload(raw)
            if (payload == null) {
                showMessage("Ses parçaları okunamadı.")
                return@evaluateJavascript
            }
            val tracks = payload.optJSONArray("tracks")
            val count = tracks?.length() ?: 0
            val videoId = currentVideoId()
            // Android WebView reports MSE support but YouTube's mobile player
            // still hides dubbed tracks on many builds, so the native resolver
            // is used whenever the web player cannot list more than one track.
            if (count <= 1 && videoId != null) {
                fetchNativeAudio(videoId, payload)
            } else {
                presentAudioOptions(payload)
            }
        }
    }

    private fun decodeJsPayload(raw: String?): JSONObject? {
        if (raw.isNullOrBlank() || raw == "null") return null
        return try {
            val value = org.json.JSONTokener(raw).nextValue()
            val text = when (value) {
                is String -> value
                is JSONObject -> value.toString()
                else -> return null
            }
            JSONObject(text)
        } catch (e: Exception) {
            null
        }
    }

    private fun presentAudioOptions(payload: JSONObject, extraMessage: String? = null) {
        val mode = payload.optString("mode", "none")
        val muted = payload.optBoolean("muted", false)
        val tracks = payload.optJSONArray("tracks")
        val count = tracks?.length() ?: 0
        val labels = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()
        for (i in 0 until count) {
            val track = tracks?.optJSONObject(i) ?: continue
            val name = track.optString("name", "Ses ${i + 1}")
            val selected = track.optBoolean("selected", false)
            labels.add((if (selected) "✓ " else "") + name)
            actions.add { selectAudioTrack(mode, i, name) }
        }
        labels.add(if (muted) "Sesi aç" else "Sesi kapat")
        actions.add { setMuted(!muted) }

        val message = when {
            count > 0 -> null
            extraMessage != null -> extraMessage
            !payload.optBoolean("mse", false) ->
                "Bu cihazda YouTube çoklu ses motoru (MSE) kapalı. " +
                    "YouTube tek ses akışı kullanıyor."
            else -> "Bu videoda tek ses parçası var."
        }

        val builder = AlertDialog.Builder(requireContext()).setTitle("Ses")
        if (message != null) builder.setMessage(message)
        builder.setItems(labels.toTypedArray()) { _, which ->
            actions.getOrNull(which)?.invoke()
        }
        builder.setNegativeButton("Kapat", null)
        builder.show()
    }

    private fun fetchNativeAudio(videoId: String, payload: JSONObject) {
        if (fetchingNative) return
        fetchingNative = true
        audioPill.isEnabled = false
        audioPill.alpha = 0.5f
        currentPlaybackTime { time ->
            executor.execute {
                var info: YTStreamInfo? = null
                var error: String? = null
                try {
                    info = YouTubeStreamService.load(videoId)
                } catch (e: Exception) {
                    error = e.message ?: "Ses parçaları alınamadı."
                }
                if (!isAdded) return@execute
                requireActivity().runOnUiThread {
                    if (!isAdded) return@runOnUiThread
                    fetchingNative = false
                    audioPill.isEnabled = true
                    audioPill.alpha = 1f
                    val loaded = info
                    if (loaded == null) {
                        presentAudioOptions(payload, error)
                    } else if (loaded.audioTracks.size <= 1) {
                        presentAudioOptions(payload, "Bu videoda tek ses parçası var.")
                    } else {
                        presentNativeAudioOptions(loaded, time)
                    }
                }
            }
        }
    }

    private fun presentNativeAudioOptions(info: YTStreamInfo, startMs: Long) {
        val labels = info.audioTracks.map { track ->
            (if (track.isDefault) "✓ " else "") + track.name
        }.toTypedArray()
        AlertDialog.Builder(requireContext())
            .setTitle("Ses")
            .setMessage("Seçtiğiniz dil yerel oynatıcıda açılır. Video ve ses " +
                "eşitlenmiş olarak oynar.")
            .setItems(labels) { _, which ->
                val track = info.audioTracks.getOrNull(which) ?: return@setItems
                openNativePlayer(info, track, startMs)
            }
            .setNegativeButton("Vazgeç", null)
            .show()
    }

    private fun openNativePlayer(info: YTStreamInfo, track: YTAudioTrack, startMs: Long) {
        pausePlayback()
        PlaybackBus.youtubeStarted()
        startActivity(Intent(requireContext(), YouTubeNativeActivity::class.java)
            .putExtra("videoId", info.videoId)
            .putExtra("trackId", track.id)
            .putExtra("startMs", startMs)
            .putExtra("title", info.title))
    }

    private fun selectAudioTrack(mode: String, index: Int, name: String) {
        val script = """
        (function(){
          $playerLookupScript
          try {
            if ('$mode' === 'native') {
              var v = document.querySelector('video');
              if (!v || !v.audioTracks || $index >= v.audioTracks.length) { return 'no'; }
              for (var j = 0; j < v.audioTracks.length; j++) {
                v.audioTracks[j].enabled = (j === $index);
              }
              return 'ok';
            }
            var p = findPlayer();
            if (!p || typeof p.setAudioTrack !== 'function') { return 'no'; }
            var tracks = p.getAvailableAudioTracks() || [];
            if ($index < 0 || $index >= tracks.length) { return 'no'; }
            var v = document.querySelector('video');
            var time = 0;
            try {
              time = (typeof p.getCurrentTime === 'function')
                ? p.getCurrentTime() : (v ? v.currentTime : 0);
            } catch (err) {
              time = v ? v.currentTime : 0;
            }
            if (!isFinite(time) || time < 0) { time = 0; }
            p.setAudioTrack(tracks[$index], time);
            return 'ok';
          } catch (e) { return 'no'; }
        })();
        """
        webView.evaluateJavascript(script) { raw ->
            val ok = raw?.contains("\"ok\"") == true || raw?.contains("ok") == true
            showMessage(if (ok) "Ses parçası seçildi: $name"
            else "Ses parçası değiştirilemedi.")
        }
    }

    private fun setMuted(muted: Boolean) {
        val script = """
        (function(){
          var v = document.querySelector('video');
          if (!v) { return 'no'; }
          window.__iptvUserMuted = ${if (muted) "true" else "false"};
          v.muted = ${if (muted) "true" else "false"};
          if (${if (muted) "false" else "true"}) { v.volume = 1; }
          return 'ok';
        })();
        """
        webView.evaluateJavascript(script) { raw ->
            val ok = raw?.contains("ok") == true
            showMessage(
                if (!ok) "Ses durumu değiştirilemedi."
                else if (muted) "Ses kapatıldı."
                else "Ses açıldı.")
        }
    }

    private fun currentVideoId(): String? {
        val url = try {
            webView.url
        } catch (e: Exception) {
            null
        } ?: return null
        return try {
            val uri = Uri.parse(url)
            uri.getQueryParameter("v")?.takeIf { it.length >= 6 } ?: run {
                val host = uri.host.orEmpty().lowercase()
                val parts = uri.pathSegments
                if (host == "youtu.be" || host.endsWith(".youtu.be")) {
                    parts.firstOrNull()
                } else {
                    val index = parts.indexOfFirst {
                        it == "shorts" || it == "embed" || it == "live" || it == "v"
                    }
                    if (index >= 0) parts.getOrNull(index + 1) else null
                }
            }
        } catch (e: Exception) {
            null
        }
    }

    private fun currentPlaybackTime(onResult: (Long) -> Unit) {
        val script = """
        (function(){
          var v = document.querySelector('video');
          if (!v) { return 0; }
          var t = v.currentTime;
          return (isFinite(t) && t > 0) ? t : 0;
        })();
        """
        webView.evaluateJavascript(script) { raw ->
            val seconds = raw?.trim('"')?.toDoubleOrNull() ?: 0.0
            onResult((seconds * 1000.0).toLong().coerceAtLeast(0L))
        }
    }

    private fun showMessage(message: String) {
        if (!isAdded) return
        AlertDialog.Builder(requireContext())
            .setTitle("Ses")
            .setMessage(message)
            .setPositiveButton("Tamam", null)
            .show()
    }

    @Suppress("DEPRECATION")
    private fun requestAudioFocus() {
        val ctx = context ?: return
        val am = audioManager ?: (ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager)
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
    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            am.abandonAudioFocus(audioFocusListener)
        }
    }

    private inner class Bridge {
        @JavascriptInterface
        fun onPlay() {
            if (!isAdded) return
            requireActivity().runOnUiThread {
                requestAudioFocus()
                PlaybackBus.youtubeStarted()
            }
        }
    }
}
