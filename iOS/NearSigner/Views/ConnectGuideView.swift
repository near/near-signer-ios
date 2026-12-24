import SwiftUI

/// How to connect a computer, on one screen: three pictures with a few words each, to be taken in
/// at a glance. Shown after the first wallet is added, and from the home screen and Settings. What
/// most people never need (Ledger Mode, the command line) is behind a link of its own.
struct ConnectGuideView: View {
    let ledgerMode: Binding<Bool>
    /// Right after the first wallet: the way out reads "Not Now" instead of a close button.
    var isFirstRun = false
    @Environment(\.dismiss) private var dismiss
    @State private var practices = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        ConnectStep(number: 1, title: "Pick NEAR Signer",
                                    text: "On the website, click Connect Wallet.") {
                            PickScene()
                        }
                        ConnectStep(number: 2, title: "Scan and approve",
                                    text: "Tap Scan Code and point this phone at the screen.") {
                            ScanScene()
                        }
                        ConnectStep(number: 3, title: "Show your code back",
                                    text: "Turn this phone to the computer's camera.") {
                            AnswerScene()
                        }
                    }
                    VStack(spacing: 0) {
                        GuideLink(title: "Connect a different account") { AnotherAccountGuideView() }
                        Divider()
                            .padding(.leading, 16)
                        GuideLink(title: "The website only offers Ledger") { LedgerGuideView(ledgerMode: ledgerMode) }
                        Divider()
                            .padding(.leading, 16)
                        GuideLink(title: "Use the command line") { CommandLineGuideView() }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("How to connect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if isFirstRun {
                        Button("Not Now") { dismiss() }
                    } else {
                        CloseButton { dismiss() }
                    }
                }
            }
            .bottomActionBar {
                Button {
                    practices = true
                } label: {
                    Text("Try a Practice Request")
                        .frame(maxWidth: .infinity)
                }
                .mainActionButton()
                .padding()
            }
            .navigationDestination(isPresented: $practices) {
                PracticeView { dismiss() }
            }
        }
    }
}

/// One step: its picture, and what to do in a few words. At the largest text sizes the picture goes
/// above the words.
private struct ConnectStep<Scene: View>: View {
    let number: Int
    let title: String
    let text: String
    @ViewBuilder let scene: Scene
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        layout {
            scene
                .frame(width: 128, height: 88)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(number). \(title)")
                    .font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct GuideLink<Destination: View>: View {
    let title: String
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink(destination: destination) {
            HStack {
                Text(title)
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Pictures

/// The website's wallet list on the computer, with NEAR Signer picked out.
private struct PickScene: View {
    var body: some View {
        MiniLaptop(width: 104) {
            VStack(spacing: 5) {
                line
                HStack(spacing: 5) {
                    AppMark(size: 14)
                    Capsule()
                        .fill(Palette.onAccent)
                        .frame(height: 4)
                }
                .padding(4)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                line
            }
            .padding(.horizontal, 12)
        }
    }

    private var line: some View {
        Capsule()
            .fill(Color(uiColor: .systemFill))
            .frame(height: 5)
            .padding(.horizontal, 4)
    }
}

/// The computer's code goes to the phone.
private struct ScanScene: View {
    var body: some View {
        HStack(spacing: 6) {
            MiniLaptop(width: 66) { MiniCode(size: 24) }
            MiniArrow()
            MiniPhone {
                ZStack {
                    Palette.scanPanel
                    ScanReticle.Corners(arm: 7, radius: 4)
                        .stroke(Palette.onScanPanel, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 24, height: 24)
                }
            }
        }
    }
}

/// The phone's code goes to the computer's camera.
private struct AnswerScene: View {
    var body: some View {
        HStack(spacing: 6) {
            MiniPhone { MiniCode(size: 21) }
            MiniArrow()
            MiniLaptop(width: 66, cameraIsOn: true) {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.accentColor)
            }
        }
    }
}

private struct MiniArrow: View {
    var body: some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color.accentColor)
    }
}

private struct MiniCode: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "qrcode")
            .font(.system(size: size))
            .foregroundStyle(.black)
            .padding(2)
            .background(.white, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

private struct MiniLaptop<Content: View>: View {
    let width: CGFloat
    var cameraIsOn = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 2) {
            content
                .frame(width: width - 10, height: (width - 10) * 0.7)
                .background(Color(uiColor: .tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.secondary, lineWidth: 2)
                }
                .overlay(alignment: .top) {
                    if cameraIsOn {
                        // The computer's camera: what the phone's screen has to face.
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 9, height: 9)
                            .offset(y: -4)
                    }
                }
            Capsule()
                .fill(Color.secondary)
                .frame(width: width, height: 4)
        }
    }
}

private struct MiniPhone<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: 38, height: 70)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary, lineWidth: 2)
            }
    }
}

// MARK: - Another account, Ledger and the command line

/// The computer names the account, so this is where to do it.
private struct AnotherAccountGuideView: View {
    var body: some View {
        List {
            Section {
                GuideStep(number: 1, title: "Disconnect", text: "If the website is already connected, disconnect it there first.")
                GuideStep(number: 2, title: "Set the account number",
                          text: "Click Connect Wallet and pick NEAR Signer. For Account 3, set Account number to 3.")
                GuideStep(number: 3, title: "Scan and check", text: "Your phone names the account before you share it.")
            } header: {
                Text("On the website")
            } footer: {
                Text("Choose Quantum-safe or Classic there too: each kind has its own Account 1, 2, 3. If you see no account number, open Advanced and end the derivation path with it: 44'/397'/0'/0'/3'.")
            }
        }
        .navigationTitle("Different Account")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// For apps that don't list NEAR Signer: the switch and what to pick on the computer.
private struct LedgerGuideView: View {
    let ledgerMode: Binding<Bool>

    var body: some View {
        List {
            Section {
                Toggle(isOn: ledgerMode) {
                    Label("Ledger Mode", systemImage: "antenna.radiowaves.left.and.right")
                }
            } footer: {
                Text("NEAR Signer works as a Ledger over Bluetooth while the app is on screen. You don't need a real one.")
            }
            Section("Then, on your computer") {
                GuideStep(number: 1, title: "Pick Ledger", text: "In Chrome or Edge, click Connect Wallet.")
                GuideStep(number: 2, title: "Choose \"NEAR Signer\"",
                          text: "It's in the list of Bluetooth devices. If you're asked to pair, check that the code matches on both screens.")
            }
            Section {
                DisclosureGroup("More than one account") {
                    Text("Account 1 is what apps use by default. To use another account, enter its number where the app asks for a Ledger account or path. Account N uses the path 44'/397'/0'/0'/N'.")
                        .font(.subheadline)
                }
                DisclosureGroup("Browsers") {
                    Text("Safari and Firefox can't use Bluetooth. On Linux, Chrome needs Web Bluetooth turned on in chrome://flags.")
                        .font(.subheadline)
                }
            }
        }
        .navigationTitle("Ledger Mode")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CommandLineGuideView: View {
    private let cliExample = """
        near tokens alice.near send-near bob.near '1 NEAR' \\
          network-config mainnet sign-with-ledger \\
          --seed-phrase-hd-path "44'/397'/0'/0'/1'" bluetooth send
        """

    var body: some View {
        List {
            Section {
                Text("near-cli-rs 0.25 or newer supports Bluetooth Ledgers. Turn on Ledger Mode, then choose sign-with-ledger and bluetooth.")
                    .font(.subheadline)
                Text(cliExample)
                    .font(.caption.monospaced())
                    .valueMenu(cliExample, title: "near-cli-rs example")
            } header: {
                Text("near-cli-rs")
            } footer: {
                Text(ValueMenuHint.text)
            }

            #if targetEnvironment(simulator)
            Section("Simulator") {
                Text("The Simulator has no Bluetooth. Send requests from the Mac instead:")
                    .font(.subheadline)
                Text("near-signer-host --tcp 127.0.0.1:9999 pubkey")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            #endif
        }
        .navigationTitle("Command Line")
        .navigationBarTitleDisplayMode(.inline)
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
