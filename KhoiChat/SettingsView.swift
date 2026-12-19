import LocalAuthentication
import SwiftUI
import UIKit

// MARK: - Shared helpers

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items,
                                 applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController,
                                context: Context) { }
}

enum BiometricAuth {
    static var isAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(
            .deviceOwnerAuthentication, error: &error)
    }

    static func authenticate(reason: String,
                             completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        context.localizedFallbackTitle = "Dùng mật mã"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication,
                                        error: &error) else {
            completion(false)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication,
                               localizedReason: reason) { success, _ in
            DispatchQueue.main.async { completion(success) }
        }
    }
}

extension Bundle {
    var appVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"]
            as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var controller: WebController
    @Environment(\.dismiss) private var dismiss
    @State private var showClearAllConfirm = false
    @State private var showDownloads = false
    @State private var showHelp = false
    @State private var showDiagnostics = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Hiển thị") {
                    Picker("Chế độ hiển thị",
                           selection: $controller.displayMode) {
                        ForEach(DisplayMode.allCases, id: \.rawValue) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Text("Giả PC, giao diện mobile: trang nhận diện máy "
                         + "tính Mac để mở tính năng chỉ có trên PC, "
                         + "nhưng bố cục vẫn là mobile dễ dùng như app "
                         + "ChatGPT gốc. PC toàn cảnh hiện nguyên giao "
                         + "diện máy tính thu nhỏ.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Toggle("Chế độ nhẹ (gập tin cũ)", isOn: $controller.lightMode)
                    Picker("Cỡ chữ", selection: $controller.fontScale) {
                        Text("Nhỏ").tag(0.92)
                        Text("Vừa").tag(1.0)
                        Text("Lớn").tag(1.1)
                    }
                    .pickerStyle(.segmented)
                    Picker("Số lượt tin hiện sẵn",
                           selection: $controller.visibleTurns) {
                        Text("8 (nhẹ nhất)").tag(8)
                        Text("12 (khuyên dùng)").tag(12)
                        Text("18").tag(18)
                    }
                    Toggle("Giữ màn hình sáng khi đang mở app",
                           isOn: $controller.keepAwake)
                }

                Section("Bảo mật") {
                    Toggle("Khóa app bằng Face ID / mật mã",
                           isOn: faceIDBinding)
                        .disabled(!BiometricAuth.isAvailable)
                    if !BiometricAuth.isAvailable {
                        Text("Máy chưa đặt Face ID/mật mã nên chưa bật được khóa app.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Dữ liệu") {
                    Button {
                        showDownloads = true
                    } label: {
                        Label("File đã tải xuống", systemImage: "folder")
                    }
                    Button {
                        controller.viewController?.clearCacheKeepingLogin()
                        dismiss()
                    } label: {
                        Label("Xóa cache (giữ đăng nhập)",
                              systemImage: "trash")
                    }
                    Button(role: .destructive) {
                        showClearAllConfirm = true
                    } label: {
                        Label("Đăng xuất / xóa dữ liệu web",
                              systemImage: "person.crop.circle.badge.xmark")
                    }
                }

                Section("Hỗ trợ") {
                    Button {
                        showHelp = true
                    } label: {
                        Label("Hướng dẫn sử dụng",
                              systemImage: "questionmark.circle")
                    }
                    Button {
                        showDiagnostics = true
                    } label: {
                        Label("Chẩn đoán khi gặp lỗi",
                              systemImage: "stethoscope")
                    }
                    Button {
                        controller.viewController?.openInSafari()
                    } label: {
                        Label("Mở trang hiện tại bằng Safari",
                              systemImage: "safari")
                    }
                }

                Section("Giới thiệu") {
                    LabeledContent("Phiên bản", value: Bundle.main.appVersion)
                    Text("Khoi Chat là vỏ native mở trực tiếp chatgpt.com. "
                         + "App không lấy mật khẩu, cookie hay token, "
                         + "không gọi API nội bộ và không tự gửi tin.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .sheet(isPresented: $showDownloads) {
                DownloadsView()
            }
            .sheet(isPresented: $showHelp) {
                HelpView()
            }
            .sheet(isPresented: $showDiagnostics) {
                DiagnosticsView(controller: controller)
            }
            .confirmationDialog(
                "Xóa toàn bộ dữ liệu web và đăng xuất?",
                isPresented: $showClearAllConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa và đăng xuất", role: .destructive) {
                    controller.viewController?.clearAllWebsiteData()
                    dismiss()
                }
                Button("Hủy", role: .cancel) { }
            } message: {
                Text("Anh sẽ phải đăng nhập lại ChatGPT trong app.")
            }
        }
    }

    /// Changing the lock setting always requires authentication first,
    /// so nobody can lock the owner out (or unlock the app) by toggling.
    private var faceIDBinding: Binding<Bool> {
        Binding(
            get: { controller.faceIDEnabled },
            set: { newValue in
                BiometricAuth.authenticate(
                    reason: newValue
                        ? "Bật khóa app Khoi Chat"
                        : "Tắt khóa app Khoi Chat"
                ) { success in
                    if success { controller.faceIDEnabled = newValue }
                }
            }
        )
    }
}

// MARK: - Downloads

struct DownloadedFile: Identifiable {
    let id = UUID()
    let url: URL
    let size: Int64
    let modified: Date
}

struct DownloadsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var files: [DownloadedFile] = []
    @State private var shareURL: URL?

    var body: some View {
        NavigationStack {
            Group {
                if files.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "folder")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary)
                        Text("Chưa có file nào được tải xuống")
                            .foregroundColor(.secondary)
                    }
                } else {
                    List {
                        ForEach(files) { file in
                            Button {
                                shareURL = file.url
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(file.url.lastPathComponent)
                                        .foregroundColor(.primary)
                                        .lineLimit(2)
                                    Text(detailText(file))
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("File đã tải xuống")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
                if !files.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        EditButton()
                    }
                }
            }
            .onAppear(perform: reload)
            .sheet(item: $shareURL) { url in
                ShareSheet(items: [url])
            }
        }
    }

    private func detailText(_ file: DownloadedFile) -> String {
        let size = ByteCountFormatter.string(
            fromByteCount: file.size, countStyle: .file)
        let date = file.modified.formatted(
            date: .abbreviated, time: .shortened)
        return "\(size) · \(date)"
    }

    private func reload() {
        let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first!
        let folder = documents.appendingPathComponent(
            "Downloads", isDirectory: true)
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey,
                                         .contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? []
        files = urls.compactMap { url in
            let values = try? url.resourceValues(
                forKeys: [.fileSizeKey, .contentModificationDateKey])
            return DownloadedFile(
                url: url,
                size: Int64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.modified > $1.modified }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            try? FileManager.default.removeItem(at: files[index].url)
        }
        files.remove(atOffsets: offsets)
    }
}

extension URL: Identifiable {
    public var id: String { absoluteString }
}

// MARK: - Help

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Bắt đầu") {
                    helpRow("1. Đăng nhập",
                            "Mở app và đăng nhập tài khoản ChatGPT Plus "
                            + "ngay trong app như trên web. App không "
                            + "nhìn thấy mật khẩu của anh.")
                    helpRow("2. Chat thường",
                            "Dùng tab Trò chuyện như bình thường. Chat "
                            + "thường không qua API nên không trừ hạn mức "
                            + "Công việc; tab Công việc vẫn tính như web.")
                    helpRow("3. Nút kính góc phải dưới",
                            "Mở cài đặt, tìm trong trang, chia sẻ, file "
                            + "đã tải và các tùy chọn của app.")
                }
                Section("Chế độ nhẹ") {
                    helpRow("Thread dài không còn trắng trang",
                            "App chỉ dựng 12 lượt tin gần nhất, tin cũ "
                            + "gập lại. Bấm \"Hiện thêm tin cũ\" để xem "
                            + "thêm từng đợt 10 lượt.")
                    helpRow("Bản nháp tự khôi phục",
                            "Chữ đang gõ dở được lưu trên máy. Nếu iOS "
                            + "đóng trang vì nặng, app mở lại đúng cuộc "
                            + "trò chuyện và điền lại bản nháp.")
                }
                Section("Khi gặp lỗi") {
                    helpRow("Trang trắng hoặc reload liên tục",
                            "Mở Cài đặt → Xóa cache (giữ đăng nhập). "
                            + "Nếu vẫn lỗi, mở cuộc trò chuyện mới và "
                            + "tiếp tục ở đó; thread quá dài là nguyên "
                            + "nhân chính.")
                    helpRow("Đăng nhập Google/Apple bị chặn",
                            "Một số cách đăng nhập chặn trình duyệt "
                            + "trong app. Hãy thử đăng nhập bằng email "
                            + "và mật khẩu của tài khoản ChatGPT.")
                    helpRow("Gửi lỗi cho người sửa app",
                            "Mở Cài đặt → Chẩn đoán khi gặp lỗi → Sao "
                            + "chép chẩn đoán rồi gửi kèm ảnh màn hình.")
                }
                Section("Quyền riêng tư") {
                    Text("Khoi Chat chỉ mở chatgpt.com trong vỏ native. "
                         + "App không lấy cookie/token, không gọi API "
                         + "nội bộ, không tự gửi tin và không gửi dữ "
                         + "liệu đi nơi khác. Bản nháp và file tải xuống "
                         + "chỉ nằm trên máy của anh.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Hướng dẫn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
        }
    }

    private func helpRow(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(body)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Diagnostics

struct DiagnosticsView: View {
    @ObservedObject var controller: WebController
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var shareLogURL: URL?
    @State private var showClearLogConfirm = false
    @State private var logPreview = ""

    private var report: String {
        """
        Khoi Chat \(Bundle.main.appVersion)
        iOS \(UIDevice.current.systemVersion) · \(UIDevice.current.model)
        Chế độ nhẹ: \(controller.lightMode ? "bật" : "tắt") · Cỡ chữ: \(controller.fontScale)
        Lượt tin trên trang: \(controller.turnCount) (đang gập: \(controller.hiddenTurnCount))
        Số lần iOS đóng trang vì nặng: \(controller.terminationCount)
        Trang hiện tại: \(controller.currentPage)
        """
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin") {
                    LabeledContent("Phiên bản", value: Bundle.main.appVersion)
                    LabeledContent("iOS",
                                   value: UIDevice.current.systemVersion)
                    LabeledContent("Chế độ hiển thị",
                                   value: controller.displayMode.title)
                    LabeledContent("Chế độ nhẹ",
                                   value: controller.lightMode
                                       ? "Đang bật" : "Đang tắt")
                    LabeledContent("Lượt tin trên trang",
                                   value: "\(controller.turnCount)")
                    LabeledContent("Đang gập tin cũ",
                                   value: "\(controller.hiddenTurnCount)")
                    LabeledContent("iOS đóng trang vì nặng",
                                   value: "\(controller.terminationCount) lần")
                    LabeledContent("Trang hiện tại",
                                   value: controller.currentPage)
                }
                Section {
                    Button {
                        UIPasteboard.general.string = report
                        copied = true
                    } label: {
                        Label(copied ? "Đã sao chép" : "Sao chép chẩn đoán",
                              systemImage: copied
                                  ? "checkmark.circle.fill" : "doc.on.doc")
                    }
                    Button {
                        shareLogURL = DiagnosticsLog.shared.exportFile()
                    } label: {
                        Label("Xuất nhật ký lỗi để gửi kiểm tra",
                              systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        showClearLogConfirm = true
                    } label: {
                        Label("Xóa nhật ký", systemImage: "trash")
                    }
                    Text("Nhật ký ghi thời điểm tải trang, lỗi mạng, "
                         + "lỗi JavaScript, cảnh báo bộ nhớ và số lần "
                         + "iOS đóng trang vì nặng. Không chứa mật khẩu, "
                         + "cookie, token hay nội dung cuộc trò chuyện; "
                         + "mã cuộc trò chuyện trong đường dẫn đã được che.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                if !logPreview.isEmpty {
                    Section("Nhật ký gần nhất") {
                        Text(logPreview)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Chẩn đoán")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .onAppear {
                logPreview = DiagnosticsLog.shared.recentText(maxLines: 60)
            }
            .sheet(item: $shareLogURL) { url in
                ShareSheet(items: [url])
            }
            .confirmationDialog(
                "Xóa toàn bộ nhật ký chẩn đoán?",
                isPresented: $showClearLogConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa nhật ký", role: .destructive) {
                    DiagnosticsLog.shared.clear()
                    DispatchQueue.main.asyncAfter(
                        deadline: .now() + 0.3) {
                        logPreview = DiagnosticsLog.shared
                            .recentText(maxLines: 60)
                    }
                }
                Button("Hủy", role: .cancel) { }
            }
        }
    }
}
