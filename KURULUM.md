# IPTV Lite — Türkçe Kurulum Rehberi (Windows + Sideloadly)

Bu rehber, imzasız IPA dosyasını **1. nesil iPad Air (iPad4,1 / iPad4,2)** ve **iOS 12.0 – 12.5.8** için kurmayı anlatır.

> iOS 18 ve üzeri iPhone/iPad için hazırlanan sürüm ayrıdır: **`KURULUM-GUNCEL-IOS.md`** dosyasına bakın.

## Gerekenler

- 1. nesil iPad Air, iOS 12.0 veya üzeri
- Windows 10 veya 11 bilgisayar
- USB veri kablosu (yalnızca şarj kablosu değil)
- Apple ID (ücretsiz hesap yeterlidir)
- IPA dosyası: `D:\Iptv\dist\IPTVLite-unsigned.ipa`

## Adım 1 — Windows'u hazırlayın

1. Apple'ın sitesinden **iTunes for Windows** kurun:
   https://www.apple.com/itunes/download/standalone

   Microsoft Store sürümünü değil, klasik iTunes kurulumunu kullanın. Sideloadly'nin ihtiyaç duyduğu Apple cihaz sürücüleri bu kurulumla gelir.

2. Sideloadly'yi resmi sitesinden indirin:
   https://sideloadly.io/

3. Sideloadly kurulumunu tamamlayın.

4. Kurulum sihirbazı isterse bilgisayarı yeniden başlatın.

## Adım 2 — iPad'i bağlayın

1. iPad'i USB kablosuyla bilgisayara bağlayın.
2. iPad'in kilidini açın.
3. Ekranda **"Bu Bilgisayara Güven?"** uyarısı çıkınca **Güven** seçeneğine dokunun.
4. İstenirse iPad parolasını girin.
5. **Sideloadly** uygulamasını açın.
6. Üst bölümde iPad'in adı ve iOS sürümünün göründüğünü kontrol edin.

Cihaz görünmüyorsa aşağıdaki "Sorun giderme" bölümüne bakın.

## Adım 3 — IPA dosyasını seçin

1.  
   **`D:\Iptv\dist\IPTVLite-unsigned.ipa`**  
   dosyasını Sideloadly penceresine sürükleyin.

   Alternatif olarak **IPA** simgesine tıklayıp dosyayı seçebilirsiniz.

2. **Apple ID** alanına kendi Apple hesabınızı yazın.
3. Diğer ayarları varsayılan bırakın.
4. **Start** düğmesine basın.

## Adım 4 — Apple hesabıyla giriş yapın

1. Sideloadly şifre istediğinde Apple ID şifrenizi girin.
2. Hesabınızda iki adımlı doğrulama varsa:
   - https://appleid.apple.com/ adresinden **uygulamaya özel şifre** oluşturun:
     **Giriş ve Güvenlik → Uygulamaya Özel Şifreler** bölümünden yeni bir şifre üretip Sideloadly'ye yapıştırın.
   - Veya Sideloadly'nin gösterdiği doğrulama kodunu takip edin.
3. Sideloadly **Done** yazana kadar bekleyin.

İlk kurulum birkaç dakika sürebilir.

## Adım 5 — iPad'de uygulamaya güvenin

1. iPad'de **Ayarlar** uygulamasını açın.
2. **Genel → Profiller ve Cihaz Yönetimi** bölümüne gidin.
3. **Geliştirici Uygulaması** altında Apple ID'nize dokunun.
4. **"[Apple ID'niz]" uygulamasına güven** seçeneğine dokunun.
5. **Güven** ile onaylayın.

Profil listede görünmüyorsa IPTV Lite'ı bir kez açıp kapatın ve menüyü tekrar kontrol edin.

## Adım 6 — Uygulamayı açın ve hesap ekleyin

1. iPad'de **IPTV Lite** uygulamasını açın.
2. **Hesaplar** sekmesine gidin.
3. **+** düğmesine dokunun ve hesap türünü seçin:
   - **M3U**: M3U oynatma listesi adresi için
   - **Xtream**: Xtream Codes hesabı için
4. Hesap bilgilerini girip kaydedin.
5. Hesabı açarak canlı TV, film ve dizileri görüntüleyin.
6. **Kitaplık** sekmesi favoriler ve "Devam Et" listesi için kullanılır.
7. Favoriler ekranındaki **Listeler** düğmesiyle yeni bir liste oluşturabilir, listeleri yeniden adlandırabilir, silebilir ve favorileri listeler arasında taşıyabilirsiniz.
8. **YouTube** sekmesi uygulama içi YouTube sayfasını açar. YouTube sesi arka planda da devam eder; IPTV ile YouTube aynı anda çalmaz. Çok ses parçalı videolarda oynatıcıdaki **Ses** düğmesinden dil seçilebilir; iOS 12'de seçilen dil, konum korunarak uygulamanın yerel oynatıcısında açılır.

Hesap bilgileri uygulamaya gömülü değildir. Yalnızca sizin eklediğiniz hesaplar iPad'de saklanır.

## Adım 7 — 7 gün sonra yeniden imzalama

Ücretsiz Apple ID ile imzalanan uygulamalar **7 gün** geçerlidir. IPTV Lite açılmamaya başladığında:

1. iPad'i tekrar bilgisayara bağlayın.
2. Sideloadly'yi açın.
3. Aynı IPA dosyasını seçin.
4. Aynı Apple ID'yi girin.
5. **Start** düğmesine tekrar basın.

Aynı paket kimliğiyle yeniden imzalamak genellikle uygulama verilerinizi korur.

## Sorun giderme

### Sideloadly iPad'i görmüyor

- Farklı bir USB kablosu veya USB portu deneyin.
- iTunes'in ve Apple Mobile Device Service'in kurulu olduğundan emin olun.
- iPad'in kilidini açıp **Güven** seçeneğine tekrar dokunun.
- Bilgisayarı ve iPad'i yeniden başlatıp Sideloadly'yi tekrar açın.

### "Unable to install" veya "integrity could not be verified"

- **Adım 5**'i tamamlayıp geliştirici profilini güvenilir olarak işaretleyin.
- Eski IPTV Lite uygulamasını silip yeniden kurun.
- Paket kimliği Apple ID'de zaten kullanılıyorsa Sideloadly'de paket kimliğini değiştirin; örneğin `com.hamzaozcan.iptvlite2`. Bu, ayrı veriye sahip ikinci bir uygulama oluşturur.

### Uygulama açılır açılmaz kapanıyor

Bu sürüm, iOS 12'de bilinen `BKSProcessErrorDomain bootstrap-failed` sorununu önlemek için **Xcode 16.2** ile derlendi. Sorun devam ederse tam hata mesajını bildirin; derleme farklı bir Xcode sürümüyle tekrarlanabilir.

### YouTube düzgün açılmıyor

iOS 12 eski bir WebKit motoru kullanır. YouTube mobil veya desteklenmeyen tarayıcı sayfası gösterebilir. YouTube sayfasındaki **Safari** düğmesini yedek olarak kullanabilirsiniz. Çok sesli videolarda **Ses** düğmesi Safari'ye ihtiyaç duymadan çalışır.

### Bir kanal veya film oynamıyor

- Xtream canlı `.ts` adresleri `.m3u8` biçimine dönüştürülür; gerekirse `.ts` yedeği kullanılır.
- Aşamalı MPEG-TS ve bazı MKV/AVI dosyaları AVPlayer tarafından desteklenmez.
- Uygulamanın içinde güncel libVLC/FFmpeg çözücüleri gömülüdür; ayrıca VLC uygulaması kurmanız gerekmez. Gerekirse oynatıcıdaki **"Dahili oynatıcıyla dene"** seçeneğini kullanın.

## Kurulu sürüm bilgileri

- Dosya: `D:\Iptv\dist\IPTVLite-unsigned.ipa`
- Paket kimliği: `com.hamzaozcan.iptvlite`
- Sürüm: `1.0.4 (5)`
- Boyut: `33.507.322` bayt
- Minimum iOS: `12.0`
- Mimari: `arm64`
- Cihaz ailesi: yalnızca iPad
- Gömülü motor: MobileVLCKit 3.7.5 (libVLC 3.0.24 + FFmpeg 8.1)
- SHA-256: `ef148bb82a03ff65661315cbd2ce56589effd9411d2ddf6d4c4d0a2091d944dd`
