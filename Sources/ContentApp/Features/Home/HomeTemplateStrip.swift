import SwiftUI

/// The proven formats Home offers, each one tap away from a chat already
/// asking for that kind of video (Abel, 7 Nov 2026: "more like template
/// previews"). Same starting prompts as the Explore tab, so both doors do the
/// same thing. Since 27 Nov 2026 they are big covers in the row under the
/// field, after your own videos (her "favourites became big cover cards").
struct HomeTemplate: Identifiable {
    let id: String
    /// The format's slug in `ContentTemplate`, for its built-in sample video.
    let slug: String
    let title: String
    /// The short line under the cover.
    let subtitle: String
    let caption: String
    let colors: [Color]
    let route: AppRoute
    /// A symbol in place of the words (Photo to video).
    var symbol: String?

    static let all: [HomeTemplate] = [
        HomeTemplate(
            id: "scary", slug: "scary", title: "Scary story", subtitle: "Voice and pictures", caption: "SHE HEARD IT AGAIN",
            colors: [Color(red: 0.08, green: 0.07, blue: 0.10), Color(red: 0.22, green: 0.12, blue: 0.30)],
            route: .makeVideo("a scary story video")
        ),
        HomeTemplate(
            id: "motivation", slug: "motivation", title: "Motivation reel", subtitle: "Quotes that hit", caption: "NOBODY SAW THE FIRST 20 TRIES",
            colors: [Color(red: 0.09, green: 0.15, blue: 0.29), Color(red: 0.16, green: 0.35, blue: 0.60)],
            route: .makeVideo("a motivational video")
        ),
        HomeTemplate(
            id: "animate", slug: "animate", title: "Photo to video", subtitle: "Bring one picture", caption: "",
            colors: [Color(red: 0.23, green: 0.17, blue: 0.14), Color(red: 0.40, green: 0.30, blue: 0.24)],
            route: .chatOpening("Turn a picture of mine into a short video"), symbol: "play.fill"
        ),
        HomeTemplate(
            id: "thumbnail", slug: "thumbnail", title: "YouTube thumbnail", subtitle: "Clicks, not guesses", caption: "I TRIED IT FOR 30 DAYS",
            colors: [Color(red: 0.54, green: 0.16, blue: 0.08), Color(red: 0.91, green: 0.27, blue: 0.17)],
            route: .chatOpening("Make a YouTube thumbnail")
        ),
    ]
}

/// A template's picture: its real sample playing muted, or its colours with
/// a symbol or its words.
struct HomeTemplatePicture: View {
    let template: HomeTemplate

    var body: some View {
        let video = ContentTemplate.builtInPreview(for: template.slug)
        ZStack {
            LinearGradient(colors: template.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            if let video {
                SampleLoopVideo(url: video)
                    .allowsHitTesting(false)
            } else if let symbol = template.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 34))
                    .foregroundStyle(.white)
            } else {
                Text(template.caption)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
        }
    }
}
