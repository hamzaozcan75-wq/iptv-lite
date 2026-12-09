# IPTV Lite

iPad Air 1. nesil (A7, iOS 12.5.x) için hazırlanmış, yerel UIKit ve AVPlayer kullanan hafif bir IPTV oynatıcı.

Uygulama, Windows için hazırlanan **İp Tv Oynatıcısı** projesindeki kullanıcı akışını ve YouTube sekmesini temel alır. Yayın hesapları uygulamaya gömülü değildir; kullanıcı kendi yetkili M3U veya Xtream hesabını ekler.

- Yayıncı: **Hamza Özcan**
- İletişim: **hamzaozcan75@hotmail.com**
- Paket kimliği: `com.hamzaozcan.iptvlite`
- Eski sürüm: `1.0.4 (5)`, iPad Air / iOS 12.0+ (yalnızca iPad)
- Güncel sürüm: `1.1.5 (7)`, iPhone + iPad / iOS 18.0+

## İki hedef

Aynı kaynaklardan iki uygulama derlenir:

- **IPTVLite** — 1. nesil iPad Air ve iOS 12 için sürüm. 60.000 öğelik liste sınırı ve Jetsam'a karşı bellek korumaları korunur.
- **IPTVLiteModern** — iOS 18 ve üzeri iPhone/iPad sürümü. 60.000 öğelik liste sınırı yoktur; sunucunun döndürdüğü tüm kanallar yüklenir. iPhone'da kategori sütunu, "Kategoriler" düğmesiyle açılan bir çekmeceye dönüşür.

İki hedef de aynı paket kimliğini kullanır. Bu sayede aynı cihazda eski sürümün üzerine, hesaplar ve önbellek korunarak kurulabilir. iOS 12'li iPad modern sürümü çalıştıramaz; o cihazda eski IPA kullanılmaya devam eder.

Kurulum adımları: iOS 12 için `KURULUM.md`, iOS 18+ iPhone/iPad için `KURULUM-GUNCEL-IOS.md`. iOS 18+ yükseltme önerileri: `UPGRADE-RECOMMENDATION-IOS18.md`.

## Android sürümü

`android/` klasöründe aynı hesap ve katalog akışını kullanan native bir Android uygulaması bulunur. Oynatıcı önce Media3 ExoPlayer'ı dener; açamadığı yayınlarda uygulamaya gömülü libVLC motoruna geçer. Kurulum ve özellik ayrıntıları: `KURULUM-ANDROID.md` ve `KURULUM-ANDROID-features.md`. APK, **Build Android APK** GitHub Actions iş akışıyla üretilir. IPA/APK üretimi, ücretsiz runner kurulumu ve ödeme sorunu adımları: `GITHUB-ACTIONS.md`.

## Özellikler

- M3U ve Xtream hesapları; ekleme, düzenleme, silme ve sıralama.
- `get.php` adresiyle eklenen Xtream hesaplarında katalog `player_api.php` üzerinden yüklenir; M3U dışa aktarımında bölüm bölüm dağılan dizi kategorileri kullanılmaz. API yanıt vermezse M3U listesine geri dönülür.
- Canlı TV, film ve dizi listeleri.
- Sunucudan gelen kategori adları ve sırası korunur. Kategoriler "Diğer kanallar" gibi bir adla değiştirilmez.
- Adlandırılabilir çoklu favori listeleri (oluşturma, yeniden adlandırma, silme, listeler arası taşıma) ve tüm hesaplarda ortak "Devam Et" listesi.
- Film ve bölümlerde kaldığı yerden devam etme; canlı yayınlarda ilerleme kaydı tutulmaz.
- AVPlayer üzerinden tam ekran oynatma, desteklendiği yerde PiP (resim içinde resim).
- Güncel sürümde oynatma yönlendirmesi: AVPlayer destekli yayınlar (HLS/MP4) doğrudan AVPlayer ile, MKV/AVI/TS gibi kapsayıcılar beklemeden gömülü motora açılır; başlatılamayan yayınlar otomatik olarak yedek motora devredilir.
- AVPlayer'ın çözemediği MKV, AVI, HEVC ve benzeri yayınlar için uygulamanın içine gömülü **MobileVLCKit 3.7.5** (libvlc 3.0.24 + FFmpeg 8.1) motoruyla otomatik yedek oynatıcı. Ayrıca VLC uygulaması kurmak gerekmez.
- Canlı yayınlarda bağlantı koptuğunda artan bekleme süresiyle otomatik yeniden bağlanma.
- Film ve bölümlerde sürüklenebilir arama çubuğu, ±10 saniye ileri/geri alma; dahili oynatıcıda da aynı kontroller.
- Yayında gömülü ses ve altyazı parçalarını seçme (AVPlayer ve dahili oynatıcı).
- YouTube'un arka planda çalmaya devam etmesi (PiP açık veya kapalıyken) ve çok ses parçalı videolarda **Ses** menüsünden parça seçimi.
- Xtream dizilerinde sezon/bölüm listesi.
- M3U listesi ve Xtream katalogları için yerel önbellek. Güncel sürümde liste açılışta önbellekten anında gösterilir; ağ isteği yalnızca **Güncelle** ile yapılır ve başarılı güncellemenin zamanı kategori başlığındaki **Son güncelleme** satırında görünür.
- Uygulama içinde YouTube sekmesi (WKWebView), son sayfayı hatırlama, geri/ileri/ana sayfa/yenileme ve Safari'de açma. IPTV oynatması ile YouTube oynatması aynı anda çalışmaz; biri başlayınca diğeri durur.
- Hesaplar ekranında gömülü "Hakkında", kullanım sözleşmesi ve bileşen bilgileri.

## Hızlı kurulum: GitHub Actions ile imzasız IPA

Bu proje macOS gerektirmeden GitHub Actions üzerinde derlenebilir. Windows'ta yalnızca IPA'yı indirip Sideloadly ile imzalamanız yeterlidir.

1. Proje klasörünü bir GitHub deposuna yükleyin.
2. Depoda **Actions** sekmesini açın.
3. **Build unsigned IPA** iş akışını seçin.
4. **Run workflow** düğmesine basın. Varsayılan Xcode sürümü **16.2**'dir.
5. İş bitince **Artifacts** bölümünden cihazınıza uygun dosyayı indirin:
   - iOS 12'li iPad Air için `IPTVLite-unsigned-ipa`
   - iOS 18+ iPhone/iPad için `IPTVLiteModern-unsigned-ipa`
6. ZIP'ten çıkan IPA dosyasını Sideloadly ile cihaza kurun.

> Apple, ücretsiz Apple ID ile imzalanan uygulamaların süresini 7 gün ile sınırlar. Ücretli geliştirici hesabıyla süre 1 yıldır. Uygulama App Store'a yüklenmek zorunda değildir.

### Xcode sürümü ve iOS 12 notu

İş akışı varsayılan olarak **Xcode 16.2** kullanır. Xcode 16.4 ile derlenen bazı iOS 12 uygulamalarında açılışta `BKSProcessErrorDomain bootstrap-failed` hatası bildirilmiştir. Bu nedenle iOS 12 hedefi için 16.2 önerilir.

İş akışını manuel çalıştırırken farklı bir sürüm de seçebilirsiniz. Runner'da kurulu Xcode sürümlerini görmek için iş akışındaki **Select Xcode** adımının çıktısına bakın. macOS 15 runner'ında 16.0–16.4 ve 26.x sürümleri bulunur.

## Windows'ta Sideloadly ile kurulum

1. [Sideloadly](https://sideloadly.io/) ve Windows için Apple aygıt sürücülerini (iTunes veya Apple Devices) kurun.
2. iPad'i USB ile bağlayın, "Bu Bilgisayara Güven" seçeneğini onaylayın.
3. Sideloadly'de IPA dosyasını seçin.
4. Apple ID'nizi girin. Ücretsiz hesap kullanıyorsanız Sideloadly'nin istediği uygulama parolasını kullanın.
5. **Start** ile kurun.
6. iPad'de **Ayarlar → Genel → VPN ve Aygıt Yönetimi** bölümünden geliştirici profilini güvenilir olarak işaretleyin.
7. Uygulamayı açın ve hesabınızı ekleyin.

İlk kurulumda paket kimliği çakışırsa Sideloadly'de farklı bir Bundle ID kullanabilirsiniz. Kalıcı kullanım için `project.yml` içindeki `PRODUCT_BUNDLE_IDENTIFIER` değerini kendi geliştirici hesabınıza uygun biçimde değiştirin.

## macOS/Xcode ile yerel derleme

Gereksinimler: macOS 14.5 veya üzeri, Xcode 16.2 (önerilen), [XcodeGen](https://github.com/yonaskolb/XcodeGen) ve [CocoaPods](https://cocoapods.org/).

```bash
brew install xcodegen cocoapods
cd /path/to/iptv-lite
xcodegen generate --spec project.yml
pod install
open IPTVLite.xcworkspace
```

`pod install`, VLC motorunu (`MobileVLCKit`) indirir ve `IPTVLite.xcworkspace` dosyasını oluşturur. Xcode'da her zaman `.xcworkspace` dosyasını açın; `.xcodeproj` tek başına VLC çerçevesini içermez.

Xcode'da:

1. **IPTVLite** target'ını seçin.
2. **Signing & Capabilities** bölümünde kendi Team'inizi seçin.
3. Gerekirse Bundle Identifier'ı değiştirin.
4. iPad'i seçip **Run** ile çalıştırın veya **Product → Archive** ile arşivleyin.

Komut satırından imzasız derleme:

```bash
xcodegen generate --spec project.yml
pod install
xcodebuild \
  -workspace IPTVLite.xcworkspace \
  -scheme IPTVLite \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build
```

## Proje yapısı

```text
.
├─ project.yml                     # XcodeGen proje tanımı
├─ Podfile                         # MobileVLCKit (VLC motoru) bağımlılığı
├─ IPTVLite/
│  ├─ AppDelegate.swift            # Uygulama girişi, tema
│  ├─ MainTabBarController.swift   # Hesaplar / Kitaplık / YouTube sekmeleri
│  ├─ Models.swift                 # Hesap, medya, kategori, favori, ilerleme modelleri
│  ├─ Store.swift                  # JSON kalıcılık, favoriler, ilerleme, önbellek
│  ├─ M3UParser.swift              # Akışlı M3U ayrıştırıcı
│  ├─ M3ULoader.swift              # M3U indirme/önbellek
│  ├─ XtreamAPI.swift              # Xtream player_api istemcisi
│  ├─ CatalogViewController.swift  # Kategori kenar çubuğu, liste, oynatma
│  ├─ EpisodesViewController.swift # Sezon/bölüm listesi
│  ├─ LibraryViewController.swift  # Favori listeleri ve Devam Et
│  ├─ FavoriteListsViewController.swift # Favori listesi yönetimi
│  ├─ AccountsViewController.swift # Hesap panosu
│  ├─ AccountEditorViewController.swift
│  ├─ PlayerPane.swift             # AVPlayer + satır içi arama çubuğu
│  ├─ VLCPlayerViewController.swift# VLC motoru, tam ekran, arama, yeniden bağlanma
│  ├─ TrackPickerViewController.swift
│  ├─ YouTubeViewController.swift  # WKWebView YouTube sayfası
│  ├─ YouTubeStreamService.swift   # YouTube ses/video akış çözümleyici
│  ├─ YouTubeNativePlayerViewController.swift # Çok sesli yerel oynatıcı
│  ├─ AboutViewController.swift    # Hakkında, sözleşme, bileşenler
│  ├─ MediaCell.swift
│  ├─ Theme.swift
│  ├─ ImageLoader.swift
│  ├─ Info.plist
│  ├─ LaunchScreen.storyboard
│  └─ Assets.xcassets/AppIcon.appiconset
├─ .github/workflows/build-ipa.yml  # İmzasız IPA derleme iş akışı
└─ tools/make-icons.ps1             # Windows'ta uygulama simgelerini yeniden üretir
```

## Oynatma motorları

Uygulama iki oynatıcı kullanır:

- **AVPlayer:** HLS (`.m3u8`), MP4, MOV, M4V gibi Apple'ın yerleşik olarak desteklediği yayınlarda birincil oynatıcıdır. PiP ve sistem oynatma kontrolleri burada çalışır.
- **Dahili oynatıcı (MobileVLCKit 3.7.5):** AVPlayer yayını açamazsa veya ses gelip görüntü gelmezse uygulama otomatik olarak uygulama içine gömülü libVLC motoruna geçer. MKV, AVI, WMV, FLV, WebM, HEVC ve ilerlemeli MPEG-TS (`.ts`) yayınlar bu motorla oynatılır. Dahili oynatıcıda ses/altyazı seçimi, sürüklenebilir arama çubuğu, ±10 saniye atlama ve canlı yayınlarda otomatik yeniden bağlanma bulunur. Harici VLC uygulamasına ihtiyaç yoktur.

Xtream canlı yayın adresleri önce `.m3u8` olarak denenir; sağlayıcı HLS sunmuyorsa `.ts` adresine geri dönülür. `.ts` yayın AVPlayer'da açılmazsa dahili libVLC motoru devreye girer.

Xtream sağlayıcısının gönderdiği harici altyazı dosyaları bu API modelinde yer almaz. Yalnızca yayının içine gömülü ses/altyazı parçaları seçilebilir.

HTTP yayınları için `NSAppTransportSecurity` izinleri açıktır. Bu, yalnızca kullanıcı tarafından eklenen yayın adreslerinin çalışabilmesi içindir.

## YouTube sekmesi

YouTube, uygulama içinde `https://m.youtube.com/` adresini `WKWebView` ile açar. Windows uygulamasındaki gibi kalıcı oturum kullanılır; son ziyaret edilen YouTube sayfası hatırlanır.

Oynatma davranışı:

- YouTube sesi uygulama arka plana geçtiğinde de devam eder; PiP penceresi açık olsun veya olmasın aynı şekilde çalışır.
- Aynı anda tek oynatma etkindir. IPTV yayını başlatıldığında YouTube durur; YouTube'da oynatma başladığında açık IPTV yayını durur.
- Sekme değiştirmek YouTube oynatmasını durdurmaz; yalnızca IPTV tarafındaki oynatma duraklatılır.
- Oynatıcıdaki **Ses** düğmesi, videonun sunduğu ses parçalarını (örneğin Türkçe, İngilizce, Korece orijinal) listeler ve seçilen parçayı oynatma konumu korunarak uygular. iOS 13 ve sonrasında bu işlem YouTube'un kendi oynatıcısında yapılır. iOS 12'de YouTube'un tarayıcı oynatıcısı çoklu ses motorunu (MSE) desteklemediği için seçilen dil, konum korunarak uygulamanın yerel oynatıcısında açılır; Safari'ye geçmek gerekmez. Tek parçalı videolarda **Sesi aç / Sesi kapat** seçeneği gösterilir.

iOS 12 WebKit, YouTube'un güncel tarayıcı gereksinimlerini karşılamayabilir. YouTube tarafından "tarayıcınız desteklenmiyor" mesajı gösterilirse:

- Çok ses parçalı videolarda **Ses** düğmesi Safari'ye ihtiyaç duymadan çalışır; seçilen dil yerel oynatıcıda açılır.
- **Safari** düğmesiyle sayfayı Safari'de açmayı deneyin.
- YouTube uygulamasını ayrıca kurmayı deneyin.
- Bu durum uygulama güncellemesiyle değil, YouTube'un iOS 12 tarayıcı desteğiyle ilgilidir.

## Gizlilik ve güvenlik

- Uygulamada gömülü kullanıcı adı, şifre veya yayın adresi yoktur.
- Hesap bilgileri yalnızca cihazın uygulama veri klasöründe saklanır.
- Şifreler ayrı bir anahtar zinciri (Keychain) yerine uygulama verisi içinde tutulur. iPad'in ekran kilidini açık tutmanız önerilir.
- Hesap silindiğinde o hesabın favorileri, izleme konumları ve katalog önbellekleri de silinir.
- Uygulama kayıt veya indirme özelliği sunmaz.

## Sorun giderme

**Liste yüklenmiyor:** Adresin `http://` veya `https://` ile başladığını, sunucunun erişilebilir olduğunu ve hesabın yetkili olduğunu kontrol edin. Xtream hesaplarında kullanıcı adı/şifre hatalıysa uygulama giriş hatası gösterir.

**Kanal açılmıyor:** Sağlayıcı yalnızca MPEG-TS sunuyor olabilir. AVPlayer bu biçimi desteklemez; uygulama otomatik olarak gömülü libVLC motoruna geçer. Yine açılmazsa "Dahili oynatıcıyla dene" seçeneğini kullanın. HLS sunan bir sağlayıcı tercih edin.

**Kategoriler farklı görünüyor:** M3U listesinde `group-title` yoksa öğeler "Kategorisiz" altında toplanır. Uygulama mevcut kategori adlarını değiştirmez.

**Uygulama iOS 12'de açılmıyor:** İş akışını **16.2** ile çalıştırın. Sorun sürerse Xcode 15.4 kurabilen eski bir macOS ortamında derleyin; Xcode 16.4'ün iOS 12 açılış hatası bilinen bir sorundur.

**YouTube açılmıyor:** Bağlantıyı ve YouTube'un iOS 12 desteğini kontrol edin. Safari'de açma düğmesini deneyin.

## Yasal not

IPTV Lite herhangi bir yayın aboneliği veya içerik sağlamaz. Yalnızca kullanıcının yetkili olduğu M3U/Xtream hesaplarıyla kullanılmalıdır. Yayın içeriği ve erişim koşulları ilgili sağlayıcıya aittir. Uygulama içindeki kullanım sözleşmesi ve bileşen bildirimleri **Hakkında** ekranında yer alır.

© 2026 Hamza Özcan
