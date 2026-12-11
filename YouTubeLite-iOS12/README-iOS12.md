# YouTube Lite - iOS 12 Edition

iOS 12 cihazları için özel olarak geliştirilen hafif YouTube oynatıcısı.

## 🎯 Özellikler

### iOS 12 Optimizasyonları
- **H.264 Codec Support**: Safari user agent ile H.264 stream'leri alır (iOS 12 VP9 desteği yok)
- **MSE (Media Source Extensions)**: Conditional enable/disable
- **Minimum RAM/CPU Usage**: iOS 12 cihazları için optimized
- **Legacy API Support**: Eski WebKit API'leri için uyumlu kod

### Temel Özellikler
- YouTube mobil web player (`m.youtube.com`)
- Geri/İleri/Ana Sayfa navigasyonu
- Arka plan ses oynatma
- Çoklu ses parçası desteği (dublajlı diller)
- PiP ve AirPlay desteği (iOS 12.2+)
- Network resilience ve auto-recovery

---

## 📋 iOS 12 Gereksinimler

| Özellik | Durum |
|---------|-------|
| Minimum iOS | 12.0 |
| Hedef Device | iPad only |
| Xcode | 14.0+ |
| Swift | 5.5+ |

---

## 🔧 iOS 12 Özel Ayarlar

### User Agent Spoofing
```swift
// iOS 12'de YouTube VP9 codec'i gönderiyor, iPad onu decode edemez
// Safari UA ile H.264 stream'leri alıyoruz
let safariUserAgent = "Mozilla/5.0 (iPad; CPU OS 12_5 like Mac OS X) " +
    "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1"
```

### Media Source Extensions (MSE)
```swift
// iOS 12 WebKit'te MSE varsayılan kapalı
// Project yapılandırmasından: YOUTUBELITE_ENABLE_MSE = YES
// Bu özel bir WebKit API'sidir - App Store'a gönderilemez
```

### Audio Session Configuration
```swift
// iOS 12'de aggressive audio handling lazım
let session = AVAudioSession.sharedInstance()
try? session.setCategory(.playback, 
                        mode: .moviePlayback, 
                        options: [.duckOthers, .defaultToSpeaker])
```

### Network Stability
```javascript
// Video stalls sık görülür - auto-recovery mekanizması
// JavaScript'te buffer state monitoring
// Stall tespit edilirse seek-back recovery yapılır
```

---

## 🚀 Derleme (iOS 12)

### Xcode İçinde
1. **Project Settings**:
   - Minimum Deployment Target: **12.0**
   - Device: **iPad**
   - Only iPad: YES

2. **Build Settings**:
   - `YOUTUBELITE_ENABLE_MSE = YES` (Sideload için)
   - `CODE_SIGNING_IDENTITY = ""` (Ad-Hoc)

3. **Signing & Capabilities**:
   - Team seçin
   - Bundle ID: `com.yourdomain.YouTubeLite-iOS12`
   - Background Modes: Audio ✓

4. **Build & Run**:
   ```bash
   ⌘ + B  # Build
   ⌘ + R  # Run
   ```

### Komut Satırından (Unsigned IPA)
```bash
xcodegen generate --spec project.yml
pod install
xcodebuild \
  -workspace IPTVLite.xcworkspace \
  -scheme YouTubeLite-iOS12 \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build-youtube12 \
  ARCHS=arm64 \
  YOUTUBELITE_ENABLE_MSE=YES \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build
```

---

## 🎬 Çoklu Ses Parçası (iOS 12 Özel)

iOS 12'de web oynatıcı tek ses parçası göstermesi sık olur. Bu durumda:

1. **Ses Menüsü**'ne basılır
2. YouTube Innertube API'si çağrılır
3. Dil başına ayrı ses/video akışları alınır
4. İki akışlı native AVPlayer açılır
5. Ses/video senkron tutulur

**Desteklenen diller** (`YouTubeStreamService.swift`):
- Türkçe, İngilizce, Fransızca, Almanca, İtalyanca, İspanyolca
- Portekizce, Rusça, Ukraynaca, Korece, Japonca, Çince
- Vietnamca, Endonezce, Hintçe, Arapça

---

## 🧪 Test Kontrol Listesi (iOS 12)

- [ ] iPad Mini/Air/Pro'da uygulama başlıyor
- [ ] YouTube ana sayfası yükleniyor
- [ ] Video oynatılıyor (VP9 değil, H.264)
- [ ] Ses gelir, sessize alma çalışır
- [ ] Ses menüsü çok dilli videolarda açılıyor
- [ ] Dil değişikliği local player'da çalışıyor
- [ ] Home tuşuna basınca ses arka planda devam ediyor
- [ ] PiP (Picture in Picture) çalışıyor
- [ ] AirPlay cihaz seçimi çalışıyor
- [ ] Telefon görüşmesi sırasında oynatma durur
- [ ] Network kesintisinden otomatik kurtarılıyor
- [ ] Hata ekranı ve Yeniden Dene çalışıyor

---

## ⚠️ iOS 12 Bilinen Kısıtlamalar

### Media Source Extensions (MSE)
- Varsayılan kapalı
- Özel koşulla açılabilir (sideload only)
- App Store dağıtımı için kaldırılması gerekli

### WebKit Yetersizlikleri
- VP9 codec desteği yok → Safari UA ile geçilir
- Bazı JavaScript API'leri yok
- Performance eski cihazlarda sınırlı

### YouTube Davranışı
- "Tarayıcınız desteklenmiyor" hata mesajı verebilir
- Safari'de açma seçeneği kullanılabilir
- Bazı videolar coğrafi kısıtlı olabilir

### Network
- 2G/3G bağlantıda sık stall
- Video buffer süresi uzun olabilir
- Auto-recovery 1-2 saniye durma getirebilir

---

## 🔒 Gizlilik & Yasal

- Kullanıcı verisi toplamaz
- YouTube cookies standart tarayıcı davranışı
- YouTube Hizmet Şartları'na tabidir
- App Store dağıtımı: Privacy Policy + YouTube CoC uyumluluğu gerekli

---

## 🛠️ Maintenance

### Xcode Version Uyumluluğu
- Xcode 14.0+: iOS 12 SDK ile gelen
- Xcode 15+: iOS 12 SDK kaldırıldı - project.yml'den iOS 12 hemen kaldırılmalı

### Dependencies
- WebKit: Native
- AVFoundation: Native
- Pods: Theme.swift, YouTubeStreamService.swift (IPTVLite'dan paylaşılan)

### Güncellemeler
- YouTube Innertube API değişiklikleri takip et
- WebKit kararsızlıkları için issue açarak raporla
- Performance test'lerini iOS 12 cihazda yap

---

## 📞 Sorun Giderme

### "Tarayıcınız desteklenmiyor"
→ Safari'de açmayı deneyin veya video YouTube'da kontrol edin

### Video oynatılmıyor
→ VP9 codec olabilir, Safari UA kontrol et

### Ses yok
→ Sessiz modu kapat, Ses Menüsü'nü aç, AirPlay/bluetooth kontrol et

### Çok yavaş
→ Network kontrol et, iPad'i restart et, Cache temizle

### Crash/Freeze
→ Metin kaydında sorun varsa issue açın

---

## 📄 Lisans

MIT Lisansı

© 2026 Hamza Özcan - iOS 12 Edition

---

**Son Güncelleme**: 11 Aralık 2026

Sorularınız için issue açabilirsiniz. 🚀
