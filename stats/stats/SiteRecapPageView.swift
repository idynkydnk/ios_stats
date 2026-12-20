import SwiftUI
import WebKit

struct SiteRecapPageView: View {
    @Environment(\.siteAppearance) private var appearance
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var auth = SiteAuthManager.shared
    @ScaledMetric(relativeTo: .body) private var readingSize = 17.0
    var title: String
    var url: URL
    var contentAuthor: String? = nil
    var showsCopyLink = true
    var onChanged: () -> Void = {}
    @State private var loading = true
    @State private var loadError: String?
    @State private var currentURL: URL?
    @State private var reloadID = UUID()
    @State private var editableShareId: String?
    @State private var sharedAuthor: String?
    @State private var linkedResult: SiteSharedLink?

    // The library, incoming links and the recap-ready banner all present
    // the same styled article, including its images and score tables.
    static func aiRecap(url: URL, contentAuthor: String? = nil, onChanged: @escaping () -> Void = {}) -> Self {
        Self(title: "AI Recap", url: url, contentAuthor: contentAuthor, onChanged: onChanged)
    }

    var body: some View {
        ZStack {
            SiteInAppWebView(url: url, appearance: appearance, readingSize: readingSize,
                             isLoading: $loading, loadError: $loadError, currentURL: $currentURL,
                             linkedResult: $linkedResult)
                .id(reloadID)
            if loading {
                ProgressView("Loading…")
                    .padding(20)
                    .background(appearance.panel, in: RoundedRectangle(cornerRadius: appearance.style.radius(16)))
            }
        }
        .background(appearance.background)
        .navigationDestination(item: $linkedResult) { link in
            SiteSharedDestination(link: link)
                .environment(\.sharedStats, link.stats)
        }
        .navigationTitle((currentURL ?? url).path.hasPrefix("/recap/") ? "AI Recap" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(appearance.background, for: .navigationBar)
        .toolbar {
            let page = currentURL ?? url
            let parts = page.pathComponents.filter { $0 != "/" }
            if SiteWebAuthentication.isSameOrigin(page, as: PythonAnywhereClient.shared.baseURL),
               parts.count == 2, ["recap", "flyer"].contains(parts[0]) {
                ToolbarItem(placement: .primaryAction) {
                    SiteContentSafetyControls(kind: parts[0], shareId: parts[1],
                        username: page.path == url.path ? (contentAuthor ?? sharedAuthor) : nil,
                        onBlocked: { onChanged(); dismiss() })
                }
            }
            if let id = editableShareId {
                ToolbarItem(placement: .primaryAction) {
                    SiteAIItemControls(kind: "recap", shareId: id,
                        onChanged: { reloadID = UUID(); onChanged() },
                        onDeleted: { onChanged(); dismiss() })
                }
            }
            if showsCopyLink, SiteSharedLink(page, origin: PythonAnywhereClient.shared.baseURL) != nil {
                ToolbarItem(placement: .primaryAction) {
                    SiteCopyLinkButton(url: page, showsTitle: true, isPublicLink: true)
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .task(id: url) {
            // A direct link has no library row. Resolve the author for Block
            // independently so this lookup never delays or replaces the article.
            sharedAuthor = nil
            let client = PythonAnywhereClient.shared
            guard contentAuthor == nil,
                  case .recap(let id) = SiteSharedLink(url, origin: client.baseURL)?.destination else { return }
            let author = try? await client.publication(kind: "recap", id: id).username
            if !Task.isCancelled { sharedAuthor = author }
        }
        .task(id: currentURL ?? url) {
            editableShareId = nil
            let page = currentURL ?? url
            let parts = page.pathComponents.filter { $0 != "/" }
            guard auth.isLoggedIn, page.host == PythonAnywhereClient.shared.baseURL.host,
                  parts.count == 2, parts[0] == "recap" else { return }
            if (try? await PythonAnywhereClient.shared.aiItemDetails(kind: "recap", shareId: parts[1])) != nil,
               !Task.isCancelled {
                editableShareId = parts[1]
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let loadError {
                HStack {
                    Text(loadError).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Try again") { reloadID = UUID() }
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
        }
    }
}

private struct SiteInAppWebView: UIViewRepresentable {
    var url: URL
    var appearance: SiteAppearance
    var readingSize: Double
    @Binding var isLoading: Bool
    @Binding var loadError: String?
    @Binding var currentURL: URL?
    @Binding var linkedResult: SiteSharedLink?

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, loadError: $loadError, currentURL: $currentURL, linkedResult: $linkedResult)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.websiteDataStore = .nonPersistent()

        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = UIColor(appearance.background)
        web.scrollView.backgroundColor = web.backgroundColor
        web.scrollView.contentInsetAdjustmentBehavior = .automatic
        context.coordinator.applyStyle(readerScript, to: web)
        context.coordinator.load(url, in: web)
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        uiView.backgroundColor = UIColor(appearance.background)
        uiView.scrollView.backgroundColor = uiView.backgroundColor
        context.coordinator.applyStyle(readerScript, to: uiView)
        context.coordinator.load(url, in: uiView)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.readerWasDismissed()
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
    }

    private var readerScript: String {
        SiteRecapReaderStyle.script(appearance: appearance, readingSize: readingSize)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, UIAdaptivePresentationControllerDelegate {
        var isLoading: Binding<Bool>
        var loadError: Binding<String?>
        var currentURL: Binding<URL?>
        let linkedResult: Binding<SiteSharedLink?>
        private var loadedURL: URL?
        private var styleScript: String?
        private var pendingConfirmation: SiteWebConfirmation?
        private weak var confirmationAlert: UIAlertController?

        func applyStyle(_ script: String, to webView: WKWebView) {
            guard styleScript != script else { return }
            styleScript = script
            webView.configuration.userContentController.removeAllUserScripts()
            webView.configuration.userContentController.addUserScript(
                WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
            webView.evaluateJavaScript(script, completionHandler: nil)
        }

        init(isLoading: Binding<Bool>, loadError: Binding<String?>, currentURL: Binding<URL?>,
             linkedResult: Binding<SiteSharedLink?>) {
            self.isLoading = isLoading
            self.loadError = loadError
            self.currentURL = currentURL
            self.linkedResult = linkedResult
        }

        func load(_ url: URL, in webView: WKWebView) {
            if loadedURL == url { return }
            loadedURL = url
            isLoading.wrappedValue = true
            loadError.wrappedValue = nil
            webView.load(SiteWebAuthentication.request(url, baseURL: PythonAnywhereClient.shared.baseURL,
                                                       token: SiteAuthManager.shared.token))
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            cancelConfirmation()
            isLoading.wrappedValue = true
        }

        private func cancelConfirmation() {
            pendingConfirmation?.finish(false)
            pendingConfirmation = nil
            confirmationAlert?.dismiss(animated: false)
            confirmationAlert = nil
        }

        func readerWasDismissed() { cancelConfirmation() }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            if presentationController.presentedViewController === confirmationAlert { cancelConfirmation() }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            let confirmation = SiteWebConfirmation(completionHandler)
            guard frame.isMainFrame, let frameURL = frame.request.url,
                  SiteWebAuthentication.isSameOrigin(frameURL, as: PythonAnywhereClient.shared.baseURL),
                  let pageURL = webView.url,
                  SiteWebAuthentication.isSameOrigin(pageURL, as: PythonAnywhereClient.shared.baseURL),
                  var presenter = webView.window?.rootViewController else {
                confirmation.finish(false)
                return
            }
            // Do not stack a web confirmation on an unrelated native alert.
            while let presented = presenter.presentedViewController { presenter = presented }
            guard !(presenter is UIAlertController), !presenter.isBeingDismissed,
                  presenter.viewIfLoaded?.window != nil else {
                confirmation.finish(false)
                return
            }
            cancelConfirmation()
            pendingConfirmation = confirmation
            let alert = UIAlertController(title: "Confirm action", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
                confirmation.finish(false)
                self?.pendingConfirmation = nil
                self?.confirmationAlert = nil
            })
            alert.addAction(UIAlertAction(title: "Continue", style: .destructive) { [weak self] _ in
                confirmation.finish(true)
                self?.pendingConfirmation = nil
                self?.confirmationAlert = nil
            })
            confirmationAlert = alert
            presenter.present(alert, animated: true) {
                if alert.presentingViewController == nil { confirmation.finish(false) }
            }
            alert.presentationController?.delegate = self
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            currentURL.wrappedValue = webView.url
            isLoading.wrappedValue = false
            loadError.wrappedValue = nil
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            currentURL.wrappedValue = webView.url
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
            loadError.wrappedValue = error.localizedDescription
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
            loadError.wrappedValue = error.localizedDescription
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "about" {
                decisionHandler(.allow)
                return
            }
            if ["http", "https"].contains(scheme) {
                guard SiteWebAuthentication.isSameOrigin(url, as: PythonAnywhereClient.shared.baseURL) else {
                    UIApplication.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
                if navigationAction.navigationType == .linkActivated,
                   navigationAction.sourceFrame.isMainFrame, navigationAction.targetFrame?.isMainFrame != false,
                   navigationAction.request.httpMethod == "GET", let page = webView.url,
                   let link = SiteSharedLink.recapResult(from: page, to: url, origin: PythonAnywhereClient.shared.baseURL) {
                    decisionHandler(.cancel)
                    linkedResult.wrappedValue = link
                    return
                }
                let authorized = SiteWebAuthentication.request(navigationAction.request, baseURL: PythonAnywhereClient.shared.baseURL,
                                                               token: SiteAuthManager.shared.token)
                if navigationAction.targetFrame == nil ||
                    navigationAction.request.value(forHTTPHeaderField: "Authorization") != authorized.value(forHTTPHeaderField: "Authorization") {
                    webView.load(authorized)
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                if SiteWebAuthentication.isSameOrigin(url, as: PythonAnywhereClient.shared.baseURL) {
                    webView.load(SiteWebAuthentication.request(navigationAction.request, baseURL: PythonAnywhereClient.shared.baseURL,
                                                               token: SiteAuthManager.shared.token))
                } else { UIApplication.shared.open(url) }
            }
            return nil
        }
    }
}
