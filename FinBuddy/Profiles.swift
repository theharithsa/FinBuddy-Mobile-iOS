import SwiftUI

private func profileColor(_ key: String) -> Color {
    switch key {
    case "ocean": .blue
    case "forest": .green
    case "lavender": .purple
    case "marigold": .orange
    case "indigo": .indigo
    case "clay": .brown
    case "jade": .teal
    case "slate": .gray
    case "monochrome": ink
    default: .pink
    }
}

private extension ProfileInvitation {
    var detail: String {
        let labels = tools.compactMap { SharedProfile.toolNames[$0] }
        return role.capitalized + " · " + labels.joined(separator:", ")
    }
}

// Scroll-based sections avoid nested collection updates during a navigation push.
private struct ProfilePage<Content:View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) { content() }
                .padding(20)
        }
        .frame(maxWidth:.infinity)
        .background(Color(uiColor:.systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
    }
}

private struct PanelTitle: View {
    let title: String
    var body: some View { Text(title) }
}

private struct ProfilePanel<Content:View, Header:View, Footer:View>: View {
    let content: Content
    let heading: Header
    let footnote: Footer

    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header = { EmptyView() },
         @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.content = content()
        heading = header()
        footnote = footer()
    }

    init(_ name: String, @ViewBuilder content: () -> Content) where Header == PanelTitle, Footer == EmptyView {
        self.init(content:content,header:{ PanelTitle(title:name) })
    }

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            heading.font(.subheadline.weight(.semibold)).foregroundStyle(subtle).padding(.horizontal,14)
            VStack(alignment:.leading,spacing:10) { content }
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(.vertical,12).padding(.horizontal,16)
                .background(paper,in:.rect(cornerRadius:20))
            footnote.font(.footnote).foregroundStyle(subtle).padding(.horizontal,14)
        }
    }
}

private enum ProfileDestination: Hashable { case create, invite }

struct CloudProfiles: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var confirm = false
    @State private var problem: String?
    private var activeID: String? { store.account?.profileID }
    private var directory: ProfileDirectory { store.directory }

    var body: some View {
        NavigationStack {
            ProfilePage {
                accountHeader
                profileList
                inviteLink
                invitations
                archives
                actions
            }
            .navigationDestination(for:ProfileDestination.self) { destination in
                switch destination {
                case .create: AddProfile().sensitivePresentation()
                case .invite: ShareProfile().sensitivePresentation()
                }
            }
            .navigationTitle("Profiles").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("Close",systemImage:"xmark") { dismiss() }.disabled(store.busy)
                }
                ToolbarItem(placement:.primaryAction) {
                    Button("Reload profiles",systemImage:"arrow.clockwise") {
                        Monitoring.tap("Reload profiles")
                        Task { await store.refreshProfiles() }
                    }.disabled(store.checkingProfiles || store.busy)
                }
            }
            .task { await store.refreshProfiles() }
            .confirmationDialog("Sign out of FinBuddy?",isPresented:$confirm,titleVisibility:.visible) {
                Button("Continue",role:.destructive) { store.leave() }.controlID("confirmLeave")
            }
            .alert("Couldn’t open profile", isPresented:Binding(get:{ problem != nil },set:{ if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: { Text(problem ?? "") }
        }
        .disabled(store.busy)
        .overlay {
            if store.changingProfile {
                LaunchView(message:"Opening profile…").transition(.opacity)
            }
        }
        .animation(reduce ? nil : .easeInOut(duration:0.2),value:store.changingProfile)
        .sensitivePresentation()
    }

    @ViewBuilder private var accountHeader: some View {
        ProfilePanel {
            HStack(spacing:14) {
                Portrait(side:54)
                VStack(alignment:.leading,spacing:3) {
                    Text(store.identity?.displayName ?? "Google account")
                        .font(.title3.bold()).privacySensitive()
                    Text("Synced with Google").font(.subheadline).foregroundStyle(subtle)
                }
            }.padding(.vertical,4).sensitivePresentation()
        }
    }

    @ViewBuilder private var profileList: some View {
        ProfilePanel {
            choice(nil, index:0)
            ForEach(Array(directory.profiles.enumerated()),id:\.element.id) { i, profile in
                Divider().padding(.leading,50)
                choice(profile,index:i+1)
            }
            if directory.hasRoom {
                Divider()
                NavigationLink(value:ProfileDestination.create) {
                    HStack {
                        Label("Add profile",systemImage:"plus.circle")
                        Spacer()
                        Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(subtle)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.controlID("addProfile")
            }
        } header: {
            HStack {
                Text("Switch profile")
                Spacer()
                if store.checkingProfiles { ProgressView().controlSize(.small) }
                else if store.directoryProblem == nil {
                    Text("\(directory.profiles.count+1) of \(ProfileDirectory.limit)")
                }
            }
        } footer: {
            if let error = store.directoryProblem {
                VStack(alignment:.leading) {
                    Text(error)
                    Button("Retry") { Task { await store.refreshProfiles() } }.controlID("retryProfiles")
                }
            } else if !directory.hasRoom {
                Text("All five slots are in use. Archive a profile on the web to make room.")
            } else if directory.profiles.isEmpty && !store.checkingProfiles {
                Text("Create a household or business profile, or accept an invitation to share one.")
            }
        }
    }

    @ViewBuilder private var inviteLink: some View {
        if activeID != nil && store.book.role == "owner" {
            ProfilePanel {
                NavigationLink(value:ProfileDestination.invite) {
                    HStack {
                        Label("Invite someone",systemImage:"person.badge.plus")
                        Spacer()
                        Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(subtle)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.controlID("inviteProfile")
            } footer: { Text("Choose which tools to share in the current profile.") }
        }
    }

    @ViewBuilder private var invitations: some View {
        ProfilePanel("Invitations") {
            if directory.invitations.isEmpty && store.directoryProblem == nil {
                Text(store.checkingProfiles ? "Checking invitations…" : "No pending invitations")
                    .foregroundStyle(subtle)
            }
            ForEach(directory.invitations) { invite in
                VStack(alignment:.leading,spacing:6) {
                    Text(invite.name).font(.headline)
                    Text(invite.detail)
                        .font(.subheadline).foregroundStyle(subtle)
                    Button("Accept invitation") { perform { try await store.applyProfile(.accept(invite)) } }
                        .buttonStyle(.bordered).disabled(!directory.hasRoom).controlID("acceptProfile")
                }.padding(.vertical,4).sensitivePresentation()
            }
        }
    }

    @ViewBuilder private var archives: some View {
        if !directory.archived.isEmpty {
            ProfilePanel("Archived") {
                ForEach(directory.archived) { profile in
                    VStack(alignment:.leading,spacing:6) {
                        Text(profile.name).font(.headline)
                        Button("Restore privately") { perform { try await store.applyProfile(.restore(profile)) } }
                            .disabled(!directory.hasRoom)
                    }.sensitivePresentation()
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        ProfilePanel {
            Button { store.sheet = nil; Task { await store.refresh(userInitiated:true) } } label: {
                Label("Refresh records",systemImage:"arrow.clockwise").frame(minHeight:44)
            }
            Link(destination:URL(string:"https://myfinbuddy.app/app")!) {
                Label("Manage members on the web",systemImage:"arrow.up.right.square").frame(minHeight:44)
            }
            Button("Sign out",role:.destructive) { confirm = true }.frame(minHeight:44).controlID("leave")
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() }
            catch {
                problem = error.localizedDescription
                await store.refreshProfiles()
            }
        }
    }

    private func choice(_ profile: SharedProfile?, index: Int) -> some View {
        let selected = activeID == profile?.id
        let tone = profile.map { profileColor($0.color) } ?? accent
        let symbol = profile == nil ? "person.fill" : profile?.kind == "Business" ? "briefcase.fill" : "house.fill"
        return Button {
            if selected { dismiss() }
            else { perform { try await store.switchProfile(profile?.id) } }
        } label: {
            HStack(spacing:12) {
                Image(systemName:symbol).font(.body).foregroundStyle(tone)
                    .frame(width:39,height:39).background(tone.opacity(0.12),in:.circle)
                VStack(alignment:.leading,spacing:3) {
                    Text(profile?.name ?? "Personal").font(.headline).foregroundStyle(ink).privacySensitive()
                    if let profile {
                        Text(profile.kind+" · "+profile.role.capitalized).font(.subheadline).foregroundStyle(subtle)
                    } else {
                        Text("Only you").font(.subheadline).foregroundStyle(subtle)
                    }
                }
                Spacer(minLength:0)
                if selected { Image(systemName:"checkmark.circle.fill").font(.title3).foregroundStyle(accent) }
            }
            .padding(.vertical,3).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        .controlID("profileChoice\(index)").sensitivePresentation()
    }
}

private struct AddProfile: View {
    @Environment(Store.self) private var store
    @State private var id = UUID().uuidString.lowercased()
    @State private var name = ""
    @State private var kind = "Household"
    @State private var color = "rose"
    @State private var problem: String?
    @FocusState private var writing: Bool
    private var clean: String { name.trimmingCharacters(in:.whitespacesAndNewlines) }

    var body: some View {
        ProfilePage {
            ProfilePanel {
                TextField("Profile name",text:$name).textInputAutocapitalization(.words).autocorrectionDisabled().focused($writing)
                    .submitLabel(.done).controlID("profileName").privacySensitive().frame(minHeight:44)
                Picker("Type",selection:$kind) {
                    Text("Household").tag("Household")
                    Text("Business").tag("Business")
                }.pickerStyle(.segmented)
            } footer: {
                Text(clean.utf16.count > 60 ? "Use up to 60 characters." : "Each profile has its own finances. You can invite people after you create it.")
            }
            ProfilePanel("Profile colour") {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),spacing:12) {
                    ForEach(SharedProfile.colors,id:\.self) { value in
                        Button { color = value } label: {
                            Circle().fill(profileColor(value)).frame(width:34,height:34)
                                .overlay {
                                    if value == color {
                                        Image(systemName:"checkmark").font(.footnote.bold()).foregroundStyle(paper)
                                            .padding(4).background(ink,in:.circle)
                                    }
                                }.frame(minHeight:44)
                        }
                        .buttonStyle(.plain).accessibilityLabel(value.capitalized)
                        .accessibilityAddTraits(value == color ? .isSelected : [])
                    }
                }
            }
            if let problem { Text(problem).foregroundStyle(.secondary) }
            Button {
                writing = false
                Task {
                    do { try await store.applyProfile(.create(id:id,name:clean,kind:kind,color:color)) }
                    catch { problem = error.localizedDescription }
                }
            } label: { Primary(title:"Create profile",symbol:"plus") }
            .buttonStyle(.plain).controlID("createProfile").disabled(store.busy || clean.isEmpty || clean.utf16.count > 60)
        }
        .navigationTitle("Add profile").navigationBarTitleDisplayMode(.inline)
        .onAppear { Monitoring.tap("Open profile creation") }
    }
}

private struct ShareProfile: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var role = "viewer"
    @State private var tools = Set<String>()
    @State private var problem: String?
    @State private var invited = false
    @State private var confirm = false
    @FocusState private var writing: Bool
    private var valid: Bool {
        let parts = email.split(separator:"@",omittingEmptySubsequences:false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !email.contains(" ") && email.count <= 254
    }
    var body: some View {
        ProfilePage {
            ProfilePanel {
                Text(store.book.profileName).font(.headline).privacySensitive()
                TextField("Google account email",text:$email)
                    .textInputAutocapitalization(.never).keyboardType(.emailAddress)
                    .autocorrectionDisabled().focused($writing).privacySensitive().controlID("inviteEmail").frame(minHeight:44)
                Picker("Access",selection:$role) {
                    Text("Viewer").tag("viewer")
                    Text("Editor").tag("editor")
                }.pickerStyle(.segmented)
            } footer: {
                Text(role == "viewer" ? "Viewers can read the tools you select." : "Editors can change records in the tools you select.")
            }
            ProfilePanel("Tools to share") {
                ForEach(SharedProfile.toolNames.keys.sorted(),id:\.self) { key in
                    Toggle(SharedProfile.toolNames[key] ?? key,isOn:Binding(
                        get:{ tools.contains(key) },set:{ if $0 { tools.insert(key) } else { tools.remove(key) } }
                    ))
                }
            }
            ProfilePanel {
                if let problem { Text(problem).foregroundStyle(.secondary) }
                Button("Create invitation") { writing = false; confirm = true }.frame(minHeight:44)
                    .disabled(store.busy || !valid || tools.isEmpty)
            } footer: {
                Text("They can accept in Profiles with their verified account within seven days.")
            }
        }.navigationTitle("Invite someone").navigationBarTitleDisplayMode(.inline)
        .onAppear { Monitoring.tap("Open profile invitation") }
        .confirmationDialog("Share the selected tools with this account?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Invite as "+role) {
                Task {
                    do {
                        try await store.invite(email,role:role,tools:tools.sorted())
                        invited = true
                    } catch { problem = error.localizedDescription }
                }
            }
        }
        .alert("Invitation created",isPresented:$invited) { Button("Done") { dismiss() } }
    }
}
