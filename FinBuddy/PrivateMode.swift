import SwiftUI
import FirebaseCore

// Only account sign-in and session restoration need Firebase.
@MainActor enum AppServices {
    static var firebaseActive: Bool { !(FirebaseApp.allApps?.isEmpty ?? true) }
    static func activate() {
        if !firebaseActive {
            FirebaseApp.configure()
            FirebaseApp.app()?.isDataCollectionDefaultEnabled = false
        }
    }
}

struct PrivateModeSection: View {
    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: Route.privateOptions) {
                HStack(spacing: 10) {
                    Image(systemName: store.privateMode ? "lock.fill" : "lock.open")
                        .frame(width: 24)
                    Text("Private Mode").foregroundStyle(ink)
                    Spacer()
                    Text(store.privateMode ? "On" : "Off")
                        .foregroundStyle(store.privateMode ? accent : subtle)
                    Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(subtle)
                }.frame(minHeight: 50).contentShape(Rectangle())
            }.padding(.horizontal,16).background(paper, in:.rect(cornerRadius:18))
            .controlID("privateMode")
            .accessibilityLabel("Private Mode")
            .accessibilityValue(store.privateMode ? "On" : "Off")
            .disabled(store.busy || Monitoring.shared.applying)
            Text(store.privateMode
                 ? "Your records are encrypted on this iPhone. Account sync is off."
                 : "Track finances offline in a separate ledger. No account needed.")
                .font(.footnote).foregroundStyle(subtle).padding(.horizontal,14)
        }
    }
}

struct PrivateModeDetails: View {
    @Environment(Store.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 37, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 86, height: 86).background(panel, in: .circle)
                    VStack(spacing: 8) {
                        Text(store.privateMode ? "Private Mode is on" : "Private Mode")
                            .font(.largeTitle.bold()).tracking(-0.9)
                        Text("Your money, only on this iPhone.")
                            .font(.headline).foregroundStyle(subtle)
                    }.multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 24) {
                        detail("wifi.slash", "Works offline", "Record income, expenses and bills, scan receipts and plan savings without an account.")
                        detail("iphone", "Stored on this iPhone", "Your private ledger is encrypted. It never syncs with your account. Deleting FinBuddy removes these records.")
                        detail("eye.slash", "Masked activity", "Your reporting and masked replay settings still apply. Usage events exclude financial details. Your app switcher preview stays hidden.")
                    }.padding(.vertical, 10)
                    Text(store.privateMode
                         ? "Leaving takes you back to the welcome screen. Your private ledger will still be here when you return."
                         : (store.mode == .sample ? "Opening your private ledger ends this sample session." : "Your Google account stays separate. Sign in again to return to it."))
                        .font(.footnote).foregroundStyle(subtle).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 25).padding(.vertical, 16)
            }
            Group {
                if store.busy {
                    ProgressView("Preparing your private ledger…").frame(maxWidth: .infinity, minHeight: 60)
                } else {
                    Button {
                        if store.privateMode { store.leave() }
                        else { Task { await store.enter(.device) } }
                    } label: {
                        Label(store.privateMode ? "Leave Private Mode" : "Open Private Mode",
                              systemImage: store.privateMode ? "rectangle.portrait.and.arrow.right" : "lock.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.glassProminent).tint(Theme.current.button)
                    .controlSize(.large).controlID("confirmPrivateMode")
                }
            }.padding(.horizontal, 22).padding(.vertical, 10)
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(store.busy)
        .background(paper.ignoresSafeArea())
        .sensitivePresentation()
    }

    private func detail(_ icon: String, _ title: String, _ caption: String) -> some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: icon).font(.title3.weight(.medium)).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(caption).font(.subheadline).foregroundStyle(subtle).fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }
}
