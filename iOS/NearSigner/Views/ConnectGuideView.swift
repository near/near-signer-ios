import SwiftUI

/// Plain-language steps for connecting a computer, with the command-line details tucked away.
struct ConnectGuideView: View {
    /// Ledger Mode's switch, shown with its step; nil where the guide can't change it.
    var ledgerMode: Binding<Bool>?
    @Environment(\.dismiss) private var dismiss
    @State private var showIntro = false

    private let cliExample = """
        near tokens alice.near send-near bob.near '1 NEAR' \\
          network-config mainnet sign-with-ledger \\
          --seed-phrase-hd-path "44'/397'/0'/0'/1'" bluetooth send
        """

    var body: some View {
        NavigationStack {
            List {
                Section {
                    GuideStep(number: 1, title: "Choose NEAR Signer on your computer",
                              text: "On a NEAR website, click Connect Wallet and pick NEAR Signer. It shows the request as a code that keeps changing.")
                    GuideStep(number: 2, title: "Tap Scan Code",
                              text: "Point this phone at the code until it reaches 100%. Check the request, then approve with \(SecureKeyVault.biometryName).")
                    GuideStep(number: 3, title: "Show the answer back",
                              text: "Turn this phone around to face the computer's camera. If the camera doesn't work, type the letters under the code instead.")
                    Button {
                        showIntro = true
                    } label: {
                        Label("Show the walkthrough", systemImage: "play.circle")
                    }
                } header: {
                    Text("Connect a Computer")
                } footer: {
                    Text("The camera only takes pictures in, so the computer can't reach anything on this phone.")
                }

                Section {
                    GuideStep(number: 1, title: "Turn on Ledger Mode",
                              text: ledgerMode == nil
                                  ? "It's in Settings › Connection. Your computer can find this phone over Bluetooth while the app is on screen."
                                  : "Use the switch below, or Settings › Connection. Your computer can find this phone over Bluetooth while the app is on screen.")
                    if let ledgerMode {
                        Toggle(isOn: ledgerMode) {
                            Label("Ledger Mode", systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }
                    GuideStep(number: 2, title: "On your computer, choose Ledger",
                              text: "Use Chrome or Edge, click Connect Wallet and pick Ledger. NEAR Signer works as a Ledger, so you don't need a real one.")
                    GuideStep(number: 3, title: "Choose \"NEAR Signer\"",
                              text: "It appears in the list of Bluetooth devices. If you're asked to pair, check that the code matches on both screens.")
                    // Details most people never need, one tap away.
                    DisclosureGroup("More than one account") {
                        Text("Account 1 is what apps use by default. To use another account, enter its number where the app asks for a Ledger account or path. Account N uses the path 44'/397'/0'/0'/N'.")
                            .font(.subheadline)
                    }
                    DisclosureGroup("Browsers") {
                        Text("Safari and Firefox can't use Bluetooth. On Linux, Chrome needs Web Bluetooth turned on in chrome://flags.")
                            .font(.subheadline)
                    }
                } header: {
                    Text("Apps That Only Offer Ledger")
                } footer: {
                    Text("Only for apps that don't list NEAR Signer.")
                }

                Section {
                    DisclosureGroup("near-cli-rs") {
                        Text("near-cli-rs 0.25 or newer supports Bluetooth Ledgers. Choose sign-with-ledger, then bluetooth.")
                            .font(.subheadline)
                        Text(cliExample)
                            .font(.caption.monospaced())
                            .valueMenu(cliExample, title: "near-cli-rs example")
                        Text(ValueMenuHint.text)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Command Line")
                }

                #if targetEnvironment(simulator)
                Section {
                    Text("The Simulator has no Bluetooth. Send requests from the Mac instead:")
                        .font(.subheadline)
                    Text("near-signer-host --tcp 127.0.0.1:9999 pubkey")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                } header: {
                    Text("Simulator")
                }
                #endif
            }
            .sheet(isPresented: $showIntro) { ConnectIntroView() }
            .navigationTitle("How to connect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    CloseButton { dismiss() }
                }
            }
        }
    }
}

private struct GuideStep: View {
    let number: Int
    let title: String
    let text: String
    /// The size of `.body` and of the number's circle, which grow with the text size setting.
    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var circle: CGFloat = RowColumns.symbol

    var body: some View {
        HStack(alignment: .firstLineCenter, spacing: RowColumns.spacing) {
            StepNumber(number: number)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .firstLineCenter(fontSize: fontSize)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .rowSeparator(after: circle)
    }
}
