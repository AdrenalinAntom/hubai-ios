// Geteiltes aus anderen Apps (Antonius 25.12.2026: „dass man direkt in einem neuen Chat ist und dabei in ein Chat oder Projekt springen
// kann und das dort rein schicken kann, dann kann man auch direkt Audios dazu machen“, Entwurf /mnt/project-files/teilen-entwurf-3).
// Es hängt am Eingabefeld, gesendet ist noch nichts. „Schicken an“ wechselt den Chat, der Entwurf zieht mit um.
import SwiftUI

/// Größe und Länge eines Anhangs, gemessen von hubai
struct AnhangInfo: Equatable {
    var bytes = 0
    var sek = 0
}

/// Geteiltes in einem Entwurf. Geht er hinaus, reist es mit der Nachricht mit und kommt mit ihr zurück, falls hubai sie ablehnt.
struct GeteilterInhalt: Equatable {
    var ids: [String] = []                  // solange die Nachricht nicht angekommen ist, hebt hubai es darunter auf
    var links: [String] = []
    // Zwei gleich aussehende Namen können auf dem Server verschiedene Pfade sein.
    var infos: [Data: AnhangInfo] = [:]     // Originalbytes des jeweiligen Pfads
    var mitText = false                     // geteilter Text steht im Feld

    /// Was hubai dazu schickt (/z/geteilt, chat-oeffnen)
    static func aus(ids: Any?, links: Any?, anhaenge: [String], infos: Any?, text: String) -> GeteilterInhalt {
        var g = GeteilterInhalt(ids: ids as? [String] ?? [], links: links as? [String] ?? [])
        guard !g.ids.isEmpty else { return g }
        let roh = infos as? [Any] ?? []
        for (i, pfad) in anhaenge.enumerated() {
            let d = i < roh.count ? roh[i] as? [String: Any] ?? [:] : [:]
            g.infos[Data(pfad.utf8)] = AnhangInfo(bytes: (d["bytes"] as? NSNumber)?.intValue ?? 0, sek: (d["sek"] as? NSNumber)?.intValue ?? 0)
        }
        g.mitText = !g.ohneLinks(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return g
    }

    /// Für ältere Apps steht der Link auch im Text. Hier hat er seine eigene Zeile.
    func ohneLinks(_ text: String) -> String {
        links.isEmpty ? text : text.components(separatedBy: "\n").filter { !links.contains($0) }.joined(separator: "\n")
    }
}

/// Eine Zeile über dem Eingabefeld: so benannt, wie man es sagen würde, nicht wie die Datei heißt
struct AnhangZeile: Equatable {
    let titel: String
    let unter: String
    let symbol: String

    static func datei(_ pfad: String, _ info: AnhangInfo?) -> AnhangZeile {
        let datei = pfad.components(separatedBy: "/").last ?? pfad
        let punkt = datei.lastIndex(of: ".")
        let ext = punkt.map { datei[datei.index(after: $0)...].lowercased() } ?? ""
        // „(2)“ hängt hubai an, wenn es den Namen schon gab.
        let name = String(punkt.map { datei[..<$0] } ?? datei[...]).replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression)
        func passt(_ muster: String) -> Bool { name.range(of: muster, options: [.regularExpression, .caseInsensitive]) != nil }
        let groesse = info.flatMap { $0.bytes > 0 ? Self.groesse($0.bytes) : nil }
        let laenge = info.flatMap { $0.sek > 0 ? dauer($0.sek) : nil }
        func zeile(_ titel: String, _ unter: [String?], _ symbol: String) -> AnhangZeile {
            AnhangZeile(titel: titel, unter: unter.compactMap { $0 }.joined(separator: " · "), symbol: symbol)
        }

        if ["zip", "txt"].contains(ext), let r = name.range(of: #"^WhatsApp[ -]Chat( -| mit| with)? +"#, options: [.regularExpression, .caseInsensitive]), r.upperBound < name.endIndex {
            return zeile("Chat mit " + name[r.upperBound...], ["WhatsApp-Export", groesse], "bubble.left")
        }
        let whatsapp = passt(#"whatsapp|^(PTT|AUD|IMG|VID|STK)-\d{8}-WA\d|^(AUDIO|PHOTO|VIDEO|GIF|STICKER)-\d{4}-\d{2}-\d{2}-"#)
        // Von einer App durchgezählt oder von Hubai mit der Uhrzeit benannt: Der Name sagt ihm nichts.
        let namenlos = whatsapp || passt(#"^(Foto|Video|Geteilt|Aufnahme) \d{4}-\d{2}-\d{2} |^(IMG|VID|MOV|DSC|PXL)[_-]?\d|^[0-9a-f-]{20,}$|^(image|video|audio|bild)\d*$"#)
        let woher = whatsapp ? "WhatsApp" : nil
        switch ext {
        case "opus", "ogg", "oga", "m4a", "mp3", "wav", "aac", "caf", "flac", "amr", "qta":
            return zeile(whatsapp ? "Sprachnachricht" : namenlos ? "Aufnahme" : name, [woher ?? "Audio", laenge ?? groesse], "waveform")
        case "mp4", "mov", "m4v", "webm", "avi", "mkv", "3gp":
            return zeile(namenlos ? "Video" : name, [namenlos ? woher : "Video", laenge ?? groesse], "play.rectangle")
        case "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "tif", "tiff":
            return zeile(namenlos ? "Foto" : name, [namenlos ? woher : "Foto", groesse], "photo")
        case "pdf": return zeile(name, ["PDF", groesse], "doc.text")
        case "vcf": return zeile(name, ["Kontakt"], "person.crop.circle")
        case "ics": return zeile(name, ["Termin"], "calendar")
        case "zip": return zeile(name, ["ZIP", groesse], "doc.zipper")
        case "txt" where passt(#"^Geteilter Text \d{4}-"#): return zeile("Geteilter Text", [groesse], "text.alignleft")
        default: return zeile(name, [ext.isEmpty ? "Datei" : ext.uppercased(), groesse], "doc")
        }
    }

    static func link(_ link: String) -> AnhangZeile {
        let host = (URL(string: link)?.host ?? link).lowercased().replacingOccurrences(of: #"^(www|m|mobile)\."#, with: "", options: .regularExpression)
        let bekannt: [(String, String, String)] = [
            ("youtube.com", "YouTube", "play.rectangle"), ("youtu.be", "YouTube", "play.rectangle"), ("instagram.com", "Instagram", "camera"),
            ("tiktok.com", "TikTok", "play.rectangle"), ("facebook.com", "Facebook", "link"), ("reddit.com", "Reddit", "link"), ("spotify.com", "Spotify", "music.note"),
            ("maps.app.goo.gl", "Google Maps", "mappin.and.ellipse"), ("maps.google.com", "Google Maps", "mappin.and.ellipse"), ("maps.apple.com", "Apple Karten", "mappin.and.ellipse"),
        ]
        let treffer = bekannt.first { host == $0.0 || host.hasSuffix("." + $0.0) }
        return AnhangZeile(titel: host, unter: treffer.map { "Link von " + $0.1 } ?? "Link", symbol: treffer?.2 ?? "link")
    }

    static func dauer(_ sek: Int) -> String {
        let s = sek % 60, m = sek / 60 % 60, h = sek / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
    static func groesse(_ bytes: Int) -> String {
        let mb = Double(bytes) / 1_000_000
        if mb < 0.95 { return "\(max(1, Int((Double(bytes) / 1000).rounded()))) KB" }
        if mb >= 9.95 { return "\(Int(mb.rounded())) MB" }
        return String(format: "%.1f", mb).replacingOccurrences(of: ".0", with: "").replacingOccurrences(of: ".", with: ",") + " MB"
    }
}

// MARK: - Über dem Eingabefeld

/// „Schicken an Neuer Chat“
struct SchickenAnKnopf: View {
    let name: String
    let stil: ChatStil
    let tippen: () -> Void
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        Button(action: tippen) {
            HStack(spacing: 8) {
                // Bei sehr großer Schrift zählt der Name, für beides reicht die Breite nicht.
                if !schrift.isAccessibilitySize { Text("Schicken an").foregroundColor(stil.leise).lineLimit(1).fixedSize() }
                Text(verbatim: name).fontWeight(.semibold).foregroundColor(stil.text).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundColor(stil.leise)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Capsule().fill(stil.fl2))
            .contentShape(Capsule())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
        .accessibilityLabel(Text(verbatim: "Schicken an " + name))
        .accessibilityHint("Wählt einen anderen Chat oder ein Projekt")
    }
}

/// Ein Anhang oder Link über die volle Breite, mit ✕
struct GeteiltZeile: View {
    let zeile: AnhangZeile
    var bild: String? = nil      // Pfad eines Fotos für die kleine Vorschau
    var datei: String? = nil     // Pfad jeder anderen Datei, hubai macht ein Bild daraus
    let hoehe: CGFloat
    let stil: ChatStil
    let oeffnen: () -> Void
    let entfernen: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: oeffnen) {
                HStack(spacing: 12) {
                    kachel
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: zeile.titel).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).lineLimit(1).truncationMode(.middle)
                        if !zeile.unter.isEmpty { Text(verbatim: zeile.unter).font(.footnote).foregroundColor(stil.leise).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 8)
                .frame(height: hoehe)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: [zeile.titel, zeile.unter].filter { !$0.isEmpty }.joined(separator: ", ")))
            .accessibilityHint("Öffnet es")
            Button(action: entfernen) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).foregroundColor(stil.leise)
                    .frame(width: 48, height: hoehe).contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: zeile.titel + " entfernen"))
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
        .background(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 18, style: .continuous).fill(stil.fl2))
    }

    private var kachel: some View {
        ZStack {
            stil.rand
            if let bild { HubaiBild(pfad: bild, fuellen: true) }
            else { KleineVorschau(pfad: datei ?? "") { Image(systemName: zeile.symbol).font(.system(size: 17, weight: .medium)).foregroundColor(stil.text) } }
        }
        .frame(width: min(hoehe - 16, 56), height: min(hoehe - 16, 56)) // sonst bliebe bei großer Schrift kaum Platz für den Titel
        .clipShape(RoundedRectangle(cornerRadius: stil.eckig ? 6 : 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - „Schicken an“

/// Chats und Projekte mit ihren Threads. Ein Tipp springt dorthin, gesendet wird erst dort.
struct SchickenAnListe: View {
    let stil: ChatStil
    let aktuell: String
    let waehlen: (String, String) -> Void
    @StateObject private var liste = ChatListe()
    @State private var projekteAuf: Bool?       // nil: noch nicht umgeschaltet, dann passend zum offenen Chat
    @State private var offen: String?           // aufgeklapptes Projekt
    @State private var anzahl = 50
    @FocusState private var suchFokus: Bool
    private var zeigtProjekte: Bool { projekteAuf ?? (ChatOrt(aktuell).pid != nil) }

    var body: some View {
        let suchlauf = liste.suchlauf
        VStack(alignment: .leading, spacing: 0) {
            Text("Schicken an").font(.title3.weight(.bold)).foregroundColor(stil.text)
                .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            ListenUmschalter(projekte: Binding(get: { zeigtProjekte }, set: { projekteAuf = $0; anzahl = 50; suchFokus = false; liste.suchen("") }),
                             chatsMarken: Marken(), projekteMarken: Marken(), stil: stil)
                .padding(.horizontal, 14)
            suchfeld
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if zeigtProjekte { projektZeilen } else { chatZeilen }
                }
                .padding(.horizontal, 8).padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(width: min(340, UIScreen.main.bounds.width * 0.87))
        .frame(maxHeight: .infinity)
        .background(stil.bg.ignoresSafeArea())
        .overlay(Rectangle().fill(stil.rand).frame(width: 0.5).ignoresSafeArea(), alignment: .trailing)
        .onAppear { let o = ChatOrt(aktuell); offen = o.koordinator ? nil : o.pid } // steht er in einem Thread, ist der gleich zu sehen
        .task {
            while !Task.isCancelled {
                await liste.laden()
                if liste.chatsDa && liste.projekteDa { return }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
            }
        }
        .task(id: suchlauf) { await liste.trefferLaden(suchlauf, chats: !zeigtProjekte) }
    }

    private var suchfeld: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(stil.leise).accessibilityHidden(true)
            TextField("Suchen", text: Binding(get: { liste.suchtext }, set: { liste.suchen($0) }))
                .focused($suchFokus).foregroundColor(stil.text).submitLabel(.search)
                .frame(minHeight: 44)
            if !liste.suchtext.isEmpty {
                Button { liste.suchen("") } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(stil.leise).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Suche löschen")
            }
        }
        .padding(.leading, 16).padding(.trailing, liste.suchtext.isEmpty ? 16 : 0)
        .overlay(Capsule().strokeBorder(stil.feldrand, lineWidth: 1).allowsHitTesting(false))
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
    }

    @ViewBuilder private var chatZeilen: some View {
        let treffer = liste.treffer, alle = treffer ?? liste.geordnet
        if treffer == nil { ZielZeile(titel: "Neuer Chat", stil: stil, symbol: "square.and.pencil", hier: aktuell == "neu") { waehlen("neu", "") } }
        if liste.ladeFehler { satz("Gerade keine Verbindung. Die Liste lädt von selbst weiter.") }
        ForEach(Array(alle.prefix(anzahl))) { c in
            ZielZeile(titel: c.titel, stil: stil, zeichen: c.zeichen, hier: c.id == aktuell) { waehlen(c.id, c.titel) }
        }
        if alle.count > anzahl { MehrKnopf(stil: stil) { anzahl += 50 } }
        if treffer?.isEmpty == true {
            switch liste.suchstand {
            case .wartet: satz("Suche läuft …")
            case .fertig: satz("Nichts gefunden")
            case .fehler: satz("Suche gerade nicht verfügbar.")
            }
        }
    }

    @ViewBuilder private var projektZeilen: some View {
        let sucht = liste.sucht, alle = sucht ? liste.passendeProjekte : liste.projektListe
        if liste.projekteFehler { satz("Gerade keine Verbindung. Die Liste lädt von selbst weiter.") }
        ForEach(Array(alle.prefix(anzahl))) { p in
            VStack(spacing: 0) {
                // Antonius 25.12.: Das Projekt selbst ist sein Projekt-Chat, nur der Pfeil zeigt die Threads darunter.
                ZielZeile(titel: p.name, stil: stil, zeichen: liste.projektZeichen[p.id], symbol: "folder", farbe: Self.farbe(p), hier: aktuell == "projekt:" + p.id,
                          offen: offen == p.id, klappen: { withAnimation(stil.wenigBewegung ? nil : Bewegung.blende) { offen = offen == p.id ? nil : p.id } }) {
                    waehlen("projekt:" + p.id, p.name)
                }
                if offen == p.id { ProjektZiele(pid: p.id, stil: stil, aktuell: aktuell, waehlen: waehlen) }
            }
            .padding(.leading, sucht || (p.bereichVon ?? "").isEmpty ? 0 : 20)
        }
        if alle.count > anzahl { MehrKnopf(stil: stil) { anzahl += 50 } }
        if alle.isEmpty, liste.projekteDa { satz(sucht ? "Nichts gefunden" : "Noch keine Projekte") }
    }

    private func satz(_ t: String) -> some View {
        Text(t).font(.subheadline).foregroundColor(stil.leise).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 10)
    }
    private static func farbe(_ p: ProjektInfo) -> Color {
        Color(red: Double(p.rgb >> 16) / 255, green: Double((p.rgb >> 8) & 255) / 255, blue: Double(p.rgb & 255) / 255)
    }
}

/// Unter einem aufgeklappten Projekt: seine Threads. Je Projekt eine eigene Liste, nie die eines anderen.
private struct ProjektZiele: View {
    let pid: String
    let stil: ChatStil
    let aktuell: String
    let waehlen: (String, String) -> Void
    @StateObject private var liste = ChatListe()
    @State private var anzahl = 12

    var body: some View {
        let hier = ChatOrt(aktuell)
        VStack(alignment: .leading, spacing: 0) {
            if let threads = liste.threads {
                if threads.isEmpty { hinweis("Noch keine Threads") }
                ForEach(Array(threads.prefix(anzahl))) { t in
                    ZielZeile(titel: t.titel, stil: stil, hier: hier.pid == pid && hier.tid == t.id) { waehlen("projekt:" + pid + "/" + t.id, t.titel) }
                }
                if threads.count > anzahl { MehrKnopf(stil: stil) { anzahl += 50 } }
            } else if liste.ladeFehler {
                hinweis("Threads laden gerade nicht.")
            } else {
                ProgressView().tint(stil.leise).frame(minHeight: 44).padding(.leading, 48).accessibilityLabel("Threads werden geladen")
            }
        }
        .task {
            while !Task.isCancelled, liste.threads == nil {
                await liste.threadsLaden(pid)
                if liste.threads == nil { try? await Task.sleep(nanoseconds: 5_000_000_000) }
            }
        }
    }
    private func hinweis(_ t: String) -> some View {
        Text(t).font(.subheadline).foregroundColor(stil.leise).padding(.leading, 48).padding(.vertical, 10)
    }
}

private struct ZielZeile: View {
    let titel: String
    let stil: ChatStil
    var zeichen: Zeichen? = nil
    var symbol: String? = nil
    var farbe: Color? = nil
    var hier = false
    var offen = false                    // nur mit klappen: Die Threads stehen darunter
    var klappen: (() -> Void)? = nil     // Projekte haben rechts einen eigenen Pfeil
    let tippen: () -> Void
    @Environment(\.dynamicTypeSize) private var schrift
    @ScaledMetric(relativeTo: .body) private var platz: CGFloat = 22

    var body: some View {
        HStack(spacing: 0) {
            Button(action: tippen) {
                HStack(spacing: 12) {
                    ZStack {
                        if let zeichen { ZeichenBild(zeichen: zeichen, hell: stil.hell, groesse: platz) }
                        else if let symbol { Image(systemName: symbol).font(.system(size: platz * 0.8)).foregroundColor(farbe ?? stil.text) }
                    }
                    .frame(width: platz, height: platz)
                    Text(verbatim: titel).font(.body).foregroundColor(stil.text)
                        .lineLimit(schrift.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if hier { Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundColor(stil.text) }
                }
                .padding(.leading, 14).padding(.trailing, klappen == nil ? 14 : 4).padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
            .accessibilityLabel(Text(verbatim: titel))
            .accessibilityAddTraits(hier ? .isSelected : [])
            if let klappen {
                Button(action: klappen) {
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundColor(stil.leise).rotationEffect(.degrees(offen ? 90 : 0))
                        .frame(minWidth: 56, minHeight: 52, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
                .accessibilityLabel(Text(verbatim: "Threads in " + titel))
                .accessibilityValue(offen ? "aufgeklappt" : "zugeklappt")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 16, style: .continuous).fill(hier ? stil.fl2 : Color.clear).padding(.vertical, 2))
    }
}

private struct MehrKnopf: View {
    let stil: ChatStil
    let tippen: () -> Void
    var body: some View {
        Button(action: tippen) {
            Text("Mehr anzeigen").font(.subheadline.weight(.medium)).foregroundColor(stil.leise)
                .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
    }
}
