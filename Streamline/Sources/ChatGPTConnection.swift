import SwiftUI
#if os(iOS)
import SafariServices
#else
import AppKit
#endif

struct ChatGPTBrowser: Identifiable { let id=UUID(); let url:URL }

@MainActor final class ChatGPTConnection:ObservableObject {
    static let shared=ChatGPTConnection()
    @Published private(set) var profiles:[BBPlanProfile]=[]
    @Published private(set) var models:[BBPlanModel]=[]
    @Published private(set) var working=false
    @Published private(set) var status="Connect ChatGPT to For You."
    @Published private(set) var failure:BBPlanFailure?
    @Published var browser:ChatGPTBrowser?
    @Published var welcome=false
    @Published var enabled:Bool {didSet {UserDefaults.standard.set(enabled,forKey:"blackbox.chatgpt.enabled")}}
    @Published var model:String {didSet {UserDefaults.standard.set(model,forKey:"blackbox.chatgpt.model")}}
    private(set) var selectedID:String
    private let auth:BBChatGPTAuth
    private var receiver:BBPlanCallback?
    private var task:Task<Void,Never>?
    private var generation=UUID()
    private var enabledIDs=Set<String>()
    var connected:Bool {enabledIDs.contains(selectedID)}
    var usesPlan:Bool {enabled && connected}
    var email:String {profiles.first {$0.id==selectedID}?.email ?? "ChatGPT account"}
    init() {
        let defaults=UserDefaults.standard
        enabled=defaults.bool(forKey:"blackbox.chatgpt.enabled")
        model=defaults.string(forKey:"blackbox.chatgpt.model") ?? ""
        selectedID=defaults.string(forKey:"blackbox.chatgpt.selected") ?? ""
        let directory=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("ChatGPT",isDirectory:true)
        auth=BBChatGPTAuth(lockDirectory:directory)
        Task {await restore()}
    }
    func restore() async {
        do {
            let snapshot=try await auth.snapshot()
            profiles=snapshot.profiles;enabledIDs=snapshot.enabledIDs
            failure=snapshot.blocked[selectedID]
            if let failure {status=failure.localizedDescription}
            else if connected {status="Connected · ChatGPT plan"}
        } catch {status="ChatGPT’s protected storage is unavailable. Unlock the device and try again."}
    }
    private func hostID() throws ->String {try BBPlanKeychainVault().hostID()}
    func signIn() {
        guard !working else {return}
        generation=UUID();let stamp=generation
        working=true;failure=nil;status="Opening ChatGPT sign-in…"
        let callback=BBPlanCallback();receiver=callback
        task=Task {
            do {
                await auth.cancelPendingChanges()
                let url=try await callback.start()
                try Task.checkCancellation()
                let returning=profiles.first {$0.id==selectedID}
                let attempt=try BBOAuthAttempt(callback:url,hostID:hostID(),returning:returning)
                let authorization=try await auth.authorizationURL(attempt,requestConsent:returning != nil && !connected)
                guard generation==stamp else {return}
                callback.acceptsCallback={url in
                    let items=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
                    let states=items.filter {$0.name=="state"}
                    return states.count==1 && BBOAuthAttempt.equal(states.first?.value ?? "",attempt.state)
                }
                callback.onCallback={ [weak connection=self] result in
                    guard let self=connection,self.generation==stamp else {return}
                    self.browser=nil
                    self.task=Task {await self.finish(attempt,result:result,stamp:stamp)}
                }
                browser=ChatGPTBrowser(url:authorization)
                status="Finish signing in with ChatGPT."
            } catch {if generation==stamp {show(error);working=false;receiver?.cancel();receiver=nil}}
        }
    }
    private func finish(_ attempt:BBOAuthAttempt,result:Result<URL,Error>,stamp:UUID) async {
        defer {if generation==stamp {receiver?.cancel();receiver=nil;working=false}}
        do {
            let profile=try await auth.finish(attempt,callback:result.get())
            guard generation==stamp else {return}
            selectedID=profile.id;UserDefaults.standard.set(profile.id,forKey:"blackbox.chatgpt.selected")
            await restore()
            guard connected else {status="Signed in. ChatGPT plan permission wasn’t granted. Continue with ChatGPT to enable it.";return}
            models=try await auth.models(profileID:selectedID)
            try Task.checkCancellation();guard generation==stamp else {return}
            chooseModel();enabled=true;failure=nil;status="Connected · Ready for For You"
            let key="blackbox.chatgpt.welcomed."+profile.id
            if !UserDefaults.standard.bool(forKey:key) {welcome=true;UserDefaults.standard.set(true,forKey:key)}
        } catch {if generation==stamp {show(error)}}
    }
    func cancelSignIn() {
        generation=UUID();task?.cancel();receiver?.cancel();receiver=nil;browser=nil;working=false
        status=connected ? "Connected · ChatGPT plan" : "Sign-in cancelled."
        Task {await auth.cancelPendingChanges()}
    }
    private func chooseModel() {
        if !models.contains(where:{$0.slug==model}) {model=(models.first(where:{$0.slug.contains("luna")}) ?? models.first)?.slug ?? ""}
    }
    func refreshModels() async {
        guard !working,connected else {return};working=true;defer {working=false}
        do {try await auth.resumeAfterReview(profileID:selectedID);models=try await auth.models(profileID:selectedID);chooseModel();failure=nil;status=models.isEmpty ? "No eligible models are available for this account." : "Connected · Ready for For You"}
        catch {show(error)}
    }
    func disconnect() async {
        guard !working,!selectedID.isEmpty else {return}
        enabled=false;working=true;defer {working=false}
        do {
            let revoked=try await auth.signOut(profileID:selectedID)
            models=[];await restore();failure=nil
            status=revoked ? "Disconnected. For You uses local recommendations." : "Disconnected on this device. Remove BlackBox in ChatGPT Settings to confirm remote revocation."
        } catch {show(error)}
    }
    private func show(_ error:Error) {
        if error is CancellationError {status="Sign-in cancelled.";return}
        failure=(error as? BBPlanFailure) ?? BBPlanFailure(.network)
        status=failure!.localizedDescription
    }
    func interpret(_ input:String,previous:WatchIntent,turns:[RecommendationTurn],taste:TasteSnapshot) async throws -> ChatGPTWatchReply {
        guard usesPlan else {throw BBPlanFailure(.consent)}
        let account=selectedID
        if models.isEmpty {models=try await auth.models(profileID:account);chooseModel()}
        guard !model.isEmpty else {throw BBPlanFailure(.unsupported)}
        let payload=try ChatGPTWatchReply.context(input:input,previous:previous,turns:turns,taste:taste)
        let provider=BBChatGPTProvider(auth:auth,profileID:account,model:model,availableModels:models,selectedTextConsent:enabled)
        do {
            let output=try await provider.complete(BBPlanRequest(trustedInstructions:ChatGPTWatchReply.instructions,input:payload))
            try Task.checkCancellation()
            guard usesPlan,selectedID==account else {throw CancellationError()}
            return try ChatGPTWatchReply.decode(output,input:input,previous:previous)
        } catch {if !(error is CancellationError) {show(error)};throw error}
    }
}

struct ChatGPTSettingsView:View {
    @ObservedObject private var connection=ChatGPTConnection.shared
    var body:some View {
        Form {
            Section {
                Text("Better conversations. Better picks.").font(.title3.bold())
                Text("Use your ChatGPT plan to understand what you’re in the mood for and find relevant movies and shows.").foregroundStyle(.secondary)
                if connection.connected {
                    Label(connection.email,systemImage:"checkmark.circle.fill")
                    Toggle("Use ChatGPT for For You",isOn:$connection.enabled)
                }
                Button {connection.signIn()} label: {
                    Text(connection.working ? "Connecting…" : "Continue with ChatGPT").font(.headline).frame(maxWidth:.infinity,minHeight:48).foregroundStyle(.black).background(.white,in:Capsule())
                }.buttonStyle(.plain).disabled(connection.working).accessibilityIdentifier("chatgpt.signin")
                if connection.working {Button("Cancel sign-in") {connection.cancelSignIn()}}
                Text(connection.status).font(.footnote).foregroundStyle(.secondary)
            } footer: {
                Text("When enabled, your For You messages, recent conversation and rated titles are sent to OpenAI. Your streaming credentials are never included. This does not read your ChatGPT history. Local recommendations remain available.")
            }
            if connection.connected {
                Section("Model") {
                    if !connection.models.isEmpty {Picker("ChatGPT model",selection:$connection.model) {ForEach(connection.models) {Text($0.displayName).tag($0.slug)}}}
                    Button("Refresh available models") {Task {await connection.refreshModels()}}.disabled(connection.working)
                }
            }
            Section {
                Link("Manage usage",destination:URL(string:"https://chatgpt.com/settings/usage")!)
                if connection.connected {Button("Disconnect ChatGPT",role:.destructive) {Task {await connection.disconnect()}}.disabled(connection.working)}
            } footer: {Text("Eligible requests use your ChatGPT plan and its limits. BlackBox does not switch to separately billed API usage.")}
        }.navigationTitle("ChatGPT")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .task {await connection.restore();if connection.connected {await connection.refreshModels()}}
        #if os(iOS)
            .sheet(item:$connection.browser) {page in SafariLogin(url:page.url) {connection.cancelSignIn()}.ignoresSafeArea().interactiveDismissDisabled()}
        #else
            .onChange(of:connection.browser?.id) {_,id in if id != nil,let url=connection.browser?.url {NSWorkspace.shared.open(url)}}
        #endif
            .alert("You’re using your ChatGPT plan",isPresented:$connection.welcome) {Button("Got it",role:.cancel) {}} message: {Text("Eligible For You requests use your ChatGPT plan. You can manage app usage and access in ChatGPT Settings.")}
    }
}
