# YouTube Lite (iPad)

iPad için hazırlanmış hafif bir YouTube oynatıcısı. Video, YouTube'un kendi mobil web oynatıcısıyla `WKWebView` içinde oynar; ağır bir video motoru (VLC/FFmpeg) uygulamaya gömülmez. Yalnızca çoklu ses parçası seçimi gerektiğinde iki akışlı yerel AVPlayer devreye girer.

- Yayıncı: **Hamza Özcan**
- Paket kimliği: `com.hamzaozcan.youtubelite`
- Sürüm: `1.0 (1)`
- Minimum iOS: **12.0**
- Cihaz: **yalnızca iPad** (`TARGETED_DEVICE_FAMILY = 2`)

## Özellikler

- YouTube mobil sitesi (`https://m.youtube.com/`) üzerinden normal oynatma.
- Geri / ileri / ana sayfa / yenileme / paylaşma.
- Son ziyaret edilen YouTube sayfasını hatırlama (yalnızca YouTube adresleri).
- Arka planda ses devamı (`UIBackgroundModes = audio`).
- PiP ve AirPlay için WebKit izinleri.
- Telefon görüşmesi, intercom, Siri ve kulaklık çıkarılmasında otomatik duraklatma.
- **Ses** menüsü:
  - YouTube web oynatıcısı birden fazla parça sunuyorsa parça doğrudan web oynatıcısında değişir.
  - Web oynatıcı tek parça gösteriyorsa (özellikle iOS 12) dublajlı ses akışları yerel çözümleyiciyle bulunur ve iki akışlı yerel oynatıcıda açılır.
- Hata ekranı ve yeniden deneme.
- Koyu tema, Türkçe arayüz.

## Proje yapısı

```text
YouTubeLite/
├── AppDelegate.swift                      # Giriş, pencere, ses kategorisi
├── YouTubePlayerViewController.swift      # WKWebView, ses menüsü, hata ekranı
├── LaunchScreen.storyboard                # Açılış ekranı
├── Info.plist                             # iOS 12 + iPad yapılandırması
├── Assets.xcassets/AppIcon.appiconset     # iPad simge seti
└── README.md

Paylaşılan kaynaklar (IPTVLite/):
├── Theme.swift                            # Renkler, yazı tipleri, ortak uzantılar
├── YouTubeStreamService.swift             # Innertube ses/video akış çözümleyici
└── YouTubeNativePlayerViewController.swift# Çoklu ses için iki akışlı AVPlayer
```

`YouTubeLite` hedefi bu üç dosyayı IPTV Lite ile ortak kullanır; ayrı kopya tutulmaz. Böylece YouTube tarafındaki düzeltmeler iki uygulamada aynı kalır.

## Derleme

Gereksinimler: macOS, Xcode 16.2 (önerilen), [XcodeGen](https://github.com/yonaskolb/XcodeGen) ve [CocoaPods](https://cocoapods.org/).

```bash
brew install xcodegen cocoapods
cd /path/to/iptv-lite
xcodegen generate --spec project.yml
pod install
open IPTVLite.xcworkspace
```

Xcode'da:

1. **YouTubeLite** scheme'ini seçin.
2. **Signing & Capabilities** bölümünde Team'inizi seçin.
3. Gerekirse `PRODUCT_BUNDLE_IDENTIFIER` değerini değiştirin.
4. iPad'i seçip **Run** ile çalıştırın.

komut satırından imzasız IPA:

```bash
xcodegen generate --spec project.yml
pod install
xcodebuild \
  -workspace IPTVLite.xcworkspace \
  -scheme YouTubeLite \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build-youtube \
  ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build
```

GitHub Actions'ta **Build unsigned IPA** iş akışı çalıştırıldığında `YouTubeLite-unsigned-ipa` artifact'i üretilir. IPA'yı Sideloadly ile kurabilirsiniz.

## iOS 12 notları

- iOS 12 WebKit'te Media Source Extensions (MSE) varsayılan olarak kapalıdır. Hedefin derleme koşullarındaki `YOUTUBELITE_ENABLE_MSE`, web görünümü oluşturulmadan önce WebKit'in MSE tercihini açar. Bu, YouTube'un uyarlanabilir akışları kullanmasını sağlar.
- Bu tercih özel (private) bir WebKit API'sidir. Yalnızca Sideloadly/Ad Hoc dağıtım için açıktır. App Store'a gönderilecek bir derlemede `project.yml` içinden `YOUTUBELITE_ENABLE_MSE` koşulunu kaldırın; uygulama yine çalışır, ancak iOS 12'de web oynatıcı tek ses parçası gösterebilir.
- iOS 12'de YouTube "tarayıcınız desteklenmiyor" derse Safari düğmesiyle sayfayı dışarıda açmayı deneyin. Bu, uygulama hatasından çok YouTube'un eski tarayıcı desteğiyle ilgilidir.

## Çoklu ses nasıl çalışır?

1. **Ses** düğmesine basılır.
2. Web oynatıcıdaki `getAvailableAudioTracks()` okunur.
3. Birden fazla parça varsa seçim YouTube'un kendi oynatıcısında, konum korunarak yapılır.
4. Tek parça varsa ve sayfada bir video kimliği bulunuyorsa `YouTubeStreamService` Innertube üzerinden ayrı ses akışlarını çözer.
5. Birden fazla dil bulunursa `YouTubeNativePlayerViewController` açılır; görüntü sessiz video akışından, seçilen dil ayrı ses akışından oynar ve iki saat senkron tutulur.

> Bu yol yalnızca kullanıcı **Ses** menüsünü açtığında çalışır. Normal oynatma her zaman YouTube'un web oynatıcısındadır.

## Test kontrol listesi

- [ ] Uygulama açılışta YouTube ana sayfasını yükler.
- [ ] Geri / ileri / ana sayfa / yenileme / paylaşma çalışır.
- [ ] Video oynatılır, ses gelir; sessize alma açma çalışır.
- [ ] **Ses** menüsü çok sesli bir videoda (ör. `APaVrMMzoN8`) dilleri listeler.
- [ ] iOS 12'de dil seçimi yerel oynatıcıda konum korunarak açılır.
- [ ] Home'a basınca ses arka planda devam eder; kullanıcı duraklattıysa kendiliğinden başlamaz.
- [ ] Telefon görüşmesi / intercom sırasında oynatma durur; görüşme bitince kendiliğinden başlamaz.
- [ ] PiP ve AirPlay cihazda denenir (WebKit/YouTube desteğine bağlıdır).
- [ ] Ağ kesildiğinde hata ekranı ve **Yeniden dene** görünür.
- [ ] Son YouTube sayfası uygulama yeniden açıldığında geri gelir.

## Bilinen sınırlar

- YouTube'un web arayüzü ve Innertube yanıtları Google tarafından değiştirilebilir; akış çözümleme bu değişikliklerden etkilenebilir.
- PiP/AirPlay, YouTube'un web oynatıcısının sunduğu kadarıyla çalışır; uygulama ayrı bir `AVPictureInPictureController` sunmaz.
- Reklamlar YouTube web oynatıcısı tarafından gösterilir; uygulama reklam engellemez.
- Uygulama içerik indirmez, kayıt tutmaz ve YouTube hesabı istemez.
- App Store dağıtımı için özel MSE tercihi kaldırılmalı ve YouTube kullanım koşulları ayrıca değerlendirilmelidir.

## Yasal not

YouTube Lite bağımsız bir istemcidir; Google/YouTube ile bağlantılı değildir. Yalnızca YouTube'un kendi web oynatıcısını gösterir. Kullanım, YouTube Hizmet Şartları'na tabidir.

© 2026 Hamza Özcan
