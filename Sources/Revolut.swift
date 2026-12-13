import Foundation

struct RevolutReport: Codable {
    struct Entry: Codable, Identifiable {
        let id: Int
        let day: String
        let ticker: String
        let type: String
        let currency: String
        let quantity: Decimal
        let amount: Decimal?
    }

    let entries: [Entry]
    let date: Date
    let excluded: Int

    var positions: [(ticker: String, quantity: Decimal)] {
        var quantities: [String: Decimal] = [:]
        for entry in entries {
            if entry.type.hasPrefix("BUY") { quantities[entry.ticker, default: 0] += entry.quantity }
            if entry.type.hasPrefix("SELL") { quantities[entry.ticker, default: 0] -= entry.quantity }
        }
        return quantities.filter { $0.value != 0 }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    static func parse(_ raw: String) throws -> Self {
        let input = raw.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let separator: Character = input.prefix(while: { $0 != "\n" }).contains(";") ? ";" : ","
        var rows: [[String]] = []
        var row: [String] = []
        var cell = ""
        var quoted = false
        var chars = Array(input).makeIterator()
        var next = chars.next()
        while let char = next {
            next = chars.next()
            if char == "\"" {
                if quoted && next == "\"" {
                    cell.append(char)
                    next = chars.next()
                } else {
                    quoted.toggle()
                }
            } else if !quoted && (char == separator || char == "\n") {
                row.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
                if char == "\n" { rows.append(row); row = [] }
            } else {
                cell.append(char)
            }
        }
        guard !quoted else { throw BrokerError.message("Le fichier CSV contient un champ non fermé.") }
        if !row.isEmpty || !cell.isEmpty { rows.append(row + [cell]) }
        guard let first = rows.first else { throw BrokerError.message("Le relevé est vide.") }
        let headers = first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let names = ["date", "ticker", "type", "quantity", "total amount", "currency"]
        let columns = names.compactMap { headers.firstIndex(of: $0) }
        guard columns.count == names.count, let lastColumn = columns.max() else {
            throw BrokerError.message("Choisissez le relevé de compte Actions Revolut au format CSV avec les en-têtes en anglais.")
        }
        var entries: [Entry] = []
        var excluded = 0
        for (index, fields) in rows.dropFirst().enumerated() where fields.contains(where: { !$0.isEmpty }) {
            guard fields.count > lastColumn else {
                throw BrokerError.message("Ligne \(index + 2) incomplète dans le relevé.")
            }
            let values = columns.map { fields[$0].trimmingCharacters(in: .whitespacesAndNewlines) }
            let (day, ticker, type) = (String(values[0].prefix(10)), values[1].uppercased(), values[2].uppercased())
            let buy = type == "BUY" || type.hasPrefix("BUY ")
            let sell = type == "SELL" || type.hasPrefix("SELL ")
            let dividend = type.contains("DIVIDEND")
            guard buy || sell || dividend else { excluded += 1; continue }
            let quantity = number(values[3], separator: separator) ?? 0
            let amount = number(values[4], separator: separator)
            let currency = values[5].uppercased()
            guard day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
                  !ticker.isEmpty, currency.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil,
                  (buy || sell) ? quantity > 0 : amount != nil else {
                throw BrokerError.message("Vérifiez les données à la ligne \(index + 2) du relevé.")
            }
            entries.append(Entry(id: index, day: day, ticker: ticker, type: type,
                                 currency: currency, quantity: quantity, amount: amount))
        }
        guard !entries.isEmpty else { throw BrokerError.message("Aucun achat, vente ou mouvement de dividende trouvé.") }
        return Self(entries: entries.sorted { $0.day > $1.day }, date: .now, excluded: excluded)
    }

    private static func number(_ text: String, separator: Character) -> Decimal? {
        var clean = text.filter { "0123456789.,-+".contains($0) }
        if separator == ";" && clean.contains(",") {
            clean = clean.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else {
            clean = clean.replacingOccurrences(of: ",", with: "")
        }
        guard clean.range(of: #"^[+-]?(\d+(\.\d+)?|\.\d+)$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX"))
    }
}
