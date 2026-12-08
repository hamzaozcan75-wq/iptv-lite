# IPTV Lite — Güncel iOS Kurulum Rehberi (iPhone + iPad)

Bu rehber, **iOS 18.0 ve üzeri** çalışan iPhone ve iPad'ler için hazırlanan modern sürümü kurmayı anlatır. Eski iPad Air / iOS 12 sürümü ayrıdır; bu dosya o cihaza kurulamaz.

## Kurulacak dosya

| Bilgi | Değer |
| --- | --- |
| Dosya | `D:\Iptv\dist\IPTVLiteModern-unsigned.ipa` |
| Boyut | 17.378.727 bayt |
| SHA-256 | `dc32e3a3fd669ccf5a3f803282c0a45f2b05ddb01939ac938d173128a274ee49` |
| Paket kökü | `Payload/IPTVLiteModern.app` |
| Paket kimliği | `com.hamzaozcan.iptvlite` |
| Sürüm | `1.1.3 (5)` |
| Minimum iOS | `18.0` |
| Cihazlar | iPhone ve iPad (`arm64`) |
| Ekran | Koyu tema |
| Liste sınırı | Yok — sunucunun döndürdüğü tüm kanallar yüklenir |

Paket kimliği eski sürümle aynıdır. Aynı cihazda daha önce IPTV Lite kuruluysa yeni sürüm **üzerine güncelleme** olarak kurulur; hesaplar, favoriler ve önbellek korunur.

> **Önemli:** Bu sürüm iOS 18 ister. iOS 12.5.x çalışan 1. nesil iPad Air'e kurulamaz. O cihaz için `D:\Iptv\dist\IPTVLite-unsigned.ipa` dosyasını kullanmaya devam edin.

## Gerekenler

- iOS 18.0 veya üzeri iPhone ya da iPad
- Windows 10 veya 11 bilgisayar
- USB veri kablosu (yalnızca şarj kablosu değil)
- Apple ID (ücretsiz hesap yeterlidir)
- Sideloadly ve Apple cihaz sürücüleri

## Adım 1 — Bilgisayarı hazırlayın

1. Apple'ın sitesinden klasik **iTunes for Windows** kurulumunu yükleyin:
   https://www.apple.com/itunes/download/standalone
2. **Sideloadly**'yi resmi sitesinden indirip kurun:
   https://sideloadly.io/
3. Kurulum isterse bilgisayarı yeniden başlatın.

## Adım 2 — Cihazı bağlayın

1. iPhone/iPad'i USB ile bilgisayara bağlayın.
2. Cihazın kilidini açın.
3. **"Bu Bilgisayara Güven?"** uyarısında **Güven**'e dokunun.
4. İstenirse cihaz parolasını girin.
5. Sideloadly'yi açın ve üst bölümde cihazın adı ile iOS sürümünün göründüğünü kontrol edin.

## Adım 3 — IPA dosyasını yükleyin

1. `D:\Iptv\dist\IPTVLiteModern-unsigned.ipa` dosyasını Sideloadly penceresine sürükleyin.
2. **Apple ID** alanına kendi Apple hesabınızı yazın.
3. Diğer ayarları varsayılan bırakın.
4. **Start** düğmesine basın.

## Adım 4 — Apple hesabıyla giriş yapın

1. Sideloadly şifre istediğinde Apple ID şifrenizi girin.
2. İki adımlı doğrulama açıksa:
   - https://appleid.apple.com/ adresinden **uygulamaya özel şifre** oluşturun:
     **Giriş ve Güvenlik → Uygulamaya Özel Şifreler**
   - veya Sideloadly'nin gösterdiği doğrulama kodunu takip edin.
3. Sideloadly **Done** yazana kadar bekleyin.

## Adım 5 — Uygulamaya güvenin

1. Cihazda **Ayarlar** uygulamasını açın.
2. **Genel → VPN ve Aygıt Yönetimi** (bazı sürümlerde **Profiller ve Cihaz Yönetimi**) bölümüne gidin.
3. **Geliştirici Uygulaması** altında Apple ID'nize dokunun.
4. **"[Apple ID'niz]" uygulamasına güven** seçeneğine dokunun.
5. **Güven** ile onaylayın.

Profil listede görünmüyorsa IPTV Lite'ı bir kez açıp kapatın ve menüyü yeniden kontrol edin.

## Adım 6 — Kullanım

1. **IPTV Lite** uygulamasını açın.
2. **Hesaplar** sekmesinden **+** ile M3U veya Xtream hesabınızı ekleyin.
3. Hesabı açın; **Canlı**, **Film**, **Dizi** sekmeleri üstteki segment kontrolündedir.
4. **iPad'de** kategori listesi sol sütunda sürekli görünür. Listenin üstünde **Son güncelleme** zamanı ve **Güncelle** düğmesi yer alır.
5. Liste açılışta önbellekten anında gelir; uygulama kendiliğinden güncelleme yapmaz. Yeni listeyi almak için **Güncelle** düğmesini kullanın. Güncelleme başarısız olursa mevcut liste ve son güncelleme zamanı korunur.
6. **iPhone'da** kategori listesi sağ üstteki **Kategoriler** düğmesiyle açılan çekmecededir; bir kategori seçince çekmece kapanır.
7. **Kitaplık** sekmesi favoriler ve "Devam Et" listesini gösterir.
8. Favoriler ekranındaki **Listeler** düğmesiyle yeni bir liste oluşturabilir, listeleri yeniden adlandırabilir, silebilir ve favorileri listeler arasında taşıyabilirsiniz.
9. **YouTube** sekmesi uygulama içi YouTube sayfasını açar. YouTube sesi arka planda da devam eder; IPTV ile YouTube aynı anda çalmaz. Çok ses parçalı videolarda oynatıcıdaki **Ses** düğmesinden dil seçilebilir.

## 7 gün sonra yeniden imzalama

Ücretsiz Apple ID ile imzalanan uygulamalar **7 gün** geçerlidir. Süre dolunca:

1. Cihazı bilgisayara bağlayın.
2. Sideloadly'yi açın.
3. Aynı IPA dosyasını seçin.
4. Aynı Apple ID ile **Start** düğmesine basın.

Aynı paket kimliğiyle yeniden imzalamak verileri genellikle korur.

## Sorun giderme

### "This app requires iOS 18.0 or later"

Dosya yanlış cihaza kuruluyor. iOS 12'li iPad Air için `D:\Iptv\dist\IPTVLite-unsigned.ipa` kullanın.

### Sideloadly cihazı görmüyor

- Farklı USB kablosu/port deneyin.
- iTunes ve Apple Mobile Device Service'in kurulu olduğunu kontrol edin.
- Cihazın kilidini açıp **Güven**'e tekrar dokunun.
- Bilgisayarı ve cihazı yeniden başlatın.

### "Unable to install" veya "integrity could not be verified"

- Adım 5'teki geliştirici profilini güvenilir olarak işaretleyin.
- Cihazdaki eski IPTV Lite imzası farklı bir Apple ID'ye aitse uygulamayı silip yeniden kurun (bu durumda yerel veriler silinir).
- Paket kimliği hesabınızda zaten kullanılıyorsa Sideloadly'de farklı bir kimlik kullanın; örneğin `com.hamzaozcan.iptvlite2`. Bu, ayrı veriye sahip ikinci bir uygulama oluşturur.

### Liste ilk açılışta uzun süre yükleniyor

Modern sürümde 60.000 öğe sınırı yoktur. 190.000 kanallı büyük listelerde ilk indirme ve ayrıştırma birkaç dakika sürebilir. Sonraki açılışlar yerel önbellekten hızlıdır; üstteki yenile düğmesi listeyi her zaman günceller.

### Bir yayın oynamıyor

- Xtream canlı `.ts` adresleri `.m3u8` biçimine dönüştürülür; gerekirse `.ts` yedeği kullanılır.
- AVPlayer'ın çözemediği MKV, AVI, HEVC gibi yayınlarda gömülü **libVLC/FFmpeg motoru** devreye girer; harici VLC uygulaması gerekmez.
- Oynatma sırasında sağ üstteki **CC** düğmesi ses/altyazı parçalarını seçmeyi sağlar.

## Kurulu sürüm bilgileri

- Dosya: `D:\Iptv\dist\IPTVLiteModern-unsigned.ipa`
- Paket kimliği: `com.hamzaozcan.iptvlite`
- Sürüm: `1.1.3 (5)`
- Minimum iOS: `18.0`
- Mimari: `arm64`
- Cihaz ailesi: iPhone ve iPad
- ATS: yalnızca `NSAllowsArbitraryLoads = true`
- Paket kökü: `Payload/IPTVLiteModern.app`
- Gömülü motor: MobileVLCKit 3.7.5 (libVLC 3.0.24 + FFmpeg 8.1)
- Boyut: `17.378.727` bayt
- SHA-256: `dc32e3a3fd669ccf5a3f803282c0a45f2b05ddb01939ac938d173128a274ee49`
