# Android Sürümü — Özellikler ve Teknik Durum

Bu belge, `android/` altındaki native Android uygulamasının gerçekte ne yaptığını
özetler. iOS sürümüne ait AVPlayer/MobileVLCKit ifadeleri Android için geçerli
değildir.

## Oynatma

- Birincil motor: AndroidX Media3 **ExoPlayer 1.4.1**.
- Yedek motor: uygulamaya gömülü **libVLC 3.6.5**
  (`org.videolan.android:libvlc-all`).
- ExoPlayer akışı açamazsa (MKV, AVI, bazı MPEG-TS yayınları) aynı ekranda
  libVLC'ye geçilir; kullanıcıya ayrı bir uygulama kurdurulmaz. libVLC de
  açamazsa yedek `altUrl` denenir.
- Canlı yayında bağlantı koparsa artan bekleme süresiyle en fazla 3 otomatik
  yeniden bağlanma denenir.
- Film ve dizilerde kaldığı yerden devam: kayıtlı konum ExoPlayer'da `seekTo`,
  libVLC'de `setTime` ile hazır olduğunda bir kez uygulanır.
- Ses/altyazı parçası seçimi: ExoPlayer `TrackSelectionOverride`, libVLC
  `audioTracks` / `spuTracks` üzerinden yapılır.
- Ekran döndürme düğmesi, ±10 saniye arama ve otomatik gizlenen kontroller
  vardır.

## Katalog

- M3U/M3U8 ve Xtream Codes hesapları desteklenir.
- Xtream kataloğu `player_api.php` üzerinden yüklenir; hata olursa M3U'ya
  dönülür.
- M3U ayrıştırma satır satır (`BufferedReader`) yapılır; 60.000 öğe sınırı
  vardır. Bu, Galaxy A3 gibi düşük bellekli cihazlarda OOM riskini azaltır.
- Canlı / Film / Dizi sekmeleri ve sunucudan gelen kategori sırası korunur.
- Kategori çipleri: Tümü, ★ Favoriler, ▶ Devam Et ve sunucu kategorileri.
- Arama: kanal adı ve kategori adı üzerinde, 180 ms gecikmeli filtre.
- Disk önbelleği: katalog ilk açılışta yerel JSON'dan gösterilir; **Güncelle**
  yalnızca elle ağ isteği yapar. Ağ hatasında mevcut liste korunur.

## Favoriler ve devam etme

- Birden çok adlandırılabilir favori listesi: oluşturma, yeniden adlandırma,
  silme ve aktif liste seçimi.
- Uzun basma ile öğeyi aktif listeye ekleme/çıkarma veya başka listeye taşıma.
- "Devam Et" çipi yalnızca kayıtlı konumu olan film/dizileri gösterir.
- İzleme konumu 15 saniyeden sonra kaydedilir; en fazla 80 kayıt tutulur.

## YouTube

- `m.youtube.com` WebView içinde açılır; IPTV ile aynı anda oynatılmaz.
- Ses parçaları önce WebView JavaScript köprüsüyle okunur. Web oynatıcı çoklu
  sesi gösteremezse yerel iki akışlı oynatıcı (`YouTubeNativeActivity`, ses +
  sessiz video ExoPlayer) devreye girer.
- Arka planda ses devam eder; ses odağı kaybedildiğinde oynatma duraklar.
- WebView izinleri yalnızca YouTube/Google kaynakları ve korumalı medya için
  verilir.

## Henüz eklenmeyenler

- Android'de PiP (resim içinde resim), MediaSession ve arka plan
  ForegroundService henüz yoktur; gelecek sürüm notlarındadır.
- Android'de AVPlayer veya MobileVLCKit yoktur; bunlar iOS sürümüne aittir.

## Derleme

Gereksinimler: JDK 17, Android SDK 34 ve Gradle 8.7.

```bash
cd android
gradle assembleDebug
```

Çıktı: `android/app/build/outputs/apk/debug/app-debug.apk`

APK, GitHub Actions üzerindeki **Build Android APK** iş akışıyla da üretilir.
