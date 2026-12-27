import SwiftUI

/// Hier legt man fest, ab welchem Betrag welche Farbe erscheint.
struct PreisfarbenAnsicht: View {
    @AppStorage("gelbAb") private var gelbAb = Preisgrenzen.gelbStandard
    @AppStorage("wertvollAb") private var rotAb = Preisgrenzen.rotStandard
    @AppStorage("violettAb") private var violettAb = Preisgrenzen.violettStandard

    private var grenzen: Preisgrenzen { Preisgrenzen(gelb: gelbAb, rot: rotAb, violett: violettAb) }
    private var passt: Bool { gelbAb < rotAb && rotAb < violettAb }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    Etikett(text: "darunter", stufe: .klein, groesse: 15)
                    beispiel(gelbAb, .mittel)
                    beispiel(rotAb, .hoch)
                    beispiel(violettAb, .spitze)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                zeile("Gelb ab", .mittel, $gelbAb, schritt: 1)
                zeile("Rot ab", .hoch, $rotAb, schritt: 5)
                zeile("Violett ab", .spitze, $violettAb, schritt: 10)
            } footer: {
                if passt {
                    Text("Tippe auf einen Betrag und gib einen neuen ein, oder nutze Plus und Minus. Alles unter dem Betrag für Gelb bleibt grau.")
                } else {
                    Text("So erscheint eine Farbe nie. Die Beträge müssen von Gelb über Rot zu Violett größer werden.").foregroundStyle(.red)
                }
            }
            if grenzen != Preisgrenzen() {
                Section {
                    Button("Auf 10, 40 und 100 € zurücksetzen") {
                        gelbAb = Preisgrenzen.gelbStandard
                        rotAb = Preisgrenzen.rotStandard
                        violettAb = Preisgrenzen.violettStandard
                    }
                }
            }
        }
        .navigationTitle("Preisfarben")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(TastaturFertig())
    }

    private func beispiel(_ betrag: Double, _ stufe: Preisstufe) -> some View {
        Etikett(text: Geld.kurz(betrag, "EUR"), stufe: stufe, groesse: 15)
    }

    private func zeile(_ titel: String, _ stufe: Preisstufe, _ wert: Binding<Double>, schritt: Double) -> some View {
        HStack(spacing: 10) {
            Circle().fill(stufe.grund).frame(width: 22, height: 22).accessibilityHidden(true)
            // Ein leeres Feld ändert nichts, der alte Betrag bleibt.
            Geldfeld(titel: titel, wert: Binding<Double?>(get: { wert.wrappedValue }, set: { if let neu = $0 { wert.wrappedValue = neu } }))
            Stepper(titel, value: wert, in: 1...10_000, step: schritt).labelsHidden().fixedSize()
        }
    }
}
