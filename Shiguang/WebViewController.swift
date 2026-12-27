import UIKit
import WebKit
import SafariServices

/// 去掉系统键盘上方的「完成」辅助横条：iOS 13+ 允许子类覆写 inputAccessoryView 返回 nil。
final class NoAccessoryWebView: WKWebView {
    override var inputAccessoryView: UIView? { nil }
}

/// 主界面：全屏 WKWebView 包住「记录时光」手机版页面，外加首启登录层、断网错误层。
final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {

    private var webView: WKWebView!
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let refreshControl = UIRefreshControl()
    private var loginOverlay: LoginOverlay!
    private var errorOverlay: ErrorOverlay!
    private var lastBackgroundDate: Date?
    private var progressObservation: NSKeyValueObservation?

    private var isShowingLogin: Bool { loginOverlay != nil && !loginOverlay.isHidden }
    private var isShowingError: Bool { errorOverlay != nil && !errorOverlay.isHidden }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
    /// iPhone 保持竖屏；iPad（含 iPad mini 7）支持横竖屏旋转
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .allButUpsideDown : .portrait
    }
    override var shouldAutorotate: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.cream
        setupWebView()
        setupOverlays()
        NotificationCenter.default.addObserver(self, selector: #selector(appDidEnterBackground),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        start()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        progressObservation?.invalidate()
    }

    // MARK: - Setup

    private func setupWebView() {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.allowsInlineMediaPlayback = true

        webView = NoAccessoryWebView(frame: .zero, configuration: cfg)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = Theme.cream
        webView.scrollView.backgroundColor = Theme.cream
        // 顶部贴安全区下沿（避开灵动岛），底部延伸到屏幕边缘，让页面用 env(safe-area-inset-bottom) 自己留白
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.alwaysBounceVertical = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.allowsBackForwardNavigationGestures = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.progressTintColor = Theme.ink
        progressBar.trackTintColor = .clear
        progressBar.isHidden = true
        view.addSubview(progressBar)
        NSLayoutConstraint.activate([
            progressBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2.5),
        ])

        refreshControl.tintColor = Theme.muted
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
            let value = Float(view.estimatedProgress)
            DispatchQueue.main.async { self?.updateProgress(value) }
        }
    }

    private func setupOverlays() {
        loginOverlay = LoginOverlay(frame: view.bounds)
        loginOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        loginOverlay.isHidden = true
        view.addSubview(loginOverlay)
        loginOverlay.onSubmit = { [weak self] server, user, password in
            self?.handleLogin(serverText: server, user: user, password: password)
        }

        errorOverlay = ErrorOverlay(frame: view.bounds)
        errorOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        errorOverlay.isHidden = true
        view.addSubview(errorOverlay)
        errorOverlay.onRetry = { [weak self] in self?.retry() }
        errorOverlay.onEdit = { [weak self] in self?.showLogin(error: nil) }
    }

    // MARK: - Flow

    private func start() {
        if CredentialStore.load() != nil, let url = ServerConfig.currentURL() {
            load(url)
        } else {
            showLogin(error: nil)
        }
    }

    private func load(_ url: URL) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadRevalidatingCacheData
        webView.load(request)
    }

    private func retry() {
        errorOverlay.isHidden = true
        if CredentialStore.load() != nil, let url = ServerConfig.currentURL() {
            load(url)
        } else {
            showLogin(error: nil)
        }
    }

    @objc private func handleRefresh() {
        if let url = webView.url, let scheme = url.scheme?.lowercased(), scheme.hasPrefix("http") {
            webView.reload()
        } else if CredentialStore.load() != nil, let url = ServerConfig.currentURL() {
            load(url)
        } else {
            refreshControl.endRefreshing()
        }
    }

    private func handleLogin(serverText: String, user: String, password: String) {
        guard let url = ServerConfig.normalizedURL(from: serverText) else {
            loginOverlay.showError("服务器地址格式不正确，例如 http://60.205.178.145:8765")
            return
        }
        let name = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !password.isEmpty else {
            loginOverlay.showError("请填写用户名和密码")
            return
        }
        ServerConfig.urlString = url.absoluteString
        CredentialStore.save(Credentials(user: name, password: password))
        loginOverlay.setBusy(true)
        load(url)
    }

    private func updateProgress(_ value: Float) {
        if value >= 1.0 {
            progressBar.setProgress(1, animated: false)
            progressBar.isHidden = true
            refreshControl.endRefreshing()
        } else if value > 0.03 && !isShowingLogin && !isShowingError {
            progressBar.isHidden = false
            progressBar.setProgress(value, animated: true)
        }
    }

    private func showLogin(error: String?) {
        errorOverlay.isHidden = true
        progressBar.isHidden = true
        let creds = CredentialStore.load()
        loginOverlay.prepare(server: ServerConfig.urlString,
                             user: creds?.user ?? "admin",
                             password: creds?.password ?? "",
                             error: error)
        loginOverlay.isHidden = false
        view.bringSubviewToFront(loginOverlay)
    }

    private func showError(message: String) {
        progressBar.isHidden = true
        let address = ServerConfig.currentURL()?.absoluteString ?? ServerConfig.urlString
        errorOverlay.show(message: message, address: address)
        errorOverlay.isHidden = false
        view.bringSubviewToFront(errorOverlay)
    }

    private func handleFailure(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }

        if ns.domain == NSURLErrorDomain && (ns.code == NSURLErrorUserCancelledAuthentication || ns.code == NSURLErrorUserAuthenticationRequired) {
            CredentialStore.clear()
            showLogin(error: "账号或密码不正确，请重新输入")
            return
        }

        if isShowingLogin {
            if loginOverlay.isBusy {
                loginOverlay.setBusy(false)
                loginOverlay.showError(friendlyMessage(ns))
            }
            return
        }

        showError(message: friendlyMessage(ns))
    }

    private func friendlyMessage(_ ns: NSError) -> String {
        guard ns.domain == NSURLErrorDomain else { return ns.localizedDescription }
        switch ns.code {
        case NSURLErrorCannotConnectToHost:
            return "连不上服务器。请检查网络，或确认服务器地址是否正确。"
        case NSURLErrorTimedOut:
            return "连接超时，稍后再试。"
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            return "网络未连接，请检查 Wi-Fi 或蜂窝网络。"
        case NSURLErrorDNSLookupFailed, NSURLErrorCannotFindHost:
            return "找不到服务器，请检查服务器地址。"
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted:
            return "安全连接失败，请检查服务器地址。"
        default:
            return ns.localizedDescription
        }
    }

    // MARK: - Foreground refresh

    @objc private func appDidEnterBackground() {
        lastBackgroundDate = Date()
    }

    @objc private func appDidBecomeActive() {
        guard let since = lastBackgroundDate else { return }
        lastBackgroundDate = nil
        guard Date().timeIntervalSince(since) > 90 else { return }
        guard !isShowingLogin, !isShowingError else { return }
        guard let url = webView.url, let scheme = url.scheme?.lowercased(), scheme.hasPrefix("http") else { return }
        // 页面正开着弹窗或正在输入时不打断
        let js = "!!document.querySelector('dialog[open]') || !!document.querySelector('input:focus, textarea:focus, select:focus')"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            if let busy = result as? Bool, busy { return }
            self?.webView.reload()
        }
    }

    // MARK: - External links

    private func openInSafari(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        let vc = SFSafariViewController(url: url)
        present(vc, animated: true)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if isShowingError { errorOverlay.isHidden = true }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        progressBar.isHidden = true
        errorOverlay.isHidden = true
        if isShowingLogin {
            loginOverlay.setBusy(false)
            loginOverlay.isHidden = true
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
        handleFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
        handleFailure(error)
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let method = challenge.protectionSpace.authenticationMethod
        if method == NSURLAuthenticationMethodHTTPBasic || method == NSURLAuthenticationMethodHTTPDigest {
            if let creds = CredentialStore.load(), challenge.previousFailureCount == 0 {
                let credential = URLCredential(user: creds.user, password: creds.password, persistence: .none)
                completionHandler(.useCredential, credential)
            } else {
                CredentialStore.clear()
                completionHandler(.cancelAuthenticationChallenge, nil)
                DispatchQueue.main.async { [weak self] in
                    self?.showLogin(error: "账号或密码不正确，请重新输入")
                }
            }
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        // 「导出 Excel」：页面在壳内导航到 /api/export，这里拦下来用原生下载 + 分享面板另存/发送
        if url.path == "/api/export" {
            decisionHandler(.cancel)
            downloadExport(url)
            return
        }
        let scheme = (url.scheme ?? "").lowercased()
        if ["tel", "mailto", "sms", "facetime"].contains(scheme) {
            decisionHandler(.cancel)
            if UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            return
        }
        // 站外链接（如账号页的「打开」）用系统浏览器打开，不在壳里跳走
        if navigationAction.targetFrame?.isMainFrame == true,
           navigationAction.navigationType == .linkActivated,
           let host = url.host, let siteHost = ServerConfig.currentURL()?.host, host != siteHost {
            decisionHandler(.cancel)
            openInSafari(url)
            return
        }
        decisionHandler(.allow)
    }

    // MARK: - 导出 Excel

    /// 带登录凭据下载 /api/export，完成后弹系统分享面板（存储到「文件」/ AirDrop / 发微信…）。
    private func downloadExport(_ url: URL) {
        guard let creds = CredentialStore.load() else {
            presentExportError("请先登录再导出")
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        let token = Data("\(creds.user):\(creds.password)".utf8).base64EncodedString()
        req.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        let task = URLSession.shared.downloadTask(with: req) { [weak self] tempURL, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let error = error {
                    self.presentExportError("导出失败：\(error.localizedDescription)")
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200, let tempURL = tempURL else {
                    self.presentExportError(status == 403 ? "只读账号不能导出 Excel" : "导出失败（HTTP \(status)）")
                    return
                }
                let name = Self.exportFilename(from: response as? HTTPURLResponse) ?? "记录时光.xlsx"
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: dest)
                do {
                    try FileManager.default.moveItem(at: tempURL, to: dest)
                } catch {
                    self.presentExportError("保存导出文件失败")
                    return
                }
                self.presentShareSheet(for: dest)
            }
        }
        task.resume()
    }

    private static func exportFilename(from response: HTTPURLResponse?) -> String? {
        guard let cd = response?.value(forHTTPHeaderField: "Content-Disposition") else { return nil }
        if let range = cd.range(of: "filename*=UTF-8''") {
            let rest = cd[range.upperBound...]
            let raw = rest.split(separator: ";").first.map(String.init) ?? ""
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let decoded = trimmed.removingPercentEncoding, !decoded.isEmpty { return decoded }
        }
        return nil
    }

    private func presentShareSheet(for fileURL: URL) {
        let vc = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = view
        vc.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
        present(vc, animated: true)
    }

    private func presentExportError(_ message: String) {
        let alert = UIAlertController(title: "导出 Excel", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { openInSafari(url) }
        return nil
    }
}

// MARK: - 登录层

final class LoginOverlay: UIView, UITextFieldDelegate, UIGestureRecognizerDelegate {

    var onSubmit: ((String, String, String) -> Void)?

    private let scroll = UIScrollView()
    private let content = UIView()
    private let logoView = UIImageView()
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let card = UIView()
    private let serverLabel = UILabel()
    private let userLabel = UILabel()
    private let passLabel = UILabel()
    private let serverField = UITextField()
    private let userField = UITextField()
    private let passField = UITextField()
    private let sep1 = UIView()
    private let sep2 = UIView()
    private let errorLabel = UILabel()
    private let submitButton = UIButton(type: .custom)
    private let hintLabel = UILabel()

    private let rowHeight: CGFloat = 50
    private let labelWidth: CGFloat = 88
    private let contentHeight: CGFloat = 470
    private var keyboardInset: CGFloat = 0
    private var busy = false

    var isBusy: Bool { busy }

    override init(frame: CGRect) {
        super.init(frame: frame)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundColor = Theme.cream
        build()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func build() {
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = false
        scroll.keyboardDismissMode = .interactive
        addSubview(scroll)
        scroll.addSubview(content)

        logoView.image = UIImage(named: "Logo")
        logoView.contentMode = .scaleAspectFit
        content.addSubview(logoView)

        titleLabel.text = "记录时光"
        titleLabel.font = .systemFont(ofSize: 27, weight: .bold)
        titleLabel.textColor = Theme.ink
        titleLabel.textAlignment = .center
        content.addSubview(titleLabel)

        subLabel.text = "家庭账本 · 连接阿里云服务"
        subLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        subLabel.textColor = Theme.muted
        subLabel.textAlignment = .center
        content.addSubview(subLabel)

        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = Theme.line.cgColor
        content.addSubview(card)

        for label in [serverLabel, userLabel, passLabel] {
            label.font = .systemFont(ofSize: 13.5, weight: .medium)
            label.textColor = Theme.muted
            card.addSubview(label)
        }
        serverLabel.text = "服务器地址"
        userLabel.text = "用户名"
        passLabel.text = "密码"

        configure(serverField, placeholder: "http://…:8765", keyboard: .URL, secure: false)
        serverField.textContentType = .URL
        serverField.returnKeyType = .next
        serverField.autocapitalizationType = .none

        configure(userField, placeholder: "admin", keyboard: .default, secure: false)
        userField.textContentType = .username
        userField.returnKeyType = .next

        configure(passField, placeholder: "网页版登录密码", keyboard: .default, secure: true)
        passField.textContentType = .password
        passField.returnKeyType = .done

        for field in [serverField, userField, passField] {
            field.delegate = self
            card.addSubview(field)
        }

        for separator in [sep1, sep2] {
            separator.backgroundColor = Theme.line
            card.addSubview(separator)
        }

        errorLabel.font = .systemFont(ofSize: 13, weight: .medium)
        errorLabel.textColor = Theme.danger
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 2
        errorLabel.isHidden = true
        content.addSubview(errorLabel)

        submitButton.setTitle("连接", for: .normal)
        submitButton.setTitleColor(Theme.creamLight, for: .normal)
        submitButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        submitButton.backgroundColor = Theme.ink
        submitButton.layer.cornerRadius = 15
        submitButton.layer.cornerCurve = .continuous
        submitButton.addTarget(self, action: #selector(submitTapped), for: .touchUpInside)
        content.addSubview(submitButton)

        hintLabel.text = "地址、账号、密码与网页版一致；凭据只保存在本机钥匙串"
        hintLabel.font = .systemFont(ofSize: 11.5)
        hintLabel.textColor = Theme.muted
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 2
        content.addSubview(hintLabel)

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    private func configure(_ field: UITextField, placeholder: String, keyboard: UIKeyboardType, secure: Bool) {
        field.font = .systemFont(ofSize: 16)
        field.textColor = Theme.ink
        field.tintColor = Theme.ink
        field.keyboardType = keyboard
        field.isSecureTextEntry = secure
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.clearButtonMode = .whileEditing
        field.placeholder = placeholder
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        scroll.frame = bounds

        let visibleHeight = height - keyboardInset
        let top = max(20, (visibleHeight - contentHeight) / 2)
        content.frame = CGRect(x: 0, y: top, width: width, height: contentHeight)
        scroll.contentSize = CGSize(width: width, height: top + contentHeight)
        scroll.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: keyboardInset, right: 0)

        let centerX = width / 2
        logoView.frame = CGRect(x: centerX - 34, y: 0, width: 68, height: 68)
        titleLabel.frame = CGRect(x: 16, y: 78, width: width - 32, height: 34)
        subLabel.frame = CGRect(x: 16, y: 114, width: width - 32, height: 20)

        let cardWidth = min(width - 44, 460)
        let cardX = (width - cardWidth) / 2
        let cardY: CGFloat = 152
        card.frame = CGRect(x: cardX, y: cardY, width: cardWidth, height: rowHeight * 3)

        let labelX: CGFloat = 16
        let fieldX = labelX + labelWidth
        let fieldWidth = cardWidth - fieldX - 10
        serverLabel.frame = CGRect(x: labelX, y: 0, width: labelWidth, height: rowHeight)
        userLabel.frame = CGRect(x: labelX, y: rowHeight, width: labelWidth, height: rowHeight)
        passLabel.frame = CGRect(x: labelX, y: rowHeight * 2, width: labelWidth, height: rowHeight)
        serverField.frame = CGRect(x: fieldX, y: 0, width: fieldWidth, height: rowHeight)
        userField.frame = CGRect(x: fieldX, y: rowHeight, width: fieldWidth, height: rowHeight)
        passField.frame = CGRect(x: fieldX, y: rowHeight * 2, width: fieldWidth, height: rowHeight)
        sep1.frame = CGRect(x: labelX, y: rowHeight, width: cardWidth - labelX - 16, height: 0.5)
        sep2.frame = CGRect(x: labelX, y: rowHeight * 2, width: cardWidth - labelX - 16, height: 0.5)

        errorLabel.frame = CGRect(x: 20, y: cardY + 150 + 6, width: width - 40, height: 32)
        let buttonWidth = min(width - 44, 460)
        submitButton.frame = CGRect(x: centerX - buttonWidth / 2, y: cardY + 150 + 44, width: buttonWidth, height: 52)
        hintLabel.frame = CGRect(x: 20, y: submitButton.frame.maxY + 12, width: width - 40, height: 32)
    }

    // MARK: API

    func prepare(server: String, user: String, password: String, error: String?) {
        serverField.text = server
        userField.text = user
        passField.text = password
        setBusy(false)
        if let error = error, !error.isEmpty {
            showError(error)
        } else {
            errorLabel.isHidden = true
        }
        scroll.contentOffset = .zero
        setNeedsLayout()
    }

    func showError(_ message: String) {
        errorLabel.text = message
        errorLabel.isHidden = false
    }

    func setBusy(_ on: Bool) {
        busy = on
        submitButton.isEnabled = !on
        submitButton.alpha = on ? 0.62 : 1
        submitButton.setTitle(on ? "连接中…" : "连接", for: .normal)
    }

    // MARK: Actions

    @objc private func submitTapped() {
        guard !busy else { return }
        errorLabel.isHidden = true
        endEditing(true)
        onSubmit?(serverField.text ?? "", userField.text ?? "", passField.text ?? "")
    }

    @objc private func dismissKeyboard() {
        endEditing(true)
    }

    @objc private func keyboardChanged(_ note: Notification) {
        guard window != nil,
              let screenFrame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
        let frame = convert(screenFrame, from: nil)
        keyboardInset = max(0, bounds.height - frame.minY)
        setNeedsLayout()
        layoutIfNeeded()
    }

    @objc private func keyboardWillHide(_ note: Notification) {
        keyboardInset = 0
        setNeedsLayout()
        layoutIfNeeded()
    }

    // MARK: UITextFieldDelegate / UIGestureRecognizerDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === serverField {
            userField.becomeFirstResponder()
        } else if textField === userField {
            passField.becomeFirstResponder()
        } else {
            submitTapped()
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl)
    }
}

// MARK: - 错误层

final class ErrorOverlay: UIView {

    var onRetry: (() -> Void)?
    var onEdit: (() -> Void)?

    private let iconBg = UIView()
    private let iconLabel = UILabel()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let retryButton = UIButton(type: .custom)
    private let editButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundColor = Theme.cream

        iconBg.backgroundColor = Theme.ink
        iconBg.layer.cornerRadius = 30
        addSubview(iconBg)

        iconLabel.text = "!"
        iconLabel.font = .systemFont(ofSize: 28, weight: .bold)
        iconLabel.textColor = Theme.cream
        iconLabel.textAlignment = .center
        addSubview(iconLabel)

        titleLabel.text = "暂时连不上"
        titleLabel.font = .systemFont(ofSize: 19, weight: .semibold)
        titleLabel.textColor = Theme.ink
        titleLabel.textAlignment = .center
        addSubview(titleLabel)

        detailLabel.font = .systemFont(ofSize: 13.5)
        detailLabel.textColor = Theme.muted
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0
        addSubview(detailLabel)

        retryButton.setTitle("重试", for: .normal)
        retryButton.setTitleColor(Theme.creamLight, for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 16.5, weight: .semibold)
        retryButton.backgroundColor = Theme.ink
        retryButton.layer.cornerRadius = 14
        retryButton.layer.cornerCurve = .continuous
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        addSubview(retryButton)

        editButton.setTitle("修改服务器地址或登录信息", for: .normal)
        editButton.setTitleColor(Theme.ink, for: .normal)
        editButton.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .medium)
        editButton.addTarget(self, action: #selector(editTapped), for: .touchUpInside)
        addSubview(editButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(message: String, address: String) {
        detailLabel.text = message + "\n" + address
        setNeedsLayout()
    }

    @objc private func retryTapped() {
        onRetry?()
    }

    @objc private func editTapped() {
        onEdit?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        let centerX = width / 2

        let iconSize: CGFloat = 60
        let detailWidth = min(width - 56, 420)
        let detailHeight = detailLabel.sizeThatFits(CGSize(width: detailWidth, height: .greatestFiniteMagnitude)).height
        let total = iconSize + 18 + 26 + 8 + detailHeight + 24 + 50 + 10 + 36
        var y = max(48, (height - total) / 2)

        iconBg.frame = CGRect(x: centerX - iconSize / 2, y: y, width: iconSize, height: iconSize)
        iconLabel.frame = iconBg.frame
        y += iconSize + 18

        titleLabel.frame = CGRect(x: 16, y: y, width: width - 32, height: 26)
        y += 26 + 8

        detailLabel.frame = CGRect(x: (width - detailWidth) / 2, y: y, width: detailWidth, height: detailHeight)
        y += detailHeight + 24

        let buttonWidth = min(width - 56, 320)
        retryButton.frame = CGRect(x: centerX - buttonWidth / 2, y: y, width: buttonWidth, height: 50)
        y += 50 + 10

        editButton.frame = CGRect(x: 16, y: y, width: width - 32, height: 36)
    }
}
