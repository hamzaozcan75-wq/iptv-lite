# GitHub Actions ile IPA/APK Üretimi

Bu depoda iki iş akışı vardır:

| İş akışı | Runner | Çıktı |
| --- | --- | --- |
| `Build unsigned IPA` | `macos-15` (Xcode 16.2) | `IPTVLite-unsigned.ipa`, `IPTVLiteModern-unsigned.ipa`, `YouTubeLite-unsigned.ipa` |
| `Build Android APK` | `ubuntu-latest` (JDK 17, SDK 34) | `IPTVLite-1.0.4-android.apk` |

Her iki iş akışı da **imzasız** çıktı üretir. IPA'lar Sideloadly/AltStore gibi
araçlarla, APK doğrudan cihaza kurulur.

## Neden şu an çalışmıyor?

Depo **private** olduğu için GitHub Actions dakikaları ücretli kota ve ödeme
yöntemine bağlıdır. Son koşuların hiçbir adımı başlamadı; GitHub şu notu
döndürdü:

> The job was not started because recent account payments have failed or your
> spending limit needs to be increased.

Bu bir kod hatası değildir. İki çözüm yolu var.

## Yol 1 — Depoyu public yap (önerilen, ücretsiz)

GitHub, **public** depolar için standart GitHub-hosted runner'ları (Linux,
Windows ve macOS dahil) ücretsiz sunar. macOS dakikaları da bu kapsamdadır;
kota/ödeme gerekmez.

Web arayüzü:

1. Depo → **Settings** → **General**
2. Sayfanın altındaki **Danger Zone** → **Change repository visibility**
3. **Change visibility** → **Make public** → depo adını yazarak onayla

GitHub CLI ile:

```bash
gh repo edit hamzaozcan75-wq/iptv-lite \
  --visibility public \
  --accept-visibility-change-consequences
```

> **Not:** Public yapmak tüm git geçmişini görünür kılar. Bu depoda imzalama
> sertifikası, `keystore`, `.p12`, `.mobileprovision`, token veya parola
> bulunmuyor; eski büyük arşivler de geçmişten temizlendi. Yine de yayınlamadan
> önce kendi hesabınızda son bir kontrol yapın.

## Yol 2 — Private kal, ödemeyi düzelt

1. <https://github.com/settings/billing> → **Payment information**: başarısız
   ödeme varsa kartı güncelle.
2. Aynı sayfada **Spending limits** → **Actions**: limiti artır veya sıfırdan
   büyük bir değere çek. Limit 0 iken private depolar için dakika tüketilemez.
3. Private depolarda macOS dakikaları **10x** sayılır (ör. Free plan 2.000
   dakika ≈ 200 macOS dakikası).

## İş akışını elle çalıştırma

```bash
# Xcode 16.2 ile (varsayılan)
gh workflow run build-ipa.yml -f xcode=16.2

# Android
gh workflow run build-apk.yml

# Durumu izle
gh run list --workflow=build-ipa.yml
gh run watch <run-id>

# Artifact indir
gh run download <run-id> -n IPTVLite-unsigned-ipa
gh run download <run-id> -n IPTVLiteModern-unsigned-ipa
gh run download <run-id> -n YouTubeLite-unsigned-ipa
```

## İş akışı notları

- `macos-15` imajında Xcode 16.2 kurulu gelir (`/Applications/Xcode_16.2.app`).
  İstenen sürüm yoksa iş akışı en yeni Xcode 16.x'e düşer ve uyarı basar.
- iOS simulator platformu imajda varsa indirilmez; yoksa
  `xcodebuild -downloadPlatform iOS` çalışır.
- CocoaPods önbelleği `Podfile` hash'ine göre tutulur; `pod install` başarısız
  olursa `--repo-update` ile bir kez daha denenir.
- Aynı dala yeni push geldiğinde önceki koşu iptal edilir (concurrency).
- Yalnızca iOS kaynakları değiştiğinde çalışır; sadece Android doküman/kod
  değişiklikleri macOS dakikası harcamaz.
