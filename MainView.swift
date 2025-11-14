//
//  ContentView.swift
//  Ibexa Exporter
//
//  Created by Atle Enersen on 10/11/2025.
//

import SwiftUI
import SwiftCSV
import Foundation
import MySQLNIO
import NIO
import NIOCore
import NIOPosix
import NIOSSL
import MySQLKit

struct MainView: View {
    private let configFilename: String = "Ibexa_Exporter"
    private let executionPreparationsStart = Int64(Date().timeIntervalSince1970 * 1000)

    @State private var version: String = "0.10.1"
    @State private var mainTitle: String = "Ibexa Exporter"
    @State private var configString: String = ""
    // @State private var config: [String: String]
    @State private var config: [String: String] = [:]
    @State private var response: String = ""
    @State private var contentObjects: [Int: contentObject] = [:]
    @State private var rowCounter: Int = 0

    // Init
    init() {
        _config = State(initialValue: Self.parseProperties(named: configFilename))
        print("Loaded \(_config.wrappedValue.count) config keys")
    }

    // Body
    var body: some View {
        HStack {
            VStack(alignment: .center) {
                Text(mainTitle)
                    .font(.footnote)
                    .bold()
                Text("v\(version)")
                    .font(.footnote)
                ScrollView {
                    TextEditor(text: $response)
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .frame(minHeight: 300)
                }
            }
            Spacer()
        }
        .padding()
        // Kjør DB-tilkobling når viewet vises (ikke i init)
        .task {
            await openDBAsync()
            exposeData()
        }
    }

    private let executionPreparationsEnd = Int64(Date().timeIntervalSince1970 * 1000)

    private func exposeData() {
        response.append("\nWe are now exposing data...\n")
        for key in contentObjects.keys.sorted() {
            let contentObject = contentObjects[key]!
            response.append("\n\n")
            response.append("Title (\(key)): \(contentObject.title)")
            response.append("\n")
            response.append("Author: \(contentObject.author)")
            response.append("\n")
            response.append("Published: \(contentObject.creationDate)")
            response.append("\n")
            response.append("Ingress: \(contentObject.intro)\n")
            if key == 85 {
                print("\n\(contentObject.body)\n")
            }
            response.append("\n")
            response.append("Body: \(contentObject.body)\n")
            response.append("\n")
        }
    }
    
    // Synkron (blokkerende) DB-funksjon
    private func openDB() throws -> String {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        defer { try? group.syncShutdownGracefully() }
        
        var tls = TLSConfiguration.makeClientConfiguration()
        tls.certificateVerification = .none // kun dev
        
        let host = config["db_host"] ?? "127.0.0.1"
        let port = config["db_port"].flatMap(Int.init) ?? 3306
        let user = config["db_username"] ?? "ecs"
        let pass = config["db_password"] ?? "EcsIsFun"
        let db   = config["db_database"] ?? "klanen_ibexa_01"
        
        print("Connecting conn to \(host):\(port) user=\(user) db=\(db)...")
        response = "Connecting conn to db=\(db) on host:port \(host):\(port)..."
        
        let conn = try MySQLConnection.connect(
            to: .makeAddressResolvingHost(host, port: port),
            username: user,
            database: db,
            password: pass,
            tlsConfiguration: tls,
            on: group.next()
        ).wait()
        defer { try? conn.close().wait() }
        
        let conn2 = try MySQLConnection.connect(
            to: .makeAddressResolvingHost(host, port: port),
            username: user,
            database: db,
            password: pass,
            tlsConfiguration: tls,
            on: group.next()
        ).wait()
        defer { try? conn2.close().wait() }
        
        print("Connected conn2 to \(host):\(port)...")
        response = "Connected conn2 to \(host):\(port)..."
        
        let rows: [MySQLRow] = try conn.simpleQuery("SELECT NOW() AS now").wait()
        let firstRow: MySQLRow? = rows.first
        let nowValueRaw: MySQLData? = firstRow?.column("now")
        let nowValue: String? = nowValueRaw?.string
        if let nowValue: String = nowValue {
            response.append("\nServer time: \(nowValue)\n")
            // return "Connected. Server time: \(nowValue)"
        } else {
            // return "Connected, but no time returned"
            print("Connected, but no time returned from conn")
        }
        
        let rows2: [MySQLRow] = try conn2.simpleQuery("SELECT * FROM ezcontentobject AS eco WHERE eco.contentclass_id = 13 AND eco.status = 1 ORDER BY eco.id, eco.published ASC").wait()
        // let firstRow2: MySQLRow? = rows2.first
        // var rowCounter = 0
        for row in rows2 {
            rowCounter += 1
            // let nowId: MySQLData? = firstRow2?.column("id")
            let nowId: MySQLData? = row.column("id")
            let nowIdValue: Int? = nowId?.int
            let nowPublished: MySQLData? = row.column("published")
            let nowPublishedValue: Int? = nowPublished?.int
            let nowName: MySQLData? = row.column("name")
            let nowNameValue2: String? = nowName?.string

            if let id = row.column("id")?.int,
               let published = row.column("published")?.int,
               let name = row.column("name")?.string {
                contentObjects[id] = contentObject(
                    id: id,
                    title: name,
                    creationDate: published
                )
            }
            if let id = nowIdValue, let _name = nowNameValue2, let _published = nowPublishedValue {
                
                
                let rowMaxVersion: [MySQLRow] = try conn.simpleQuery("""
                    SELECT MAX(ecoa.version) AS max_version
                    FROM ezcontentobject_attribute AS ecoa
                    WHERE ecoa.contentobject_id = \(id)
                """).wait()
                let firstRowMaxVersion: MySQLRow? = rowMaxVersion.first
                let maxVersionData: MySQLData? = firstRowMaxVersion?.column("max_version")
                let maxVersionValue: Int? = maxVersionData?.int
                let maxVersionString: String = String(describing: maxVersionValue ?? 0)
                
                let rows3: [MySQLRow] = try conn.simpleQuery("SELECT * FROM ezcontentobject_attribute AS ecoa WHERE ecoa.contentobject_id = \(id) AND ecoa.version = \(maxVersionString) ORDER BY ecoa.contentobject_id").wait()
                for row2 in rows3 {
                    let attrId: MySQLData? = row2.column("id")
                    let attrIdValue: Int? = attrId?.int

                    /*
                    if let data = row2.column("data_text"), let text = data.string {
                        contentObjects[id]?.body = text
                    }
                    */

                    if let data = row2.column("data_text"),
                        let text = data.string,
                        let attrId = row2.column("contentclassattribute_id")?.int {
                            if attrId == 181 { // Title
                                contentObjects[id]?.title = text
                            } else if attrId == 184 { // Ingress
                                contentObjects[id]?.intro = cleanFields(line: text)
                            } else if attrId == 185 { // Body
                                contentObjects[id]?.body = cleanFields(line: text)
                            } else if attrId == 188 { // Real Author
                                contentObjects[id]?.author = text
                            } else if attrId == 193 { // Text Identifier
                                contentObjects[id]?.textIdentifier = text
                            
                            }
                    }

                    let attrContentClassAttributeId: MySQLData? = row2.column("contentclassattribute_id")
                    let _attrContentClassAttributeIdValue: String? = attrContentClassAttributeId?.string

                }
            } else {
                response.append("\nMangler id eller name (NULL / feil kolonnenavn / type)\n")
            }
        }
        response.append("\nRows read from database: \(rowCounter).\n")
        response.append("\nDictionary has \(contentObjects.count) items.\n")
        return "Ok"
    }

    func cleanFields(line: String) -> String {
        var modifiedText: String = line
        modifiedText = modifiedText.replacingOccurrences(of: "<para>", with: "<p>", options: .caseInsensitive)
        modifiedText = modifiedText.replacingOccurrences(of: "</para>", with: "</p>", options: .caseInsensitive)
        modifiedText = modifiedText.replacingOccurrences(of: "</section>", with: "", options: .caseInsensitive)
        modifiedText = modifiedText.replacingOccurrences(of: "<?xml version=\"1.0\" encoding=\"UTF-8\"?>", with: "", options: .caseInsensitive)
        modifiedText = modifiedText.replacingOccurrences(of: "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>", with: "", options: .caseInsensitive)
        modifiedText = modifiedText.replacingOccurrences(
            of: """
            <section xmlns="http://docbook.org/ns/docbook" xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:ezxhtml="http://ez.no/xmlns/ezpublish/docbook/xhtml" xmlns:ezcustom="http://ez.no/xmlns/ezpublish/docbook/custom" version="5.0-variant ezpublish-1.0">
            """, with: "", options: .caseInsensitive)
        return modifiedText
    }
    
    // Asynkron wrapper som ikke blokkerer UI
    private func openDBAsync() async {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let _title = try openDB()
                    DispatchQueue.main.async {
                        // self.mainTitle = title
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.mainTitle = "DB-feil: \(error.localizedDescription)"
                        print("DB error:", error)
                    }
                }
                cont.resume()
            }
        }
    }

    // Properties-lesing
    private static func parseProperties(named filename: String) -> [String: String] {
        guard let url = Bundle.main.url(forResource: filename, withExtension: "properties") else {
            print("Fant ikke \(filename).properties i bundle")
            return [:]
        }
        do {
            let contents = try String(contentsOf: url, encoding: .utf8)
            var result: [String: String] = [:]
            for raw in contents.components(separatedBy: .newlines) {
                let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
                let parts = line.split(separator: "=", maxSplits: 1)
                if parts.count == 2 {
                    let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let val = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    result[key] = val
                }
            }
            return result
        } catch {
            print("Properties read error: \(error)")
            return [:]
        }
    }
    
    class contentObject {
        var id: Int = 0
        var title: String = ""
        var intro: String = ""
        var body: String = ""
        var author: String = ""
        var creationDate: Int = 0 // Unixtime
        var textIdentifier: String = ""
        var printableDate: String = ""
        
        init(id: Int, title: String, creationDate: Int = 0) {
            self.id = id
            self.title = title
            self.creationDate = creationDate
        }
        
        func setIntro(intro: String) {
            self.intro = intro
        }
        
        func setBody(body: String) {
            self.body = body
        }
        
        func setAuthor(author: String) {
            self.author = author
        }
        
        func setTextIdentifier(textIdentifier: String) {
            self.textIdentifier = textIdentifier
        }
        
        func getBody() -> String {
            return self.body
        }
        
        func getIntro() -> String {
            return self.intro
        }
        
        func getAuthor() -> String {
            return self.author
        }
        
        func getTextIdentifier() -> String {
            return self.textIdentifier
        }
        
        func getPrintableDate() -> String {
            return self.printableDate
        }
        
        func getCreationDate() -> Int {
            return self.creationDate
        }
        
        func getTitle() -> String {
            return self.title
        }
    }
}

#Preview {
    MainView()
}
