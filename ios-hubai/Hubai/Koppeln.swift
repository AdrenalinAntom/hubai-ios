// Neu koppeln (24.12.): Wurde dieses iPhone in Hubai abgemeldet, kommt es mit einem Code von einem anderen Gerät wieder hinein.
// Ein eigenes Fenster statt der Webseite: Die App braucht den neuen Schlüssel selbst, und von einer verdeckten Seite
// muss dafür nichts aufgedeckt werden. Hier steht nichts Privates.
import SwiftUI
import UIKit

final class KoppelController: UIHostingController<KoppelAnsicht> {
    /// gekoppelt: kommt, wenn der neue Schlüssel gespeichert und das Fenster zu ist. spaeter: sofort beim Tippen.
    init(spaeter: @escaping () -> Void, gekoppelt: @escaping () -> Void) {
        super.init(rootView: KoppelAnsicht(gekoppelt: {}, spaeter: {}))
        rootView = KoppelAnsicht(gekoppelt: { [weak self] in self?.dismiss(animated: true, completion: gekoppelt) },
                                 spaeter: { [weak self] in spaeter(); self?.dismiss(animated: true) })
        isModalInPresentation = true   // ein Wischer soll den Code nicht verwerfen, dafür gibt es „Später“
    }
    required init?(coder: NSCoder) { fatalError() }
}

struct KoppelAnsicht: View {
    let gekoppelt: () -> Void
    let spaeter: () -> Void
    @State private var code = ""
    @State private var fehler: String?
    @State private var laeuft = false
    @FocusState private var fokus: Bool

    private var bereit: Bool { !laeuft && KoppelCode.sauber(code).count == KoppelCode.laenge }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Code", text: $code)
                        .font(.title2.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .textContentType(.oneTimeCode)
                        .submitLabel(.go)
                        .focused($fokus)
                        .onSubmit { koppeln() }
                        .disabled(laeuft)
                        .accessibilityLabel("Code")
                } header: {
                    Text("Dieses iPhone ist in Hubai abgemeldet. Öffne Hubai auf einem anderen Gerät und hol dir unter Einstellungen → Geräte einen Code.")
                        .font(.subheadline).textCase(nil).padding(.bottom, 8)
                } footer: {
                    if let f = fehler { Text(f).foregroundColor(.red) }
                }
                Section {
                    Button { koppeln() } label: {
                        HStack {
                            Text("Koppeln").fontWeight(.semibold)
                            Spacer()
                            if laeuft { ProgressView() }
                        }
                    }
                    .disabled(!bereit)
                }
            }
            .navigationTitle("Neu koppeln")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Später", action: spaeter).disabled(laeuft) }
            }
        }
        .onAppear { fokus = true }
    }

    private func koppeln() {
        guard bereit else { return }
        laeuft = true
        fehler = nil
        Task {
            do {
                try await Verbindung.koppeln(code: KoppelCode.sauber(code), name: UIDevice.current.name)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                gekoppelt()
            } catch {
                laeuft = false
                fehler = error.localizedDescription
                UIAccessibility.post(notification: .announcement, argument: error.localizedDescription)
            }
        }
    }
}
