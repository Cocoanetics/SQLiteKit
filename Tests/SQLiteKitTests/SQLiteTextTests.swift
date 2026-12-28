import Testing
@testable import SQLiteKit

@Suite struct SQLiteTextTests {
    @Test(arguments: [
        ("", ""),
        ("a\u{0}b", "610062"),
        ("\u{0}", "00"),
        ("\u{0}a\u{0}", "006100"),
        ("é\u{0}🙂\u{0}終", "C3A900F09F998200E7B582")
    ])
    func boundTextPreservesUTF8(value: String, hex: String) throws {
        let db = try SQLiteDatabase.inMemory()
        let row = try db.evaluate("SELECT hex(?), typeof(?);", [.text(value), .text(value)])[0].rows[0]
        #expect(row == [.text(hex), .text("text")])
    }

    @Test func textDecodingPreservesEmbeddedNUL() throws {
        let db = try SQLiteDatabase.inMemory()
        // SQL generates the bytes, independently of Swift parameter binding.
        let row = try db.evaluate("SELECT CAST(X'C3A900F09F998200E7B582' AS TEXT), '', NULL;")[0].rows[0]
        #expect(row == [.text("é\u{0}🙂\u{0}終"), .text(""), .null])
        let malformed = try db.evaluate("SELECT CAST(X'FF0061' AS TEXT);")[0].rows[0]
        #expect(malformed == [.text("\u{FFFD}\u{0}a")])
    }

    @Test func storedTextRoundTripsAfterStatementReset() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.evaluate("CREATE TABLE t(value TEXT);")
        let insert = try SQLiteStatement(db, "INSERT INTO t VALUES (:value);")
        let values = ["a\u{0}b", "é\u{0}🙂\u{0}終", "", "\u{0}"]
        for value in values {
            try insert.bind(":value", .text(value))
            try insert.step()
            insert.reset()
        }
        let rows = try db.evaluate("SELECT value FROM t ORDER BY rowid;")[0].rows
        #expect(rows == values.map { [.text($0)] })
        let named = try db.evaluate("SELECT :value;", [":value": .text(values[1])])[0].rows
        #expect(named == [[.text(values[1])]])
    }

    @Test(arguments: ["UTF-8", "UTF-16le", "UTF-16be"])
    func formattedTextReplaysWithoutTruncation(encoding: String) throws {
        let source = try SQLiteDatabase.inMemory()
        try source.evaluate("CREATE TABLE t(value TEXT);")
        let values = ["a\u{0}b", "\u{0}", "\u{0}\u{0}", "\u{0}é'🙂\u{0}終\u{0}", "", "after"]
        for value in values {
            try source.evaluate("INSERT INTO t VALUES (?);", [.text(value)])
        }
        let set = try source.evaluate("SELECT value FROM t ORDER BY rowid;")[0]
        let script = ResultFormatter(mode: .insert, insertTable: "t").render(set)
        #expect(!script.contains("\u{0}"))

        let restored = try SQLiteDatabase.inMemory()
        try restored.evaluate("PRAGMA encoding = '\(encoding)'; CREATE TABLE t(value TEXT);")
        #expect(try restored.evaluate("PRAGMA encoding;")[0].rows == [[.text(encoding)]])
        try restored.evaluate(script)
        let rows = try restored.evaluate("SELECT value FROM t ORDER BY rowid;")[0].rows
        #expect(rows == set.rows)

        for value in values {
            let single = ResultSet(columns: ["value"], rows: [[.text(value)]])
            let expression = ResultFormatter(mode: .quote).render(single)
            let quoted = try restored.evaluate("SELECT \(expression);")[0].rows
            #expect(quoted == single.rows)
        }
    }
}
