# YouTube Lite for iPad

Hafif, hızlı ve verimli bir YouTube oynatıcısı uygulaması. iPad için optimize edilmiş minimal tasarım.

## 🎯 Özellikler

### ✨ Temel Özellikler
- **WebKit Tabanlı Oynatıcı**: WKWebView kullanarak YouTube'un mobil web player'ını kullanır
- **Hafif ve Hızlı**: Minimum kaynak tüketimi, maksimum performans
- **iPad için Optimize**: Tüm iPad modellerinde mükemmel çalışır
- **Çoklu Ses Parçası Desteği**: YouTube'un dublajlı ses parçalarını seçebilme
- **Arka Plan Oynatma**: Uygulama arka plandayken müzik çalmaya devam eder
- **Picture in Picture (PiP)**: Video izlerken diğer uygulamaları kullanabilme
- **AirPlay Desteği**: Apple TV'ye veya diğer cihazlara aktarım

### 🎬 Oynatıcı Özellikleri
- Geri/İleri navigasyon
- Ana sayfa butonu
- Ses parçası seçici
- Paylaşım özelliği
- Yenileme butonu
- İlerleme çubuğu

### 🔊 Ses Yönetimi
- Çoklu ses parçası desteği (dublajlı diller)
- Sessiz/sesli geçiş
- Otomatik ses devam ettirme
- Arka plan ses oynatma

## 📋 Gereksinimler

- iOS 12.0 veya üzeri
- iPad (tüm modeller)
- Xcode 14.0 veya üzeri (geliştirme için)

## 🚀 Kurulum

### Xcode ile Derleme

1. **Proje Dosyalarını Hazırlayın**
   ```bash
   cd YouTubeLite
   ```

2. **Xcode Projesi Oluşturun**
   - Xcode'u açın
   - File → New → Project
   - iOS → App seçin
   - Proje adı: `YouTubeLite`
   - Interface: Storyboard
   - Language: Swift
   - Mevcut dosyaları projeye ekleyin

3. **Gerekli Ayarları Yapın**
   - **Signing & Capabilities** sekmesinde:
     - Team seçin
     - Bundle Identifier: `com.yourdomain.YouTubeLite`
     - Background Modes → Audio'yu aktif edin

4. **Derleyin ve Çalıştırın**
   - iPad simulatör veya gerçek cihaz seçin
   - ⌘+R tuşlarına basın

### Manuel Kurulum (IPA)

1. Xcode'da Archive oluşturun
2. Export → Ad Hoc veya Enterprise
3. IPA dosyasını iPad'e yükleyin

## 📱 Kullanım

### Temel Navigasyon
- **Ana Ekran**: YouTube mobil sitesi otomatik açılır
- **Geri/İleri Butonları**: Sayfa geçişi yapın
- **Home Butonu**: youtube.com ana sayfasına dönün

### Ses Parçası Değiştirme
1. Video oynatın
2. "Audio" butonuna tıklayın
3. İstediğiniz dili seçin
4. Video otomatik olarak seçilen dilde devam eder

### Arka Plan Oynatma
1. Videoyu başlatın
2. Home butonuna basın veya başka uygulamaya geçin
3. Ses otomatik olarak çalmaya devam eder
4. Kontrol merkezi üzerinden duraklatma/oynatma yapabilirsiniz

### Picture in Picture (PiP)
1. Video tam ekran modunda başlatın
2. Home butonuna basın
3. Video küçük pencerede çalmaya devam eder

## 🏗️ Proje Yapısı

```
YouTubeLite/
├── AppDelegate.swift              # Uygulama başlatma ve lifecycle
├── YouTubePlayerViewController.swift  # Ana oynatıcı controller
├── Info.plist                     # Uygulama konfigürasyonu
└── README.md                      # Bu dosya
```

## 🔧 Teknik Detaylar

### Kullanılan Teknolojiler
- **WKWebView**: YouTube web player entegrasyonu
- **AVFoundation**: Ses oturumu yönetimi
- **JavaScript Bridge**: WebView ile native kod iletişimi
- **Background Audio**: Arka plan ses oynatma desteği

### Özellik Detayları

#### WebView Konfigürasyonu
```swift
- allowsInlineMediaPlayback: true
- allowsPictureInPictureMediaPlayback: true
- allowsAirPlayForMediaPlayback: true
- mediaTypesRequiringUserActionForPlayback: []
```

#### Audio Session
```swift
AVAudioSession.sharedInstance()
    .setCategory(.playback, mode: .default)
    .setActive(true)
```

#### JavaScript Bridge
- Playback event'lerini dinler
- Kullanıcı pause/play durumlarını takip eder
- Arka plan geçişlerinde otomatik devam ettirir

## 🎨 Özelleştirme

### Renk Teması
Ana renk şeması `YouTubePlayerViewController.swift` içinde değiştirilebilir:

```swift
// Kırmızı YouTube rengi
UIColor(red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0)

// Siyah arkaplan
UIColor.black

// Koyu gri toolbar
UIColor(white: 0.1, alpha: 1.0)
```

### Ana Sayfa URL'si
```swift
private let homeURL = URL(string: "https://m.youtube.com/")!
```

## 🐛 Bilinen Sorunlar

1. **iOS 12'de Media Source Extensions**: 
   - Bazı iOS 12 cihazlarda MSE desteği sınırlı
   - Çoklu ses parçası özelliği etkilenebilir

2. **WebView Memory**:
   - Uzun süre kullanımda memory kullanımı artabilir
   - Uygulama restart ile düzelir

## 🔒 Gizlilik

- Kullanıcı verisi toplamaz
- YouTube cookies'leri kullanır (standart web tarayıcı davranışı)
- İnternet bağlantısı gereklidir

## 📄 Lisans

Bu proje açık kaynak kodludur ve MIT lisansı altında dağıtılmaktadır.

## 👨‍💻 Geliştirici

IPTV Lite projesinden türetilmiştir.

## 🤝 Katkıda Bulunma

1. Fork edin
2. Feature branch oluşturun (`git checkout -b feature/AmazingFeature`)
3. Commit edin (`git commit -m 'Add some AmazingFeature'`)
4. Push edin (`git push origin feature/AmazingFeature`)
5. Pull Request açın

## 📞 İletişim

Sorularınız için issue açabilirsiniz.

## 🙏 Teşekkürler

- IPTV Lite projesine temel kod yapısı için teşekkürler
- YouTube web API kullanımı için Google'a teşekkürler

---

**Not**: Bu uygulama bağımsız bir YouTube client'tır ve Google/YouTube ile bağlantılı değildir.
