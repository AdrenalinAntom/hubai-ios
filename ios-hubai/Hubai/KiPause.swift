// Hinweis im Chat, wenn eine KI leer oder abgemeldet ist (24.12.). Sein Auftrag wartet, er wählt, wie es weitergeht.
// Von selbst wechselt nichts: Jeder Knopf gilt für genau diesen Auftrag, der Haken bis zur gemeldeten Rückkehrzeit.
import SwiftUI

struct KiPauseKarte: View {
    let text: String
    let karte: ChatAbo
    let dran: Bool              // die letzte Nachricht, und gerade läuft nichts
    let sendet: Bool            // sein Tipp ist unterwegs: Die Knöpfe bleiben stehen, gehen aber nicht
    let stil: ChatStil
    let akzent: Color
    let meldung: String?        // warum der letzte Tipp noch nichts änderte
    let namen: (String) -> String
    let anmelden: () -> Void
    let weiter: (String, Bool) -> Void
    @State private var bleiben = false

    /// Was als Nächstes am ehesten hilft, ist der gefüllte Knopf.
    private enum Schritt { case anmelden, wechseln, nochmal }
    private var naheliegend: Schritt {
        if karte.anmeldung { return .anmelden }
        if karte.ziele.isEmpty { return .nochmal }
        return karte.bis == nil || karte.wartet ? .wechseln : .nochmal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: karte.anmeldung ? "person.crop.circle.badge.exclamationmark" : "hourglass")
                    .font(.subheadline.weight(.semibold)).foregroundColor(.orange).accessibilityHidden(true)
                Text(ChatText.ohneFirma(text)).font(.subheadline).foregroundColor(stil.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if dran { wahl.disabled(sendet) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 16, style: .continuous).fill(stil.fl))
        .overlay(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
    }

    @ViewBuilder private var wahl: some View {
        if karte.wartet, !karte.ziele.isEmpty {
            Toggle(isOn: $bleiben) {
                Text("Bis dahin in diesem Chat bei der anderen KI bleiben").font(.subheadline).foregroundColor(stil.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(akzent)
            .frame(minHeight: 44)
        }
        VStack(spacing: 8) {
            if karte.anmeldung {
                aussehen(Button(action: anmelden) { beschriftung("Neu anmelden", "person.badge.key", haupt: naheliegend == .anmelden) }, haupt: naheliegend == .anmelden)
            }
            if karte.ziele.count == 1 {
                aussehen(Button { weiter(karte.ziele[0], bleiben) } label: { beschriftung("Mit anderer KI weiter", "arrow.right", haupt: naheliegend == .wechseln) }, haupt: naheliegend == .wechseln)
            } else if karte.ziele.count > 1 {
                aussehen(Menu {
                    ForEach(karte.ziele, id: \.self) { k in Button(namen(k)) { weiter(k, bleiben) } }
                } label: { beschriftung("Mit anderer KI weiter", "arrow.right", haupt: naheliegend == .wechseln) }.menuStyle(.button), haupt: naheliegend == .wechseln)
            }
            aussehen(Button { weiter(karte.von, false) } label: { beschriftung("Nochmal versuchen", "arrow.clockwise", haupt: naheliegend == .nochmal) }, haupt: naheliegend == .nochmal)
        }
        if let meldung {
            Text(meldung).font(.footnote).foregroundColor(.red).fixedSize(horizontal: false, vertical: true)
        }
        Text("Zum Warten einfach offen lassen.").font(.footnote).foregroundColor(stil.leise)
    }

    private func beschriftung(_ titel: String, _ symbol: String, haupt: Bool) -> some View {
        Label(titel, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundColor(haupt ? stil.aufSende : akzent).frame(maxWidth: .infinity, minHeight: 34)
    }

    @ViewBuilder private func aussehen(_ knopf: some View, haupt: Bool) -> some View {
        if haupt { knopf.buttonStyle(.borderedProminent).tint(stil.sendefarbe) }
        else { knopf.buttonStyle(.bordered).tint(akzent) }
    }
}
