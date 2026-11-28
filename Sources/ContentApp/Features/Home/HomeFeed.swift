import SwiftUI

/// Home as redesigned from the "redesigning Spotify" reel Abel picked
/// (27 Nov 2026), one piece per line of her voiceover:
///
///   "a warm greeting... with your filters right above it" -- `HomeGreetingTitle`
///     in the bar, `HomeChips` under it
///   "your favourites became big cover cards you can swipe" -- `HomeCover`
///   "play right beside the title, one tap and it starts" -- `FirstVideoCard`
///     and the Up next card
///   "keeps your songs together in one calm card" -- `HomeTrendingCard`
///   "the tab bar floats, with create always one tap away" -- the system's bar

// MARK: - Greeting

/// "Good morning, Ferox" on the left of the system's bar, Upgrade and the
/// photo on the right as before (Abel, 27 Nov 2026: smaller than the first
/// try, and those two native). Plain text, without a glass bubble.
struct HomeGreetingTitle: View {
    @Environment(AppSession.self) private var session

    static func greeting(name: String?) -> String {
        let time = switch Calendar.current.component(.hour, from: .now) {
        case 5..<12:  "Good morning"
        case 12..<18: "Good afternoon"
        default:      "Good evening"
        }
        guard let first = name?.split(separator: " ").first else { return time }
        return "\(time), \(first)"
    }

    var body: some View {
        Text(Self.greeting(name: session.displayName))
            .font(.system(size: 22, weight: .bold))
            .tracking(-0.3)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            // Room for Upgrade and the photo on the smallest phones.
            .frame(width: 196, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Filters

/// What the chips at the top show.
enum HomeFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case yours = "Yours"
    case templates = "Templates"
    case trending = "Trending"

    var id: String { rawValue }
    var showsYours: Bool { self == .all || self == .yours }
    var showsTemplates: Bool { self == .all || self == .templates }
    var showsTrending: Bool { self == .all || self == .trending }
}

struct HomeChips: View {
    @Binding var filter: HomeFilter
    /// "Yours" only once there is something of yours.
    let hasVideos: Bool

    private var shown: [HomeFilter] {
        HomeFilter.allCases.filter { $0 != .yours || hasVideos }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(shown) { item in
                    let on = filter == item
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { filter = item }
                    } label: {
                        Text(item.rawValue)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(on ? Color(uiColor: .systemBackground) : Color.primary)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(on ? Color.primary : Color.raised, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, Style.gutter)
        }
        .padding(.horizontal, -Style.gutter)
    }
}

// MARK: - Covers

enum HomeCoverSize {
    static let width: CGFloat = 140
    static let height: CGFloat = 196
    static let radius: CGFloat = 20
}

/// One big cover: the picture, a tag at the top left, the purple play at the
/// bottom right, the title and a short line under it.
struct HomeCover<Picture: View>: View {
    let title: String
    let subtitle: String
    var tag: AnyView?
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture()
                .frame(width: HomeCoverSize.width, height: HomeCoverSize.height)
                .clipped()
                .overlay(alignment: .topLeading) {
                    if let tag { tag.padding(9) }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Theme.accent, in: Circle())
                        .padding(9)
                }
                .clipShape(RoundedRectangle(cornerRadius: HomeCoverSize.radius, style: .continuous))
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.top, 8)
            Text(subtitle)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(width: HomeCoverSize.width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A small dark label on a cover: Ready, Posted, Template.
struct HomeCoverTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.black.opacity(0.6), in: Capsule())
    }
}

// MARK: - First video

/// Before anything is made: the first video, with Make right beside the title.
struct FirstVideoCard: View {
    @Environment(AppSession.self) private var session

    private var template: HomeTemplate? { HomeTemplate.all.first }

    var body: some View {
        Button {
            session.push(template?.route ?? .makeVideo(""))
        } label: {
            HStack(spacing: 14) {
                Group {
                    if let template { HomeTemplatePicture(template: template) } else { Color.track }
                }
                .frame(width: 58, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("YOUR FIRST VIDEO")
                        .font(.caption2.weight(.heavy))
                        .kerning(1.0)
                        .foregroundStyle(.secondary)
                    Text("Make your first scary story")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                    Text("Make")
                }
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(Theme.accent, in: Capsule())
                .fixedSize()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .raisedCard(radius: Style.bigCard)
            .contentShape(RoundedRectangle(cornerRadius: Style.bigCard, style: .continuous))
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel("Your first video: make your first scary story")
    }
}

// MARK: - Trending today

/// What is trending, as one calm card of rows, each with its picture the way
/// her Spotify rows have their covers (Abel, 27 Nov 2026: "we actually need
/// the image... that's required"). Hidden only when nothing has ever loaded.
struct HomeTrendingCard: View {
    @Environment(AppSession.self) private var session
    /// Nil while loading.
    let trends: [TrendCard]?
    let limit: Int

    var body: some View {
        if trends == nil || !(trends ?? []).isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HomeHeader(title: "Trending today", live: true, trailing: "See all") {
                    session.push(.chatOpening("What's trending right now for creators on TikTok and Reels? Pick the best one for me and write the post."))
                }
                rows
                    .padding(.top, 12)
            }
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            if let trends {
                let shown = Array(trends.prefix(limit).enumerated())
                ForEach(shown, id: \.element.id) { index, trend in
                    if index > 0 { Divider().padding(.leading, 84) }
                    Button {
                        session.push(.chatOpening("Make me a post on this trend: \(trend.title). \(trend.idea)"))
                    } label: {
                        TrendRow(trend: trend, rank: index + 1)
                    }
                    .buttonStyle(SoftPressStyle())
                }
            } else {
                ForEach(0..<3, id: \.self) { index in
                    if index > 0 { Divider().padding(.leading, 84) }
                    HStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.track)
                            .frame(width: 56, height: 56)
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.track)
                            .frame(height: 14)
                    }
                    .padding(14)
                    .breathing()
                }
            }
        }
        .raisedCard(radius: Style.bigCard)
    }
}

/// One trend: its picture, its name and why, and Make.
private struct TrendRow: View {
    let trend: TrendCard
    let rank: Int

    private static let backgrounds: [Color] = [
        Color(red: 0.106, green: 0.078, blue: 0.188),
        Color(red: 0.059, green: 0.133, blue: 0.188),
        Color(red: 0.169, green: 0.090, blue: 0.063),
    ]

    private var symbol: String {
        switch trend.kind.lowercased() {
        case "sound": "waveform"
        case "challenge": "flag.checkered"
        case "topic": "newspaper"
        default: "film.stack"
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            picture
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(trend.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(trend.why)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("Make")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(Color.track, in: Capsule())
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Number \(rank), \(trend.kind): \(trend.title). \(trend.why)")
        .accessibilityHint("Make this")
    }

    /// The trend's own picture once the server has made it; until then its
    /// colour and a symbol for its kind.
    private var picture: some View {
        ZStack {
            Self.backgrounds[(rank - 1) % Self.backgrounds.count]
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            if let url = trend.imageURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
            }
        }
    }
}
