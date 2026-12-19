import SwiftUI
import UIKit

/// Bridges SwiftUI chrome (floating menu, settings) to the UIKit web view.
final class WebController: ObservableObject {
    weak var viewController: WebViewController?

    @Published var lightMode: Bool {
        didSet { viewController?.lightModeEnabled = lightMode }
    }
    @Published var fontScale: Double {
        didSet { viewController?.fontScale = fontScale }
    }
    @Published var visibleTurns: Int {
        didSet { viewController?.visibleTurns = visibleTurns }
    }
    @Published var displayMode: DisplayMode {
        didSet { viewController?.displayMode = displayMode }
    }
    @Published var keepAwake: Bool {
        didSet {
            UserDefaults.standard.set(keepAwake, forKey: "khoichat.keepAwake")
            viewController?.applyKeepAwake(keepAwake)
        }
    }
    @Published var faceIDEnabled: Bool {
        didSet {
            UserDefaults.standard.set(faceIDEnabled,
                                      forKey: "khoichat.faceIDLock")
        }
    }
    @Published var turnCount = 0
    @Published var hiddenTurnCount = 0
    @Published var terminationCount = 0
    @Published var currentPage = "chatgpt.com"

    init() {
        let defaults = UserDefaults.standard
        lightMode = defaults.object(forKey: "khoichat.lightMode") as? Bool
            ?? true
        let savedScale = defaults.double(forKey: "khoichat.fontScale")
        fontScale = savedScale == 0 ? 1.0 : savedScale
        let savedTurns = defaults.integer(forKey: "khoichat.visibleTurns")
        visibleTurns = savedTurns == 0 ? 12 : savedTurns
        let rawMode = defaults.string(forKey: "khoichat.displayMode") ?? ""
        displayMode = DisplayMode(rawValue: rawMode) ?? .desktopMobileUI
        keepAwake = defaults.bool(forKey: "khoichat.keepAwake")
        faceIDEnabled = defaults.bool(forKey: "khoichat.faceIDLock")
        terminationCount = defaults.integer(
            forKey: "khoichat.terminationCount")
    }

    func attach(_ vc: WebViewController) {
        viewController = vc
        vc.onStats = { [weak self] turns, hidden in
            DispatchQueue.main.async {
                self?.turnCount = turns
                self?.hiddenTurnCount = hidden
            }
        }
        vc.onTermination = { [weak self] count in
            DispatchQueue.main.async { self?.terminationCount = count }
        }
        vc.onPageChange = { [weak self] page in
            DispatchQueue.main.async { self?.currentPage = page }
        }
    }
}

struct WebViewRepresentable: UIViewControllerRepresentable {
    let controller: WebController

    func makeUIViewController(context: Context) -> WebViewController {
        let vc = WebViewController()
        controller.attach(vc)
        return vc
    }

    func updateUIViewController(_ uiViewController: WebViewController,
                                context: Context) { }
}

struct ContentView: View {
    @StateObject private var controller = WebController()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false
    @State private var showDownloads = false
    @State private var showOnboarding = false
    @State private var isLocked = false
    @State private var authenticating = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            WebViewRepresentable(controller: controller)
                .ignoresSafeArea()

            if !isLocked {
                menuButton
                    .padding(.trailing, 14)
                    .padding(.bottom, 108) // float above the composer
            }

            if isLocked {
                lockScreen
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(controller: controller)
        }
        .sheet(isPresented: $showDownloads) {
            DownloadsView()
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView {
                UserDefaults.standard.set(true,
                                          forKey: "khoichat.seenOnboarding")
                showOnboarding = false
            }
            .interactiveDismissDisabled()
        }
        .onAppear {
            if controller.faceIDEnabled { isLocked = true; unlock() }
            if !UserDefaults.standard.bool(
                forKey: "khoichat.seenOnboarding") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if !isLocked { showOnboarding = true }
                }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background, controller.faceIDEnabled {
                isLocked = true
            }
            if phase == .active, isLocked {
                unlock()
            }
        }
    }

    // MARK: - Lock screen

    private var lockScreen: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 52))
                .foregroundColor(.teal)
            Text("Khoi Chat đang khóa")
                .font(.title3.weight(.semibold))
            Text("Mở khóa bằng Face ID hoặc mật mã để tiếp tục.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                unlock()
            } label: {
                Label("Mở khóa", systemImage: "faceid")
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(authenticating)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .ignoresSafeArea()
    }

    private func unlock() {
        guard !authenticating else { return }
        authenticating = true
        BiometricAuth.authenticate(reason: "Mở khóa Khoi Chat") { success in
            authenticating = false
            if success { isLocked = false }
        }
    }

    // MARK: - Floating menu

    private var menuButton: some View {
        Menu {
            Button {
                haptic()
                controller.viewController?.loadHome()
            } label: {
                Label("Cuộc trò chuyện mới", systemImage: "square.and.pencil")
            }
            Button {
                haptic()
                controller.viewController?.reload()
            } label: {
                Label("Tải lại trang", systemImage: "arrow.clockwise")
            }
            Button {
                controller.viewController?.findInPage()
            } label: {
                Label("Tìm trong trang", systemImage: "magnifyingglass")
            }

            Divider()

            Button {
                haptic()
                controller.lightMode.toggle()
            } label: {
                Label(controller.lightMode
                        ? "Chế độ nhẹ: Đang bật"
                        : "Chế độ nhẹ: Đang tắt",
                      systemImage: controller.lightMode
                        ? "checkmark.circle.fill" : "circle")
            }
            Menu {
                ForEach(DisplayMode.allCases, id: \.rawValue) { mode in
                    Button {
                        haptic()
                        controller.displayMode = mode
                    } label: {
                        if controller.displayMode == mode {
                            Label(mode.title, systemImage: "checkmark")
                        } else {
                            Text(mode.title)
                        }
                    }
                }
            } label: {
                Label("Chế độ hiển thị: \(controller.displayMode.title)",
                      systemImage: "desktopcomputer")
            }
            Button {
                showDownloads = true
            } label: {
                Label("File đã tải xuống", systemImage: "folder")
            }
            Button {
                controller.viewController?.shareCurrentPage()
            } label: {
                Label("Chia sẻ trang này", systemImage: "square.and.arrow.up")
            }
            Button {
                controller.viewController?.copyCurrentLink()
            } label: {
                Label("Sao chép liên kết", systemImage: "link")
            }

            Divider()

            Button {
                showSettings = true
            } label: {
                Label("Cài đặt", systemImage: "gearshape")
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.primary)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Color.primary.opacity(0.12),
                                         lineWidth: 0.5))
                .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
        }
        .accessibilityLabel("Menu Khoi Chat")
    }

    private func haptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

// MARK: - First-launch onboarding

struct OnboardingView: View {
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 56))
                .foregroundColor(.teal)
            Text("Khoi Chat")
                .font(.largeTitle.weight(.bold))
            Text("ChatGPT bản web trong vỏ app native, nhẹ và không "
                 + "reload ở thread dài.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)

            VStack(alignment: .leading, spacing: 16) {
                row("person.crop.circle.badge.checkmark",
                    "Đăng nhập Plus ngay trong app",
                    "Dùng tab Trò chuyện như web, không qua API, "
                    + "không trừ hạn mức Công việc cho chat thường.")
                row("feather",
                    "Chế độ nhẹ chống reload",
                    "Tin cũ được gập lại để trang không trắng và "
                    + "không tự nạp lại ở cuộc trò chuyện dài.")
                row("lock.shield",
                    "Không lấy token, không tự gửi tin",
                    "App chỉ mở chatgpt.com; mật khẩu, cookie và "
                    + "nội dung chat không đi qua máy chủ nào khác.")
            }
            .padding(.horizontal, 4)

            Spacer()
            Button {
                onDone()
            } label: {
                Text("Bắt đầu")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(28)
    }

    private func row(_ icon: String, _ title: String,
                     _ body: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundColor(.teal)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(body)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
    }
}
