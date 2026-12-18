import SwiftUI
import WebKit

struct WebPaneView: View {
    @ObservedObject var model: WebPaneModel

    var body: some View {
        ZStack {
            WebContainer(model: model)

            if model.isLoading && model.errorMessage == nil {
                VStack(spacing: 0) {
                    ProgressView(value: model.progress)
                        .progressViewStyle(.linear)
                        .tint(model.service.tint)
                        .padding(.horizontal, 14)
                        .padding(.top, 6)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if let error = model.errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(model.service.tint)
                        .symbolRenderingMode(.hierarchical)

                    Text("Can’t open \(model.service.title)")
                        .font(.headline)

                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 10) {
                        Button("Retry") {
                            model.retry()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Open in Safari") {
                            model.openInSafari()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(22)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(24)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }
}

private struct WebContainer: UIViewRepresentable {
    @ObservedObject var model: WebPaneModel

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .systemBackground

        let webView = model.webView
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
