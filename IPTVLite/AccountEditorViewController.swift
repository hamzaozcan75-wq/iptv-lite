import UIKit

final class AccountEditorViewController: UIViewController, UITextFieldDelegate {
    private let original: Account?
    private var mode: AccountMode

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let nameField = AccountEditorViewController.makeField("Örn. Salon hesabı")
    private let modeControl = UISegmentedControl(items: ["M3U", "Xtream"])
    private let m3uField = AccountEditorViewController.makeField("http://sunucu:port/get.php?...")
    private let serverField = AccountEditorViewController.makeField("http://sunucu:port")
    private let userField = AccountEditorViewController.makeField("Kullanıcı adı")
    private let passwordField = AccountEditorViewController.makeField("Şifre")
    private let m3uBox = UIStackView()
    private let xtreamBox = UIStackView()
    private let testButton = UIButton(type: .system)
    private let statusLabel = makeLabel("", size: 12, color: Theme.textSecondary)

    init(account: Account?) {
        self.original = account
        self.mode = account?.mode ?? .m3u
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = original == nil ? "Hesap Ekle" : "Hesabı Düzenle"
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel,
                                                           target: self,
                                                           action: #selector(cancelTapped))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Kaydet",
                                                            style: .done,
                                                            target: self,
                                                            action: #selector(saveTapped))
        setupFields()
        setupLayout()
        fill()
        registerKeyboard()
    }

    private func setupFields() {
        nameField.textContentType = .nickname
        m3uField.keyboardType = .URL
        m3uField.textContentType = .URL
        serverField.keyboardType = .URL
        serverField.textContentType = .URL
        userField.textContentType = .username
        passwordField.textContentType = .password
        passwordField.isSecureTextEntry = true

        for field in [nameField, m3uField, serverField, userField, passwordField] {
            field.delegate = self
            field.returnKeyType = .next
        }
        passwordField.returnKeyType = .done

        modeControl.selectedSegmentIndex = mode == .m3u ? 0 : 1
        modeControl.tintColor = Theme.accent
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)

        testButton.setTitle("Bağlantıyı test et", for: .normal)
        testButton.setTitleColor(Theme.accent, for: .normal)
        testButton.titleLabel?.font = Theme.font(14, weight: .semibold)
        testButton.contentHorizontalAlignment = .left
        testButton.addTarget(self, action: #selector(testTapped), for: .touchUpInside)

        statusLabel.numberOfLines = 0
    }

    private func setupLayout() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -22),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -30),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -44)
        ])

        stack.addArrangedSubview(sectionLabel("HESAP"))
        stack.addArrangedSubview(formLabel("Hesap adı"))
        stack.addArrangedSubview(nameField)
        stack.setCustomSpacing(18, after: nameField)

        stack.addArrangedSubview(formLabel("Bağlantı türü"))
        stack.addArrangedSubview(modeControl)
        stack.setCustomSpacing(18, after: modeControl)

        m3uBox.axis = .vertical
        m3uBox.spacing = 8
        m3uBox.addArrangedSubview(formLabel("M3U liste adresi"))
        m3uBox.addArrangedSubview(m3uField)
        let m3uHint = makeLabel("İnternet adresi (http/https). get.php adresleri de kabul edilir.",
                                size: 11, color: Theme.textFaint)
        m3uHint.numberOfLines = 0
        m3uBox.addArrangedSubview(m3uHint)
        stack.addArrangedSubview(m3uBox)

        xtreamBox.axis = .vertical
        xtreamBox.spacing = 8
        xtreamBox.addArrangedSubview(formLabel("Sunucu adresi"))
        xtreamBox.addArrangedSubview(serverField)
        xtreamBox.addArrangedSubview(formLabel("Kullanıcı adı"))
        xtreamBox.addArrangedSubview(userField)
        xtreamBox.addArrangedSubview(formLabel("Şifre"))
        xtreamBox.addArrangedSubview(passwordField)
        let xtreamHint = makeLabel("Sunucu adresi genellikle http://host:port biçimindedir.",
                                   size: 11, color: Theme.textFaint)
        xtreamHint.numberOfLines = 0
        xtreamBox.addArrangedSubview(xtreamHint)
        stack.addArrangedSubview(xtreamBox)

        stack.addArrangedSubview(testButton)
        stack.addArrangedSubview(statusLabel)
        stack.setCustomSpacing(22, after: statusLabel)

        let note = makeLabel("Hesap bilgileri yalnızca bu iPad'de saklanır. Şifreler sağlayıcıya bağlanmak için kullanılır.",
                             size: 11, color: Theme.textFaint)
        note.numberOfLines = 0
        stack.addArrangedSubview(note)

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        m3uBox.isHidden = mode != .m3u
        xtreamBox.isHidden = mode != .xtream
    }

    private func fill() {
        guard let account = original else { return }
        nameField.text = account.name
        m3uField.text = account.m3uURL
        serverField.text = account.server
        userField.text = account.username
        passwordField.text = account.password
    }

    @objc private func modeChanged() {
        mode = modeControl.selectedSegmentIndex == 0 ? .m3u : .xtream
        m3uBox.isHidden = mode != .m3u
        xtreamBox.isHidden = mode != .xtream
        statusLabel.text = ""
    }

    @objc private func cancelTapped() {
        dismiss(animated: true, completion: nil)
    }

    @objc private func saveTapped() {
        dismissKeyboard()
        guard let account = validatedAccount() else { return }
        if original == nil {
            Store.shared.addAccount(account)
        } else {
            Store.shared.updateAccount(account)
        }
        dismiss(animated: true, completion: nil)
    }

    private func validatedAccount() -> Account? {
        let name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var account = original ?? Account(name: "", mode: mode)
        account.mode = mode

        if mode == .m3u {
            let raw = (m3uField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else {
                showAlert("M3U adresi gerekli.")
                return nil
            }
            let normalized = AccountEditor.normalizedURL(raw)
            guard let url = URL(string: normalized), let host = url.host, !host.isEmpty,
                  let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                showAlert("Geçerli bir M3U adresi girin.")
                return nil
            }
            account.m3uURL = normalized
            account.server = ""
            account.username = ""
            account.password = ""
            if name.isEmpty { account.name = host }
        } else {
            let raw = (serverField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let user = (userField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let password = passwordField.text ?? ""
            guard !raw.isEmpty, !user.isEmpty, !password.isEmpty else {
                showAlert("Sunucu, kullanıcı adı ve şifre gerekli.")
                return nil
            }
            let normalized = AccountEditor.normalizedURL(raw)
            guard let url = URL(string: normalized), let host = url.host, !host.isEmpty,
                  let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                showAlert("Geçerli bir sunucu adresi girin.")
                return nil
            }
            account.server = normalized
            account.username = user
            account.password = password
            account.m3uURL = ""
            if name.isEmpty { account.name = host }
        }

        account.name = name.isEmpty ? account.displayHost : name

        if let previous = original {
            let changed = previous.mode != account.mode
                || previous.m3uURL != account.m3uURL
                || previous.server != account.server
                || previous.username != account.username
                || previous.password != account.password
            if changed {
                account.liveCount = -1
                account.movieCount = -1
                account.seriesCount = -1
                account.statsUpdated = nil
                account.lastOpened = nil
            }
        }
        return account
    }

    @objc private func testTapped() {
        dismissKeyboard()
        guard let account = validatedAccount() else { return }
        testButton.isEnabled = false
        statusLabel.textColor = Theme.textSecondary
        statusLabel.text = "Bağlantı deneniyor…"

        if account.mode == .xtream {
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try XtreamAPI(account: account).testConnection()
                    DispatchQueue.main.async {
                        self.statusLabel.textColor = Theme.success
                        self.statusLabel.text = result
                        self.testButton.isEnabled = true
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.statusLabel.textColor = Theme.danger
                        self.statusLabel.text = error.localizedDescription
                        self.testButton.isEnabled = true
                    }
                }
            }
        } else {
            testM3U(account.m3uURL)
        }
    }

    private func testM3U(_ raw: String) {
        guard let url = URL(string: AccountEditor.normalizedURL(raw)) else {
            statusLabel.textColor = Theme.danger
            statusLabel.text = "Adres geçersiz."
            testButton.isEnabled = true
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 20
        request.setValue("IPTVLite/1.0 (iPad; iOS 12)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                self.testButton.isEnabled = true
                if let error = error {
                    self.statusLabel.textColor = Theme.danger
                    self.statusLabel.text = "Adrese ulaşılamadı: \(error.localizedDescription)"
                    return
                }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 405 || code == 403 {
                    self.statusLabel.textColor = Theme.success
                    self.statusLabel.text = "Adres yanıt veriyor (HTTP \(code)). Listeyi açınca tam kontrol yapılır."
                } else if code >= 200 && code < 400 {
                    self.statusLabel.textColor = Theme.success
                    self.statusLabel.text = "Adres yanıt veriyor (HTTP \(code))."
                } else {
                    self.statusLabel.textColor = Theme.danger
                    self.statusLabel.text = "Sunucu HTTP \(code) döndü."
                }
            }
        }.resume()
    }

    private func showAlert(_ message: String) {
        let alert = UIAlertController(title: "Eksik bilgi", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Tamam", style: .default))
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Keyboard

    private func registerKeyboard() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification,
                                               object: nil)
    }

    @objc private func keyboardChanged(_ note: Notification) {
        guard let value = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
        let frame = view.convert(value.cgRectValue, from: nil)
        let overlap = max(0, view.bounds.maxY - frame.minY)
        scroll.contentInset.bottom = overlap > 0 ? overlap + 16 : 0
        scroll.scrollIndicatorInsets.bottom = scroll.contentInset.bottom
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    // MARK: - UITextFieldDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        switch textField {
        case nameField: m3uField.becomeFirstResponder()
        case m3uField: testTapped()
        case serverField: userField.becomeFirstResponder()
        case userField: passwordField.becomeFirstResponder()
        default: dismissKeyboard()
        }
        return true
    }

    // MARK: - Builders

    private func sectionLabel(_ text: String) -> UILabel {
        let label = makeLabel(text, size: 11, weight: .semibold, color: Theme.accent)
        label.numberOfLines = 1
        return label
    }

    private func formLabel(_ text: String) -> UILabel {
        return makeLabel(text, size: 12, weight: .medium, color: Theme.textSecondary)
    }

    private static func makeField(_ placeholder: String) -> UITextField {
        let field = UITextField()
        field.backgroundColor = Theme.field
        field.textColor = Theme.text
        field.font = Theme.font(15)
        field.attributedPlaceholder = Theme.placeholder(placeholder)
        field.layer.cornerRadius = 9
        field.addBorder()
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.clearButtonMode = .whileEditing
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 1))
        field.rightViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 46).isActive = true
        return field
    }
}
