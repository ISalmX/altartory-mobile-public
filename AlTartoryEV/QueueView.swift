import SwiftUI

struct QueueResponse: Decodable {
    struct Group: Decodable { let waiting: Int; let called: Int }
    struct Item: Decodable, Identifiable {
        let display_number: String
        let business_day: String?
        let type: String
        let state: String
        let outlet: String?
        var id: String { (business_day ?? "") + ":" + type + ":" + display_number + ":" + state }
    }
    let groups: [String: Group]
    let items: [Item]
}

@MainActor
final class QueueModel: ObservableObject {
    @Published var data: QueueResponse?
    @Published var error: String?
    @Published var lastUpdate: Date?
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()
    private var busy = false
    func refresh() async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do {
            let url = URL(string: "https://manage.altartoryev.com/public/queue")!
            let (bytes, response) = try await session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let resolved = response.url, AppLinks.isInternal(resolved) else { throw URLError(.badServerResponse) }
            data = try JSONDecoder().decode(QueueResponse.self, from: bytes)
            error = nil; lastUpdate = Date()
        } catch {
            if !Task.isCancelled { self.error = "تعذّر تحديث الدور؛ الأرقام المعروضة قديمة حتى عودة الاتصال." }
        }
    }
}

@MainActor
struct QueueView: View {
    @StateObject private var model = QueueModel()
    @Environment(\.scenePhase) private var phase
    private let types = [("GBT", "صيني · GBT"), ("CCS1", "كوري · CCS1"), ("CCS2", "أوروبي · CCS2"), ("NACS", "تسلا · NACS")]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("الدور المباشر").font(.largeTitle.bold())
                Text("متاح للجميع بدون تسجيل دخول. الحجز والاستدعاء من حسابك أو موظف الساحة.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let error = model.error { Text(error).font(.footnote).foregroundStyle(.orange) }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(types, id: \.0) { type in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(type.1).font(.subheadline.bold())
                            Text(model.data.map { String($0.groups[type.0]?.waiting ?? 0) } ?? "—").font(.largeTitle.bold())
                            Text("شخص بالانتظار").font(.caption).foregroundStyle(.secondary)
                            Text("مستدعى الآن: \(model.data?.groups[type.0]?.called ?? 0)").font(.caption)
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                Text("الأدوار المستدعاة").font(.title3.bold())
                if let data = model.data {
                    let called = data.items.filter { $0.state == "called" }
                    if called.isEmpty { Text("لا توجد أدوار مستدعاة حاليًا").foregroundStyle(.secondary) }
                    ForEach(called) { item in
                        HStack {
                            Text(item.display_number).font(.title2.bold()).monospacedDigit()
                            VStack(alignment: .leading) {
                                Text(item.outlet ?? "راجع موظف الساحة").font(.headline)
                                Text(item.business_day ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }.padding(16).background(Color(red: 0.90, green: 0.96, blue: 0.91), in: RoundedRectangle(cornerRadius: 16))
                    }
                } else if model.error == nil { ProgressView("جارٍ قراءة الدور…") }
                Button("تحديث الآن") { Task { await model.refresh() } }.buttonStyle(.bordered)
                if let date = model.lastUpdate { Text("آخر تحديث: " + date.formatted(date: .omitted, time: .standard)).font(.caption).foregroundStyle(.secondary) }
                Text("VIP له الأولوية بين المنتظرين، ثم حسب وقت الحجز لكل فئة. لا تُعرض أسماء الأشخاص أو بيانات حساباتهم هنا.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable { await model.refresh() }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await model.refresh()
                do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { break }
            }
        }
    }
}
