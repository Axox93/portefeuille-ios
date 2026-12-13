import SwiftUI
import Charts
import UIKit
import UniformTypeIdentifiers

@main
struct PortefeuilleApp: App {
    var body: some Scene {
        WindowGroup { PortfolioView() }
    }
}

@MainActor
final class Portfolio: ObservableObject {
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var report: RevolutReport?
    @Published private(set) var credentials = Credentials.load()
    @Published private(set) var busy = false
    @Published var error: String?
    private let defaults = UserDefaults.standard

    init() {
        snapshot = read("trading212")
        report = read("revolut")
    }

    private func read<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func sync(_ candidate: Credentials? = nil) async {
        guard !busy, let source = candidate ?? credentials else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await Trading212.sync(source)
            let data = try JSONEncoder().encode(result)
            if let candidate { try candidate.save(); credentials = candidate }
            defaults.set(data, forKey: "trading212")
            snapshot = result
        } catch {
            self.error = error.localizedDescription
        }
    }

    func disconnect() {
        do {
            try Credentials.remove()
            credentials = nil
            defaults.removeObject(forKey: "trading212")
            snapshot = nil
        } catch { self.error = error.localizedDescription }
    }

    func importReport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 10_000_000 else { throw BrokerError.message("Le relevé doit faire moins de 10 Mo.") }
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
                throw BrokerError.message("Utilisez un fichier CSV encodé en UTF-8 ou UTF-16.")
            }
            let parsed = try RevolutReport.parse(text)
            defaults.set(try JSONEncoder().encode(parsed), forKey: "revolut")
            report = parsed
        } catch { self.error = error.localizedDescription }
    }

    func removeReport() {
        defaults.removeObject(forKey: "revolut")
        report = nil
    }
}

struct PortfolioView: View {
    @StateObject private var model = Portfolio()
    @State private var key = ""
    @State private var secret = ""
    @State private var demo = false
    @State private var importing = false
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { overview }
                .tabItem { Label("Tableau de bord", systemImage: "square.grid.2x2") }.tag(0)
            NavigationStack { assets }
                .tabItem { Label("Portefeuille", systemImage: "chart.pie") }.tag(1)
            NavigationStack { activity }
                .tabItem { Label("Activité", systemImage: "calendar") }.tag(2)
            NavigationStack { brokers }
                .tabItem { Label("Courtiers", systemImage: "link") }.tag(3)
        }
        .tint(Color(red: 0.30, green: 0.31, blue: 0.88))
        .alert("Portefeuille", isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button("OK", role: .cancel) { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let snapshot = model.snapshot {
                    let account = snapshot.account
                    VStack(alignment: .leading, spacing: 9) {
                        Label(snapshot.demo ? "Trading 212 · Démo" : "Trading 212", systemImage: "chart.line.uptrend.xyaxis")
                            .font(.subheadline.weight(.medium))
                        Text(account.totalValue, format: .currency(code: account.currency))
                            .font(.largeTitle.bold().monospacedDigit())
                        Text("Valeur du compte")
                            .font(.subheadline)
                        Text(account.investments.unrealizedProfitLoss, format: .currency(code: account.currency))
                            .font(.title3.bold().monospacedDigit())
                        Text("Plus ou moins-value latente")
                            .font(.caption)
                        Text(snapshot.date, format: .dateTime.day().month().hour().minute())
                            .font(.caption)
                    }
                    .foregroundStyle(.white)
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 24))
                    let largest = Array(snapshot.positions.filter { $0.walletImpact.currentValue > 0 }
                        .sorted { $0.walletImpact.currentValue > $1.walletImpact.currentValue }.prefix(5))
                    if !largest.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Principales positions").font(.headline)
                            Chart(largest) { position in
                                BarMark(x: .value("Valeur", position.walletImpact.currentValue),
                                        y: .value("Instrument", position.id))
                                    .foregroundStyle(Color.indigo.gradient)
                            }
                            .frame(height: 185)
                            .accessibilityLabel("Valeur des principales positions en \(account.currency)")
                        }
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    }
                } else {
                    ContentUnavailableView {
                        Label("Votre portefeuille", systemImage: "chart.line.uptrend.xyaxis")
                    } description: {
                        Text("Connectez Trading 212 pour retrouver la valeur et la répartition de vos positions.")
                    } actions: {
                        Button("Configurer mes courtiers") { tab = 3 }.buttonStyle(.borderedProminent)
                    }
                }
                if let report = model.report {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Revolut Invest").font(.headline)
                        Text("\(report.entries.count) opérations importées")
                        Text("Quantités d’après le relevé, sans valorisation en direct")
                            .foregroundStyle(.secondary).font(.footnote)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
            }.padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Vue d’ensemble")
        .refreshable { await model.sync() }
    }

    private var assets: some View {
        List {
            Section(model.snapshot?.demo == true ? "Trading 212 · Démo" : "Trading 212") {
                if let positions = model.snapshot?.positions, !positions.isEmpty {
                    ForEach(positions) { position in
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent(position.instrument.name) {
                                Text(position.walletImpact.currentValue,
                                     format: .currency(code: position.walletImpact.currency))
                            }
                            Text("\(position.id) · \(position.quantity.formatted()) titres")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else { Text("Aucune position disponible").foregroundStyle(.secondary) }
            }
            Section {
                if let positions = model.report?.positions, !positions.isEmpty {
                    ForEach(positions.map(ImportedPosition.init)) { item in
                        LabeledContent(item.ticker, value: item.quantity.formatted())
                    }
                } else { Text("Aucune position disponible").foregroundStyle(.secondary) }
            } header: {
                Text("Revolut Invest")
            } footer: {
                if model.report != nil {
                    Text("Quantités nettes des achats et ventes du relevé. Un historique complet est nécessaire. Les opérations sur titres peuvent modifier les quantités.")
                }
            }
        }
        .navigationTitle("Portefeuille")
    }

    private var activity: some View {
        List {
            if let report = model.report {
                Section("Dividendes Revolut par devise") {
                    let dividends = Dictionary(grouping: report.entries.filter { $0.type.contains("DIVIDEND") }, by: \.currency)
                    ForEach(dividends.keys.sorted(), id: \.self) { currency in
                        let total = (dividends[currency] ?? []).reduce(Decimal.zero) { $0 + ($1.amount ?? 0) }
                        LabeledContent(currency) { Text(total, format: .currency(code: currency)) }
                    }
                    if dividends.isEmpty { Text("Aucun dividende importé").foregroundStyle(.secondary) }
                }
                Section("Opérations Revolut") {
                    ForEach(report.entries) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            LabeledContent(entry.ticker) {
                                if let amount = entry.amount { Text(amount, format: .currency(code: entry.currency)) }
                            }
                            Text("\(entry.day) · \(entry.type)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ContentUnavailableView("Aucune activité importée", systemImage: "calendar",
                                       description: Text("Importez votre relevé Revolut dans Courtiers."))
            }
        }.navigationTitle("Activité")
    }

    private var brokers: some View {
        Form {
            Section {
                if let credentials = model.credentials {
                    Label(credentials.demo ? "Compte démo connecté" : "Compte réel connecté", systemImage: "checkmark.circle.fill")
                    Button("Actualiser les positions") { Task { await model.sync() } }.disabled(model.busy)
                    Button("Déconnecter Trading 212", role: .destructive) { model.disconnect() }.disabled(model.busy)
                } else {
                    SecureField("Clé API", text: $key)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    SecureField("Secret API", text: $secret)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Toggle("Compte de démonstration", isOn: $demo)
                    Button("Connecter Trading 212") {
                        let credentials = Credentials(key: key.trimmingCharacters(in: .whitespacesAndNewlines),
                                                      secret: secret.trimmingCharacters(in: .whitespacesAndNewlines), demo: demo)
                        Task {
                            await model.sync(credentials)
                            if model.credentials != nil { key = ""; secret = "" }
                        }
                    }
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
                }
                if model.busy { ProgressView("Synchronisation…") }
            } header: {
                Text("Trading 212")
            } footer: {
                Text("Utilisez une clé en lecture seule avec accès au compte et au portefeuille. La clé et le secret sont conservés dans le trousseau de l’iPhone.")
            }
            Section {
                Button(model.report == nil ? "Importer un relevé CSV" : "Remplacer le relevé CSV") { importing = true }
                if let report = model.report {
                    LabeledContent("Opérations importées", value: report.entries.count.formatted())
                    LabeledContent("Autres opérations ignorées", value: report.excluded.formatted())
                    Button("Supprimer le relevé", role: .destructive) { model.removeReport() }
                }
            } header: {
                Text("Revolut Invest")
            } footer: {
                Text("Dans Revolut, ouvrez Investir → Plus → Documents → Actions. Exportez un relevé Actions CSV en anglais couvrant tout votre historique. Chaque import remplace le relevé précédent.")
            }
        }
        .navigationTitle("Courtiers")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) {
            model.importReport($0)
        }
    }
}

private struct ImportedPosition: Identifiable {
    let ticker: String
    let quantity: Decimal
    var id: String { ticker }

    init(_ position: (ticker: String, quantity: Decimal)) {
        ticker = position.ticker
        quantity = position.quantity
    }
}
