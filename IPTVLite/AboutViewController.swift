import UIKit

final class AboutViewController: UIViewController {
    private let scroll = UIScrollView()
    private let stack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "Hakkında"

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -22),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -30),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -44)
        ])

        buildContent()
    }

    private func buildContent() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

        let brand = UIView()
        brand.backgroundColor = Theme.panel
        brand.layer.cornerRadius = 16
        brand.addBorder()

        let icon = makeLabel("IP", size: 28, weight: .bold, color: Theme.accent)
        icon.textAlignment = .center
        icon.backgroundColor = Theme.accentSoft
        icon.layer.cornerRadius = 16
        icon.clipsToBounds = true
        icon.translatesAutoresizingMaskIntoConstraints = false

        let name = makeLabel("IPTV Lite", size: 23, weight: .bold)
#if MODERN
        let subtitle = makeLabel("iPhone ve iPad için hafif IPTV oynatıcı", size: 12, color: Theme.textSecondary)
#else
        let subtitle = makeLabel("iPad için hafif IPTV oynatıcı", size: 12, color: Theme.textSecondary)
#endif
        let versionLabel = makeLabel("Sürüm \(version) (\(build))", size: 11, color: Theme.textFaint)
        let info = UIStackView(arrangedSubviews: [name, subtitle, versionLabel])
        info.axis = .vertical
        info.spacing = 1
        info.translatesAutoresizingMaskIntoConstraints = false

        brand.addSubview(icon)
        brand.addSubview(info)
        NSLayoutConstraint.activate([
            brand.heightAnchor.constraint(equalToConstant: 104),
            icon.leadingAnchor.constraint(equalTo: brand.leadingAnchor, constant: 18),
            icon.centerYAnchor.constraint(equalTo: brand.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 58),
            icon.heightAnchor.constraint(equalToConstant: 58),
            info.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14),
            info.trailingAnchor.constraint(lessThanOrEqualTo: brand.trailingAnchor, constant: -18),
            info.centerYAnchor.constraint(equalTo: brand.centerYAnchor)
        ])
        stack.addArrangedSubview(brand)

        stack.addArrangedSubview(card(title: "YAYINCI",
                                      body: "Hamza Özcan\nİletişim: hamzaozcan75@hotmail.com"))

        let contactButton = UIButton(type: .system)
        contactButton.setTitle("E-posta gönder", for: .normal)
        contactButton.setTitleColor(Theme.accent, for: .normal)
        contactButton.titleLabel?.font = Theme.font(14, weight: .semibold)
        contactButton.contentHorizontalAlignment = .left
        contactButton.addTarget(self, action: #selector(sendMail), for: .touchUpInside)
        stack.addArrangedSubview(contactButton)

        stack.addArrangedSubview(card(title: "BU SÜRÜMDE",
                                      body: "• M3U ve Xtream hesapları\n• Canlı TV, film ve dizi listeleri\n• Sunucudan gelen kategori adları ve sırası\n• Adlandırılabilir çoklu favori listeleri\n• İzlemeye devam etme\n• Gömülü güncel video/ses çözücüleri\n• Ses ve altyazı parçası seçimi\n• Tam ekran ve desteklendiği yerde PiP\n• Uygulama içinde YouTube sayfası"))

#if MODERN
        stack.addArrangedSubview(card(title: "CİHAZ UYUMLULUĞU",
                                      body: "Bu sürüm iOS 18 ve üzeri iPhone ve iPad cihazlar için hazırlandı. Uyumlu yayınlar Apple AVPlayer ile doğrudan açılır. MKV, AVI, WMV, FLV, HEVC ve ilerlemeli MPEG-TS gibi biçimler için uygulamanın içine gömülü güncel libVLC/FFmpeg motoru otomatik devreye girer; ayrıca VLC uygulaması kurmak gerekmez."))

        stack.addArrangedSubview(card(title: "YOUTUBE",
                                      body: "YouTube sekmesi, uygulamanın içinde m.youtube.com sayfasını WebKit ile açar. Oturum, arama, abonelikler ve oynatma listeleri YouTube üzerinden yönetilir. Arka planda ses devam eder ve çok sesli videolarda Ses menüsünden parça seçilebilir."))
#else
        stack.addArrangedSubview(card(title: "CİHAZ UYUMLULUĞU",
                                      body: "Bu sürüm iPad Air 1. nesil ve iOS 12.5.x için hazırlandı. Uyumlu yayınlar Apple AVPlayer ile oynatılır. HLS (.m3u8) ve iPad'in desteklediği MP4 aileleri doğrudan açılır. MKV, AVI, WMV, FLV, HEVC ve ilerlemeli MPEG-TS gibi biçimler için uygulamanın içine gömülü güncel libVLC/FFmpeg motoru otomatik devreye girer; ayrıca VLC uygulaması kurmak gerekmez."))

        stack.addArrangedSubview(card(title: "YOUTUBE",
                                      body: "YouTube sekmesi, uygulamanın içinde m.youtube.com sayfasını WebKit ile açar. Oturum, arama, abonelikler ve oynatma listeleri YouTube üzerinden yönetilir. YouTube'un iOS 12 tarayıcı desteğini sonlandırması hâlinde sayfa veya video oynatma çalışmayabilir; bu durum uygulama güncellemesiyle değil YouTube tarafındaki değişiklikle ilgilidir."))
#endif

        stack.addArrangedSubview(card(title: "KULLANIM SÖZLEŞMESİ",
                                      body: legalText))

        stack.addArrangedSubview(card(title: "KULLANILAN YAZILIMLAR",
                                      body: componentsText))

        let copyright = makeLabel("© 2026 Hamza Özcan · IPTV Lite", size: 11, color: Theme.textFaint)
        copyright.textAlignment = .center
        stack.addArrangedSubview(copyright)
    }

    private func card(title: String, body: String) -> UIView {
        let container = UIView()
        container.backgroundColor = Theme.panel
        container.layer.cornerRadius = 13
        container.addBorder()

        let heading = makeLabel(title, size: 10, weight: .semibold, color: Theme.accent)
        let text = UILabel()
        text.numberOfLines = 0
        text.font = Theme.font(12.5)
        text.textColor = Theme.textSecondary
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3.5
        text.attributedText = NSAttributedString(string: body, attributes: [
            .font: Theme.font(12.5),
            .foregroundColor: Theme.textSecondary,
            .paragraphStyle: paragraph
        ])

        let stack = UIStackView(arrangedSubviews: [heading, text])
        stack.axis = .vertical
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 15),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -15),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14)
        ])
        return container
    }

    @objc private func sendMail() {
        guard let url = URL(string: "mailto:hamzaozcan75@hotmail.com?subject=IPTV%20Lite") else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private var legalText: String {
        return """
        IPTV Lite \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")

        1. Kullanım
        Bu sözleşmeyi kabul ederek IPTV Lite'ı iPad cihazınızda kullanabilirsiniz. Yayın bağlantılarını ve hesapları siz eklersiniz. Uygulamanın kurulması herhangi bir yayın aboneliği sağlamaz.

        2. Yayın ve içerik
        Yayın sağlayıcınızın kullanım koşulları ve içerik üzerindeki haklar geçerlidir. Uygulama kayıt veya indirme özelliği sunmaz.

        3. Hesaplar
        Hesap bilgileri yalnızca ilgili sağlayıcıya bağlanmak için kullanılır ve bu cihazda saklanır. Hesap bilgilerinizin doğruluğu ve yetkili kullanımı size aittir. Cihazınızda ekran kilidi kullanmanız önerilir.

        4. Üçüncü taraf bileşenleri
        Apple sistem çerçeveleri ve varsa üçüncü taraf yazılımlar kendi lisanslarına tabidir. Bu sözleşme, bu lisanslarla tanınan hakları sınırlamaz.

        5. Sürümün kapsamı
        Yayıncı yazılımı bu sürümdeki özellikleriyle sunar. Kanundan doğan yükümlülükler saklı kalmak üzere; teknik destek, belirli sürede yanıt, bakım, güncelleme, yeni özellik veya hata giderme taahhüdü vermez. İletişim adresi bildirim iletmek içindir.

        6. Yayın erişimi ve sorumluluğun kapsamı
        Yayınların erişilebilirliği, içeriği ve kalitesi ilgili sağlayıcıya, kullanıcının aboneliğine, cihazına ve bağlantısına bağlıdır. Yayıncı; kesintisiz yayın, belirli bir sağlayıcıyla sürekli uyumluluk veya eksiksiz oynatma için ek bir garanti vermez. Bu hükümler yalnızca hukuken izin verilen ölçüde uygulanır. Yayıncının kastından veya ağır kusurundan doğan sorumluluğu ve kullanıcının kanunen vazgeçemeyeceği hakları saklıdır.

        7. Kaldırma
        Uygulamayı iPad'inizden silerek kaldırabilirsiniz. Uygulama verileri de cihazdan silinir; favoriler ve izleme konumları için ayrı yedekleme yapılmaz.
        """
    }

    private var componentsText: String {
        return """
        Uygulama, Apple tarafından sağlanan Foundation, UIKit, AVFoundation, AVKit ve WebKit çerçevelerini kullanır. Bu çerçeveler Apple'ın lisans ve kullanım koşullarına tabidir.

        Proje dosyaları XcodeGen ile üretilir (MIT lisansı, https://github.com/yonaskolb/XcodeGen). Derleme isteğe bağlı olarak GitHub Actions üzerinde yapılabilir (https://github.com/features/actions).

        Uygulama, AVPlayer'ın çözemediği yayınlar için MobileVLCKit 3.7.5 (libVLC 3.0.24 ve FFmpeg 8.1) motorunu içerir. MobileVLCKit ve libVLC, VideoLAN tarafından LGPL v2.1 altında sunulur; kaynak kodu https://code.videolan.org/videolan/VLCKit adresindedir. FFmpeg, LGPL/GPL koşullarına tabidir; ayrıntılar https://ffmpeg.org/legal.html adresindedir. YouTube sayfası WebKit üzerinde yüklenir; YouTube içeriği Google/YouTube koşullarına tabidir.

        Kaynaklar:
        Apple: https://developer.apple.com/
        AVFoundation: https://developer.apple.com/av-foundation/
        WebKit: https://developer.apple.com/documentation/webkit
        VLCKit: https://code.videolan.org/videolan/VLCKit
        FFmpeg: https://ffmpeg.org/
        YouTube: https://www.youtube.com/
        """
    }
}
