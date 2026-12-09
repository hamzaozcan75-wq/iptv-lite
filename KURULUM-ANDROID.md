# Android APK Kurulumu ve Özellikler

Bu APK, iOS sürümündeki kullanıcı akışını ve oynatma mantığını Android'e taşır:
M3U/Xtream hesapları, kategori sırası korunan Canlı/Film/Dizi kataloğu, kategori
çipleri ve arama, adlandırılabilir çoklu favori listeleri, kaldığı yerden devam,
ExoPlayer + gömülü libVLC yedek oynatıcısı ve YouTube sekmesinde ses parçası seçimi.

## Dosya Bilgileri

| Alan | Değer |
| --- | --- |
| Paket | `com.hamzaozcan.iptvlite` |
| Sürüm | `1.0.4 (5)` |
| En düşük Android | 5.0 (API 21) |
| Hedef Android | 11 (API 30) |
| Mimariler | `armeabi-v7a`, `arm64-v8a` (Galaxy A3 SM-A310F dahil) |

APK, GitHub Actions'ta **Build Android APK** ([build-apk.yml](.github/workflows/build-apk.yml))
iş akışıyla üretilir ve debug anahtarıyla imzalanır. Play Store dışından
sideload kurulum içindir; ayrıca imzalama işlemi gerekmez.

## Kurulum

1. GitHub Actions → **Build Android APK** çıktısından `IPTVLite-android-apk` dosyasını indirin ve telefonuza aktarın.
2. Android 7'de **Ayarlar → Güvenlik → Bilinmeyen kaynaklar** iznini açın.
   Android 8 ve üzerinde dosya yöneticisi ilk kurulumda izin ister.
3. APK dosyasına dokunup **Kur** deyin.

## Kullanım

- **Hesap Ekle** ile `get.php`/M3U adresi ya da Xtream Codes sunucu, kullanıcı
  adı ve şifresi ekleyin. `get.php` hesaplarında katalog önce `player_api.php`
  üzerinden yüklenir; API yanıt vermezse akışlı M3U ayrıştırıcısına dönülür.
- Hesaba dokunun; **Canlı**, **Film**, **Dizi** düğmeleri, yatay kategori
  çipleri (`Tümü`, `★ Favoriler`, `▶ Devam Et` ve sunucu kategorileri) ile
  arama kutusunu kullanarak kataloğu filtreleyin.
- **Listeler** düğmesiyle çoklu favori listeleri oluşturabilir, yeniden
  adlandırabilir veya silebilirsiniz. Uzun basarak öğeleri aktif listeye ekleyin.
- Katalog açılışta yerel önbellekten yüklenir; **Güncelle** yalnızca elle
  yeniler ve ağ hatasında mevcut listeyi korur.
- Bir kanala/filme dokununca oynatıcı açılır. Oynatıcı önce **Media3 ExoPlayer**
  dener; MKV/AVI/TS gibi açılamayan yayınlarda gömülü **libVLC 3.6.5** motoruna
  geçer ve canlı yayınlarda bağlantı koptuğunda otomatik yeniden bağlanır.
- **YouTube** sekmesi `m.youtube.com` adresini açar. Üstteki **Ses** düğmesi
  videonun ses parçalarını listeler; web oynatıcı çoklu sesi gösteremezse
  uygulama yerel iki-akışlı oynatıcıyı (`YouTubeNativeActivity`) açar.
- Telefon görüşmesi veya başka medya uygulaması ses odağını aldığında oynatma
  duraklatılır.

Ayrıntılı teknik özellik listesi: `KURULUM-ANDROID-features.md`.

## Derleme

Gereksinimler: JDK 17, Android SDK 34 ve Gradle 8.7.

```bash
cd android
gradle assembleDebug
# Çıktı: app/build/outputs/apk/debug/app-debug.apk
```
