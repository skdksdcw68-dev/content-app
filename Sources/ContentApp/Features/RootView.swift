import SwiftUI

/// The shell.
///
/// This is Apple's TabView, not a hand-drawn bar. The previous version was
/// custom because a detached Profile is something TabView cannot do -- and the
/// moment it shipped, it read as hand-made, which is exactly what a custom bar
/// always reads as. Detaching Profile was not worth that.
///
/// On iOS 26 the system bar floats over the content, blurs what is behind it,
/// and shrinks out of the way as you scroll down. All of that is free here and
/// impossible to reproduce convincingly by hand, which is the whole argument.
struct RootView: View {
    /// Named rather than positional, the way email-app does it. A selection
    /// binding is what lets anything outside the bar move between tabs -- an
    /// onboarding step finishing, a notification, a card on Home.
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = AppTab.launchValue
    /// Light unless the person chose otherwise (Remi's default). Read here, at
    /// the root, so the choice reaches every screen -- sheets included -- at once.
    @State private var appearance = AppAppearance.current
    /// The launch splash, gone for the rest of the run once it has lifted.
    @State private var splashDone = false

    var body: some View {
        @Bindable var session = session

        Group {
            switch session.state {
            case .starting:
                // The splash on top draws the logo; underneath is just the page.
                Color(uiColor: .systemBackground).ignoresSafeArea()
            case .failed(let reason):
                StartupFailedView(reason: reason) {
                    Task { await session.start() }
                }
            case .ready:
                // First run comes before the app, and only once. The step is
                // read from UserDefaults before any query resolves, so nobody
                // sees the tabs flash past on the way to the welcome screen.
                if session.onboarding == .done {
                    // ONE stack, around the tabs, not one inside each.
                    //
                    // Telegram is the reference (Abel, 22 Sep 2026): a page
                    // opens OVER the tab bar, and when you drag it back the
                    // screen underneath is still wearing its bar. With a stack
                    // inside each tab, the bar belonged to the pushed page's
                    // own hierarchy and the only thing SwiftUI could do with
                    // it was switch it off -- it vanished on the push and
                    // popped back before the swipe had finished, which is what
                    // he saw. Here the pushed page is pushed on top of the
                    // whole TabView, bar included, so nothing has to hide
                    // anything: the bar simply stays on the screen it belongs
                    // to and slides with it, at UIKit's own parallax, under
                    // UIKit's own shadow.
                    //
                    // Two things that stack cannot see from inside a tab, so
                    // they are done out here: where a tab root can go by value
                    // (`AppRoute`) and what each tab wants in the bar
                    // (`TabChrome`). Build 72 lost both -- the chat stopped
                    // opening and the Upgrade button vanished -- because they
                    // were declared inside the tabs.
                    NavigationStack(path: $session.path) {
                        tabs
                            .navigationDestination(for: AppRoute.self) { route in
                                switch route {
                                case .chat(let id):         ChatView(threadId: id)
                                case .generation(let id):   ChatView(threadId: id, opensAsGeneration: true)
                                case .chatCreating:         ChatView(startsInCreate: true)
                                case .chatOpening(let text): ChatView(opening: text)
                                case .makeVideo(let text):  ChatView(opening: text, makingVideo: true)
                                case .plan(let proposal):   PlanView(notice: proposal)
                                case .post(let id):         PostDetailView(postID: id)
                                case .library:              LibraryView()
                                case .generated:            GeneratedLibraryView()
                                case .inspiration:          InspirationView()
                                case .recentlyDeleted:      RecentlyDeletedView()
                                }
                            }
                            .backgroundPreferenceValue(TabChromeKey.self) { chrome in
                                TabShellChrome(chrome: chrome[tab] ?? TabChrome())
                            }
                    }
                } else {
                    OnboardingFlowView()
                }
            }
        }
        .animation(.snappy(duration: 0.3), value: session.onboarding == .done)
        .tint(Theme.accent)
        // Dragging any list puts the keyboard away. This one is safe: it is a
        // scroll behaviour, not a gesture recogniser, so it competes with
        // nothing.
        //
        // 🔴 There was a `.simultaneousGesture(TapGesture())` here to close the
        // keyboard on a tap anywhere. It made the app unusable (Abel, 23 Sep
        // 2026: "you cannot click the settings, the chats and anything, only
        // few works and others doesnt even responds"). "Simultaneous" does not
        // mean "passive": the recogniser still joins gesture arbitration for
        // every touch in the app, and against a List row, a NavigationLink, a
        // toolbar button or the tab bar it sometimes wins -- so a tap that
        // should have opened a page only dismissed a keyboard that was not up.
        // Tap-to-dismiss belongs on the screens that actually have a field,
        // behind their content, where it cannot take a control's touch. See
        // `dismissesKeyboardOnBackgroundTap()`.
        .scrollDismissesKeyboard(.interactively)
        .preferredColorScheme(appearance.colorScheme)
        // Every switch in the app is the system's own, in the system's green.
        // The drawn one read as "black and not native" (Abel, 22 Sep 2026).
        .toggleStyle(SwitchToggleStyle(tint: Color(uiColor: .systemGreen)))
        .onReceive(NotificationCenter.default.publisher(for: .appearanceChanged)) { _ in
            appearance = AppAppearance.current
        }
        // A Pro limit anywhere opens Autocast Pro; the message that came with
        // it is the paywall's reason, not a second alert. A sheet with its own
        // title bar and an X, the way Drobe presents its Pro screen.
        .sheet(isPresented: $session.showingPaywall, onDismiss: { session.lastError = nil }) {
            PaywallView()
        }
        .sheet(isPresented: $session.showingSettings) {
            SettingsSheet()
        }
        // The splash lifts as soon as the session is ready, once per launch.
        .overlay {
            if !splashDone {
                LaunchSplash(ready: session.state != .starting) { splashDone = true }
                    .transition(.identity)
            }
        }
        // Signing out or in starts the session over: the splash plays again
        // instead of a blank page while the account loads.
        // Not while signing out: that splash is already over everything, in its
        // own window, and opens into the welcome by itself.
        .onChange(of: session.state) { _, state in
            if state == .starting && !SignOutCover.isShowing { splashDone = false }
        }
        .task { await session.listenForTransactions() }
        // Back from the background: read the accounts again, so a change made
        // while the app was away is on screen without a pull to refresh.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await session.refreshOnForeground() } }
        }
        .alert(
            "That did not work",
            isPresented: Binding(
                // An empty message is a cancelled request, not a failure.
                get: { !(session.lastError ?? "").isEmpty && !session.showingPaywall && !Self.demoRun },
                set: { if !$0 { session.lastError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { session.lastError = nil }
        } message: {
            Text(session.lastError ?? "")
        }
    }

    private var tabs: some View {
        // Filled symbols and a selection binding, matching email-app. The
        // outlined variants read as lighter than the bar they sit in, which is
        // why every Apple app uses the filled ones here.
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView().environment(\.chromeTab, .home)
            }

            // The one tab that hides the bar it lives in.
            //
            // Not a preference. The composer is pinned to the bottom of the
            // screen by UIKit, through the keyboard's own frame -- it does not
            // know the tab bar exists and cannot be told, because the whole
            // reason it is done that way is that SwiftUI's layout was too slow
            // to keep up with the keyboard. Two things owning the bottom edge
            // means the send button sits behind the bar.
            //
            // A conversation is a place you are *in* rather than a section you
            // are browsing, which is why it takes the full screen and hides the
            // bar. But the TAB is not a conversation -- it used to open
            // straight into whichever chat was in memory, so there was no way
            // back to an earlier one and no obvious way to start a fresh one.
            //
            // So the tab is the list, where the bar belongs because browsing is
            // browsing, and a conversation is pushed over it -- over the bar
            // too, since the stack is outside the tabs.
            Tab("Chat", systemImage: "sparkles", value: AppTab.chat) {
                ChatListView().environment(\.chromeTab, .chat)
            }

            // Analytics took Library's place (Abel, 15 Sep 2026). The full post
            // list is still one tap away, at the bottom of Analytics.
            Tab("Analytics", systemImage: "chart.bar.fill", value: AppTab.analytics) {
                AnalyticsView().environment(\.chromeTab, .analytics)
            }

            // Explore took the You tab's place (Abel, 3 Nov 2026). The person's
            // own page is Settings, a sheet from the round photo at the top
            // right; the warnings' red dot is on that photo.
            Tab("Explore", systemImage: "safari.fill", value: AppTab.explore) {
                ExploreView().environment(\.chromeTab, .explore)
            }

            // The detached one, sitting in its own circle beside the bar.
            //
            // `.search` is the only role iOS 26 detaches, and it is the reason
            // the previous version of this app hand-built a tab bar and then
            // read as hand-built. This gets the same shape from the system: the
            // pill keeps four tabs, the plus floats to its right, and all the
            // Liquid Glass behaviour comes free.
            //
            // Semantically it is the search slot, which is a stretch. It takes
            // a custom icon and shows whatever content it is given rather than
            // forcing a search field, so the stretch is in the name and not in
            // the behaviour. If a future iOS insists on a search field here,
            // the fallback is `.tabViewBottomAccessory` with a Create pill --
            // a different shape, same job, still native.
            Tab("Create", systemImage: "plus", value: AppTab.create, role: .search) {
                CreateView().environment(\.chromeTab, .create)
            }
        }
        // 🔴 `.tabBarMinimizeBehavior(.onScrollDown)` was here, and it is gone
        // because Abel hated it -- correctly. It is a genuinely good iOS 26
        // behaviour for a reading app, where the content is the point and the
        // chrome is in the way. This is a control centre: the bar is how you
        // move between the four things the product does, and a bar that
        // disappears while you scroll a status page makes you scroll back up
        // to reach it. Free from the system is not a reason to take it.
    }
}

/// The selected tab's title and bar items, drawn on the shell where the
/// stack around the tabs can see them. Sits behind the tabs, draws nothing.
private struct TabShellChrome: View {
    let chrome: TabChrome

    var body: some View {
        Color.clear
            .navigationTitle(chrome.title)
            .toolbarTitleDisplayMode(chrome.mode.system)
            // Home draws its own header row (Photoroom's shape), so the
            // system bar steps aside there and comes back on the other tabs.
            .toolbar(chrome.mode == .hidden ? .hidden : .visible, for: .navigationBar)
            // No "wall" behind the bar on Home: the items float, the heading
            // is the page's own and scrolls away (Abel, 23 Sep 2026: "make
            // sure it doesn't have a background wall").
            .toolbarBackground(chrome.mode == .bare ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                if let leading = chrome.leading {
                    ToolbarItem(placement: .topBarLeading) { leading }
                        .sharedBackgroundVisibility(chrome.plainLeading ? .hidden : .automatic)
                }
                if let trailing = chrome.trailing {
                    ToolbarItem(placement: .topBarTrailing) { trailing }
                }
            }
    }
}

/// Says what went wrong and offers the only useful action, rather than leaving
/// a spinner turning forever.
private struct StartupFailedView: View {
    let reason: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)

            Text("Could not reach Postpilot AI")
                .font(.headline)

            Text(reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button("Try again", action: retry)
                .buttonStyle(RemiFilledButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas.ignoresSafeArea())
    }
}

extension RootView {
    /// A screenshot run signs in to the demo account, whose TikTok link is a
    /// stand-in: errors about it are not drawn over the pictures. Debug only.
    static var demoRun: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "demoEmail") != nil
        #else
        return false
        #endif
    }
}
