import SwiftUI
import VoxCore

extension EnvironmentValues {
    @Entry var staticResult = false
}

/// Both sizes reserve the same space while a site's icon loads.
struct ResultBadge: View {
    let line: ResultLine
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.staticResult) private var staticResult
    @State private var appeared = false
    @State private var artwork: NSImage?
    private static let images = NSCache<NSURL, NSImage>()

    private var size: CGFloat { compact ? 22 : 26 }
    private var symbol: String {
        if line.isFailure { return "exclamationmark" }
        return line.media?.resultSymbol ?? (line.kind == .media ? "magnifyingglass" : line.kind.icon)
    }

    var body: some View {
        ZStack {
            if let image = line.icon ?? artwork ?? line.site.flatMap({ Self.images.object(forKey: $0.iconURL as NSURL) }) {
                Image(nsImage: image).resizable().scaledToFit()
                    .padding(line.site == nil ? 0 : 2)
                    .background(line.site == nil ? Color.clear : .white)
                    .clipShape(.rect(cornerRadius: size * 0.23))
            } else {
                Image(systemName: symbol).font(.system(size: compact ? 10 : 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: compact ? 20 : 26, height: compact ? 20 : 26)
                    .background(line.isFailure ? Color.pillError : line.kind.pillColor, in: .circle)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .keyframeAnimator(initialValue: CGFloat(1), trigger: appeared) { [reduceMotion, shift, staticResult] content, value in
            let progress = staticResult ? 1 : value
            let remaining = reduceMotion ? 0 : 1 - progress
            content
                .scaleEffect(x: 1 - remaining * (line.media == .pause ? 0.65 : 0.35),
                             y: 1 - remaining * (line.media == .pause ? 0 : 0.35))
                .offset(x: shift.width * remaining, y: shift.height * remaining)
                .opacity(Double(min(1, progress * 1.6)))
        } keyframes: { _ in
            MoveKeyframe(0)
            SpringKeyframe(1, duration: reduceMotion ? 0.2 : 0.34, spring: .bouncy)
        }
        .onAppear { appeared = true }
        .task(id: line.site?.iconURL) {
            artwork = nil
            guard !staticResult, let site = line.site, line.icon == nil, Self.images.object(forKey: site.iconURL as NSURL) == nil,
                  let cg = await SiteIcon.load(site), !Task.isCancelled else { return }
            let image = NSImage(cgImage: cg, size: .zero)
            Self.images.setObject(image, forKey: site.iconURL as NSURL)
            withAnimation(.easeOut(duration: 0.16)) { artwork = image }
        }
    }

    private var shift: CGSize {
        if line.isFailure { return .init(width: 5, height: 0) }
        switch line.media {
        case .next, .resume: return .init(width: -7, height: 0)
        case .previous: return .init(width: 7, height: 0)
        case .pause: return .zero
        case nil: break
        }
        switch line.kind {
        case .later, .dictation: return .init(width: 0, height: -5)
        case .site, .web: return .init(width: -3, height: 3)
        default: return .init(width: 0, height: 5)
        }
    }
}
