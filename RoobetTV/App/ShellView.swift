import SwiftUI

@Observable
final class ShellModel {
    enum Phase: Equatable {
        case splash, ready
        case failed(String)
    }

    var phase = Phase.splash
    var isLoading = true
    var notice: String?
    var checkingConnection = false
    var reload: () -> Void = {}
    var checkConnection: () -> Void = {}
}

/// Native screens drawn over the page: splash, loading indicator, blocked-link notice and errors.
struct ShellView: View {
    let model: ShellModel

    private let background = Color(red: 0.098, green: 0.106, blue: 0.192) // the site's theme colour #191b31

    var body: some View {
        ZStack {
            switch model.phase {
            case .splash:
                background.ignoresSafeArea()
                VStack(spacing: 50) {
                    Text("ROOBET").font(.system(size: 130, weight: .black)).foregroundStyle(.yellow)
                    ProgressView()
                }
            case .ready:
                if model.isLoading {
                    ProgressView()
                        .padding(24)
                        .background(.black.opacity(0.7), in: .circle)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            case .failed(let message):
                background.ignoresSafeArea()
                VStack(spacing: 40) {
                    Text("Roobet could not be loaded").font(.title2).bold()
                    Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    HStack(spacing: 40) {
                        Button("Reload", action: model.reload)
                        Button("Check Connection and Retry", action: model.checkConnection)
                            .disabled(model.checkingConnection)
                    }
                    if model.checkingConnection { ProgressView() }
                }
                .frame(maxWidth: 1200)
            }

            if let notice = model.notice {
                Text(notice)
                    .font(.headline)
                    .padding(.horizontal, 40).padding(.vertical, 24)
                    .background(.black.opacity(0.85), in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .foregroundStyle(.white)
    }
}
