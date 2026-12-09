# IPTV Lite — iOS 18+ Yükseltme Önerisi

**Tarih:** 12 Aralık 2026
**Amaç:** iOS 18.0 ve üzeri cihazlar için IPTV Lite uygulamasının yükseltme (upgrade) önerilerini hazırlamak.

## 1. Mevcut Durum Özeti

IPTV Lite iki ayrı derleme halinde yayınlanmaktadır. Kaynak kodu aynı `IPTVLite/` dizinini paylaşır; yalnızca proje ayarları ve `Info.plist` farklıdır.

| Özellik | IPTVLite (Eski) | IPTVLiteModern (Yeni) |
| --- | --- | --- |
| Minimum iOS | 12.0 | **18.0** |
| Hedef cihaz | Yalnızca iPad (1. nesil Air / A7) | iPhone + iPad |
| Mimari | arm64 | arm64 |
| Sürüm | `1.0.4 (5)` | `1.1.5 (7)` |
| Liste sınırı | 60.000 | Yok (sunucudan gelen tam liste) |
| Güncelleme davranışı | Önbellek freshness ile otomatik | Sadece manuel **Güncelle** |
| YouTube ses motoru | Yerel oynatma + iOS 12 fallback | YouTube oynatıcı API / native fallback |
| IPA | `D:\Iptv\dist\IPTVLite-unsigned.ipa` | `D:\Iptv\dist\IPTVLiteModern-unsigned.ipa` |
| Boyut | 33.507.322 bayt | 17.433.161 bayt |
| SHA-256 | `ef148bb82a03ff65661315cbd2ce56589effd9411d2ddf6d4c4d0a2091d944dd` | `c9805ababd36716ee783e90fbdc0be6ad46df28ff0e2637c446278473a71b131` |

## 2. Yükseltme Senaryoları

### 2.1 Mevcut Kullanıcı → iOS 18+ Cihaza Yükseltme

Kullanıcı, mevcut uygulamasından (`IPTVLite-unsigned.ipa`) modern IPA'ya (`IPTVLiteModern-unsigned.ipa`) yükseltme yapabilir:

1. `D:\Iptv\dist\IPTVLiteModern-unsigned.ipa` dosyasını Sideloadly'e sürükleyin.
2. **Apple ID** alanına kendi Apple hesabınızı girin.
3. **Start** ile kurulumu tamamlayın.
4. **Ayarlar → Genel → VPN ve Aygıt Yönetimi → Geliştirme** altında Apple ID profilinizi onaylayın.
5. Uygulamayı açın; hesaplar, favoriler, ilerleme ve katalog önbelleği korunur.

> **Not:** Paket kimliği aynıdır (`com.hamzaozcan.iptvlite`), bu yüzden kurulum **güncelleme** olarak algılanır ve veriler taşınmaz.

### 2.2 Eski Cihaz (iOS 12 / 1. nesil iPad Air) → Modern IPA

Eski cihazda modern IPA kurulamaz (`This app requires iOS 18.0 or later`). Bu cihazda:

- `D:\Iptv\dist\IPTVLite-unsigned.ipa` kullanılmaya devam eder.
- Hiçbir şekilde kaldırılmamalıdır; iki IPA aynı bundle ID altında dağıtılım yapılmaktadır.

## 3. Önerilen Yükseltme Sonrası Doğrulama Listesi

Yükseltme sonrası şu kontroller önerilir:

- [ ] Hesap ekleme / açma ve canlı TV, film, dizi listeleri görüntülenme.
- [ ] Favori ekleme / favori listeleri.
- [ ] "Devam Et" listesi ve film/dizi ilerleme kaydı.
- [ ] YouTube sekmesi: ses parçacığı değişimi (`APaVrMMzoN8` gibi çok sesli videolar).
- [ ] YouTube arka plan ses devamı (PiP açık/kapalı).
- [ ] IPTV ile YouTube aynı anda oynatılmama.
- [ ] Arama çubuğu ve kategori gezinmesi.
- [ ] VLC fallback (MKV/AVI/TS).
- [ ] Manuel **Güncelle** butonu ve "Son güncelleme" gösterimi.

## 4. Gelecek Yükseltme / Güncelleme Önerileri

### 4.1 Deployment Target Yükseltme

- **Modern hedef (`IPTVLiteModern`):** Mevcut `18.0` hedefi ilerleyen iOS sürümlerle (ör. `19.x`, `26.x`) güncellenebilir. Kaynak koda `#if MODERN` koşulları sayesinde eski hedef kırılmadan yeni hedefe taşınabilir.
- **Legacy hedef (`IPTVLite`):** iPad Air cihaz zinciri için `12.0` hedefi uzun süre korunabilir; yeni cihaz desteği ihtiyaç duyulmazsa değiştirilmemelidir.

### 4.2 Tekrar Kullanılabilir Kaynaklar

- `IPTVLite/` dizini her iki hedef için de ortak kaynaktır.
- Deployment hedefi, `Info.plist`, sürüm numaraları ve `SWIFT_ACTIVE_COMPILATION_CONDITIONS` tek yönetim noktasından (`project.yml`) yapılır.
- Legacy ve modern davranış farkları yalnızca `#if MODERN` bloklarında tutulur.

### 4.3 Bağımlılık ve Araç Önerileri

- `MobileVLCKit 3.7.5` (`Podfile`): libVLC 3.0.24 + FFmpeg 8.1; iOS 12 uyumlu slice içerir. Yeni sürümlerde iOS 12 slice'ı kaldırılırsa legacy hedef yeniden gözden geçirilmelidir.
- Xcode 16.2 (`project.yml`): iOS 12 derlemesi için önerilen sürüm; iOS 18 hedefi için de uyumlu.
- GitHub Actions (`build-ipa.yml`): macOS 15 runner, Xcode 16.2 default, iki scheme (`IPTVLite`, `IPTVLiteModern`).

### 4.4 Sürüm Geçişleri

- Legacy: `1.0.4 (5)` → build `5`.
- Modern: `1.1.5 (7)` → build `7`.
- Yükseltme sonrası modern sürüm numarası genellikle legacy sürümden bağımsız ilerler; iki paket aynı bundle ID kullanır.

## 5. İlgili Dosyalar

- `project.yml` — iki hedef tanımı ve ayarları.
- `Podfile` — MobileVLCKit ve platform sürümü.
- `IPTVLite/Info.plist` — legacy uygulama ayarları.
- `IPTVLiteModern/Info.plist` — modern uygulama ayarları.
- `.github/workflows/build-ipa.yml` — iki IPA ayrı ayrı derleme ve paketleme.
- `KURULUM.md` — legacy kurulum.
- `KURULUM-GUNCEL-IOS.md` — modern (iOS 18+) kurulum.
- `README.md` — genel proje bilgileri.

## 6. Özet

- **iOS 18+ cihaz:** `IPTVLiteModern` kullanılır; minimum iOS 18.0, liste sınırı yok, manuel güncelleme.
- **iOS 12 cihaz:** `IPTVLite` kullanılır; minimum iOS 12.0, 60.000 liste sınırı, otomatik güncelleme.
- İki sürüm aynı kaynak üzerinden, `#if MODERN` ile ayırt edilir.
- Kullanıcı yükseltmesi veri kaybı olmadan yapılabilir (aynı bundle ID).

## 7. Telefon / Görüşme (İletişim) Kullanımı Sırasında Oynatma Durdurma

### 7.1 Talep

iOS 18+ (`IPTVLiteModern`) YouTube sekmesi açık iken **telefon ile / kulaklık (intercom) iletişim** kullanılıyor
(telefon görüşmesi, hands-free konuşma) durumunda YouTube oynatması **oynamaya devam ediyor** ve uygulamanın
aktif oynatma kaynağı olarak kalıyor. İstenen davranış: oynatma otomatik olarak durdurulmalı.

### 7.2 Önerilen Çözüm

> **Durum (uygulandı):** `PlayerPane`, `VLCPlayerViewController`,
> `YouTubeViewController` ve `YouTubeNativePlayerViewController` içine
> `interruptionNotification` ve `routeChangeNotification` gözlemcileri eklendi.
> Görüşme bitiminde uygulama kendiliğinden oynatmaya dönmez.

`AVAudioSession.interruptionNotification` bildiriminde:

- `InterruptionType.began` → **aktif oynatma kaynağı otomatik durdurulur**
  - Web (YouTube sekmesi): `YouTubeViewController.pausePlayback()`
  - Mevcut `observeAudioSession()` yalnızca `.ended` + `didBecomeActive` + `didEnterBackground`
    dinliyor; `.began` handler'ı eklenmeli.
- `InterruptionType.ended` → ses oturumu yeniden etkinleştirilir
  - `activateAudioSession()` + gerekirse `resumeBackgroundPlayback()`.

### 7.3 Uygulama Planı

1. **`YouTubeViewController.swift`** — `observeAudioSession()` içine `.began` handler'ı:
   - `wasPlayingBeforeInterruption` bayrağı ile oynatılıp oynatılmadığını işaretle.
   - `pausePlayback()` çağır (WebView `__iptvUserPaused` + `pauseAllMediaPlayback`).
2. **`YouTubeNativePlayerViewController.swift`** — `observeNotifications()` içine:
   - `.began` → native iki-player (`videoPlayer`/`audioPlayer`) durdur.
   - `.ended` → `activateAudioSession()` + isteğe bağlı devam.
3. **`PlayerPane.swift`** — aktif IPTV oynatma kaynağı varsa aynı interruption mantığı;
   tek aktif kaynak kuralı (`.pausePlayback` / `.iptvPlaybackStarted`) köprüsü korunur.
4. **CI / paketleme:** GitHub Actions (`build-ipa.yml`) modern scheme ile yeniden IPA üret.
5. **Cihaz testi:** telefon / intercom başlat → YouTube otomatik durur; bitir → ses oturumu kurulur.

### 7.4 Kabul Kriterleri

- Telefon görüşmesi / intercom sırasında YouTube sekmesinde oynatma durur.
- İkinci oynatma kaynağı (IPTV) aktifse tek aktif kaynak kuralı bozulmaz.
- Konuşma bitiminde uygulama otomatik oynatıma geçmez; kullanıcı YouTube'da oynat'a basarsa devam eder.

## 8. iOS 18+ Tam Ekran Desteği

### 8.1 Talep

**18+ (`IPTVLiteModern`) iOS'ta tam ekran (YouTube / IPTV) yapılamıyor.**

### 8.2 Durum / Öneri

- **IPTV:** **Uygulandı.** `PlayerPane` içindeki **Tam Ekran** düğmesi
  `FullscreenPlayerViewController` ile AVPlayerViewController'ı sunar; kapatınca
  oynatıcı inline yerleşime geri taşınır. Çakışan constraint'ler ve eksik
  `addSubview` düzeltildi.
- **YouTube:** WKWebView inline player; tam ekran → native full-screen player
  (`YouTubeNativePlayerViewController`, `.fullScreen` modal + `AVPictureInPictureController`) planı.

### 8.3 Plan

1. **IPTV:** `PlayerPane` içinde AVPlayerViewController'ı full screen modunda sun (present full screen akışı) ekle.
2. **YouTube:** Tam ekran isteği → native full-screen player'a yönlendirme (`openNativePlayer` altyapısı mevcut).
3. **YouTubeNativePlayerViewController:** Full-screen sırasında ses parçacığı + PiP yönetimi (mevcut).
4. CI / paketleme: GitHub Actions modern scheme → yeni IPA.
5. Test: iOS 18+ cihazda tam ekran → ses + PiP + oynatma akışı doğrulama.

### 8.4 Kabul Kriterleri

- **IPTV tam ekran aktif** olmalı (`PlayerPane` → AVPlayer full screen).
- YouTube tam ekran → native full-screen player açılmalı; ses parçacığı + PiP çalışmalı.

## 9. iOS 18+ YouTube Ses Parçacığı Seçimi

### 9.1 Talep

**YouTube sekmesi: ses parçacığı değişimi** (`APaVrMMzoN8` gibi çok sesli videolar).
**18+ iOS:** Güncel (Safari tabanlı) WebKit kullanılıyorsa ses parçacıkları seçilebilir mi?

### 9.2 Güncel Durum / Öneri

> **Durum (uygulandı):** iOS 12 tarafında `!mse` kapısı kaldırıldı; web
> oynatıcı en fazla bir ses parçası bildirdiğinde yerel çözümleyici her durumda
> devreye giriyor. iOS 18+ tarafında güncel WebKit yeterli olduğu için ek işlem
> yapılmıyor.

- **iOS 18+:** Ses parçacığı geçişine **gerek yok** — artık ek bir işlem gerekmiyor (geçiş zaten güncel WebKit ile çalışıyor / ihtiyaç duyulmuyor).
- **iOS 12:** Ses parçaları bölümünde **hata var** → bu hata **düzeltilmeli**.

### 9.3 Kabul Kriterleri

- iOS 12: ses parçaları bölümünde hata düzeltildi.
- iOS 18+: ses parçacığı geçişine gerek yok.

## 10. iOS 12 ve iOS 18+ Kaynak Dosyalarının Ayırma Kararı

### 10.1 Durum

- **Mevcut:** Tek `IPTVLite/` kaynak seti + `#if MODERN` derleme koşulu ile iOS 12 ve iOS 18+ davranışları aynı kaynak üzerinden ayırt ediliyor.

### 10.2 Karar / Plan

- **Şart:** iOS 12'ye özel (veya iOS 18+ dışında) yeni bir işlem gerektiğinde kaynak dosyalarının **ayrılması** gerekirse:
  - iOS 12 hedefi: ayrı kaynak klasörü (ör. `IPTVLite12/`)
  - iOS 18+ hedefi: ayrı kaynak klasörü (ör. `IPTVLiteModern/`)
- **Alternatif:** Mevcut `#if MODERN` deseni korunur; yeni iOS 12'ye özel değişiklikler yalnızca iOS 12 yoluyla (veya koşul üzerinden) eklenebilir.
- **Uyumluluk:** İki hedef aynı bundle ID altında (`com.hamzaozcan.iptvlite`) dağıtılır; kaynak ayrımı yeni sürümlerde veri kaybı olmadan yapılabilir.
