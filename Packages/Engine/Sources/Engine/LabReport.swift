import Foundation
import Vault

/// Finds blood values in the text of a lab report. It only knows the values the app has a name for, and the person checks all of them.
public enum LabReport {
    /// How labs write the values, in the languages of the app that use Latin or Cyrillic letters. Longer words come first where one holds another.
    static let names: [(id: String, words: [String])] = [
        ("ferritin", ["ferritin", "ferritine", "ferritina", "ferrytyna", "ферритин"]),
        ("hba1c", ["hba1c", "hb a1c", "a1c", "glykohamoglobin", "glycated hemoglobin"]),
        ("hemoglobin", ["hemoglobin", "haemoglobin", "hamoglobin", "hemoglobine", "hemoglobina", "гемоглобин", "hgb"]),
        ("vitaminD", ["25-oh-vitamin d", "vitamin d", "vitamine d", "vitamina d", "witamina d", "витамин d", "25-oh-d"]),
        ("b12", ["vitamin b12", "vitamine b12", "vitamina b12", "witamina b12", "витамин b12", "cobalamin", "b12"]),
        ("folate", ["folsaure", "folate", "folic acid", "acide folique", "folato", "kwas foliowy", "фолиевая"]),
        ("ldl", ["ldl"]), ("hdl", ["hdl"]),
        ("triglycerides", ["triglyceride", "triglycerides", "trigliceridos", "triglicerideos", "triglicerides", "trojglicerydy", "триглицериды"]),
        ("cholesterol", ["cholesterin", "cholesterol", "colesterol", "холестерин"]),
        ("glucose", ["glucose", "glukose", "glucosa", "glicose", "glukoza", "глюкоза", "blutzucker"]),
        ("crp", ["c-reactive protein", "c-reaktives protein", "hs-crp", "crp", "pcr"]),
        ("tsh", ["tsh"]),
        ("creatinine", ["creatinine", "kreatinin", "creatinina", "kreatynina", "креатинин"]),
        ("alt", ["alt", "alat", "gpt", "sgpt"]),
        ("testosterone", ["testosterone", "testosteron", "testosterona", "тестостерон"]),
        ("magnesium", ["magnesium", "magnesio", "magnez", "магний"]),
        ("iron", ["iron", "eisen", "hierro", "ferro", "zelazo", "железо", "fer"]),
    ]
    /// Lines about something else that has one of the names in it.
    private static let others = ["ratio", "quotient", "non-hdl", "non hdl", "urin", "urine", "clearance", "binding", "transferrin", "free", "freies", "egfr", "gfr", "vldl"]

    private static func plain(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).lowercased().replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ł", with: "l")
    }

    /// - Parameter lines: one for each row of the table, with its columns from left to right.
    public static func values(_ lines: [String]) -> [BloodValue] {
        var out: [BloodValue] = []
        for line in lines { if let v = value(line), !out.contains(where: { $0.marker == v.marker }) { out.append(v) } }
        return out
    }

    static func value(_ line: String) -> BloodValue? {
        // Reading a picture often takes the l in "U/l" for an I or a 1.
        let text = plain(line).replacingOccurrences(of: #"([a-zµμ])/([md]?)[i1|](?![a-z0-9])"#, with: "$1/$2l", options: .regularExpression)
        guard !others.contains(where: { has($0, in: text) != nil }) else { return nil }
        guard let (id, end) = names.lazy.compactMap({ n in n.words.lazy.compactMap { has($0, in: text) }.first.map { (n.id, $0) } }).first else { return nil }
        let rest = String(text[end...])
        // A date or a time is no result.
        guard rest.range(of: #"\d{1,2}[./]\d{1,2}[./]\d{2,4}|\d{1,2}:\d{2}"#, options: .regularExpression) == nil else { return nil }
        let number = #"\d+(?:[.,]\d+)?"#
        var range: (low: Double?, high: Double?) = (nil, nil), free = rest
        if let r = rest.range(of: "(\(number))\\s*(?:-|–|—|bis|to)\\s*(\(number))", options: .regularExpression) {
            let both = all(number, String(rest[r])).compactMap(double)
            // Without its range the row still has to hold a result of its own.
            if both.count == 2, both[0] < both[1] { range = (both[0], both[1]); free.replaceSubrange(r, with: " | ") }
        } else if let r = rest.range(of: "[<≤]\\s*\(number)", options: .regularExpression), all(number, rest).count > 1 {
            range.high = all(number, String(rest[r])).first.flatMap(double); free.replaceSubrange(r, with: " | ")
        } else if let r = rest.range(of: "[>≥]\\s*\(number)", options: .regularExpression), all(number, rest).count > 1 {
            range.low = all(number, String(rest[r])).first.flatMap(double); free.replaceSubrange(r, with: " | ")
        }
        guard let found = free.range(of: number, options: .regularExpression), let value = double(String(free[found])), value > 0 else { return nil }
        let unit = units.first { free.contains($0.0) || rest.contains($0.0) }?.1 ?? (rest.contains("%") ? "%" : "")
        guard !unit.isEmpty else { return nil }
        // The µ gets lost easily, and nobody has grams of these in a liter.
        let small = ["ferritin", "iron", "b12", "folate"].contains(id) ? ["g/L": "µg/L", "g/dL": "µg/dL"][unit] : nil
        return BloodValue(marker: id, value: value, unit: small ?? unit, low: range.low, high: range.high)
    }

    /// As they are read, without their accents, and as the app writes them. The longer ones first.
    private static let units: [(String, String)] = [
        ("mmol/mol", "mmol/mol"), ("mmol/l", "mmol/L"), ("nmol/l", "nmol/L"), ("pmol/l", "pmol/L"), ("umol/l", "µmol/L"), ("μmol/l", "µmol/L"), ("µmol/l", "µmol/L"),
        ("mg/dl", "mg/dL"), ("ng/ml", "ng/mL"), ("pg/ml", "pg/mL"), ("ng/dl", "ng/dL"), ("ug/dl", "µg/dL"), ("μg/dl", "µg/dL"), ("µg/dl", "µg/dL"), ("ug/l", "µg/L"), ("μg/l", "µg/L"), ("µg/l", "µg/L"),
        ("mg/l", "mg/L"), ("ng/l", "ng/L"), ("g/dl", "g/dL"), ("g/l", "g/L"), ("miu/l", "mU/L"), ("mu/l", "mU/L"), ("uiu/ml", "mU/L"), ("μiu/ml", "mU/L"), ("µiu/ml", "mU/L"), ("iu/l", "U/L"), ("u/l", "U/L"),
    ]

    /// Where the word ends, if it stands there by itself.
    private static func has(_ word: String, in text: String) -> String.Index? {
        var from = text.startIndex
        while let r = text.range(of: word, range: from..<text.endIndex) {
            let before = r.lowerBound == text.startIndex || !text[text.index(before: r.lowerBound)].isLetter, after = r.upperBound == text.endIndex || !text[r.upperBound].isLetter
            if before, after { return r.upperBound }
            from = r.upperBound
        }
        return nil
    }
    private static func all(_ pattern: String, _ s: String) -> [String] {
        var out: [String] = [], from = s.startIndex
        while let r = s.range(of: pattern, options: .regularExpression, range: from..<s.endIndex) { out.append(String(s[r])); from = r.upperBound }
        return out
    }
    private static func double(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
}
