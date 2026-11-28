import AVKit
import SwiftUI

/// Home, as redesigned on 27 Nov 2026 from a "redesigning Spotify" reel Abel
/// picked. Its order:
///
///   "Good evening, Abel", Upgrade and the photo on one line
///   one field to type into
///   "Pick up where you left off" -- what you made, as big covers
///   the next video, its button beside the title
///   what is trending, the templates, posting every day
///
/// It promotes and never warns (his call, 15 Sep 2026). What is wrong
/// reaches him as a badge on the You tab.
///
/// Every number here is read from the database. There is no sample data.
struct HomeView: View {
    @Environment(AppSession.self) private var session
    /// Every video made for this brand, newest first. Nil until loaded.
    @State private var loadedVideos: [BoardPost]?
    /// A video long-pressed for deletion, waiting for the confirm.
    @State private var deleting: BoardPost?
    /// A video tapped, opened to trim and take further.
    @State private var reviewing: BoardPost?
    /// The once-ever reminder to connect somewhere.
    @State private var nudging = false
    /// Planning a month, started from Home and finished on the plan screen.
    @State private var planning = false
    @State private var proposed: PlanProposal?
    /// Starting a series, and the plan it made, pushed once the sheet is gone.
    @State private var startingSeries = false
    @State private var series: PlanProposal?
    /// Connecting where it posts, as a sheet over Home.
    @State private var connecting = false
    /// The intro plays once, the first time Home opens (Netro, 19 Oct 2026).
    @AppStorage("home.intro.seen") private var introSeen = false

    private var videos: [BoardPost] { loadedVideos ?? [] }

    /// The next thing due that has not gone out yet.
    private var nextUp: PlannedPost? {
        session.planPosts
            .filter { ($0.scheduledFor ?? .distantPast) > .now }
            .min { ($0.scheduledFor ?? .distantFuture) < ($1.scheduledFor ?? .distantFuture) }
    }

    /// The next video to go out, shown first -- only once there is a generator,
    /// which is what the old bottom card also needed.
    private var heroNext: PlannedPost? { hasGenerator ? nextUp : nil }

    private var brandTimeZone: TimeZone {
        session.brand.flatMap { TimeZone(identifier: $0.timezone) } ?? .current
    }

    /// The generator that can make videos, if there is one.
    private var generator: ProviderConnection? {
        session.connectedProviders.first { $0.isHealthy && $0.capabilities.contains("video_generation") }
            ?? session.connectedProviders.first(where: \.isHealthy)
    }

    private var hasGenerator: Bool {
        generator != nil || session.generators.contains(where: \.isWorking)
    }

    private let pair = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]


    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The redesign Abel approved on 27 Nov 2026: a greeting, the
                // field, your own videos first as big covers, the next video
                // with its button beside the title, then what is trending.
                HomeGreeting(hasVideos: loadedVideos == nil || !videos.isEmpty || !session.uploads.isEmpty)
                    .padding(.top, 8)
                    .entrance(1)

                askField
                    .padding(.top, 16)
                    .entrance(1)

                keepCreating
                    .padding(.top, 16)
                    .entrance(1)

                if let next = heroNext {
                    NavigationLink { PlanView() } label: {
                        UpNextCard(post: next, timezone: brandTimeZone)
                    }
                    .buttonStyle(SoftPressStyle())
                    .padding(.top, 24)
                    .entrance(2)
                }

                HomeTrendingSection()
                    .padding(.top, 28)
                    .entrance(2)

                HomeHeader(title: "Start from a template")
                    .padding(.top, 30)

                HomeTemplateStrip()
                    .padding(.top, 12)
                    .entrance(2)

                // A running series stays a card; before one there is the row.
                Group {
                    if let plan = session.plan, plan.isSeries, !plan.isProposal {
                        NavigationLink { PlanView() } label: {
                            SeriesCard(title: plan.title, line: "Running. The next video is made and waits for your tap; the one after is written once it is out.", action: "Open")
                        }
                        .buttonStyle(SoftPressStyle())
                    } else {
                        // Abel, 5 Nov 2026: not "autopilot" or "turn on".
                        PostForMeRow { startingSeries = true }
                    }
                }
                .padding(.top, 30)
                .entrance(1)
            }
            .screenGutter()
            .padding(.bottom, 32)
        }
        .background(Color.canvas.ignoresSafeArea().dismissesKeyboardOnTap())
        // The greeting, Upgrade and the photo are one row the page draws
        // (`HomeGreeting`): the system's title truncated "Good afternoon,
        // Abel" beside Upgrade. So the bar steps aside on Home.
        .tabChrome(title: "Home", mode: .hidden)
        .task {
            await session.refreshConnectedProviders()
            await session.refreshConnectable()
            // A moment after the app is on screen, not over the top of it.
            try? await Task.sleep(for: .seconds(1.2))
            if SetupNudge.due(session) {
                SetupNudge.markShown()
                nudging = true
            }
        }
        .sheet(isPresented: $nudging) { SetupNudge() }
        .task(id: session.brand?.id) {
            loadedVideos = try? await session.videos()
            // Reads the table first and only pays the writer when there is
            // nothing standing, so opening Home is free after the first time.
            await session.refreshInspiration()
        }
        // An upload finishing means a new row on the board.
        .onChange(of: session.uploads.count) { _, _ in
            Task {
                loadedVideos = try? await session.videos()
                await session.refreshPosts()
            }
        }
        .refreshable {
            loadedVideos = try? await session.videos()
            await session.refreshConnections()
            await session.refreshPosts()
            await session.refreshPlan()
            await session.refreshHealth()
            await session.refreshConnectedProviders()
            await session.refreshConnectable()
            await session.refreshInspiration(force: true)
        }
        .sheet(isPresented: $planning, onDismiss: {
            // Pushed by value on the shell's stack, after the sheet is gone.
            if let proposed { session.push(.plan(proposed)) }
        }) {
            NewPlanSheet(brief: "") { proposed = $0 }
        }
        .fullScreenCover(item: $reviewing) { post in
            VideoReviewView(post: post)
        }
        .fullScreenCover(isPresented: Binding(get: { !introSeen }, set: { if !$0 { introSeen = true } })) {
            HomeIntroView { introSeen = true }
        }
        .sheet(isPresented: $connecting) { ConnectAccountsSheet() }
        .sheet(isPresented: $startingSeries, onDismiss: {
            // Pushed once the sheet is gone; a push during the dismissal is
            // dropped often enough to look like a dead button.
            if let series {
                self.series = nil
                session.push(.plan(series))
            }
        }) {
            SeriesFlowView { series = $0 }
        }
        .alert("Delete this video?", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("Cancel", role: .cancel) { deleting = nil }
            Button("Delete", role: .destructive) {
                guard let video = deleting else { return }
                deleting = nil
                Task {
                    // The copy on the phone goes with it: a video of a post
                    // that no longer exists is space nobody can reach.
                    if let media = video.media { session.forgetVideo(of: media) }
                    if await session.deletePost(video.id) {
                        loadedVideos?.removeAll { $0.id == video.id }
                    }
                }
            }
        } message: {
            Text("It’s removed from Postpilot. Anything already on TikTok stays there.")
        }
    }

    // MARK: - The field

    /// One field: describe a video, and the chat makes it (Abel, 23 Sep
    /// 2026: "let's make it something people make videos from").
    /// The way into making a video. A door, not a field.
    ///
    /// Abel, 25 Sep 2026: "when they click I want it to exactly redirect them
    /// to the next page." Typing on Home meant writing the whole request
    /// through a capsule with no room, on a screen with no reply -- so the tap
    /// opens the page that has both, with the cursor already in it.
    private var askField: some View {
        // Netro, 19 Oct 2026: it works well, so it keeps working the same way
        // -- one tap lands on the page with the cursor in the field -- but it
        // is now a card that says what it does, with the button that does it.
        // Abel, 10 Nov 2026 (approved mockup): one quiet pill -- a spark, the
        // words, and the purple arrow.
        Button { session.push(.makeVideo("")) } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Describe a video…")
                    .font(.system(size: 17))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 38, height: 38)
                    .background(Theme.accent, in: Circle())
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .frame(height: 54)
            .frame(maxWidth: .infinity)
            .background(Color.raised, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel("Create video")
        .accessibilityHint("Describe the video you want to make")
    }

    // MARK: - Keep creating

    @ViewBuilder
    private var keepCreating: some View {
        if loadedVideos == nil {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: Cover.radius, style: .continuous)
                            .fill(Color.track)
                            .frame(width: Cover.width, height: Cover.height)
                    }
                }
                .padding(.horizontal, Style.gutter)
            }
            .padding(.horizontal, -Style.gutter)
            .breathing()
        } else if videos.isEmpty && session.uploads.isEmpty {
            NavigationLink { StudioFlowView() } label: {
                HStack(spacing: 14) {
                    Image(systemName: "video.badge.plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 46, height: 46)
                        .background(Color.track, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Post your first video")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("Videos you make and post show up here.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(16)
                .raisedCard(radius: Style.rowCard)
            }
            .buttonStyle(SoftPressStyle())
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(session.uploads) { upload in
                        UploadCard(upload: upload)
                    }
                    ForEach(videos) { video in
                        Button { reviewing = video } label: {
                            RecentVideoCard(post: video)
                        }
                        .buttonStyle(SoftPressStyle())
                        .contextMenu {
                            Button {
                                session.push(.post(video.id))
                            } label: {
                                Label("Details", systemImage: "info.circle")
                            }
                            if video.stage != .publishing && video.stage != .verifying {
                                Button(role: .destructive) { deleting = video } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                // Lets the row run to the screen's edges while the gutter
                // stays on everything else.
                .padding(.horizontal, Style.gutter)
            }
            .padding(.horizontal, -Style.gutter)
        }
    }
}

// MARK: - Pieces

private struct SectionHeader: View {
    let title: String
    let chevron: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!chevron)
    }
}

/// Into the library: the three newest frames fanned, the count, one line.
private struct ManageLibraryCard: View {
    let posts: [BoardPost]

    private var waiting: Int { posts.filter { $0.stage == .readyForReview || $0.stage == .needsAttention }.count }

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                ForEach(Array(posts.prefix(3).enumerated().reversed()), id: \.element.id) { index, post in
                    PostThumb(media: post.media, stage: post.stage, width: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.raised, lineWidth: 2)
                        }
                        .rotationEffect(.degrees(Double(index - 1) * 8))
                        .offset(x: CGFloat(index - 1) * 14, y: CGFloat(abs(index - 1)) * 3)
                }
            }
            .frame(width: 92, height: 84)

            VStack(alignment: .leading, spacing: 3) {
                Text("Manage library")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(waiting > 0
                     ? (waiting == 1 ? "\(posts.count) videos · 1 waiting for you" : "\(posts.count) videos · \(waiting) waiting for you")
                     : (posts.count == 1 ? "1 video" : "\(posts.count) videos"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .raisedCard(radius: Style.rowCard)
        .contentShape(RoundedRectangle(cornerRadius: Style.rowCard, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A big cover in "Pick up where you left off" (the 27 Nov 2026 redesign):
/// the video's frame, where it is at the top right, its words over the bottom.
private enum Cover {
    static let width: CGFloat = 150
    static let height: CGFloat = width * 16 / 9
    static let radius: CGFloat = Style.bigCard
}

private struct CoverCard<Picture: View>: View {
    let title: String
    let chip: AnyView
    var playable = false
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            picture()
                .frame(width: Cover.width, height: Cover.height)
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)
            if playable {
                Image(systemName: "play.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.9), in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(12)
        }
        .frame(width: Cover.width, height: Cover.height)
        .overlay(alignment: .topTrailing) { chip.padding(8) }
        .clipShape(RoundedRectangle(cornerRadius: Cover.radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Cover.radius, style: .continuous))
    }
}

/// One made video in the row.
private struct RecentVideoCard: View {
    let post: BoardPost

    var body: some View {
        CoverCard(
            title: post.hook.isEmpty ? "Untitled" : post.hook,
            chip: AnyView(
                StageChip(stage: post.stage, compact: true)
                    .background(.regularMaterial, in: Capsule())
            ),
            playable: post.media != nil
        ) {
            PostThumb(media: post.media, stage: post.stage, width: Cover.width)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(post.stage.title): \(post.hook)")
    }
}

/// A video on its way up from this phone.
private struct UploadCard: View {
    let upload: AppSession.LocalUpload

    var body: some View {
        CoverCard(
            title: upload.caption.isEmpty ? "New video" : upload.caption,
            chip: AnyView(
                Text("Uploading")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
            )
        ) {
            if let poster = upload.poster {
                Image(uiImage: poster).resizable().scaledToFill()
            } else {
                Color.track
            }
        }
        .breathing()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Uploading: \(upload.caption)")
    }
}


/// A series, as the black card at the top: the words on the left, the
/// picture (asset `home-series`) bleeding off the right, the one line of
/// action with an arrow. Fresha's "Send a special gift card", in ink.
/// The card that starts a series, in the canvas's look (row 2, "POSTING"): a
/// label, the promise, two sample videos fanned at the side, and Start posting.
/// The whole card opens Start a series.
private struct PostingCard: View {
    private static let samples = ["facts", "scary"].compactMap {
        URL(string: "https://dosszkllkassvyprkhrg.supabase.co/storage/v1/object/public/samples/formats/\($0).mp4")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("POSTING")
                        .font(.caption.weight(.bold))
                        .kerning(0.8)
                        .foregroundStyle(Theme.accent)
                    Text("Let Postpilot post for you every day")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("A new video in your format each day. You see it before it goes out.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    if Self.samples.count > 1 {
                        SampleLoopVideo(url: Self.samples[1])
                            .frame(width: 66, height: 118)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .rotationEffect(.degrees(-8))
                            .offset(x: -16, y: 6)
                            .opacity(0.85)
                    }
                    if let first = Self.samples.first {
                        SampleLoopVideo(url: first)
                            .frame(width: 72, height: 128)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .rotationEffect(.degrees(5))
                            .offset(x: 12)
                    }
                }
                .frame(width: 96, height: 136)
                .allowsHitTesting(false)
            }

            Text("Start posting")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Capsule().fill(Theme.accent))
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: Style.bigCard, style: .continuous)
                .fill(Theme.surface)
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(Theme.accent.opacity(0.22))
                        .frame(width: 220, height: 220)
                        .blur(radius: 46)
                        .offset(x: 60, y: -70)
                }
                .clipShape(RoundedRectangle(cornerRadius: Style.bigCard, style: .continuous))
        }
        .contentShape(RoundedRectangle(cornerRadius: Style.bigCard, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Posting. Let Postpilot post for you every day. Start posting.")
    }
}

private struct SeriesCard: View {
    let title: String
    let line: String
    let action: String

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(action)
                    Image(systemName: "arrow.right")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.top, 4)
            }
            .padding(.leading, 20)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)

            Group {
                if let image = UIImage(named: "home-series") {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "rectangle.stack.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.25))
                }
            }
            .frame(width: 150)
            .frame(maxHeight: .infinity)
            .clipped()
        }
        .frame(height: 164)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: Style.bigCard, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Style.bigCard, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(line)")
    }
}

/// The next post in the plan, made to be looked at: the day on a tile, the
/// theme and the time on one line, the hook as the headline, and underneath
/// where the post has got to.
private struct UpNextCard: View {
    let post: PlannedPost
    let timezone: TimeZone

    private var day: (weekday: String, number: String) {
        guard let date = post.scheduledFor else { return ("TBD", "?") }
        let style = Date.FormatStyle(timeZone: timezone)
        return (
            date.formatted(style.weekday(.abbreviated)).uppercased(),
            date.formatted(style.day())
        )
    }

    private var time: String? {
        post.scheduledFor?.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timezone))
    }

    /// Where the post is, in a person's words.
    private var standing: (symbol: String, text: String) {
        switch post.status {
        case .planned:       ("lightbulb", "Idea in place. Postpilot writes it next")
        case .scripted:      ("text.alignleft", "Written, the video comes next")
        case .sourcing:      ("wand.and.stars", "Being made now")
        case .needsApproval: ("hand.raised", "Ready for your approval")
        case .scheduled:     ("clock", "Approved and scheduled")
        case .posted:        ("checkmark.circle.fill", "Posted")
        case .failed:        ("arrow.counterclockwise", "Needs another try")
        }
    }

    /// What the button beside the title says: Review when it waits for you.
    private var action: (symbol: String?, title: String) {
        post.status == .needsApproval ? ("checkmark", "Review") : (nil, "Open")
    }

    /// One row, the button beside the title (the 27 Nov 2026 redesign, from
    /// her "play right beside the title"): the day, the time and the hook,
    /// then the purple pill. The whole card is the tap.
    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(day.weekday)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(day.number)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .frame(width: 58, height: 62)
            .background(Color.track, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(time.map { "UP NEXT · \($0)" } ?? "UP NEXT")
                    .font(.caption2.weight(.heavy))
                    .kerning(1.0)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(post.hook.isEmpty ? "A post from your plan" : post.hook)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 5) {
                if let symbol = action.symbol {
                    Image(systemName: symbol)
                }
                Text(action.title)
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(Theme.accent, in: Capsule())
            .fixedSize()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raisedCard(radius: Style.bigCard)
        .contentShape(RoundedRectangle(cornerRadius: Style.bigCard, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Up next, \(day.weekday) \(day.number)\(time.map { " at \($0)" } ?? ""): \(post.hook). \(standing.text)")
        .accessibilityHint(action.title)
    }
}

/// The offer when nothing is scheduled and the generator is in place: a
/// month of posts. A white card, the calendar, two lines, the one button.
private struct PlanMonthCard: View {
    let hasPlan: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "calendar")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 46, height: 46)
                    .background(Color.track, in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(hasPlan ? "Plan the next month" : "Plan a month")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(hasPlan
                         ? "Your month is done. Write the next one."
                         : "A month of posts from one sentence. You approve each one.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(action: action) {
                PrimaryButtonLabel(title: "Start", systemImage: "arrow.right")
            }
            .primaryButtonStyle()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raisedCard(radius: Style.bigCard)
    }
}
