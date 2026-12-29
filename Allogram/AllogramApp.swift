import SwiftUI
import WebKit
import UIKit

@main
struct AllogramApp: App {
    var body: some Scene {
        WindowGroup {
            AllogramView()
                .preferredColorScheme(.dark)
        }
    }
}

private enum Brand {
    static let home = URL(string: "https://app.allogram.ru/")!
    static let background = Color(red: 0.035, green: 0.047, blue: 0.078)
    static let accent = Color(red: 0.824, green: 0.784, blue: 1.0)

    static func allowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "app.allogram.ru",
              url.user == nil, url.password == nil else { return false }
        return url.port == nil || url.port == 443
    }

    static func safeExternal(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil else { return false }
        return url.port == nil || url.port == 443
    }
}

@MainActor
private final class Browser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var loading = false
    @Published var canGoBack = false
    @Published var errorMessage: String?
    @Published var externalURL: URL?
    private var started = false
    private var lastRequestURL = Brand.home

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.035, green: 0.047, blue: 0.078, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
    }

    func start() {
        guard !started else { return }
        started = true
        load(Brand.home)
    }

    private func load(_ url: URL) {
        guard Brand.allowed(url) else { return }
        errorMessage = nil
        loading = true
        lastRequestURL = url
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
    }

    func home() { load(Brand.home) }

    func retry() { load(lastRequestURL) }

    func reload() {
        if errorMessage != nil { retry(); return }
        // Reload the displayed page in place so forms are not inadvertently resubmitted.
        guard let url = webView.url, Brand.allowed(url) else { home(); return }
        load(url)
    }

    func goBack() {
        guard webView.canGoBack else { return }
        errorMessage = nil
        webView.goBack()
    }

    func openExternal() {
        guard let url = externalURL, Brand.safeExternal(url) else { return }
        externalURL = nil
        UIApplication.shared.open(url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if Brand.allowed(url) {
            if action.targetFrame == nil {
                if action.navigationType == .linkActivated { webView.load(action.request) }
                decisionHandler(.cancel)
            } else {
                if action.targetFrame?.isMainFrame == true {
                    lastRequestURL = url
                }
                decisionHandler(.allow)
            }
            return
        }
        // Explicit HTTPS link taps may be opened in Safari only after user confirmation.
        if action.navigationType == .linkActivated,
           (action.targetFrame == nil || action.targetFrame?.isMainFrame == true),
           Brand.safeExternal(url) {
            externalURL = url
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard !response.isForMainFrame || (response.response.url.map(Brand.allowed) ?? false) else {
            decisionHandler(.cancel)
            return
        }
        if response.isForMainFrame,
           let http = response.response as? HTTPURLResponse,
           (500...599).contains(http.statusCode) {
            errorMessage = "Сервер Allogram временно недоступен. Попробуйте позже."
            loading = false
            canGoBack = webView.canGoBack
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
        loading = true
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        canGoBack = webView.canGoBack
        if let url = webView.url, Brand.allowed(url) { lastRequestURL = url }
    }

    private func failed(_ error: Error) {
        let code = error as NSError
        if code.domain == NSURLErrorDomain && code.code == NSURLErrorCancelled { return }
        loading = false
        canGoBack = webView.canGoBack
        errorMessage = "Не удалось открыть Allogram. Проверьте подключение к интернету и повторите попытку."
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        errorMessage = "Страница остановлена. Обновите её."
    }

    // Do not suppress certificate warnings or add trust exceptions.
    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(.performDefaultHandling, nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Navigation policy handles explicit link taps. Do not create pop-up browser windows.
        return nil
    }
}

private struct HostedPage: UIViewRepresentable {
    let browser: Browser
    func makeUIView(context: Context) -> WKWebView { browser.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct AllogramView: View {
    @StateObject private var browser = Browser()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: browser.goBack) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .disabled(!browser.canGoBack)
                .accessibilityLabel("Назад")

                Button(action: browser.home) {
                    HStack(spacing: 7) {
                        Image("BrandMark")
                            .resizable().scaledToFit()
                            .frame(width: 27, height: 27)
                            .accessibilityHidden(true)
                        Text("Allogram").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                    }.frame(minHeight: 44)
                }
                .accessibilityLabel("Главная Allogram")

                Spacer()
                Button(action: browser.reload) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                }.accessibilityLabel("Обновить")
            }
            .foregroundStyle(Brand.accent)
            .padding(.horizontal, 12)
            .background(Brand.background)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Brand.accent.opacity(0.13)).frame(height: 1)
            }

            ZStack {
                HostedPage(browser: browser)
                if let message = browser.errorMessage {
                    VStack(spacing: 18) {
                        Image("BrandMark")
                            .resizable().scaledToFit()
                            .frame(width: 64, height: 64)
                            .accessibilityHidden(true)
                        Text("Allogram").font(.title2.bold())
                        Text(message)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Повторить", action: browser.retry)
                            .buttonStyle(.borderedProminent)
                            .tint(Brand.accent)
                            .foregroundStyle(Brand.background)
                            .frame(minHeight: 44)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Brand.background)
                } else if browser.loading {
                    VStack {
                        ProgressView().tint(Brand.accent)
                            .accessibilityLabel("Загрузка Allogram")
                        Spacer()
                    }
                    .padding(.top, 12)
                    .allowsHitTesting(false)
                }
            }
        }
        .background(Brand.background.ignoresSafeArea())
        .onAppear { browser.start() }
        .alert("Открыть ссылку в Safari?", isPresented: Binding(
            get: { browser.externalURL != nil },
            set: { if !$0 { browser.externalURL = nil } }
        )) {
            Button("Отмена", role: .cancel) { browser.externalURL = nil }
            Button("Открыть", action: browser.openExternal)
        } message: {
            Text(browser.externalURL?.host ?? "")
        }
        .tint(Brand.accent)
    }
}
