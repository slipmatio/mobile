#if os(iOS)
import SwiftUI

/// A list of any number of songs and artists.
///
/// `List` makes and measures the views of each row that comes on screen, which is too slow for fast scrolling. This table
/// reuses its cells and knows the heights of all songs.
struct SongTable: UIViewControllerRepresentable {
    enum Row {
        case song(Song)
        case artist(SongArtist)
        case letter(String)
        /// Sets its own height. No other row has the same ID.
        case view(id: String, AnyView)
    }

    @Environment(RequestRoom.self) private var room
    @Environment(RequestNavigation.self) private var navigation
    /// Stands for the rows, because comparing thousands of them takes time: the table reads them again if it changes.
    let id: AnyHashable
    let count: Int
    let row: (Int) -> Row
    /// The space for an index at the edge.
    var trailing: CGFloat = 12
    /// The first row is behind the bar, and not below it.
    var startsBehindBar = false
    /// A new value moves the list to its start.
    var startTrigger: String?
    var scroller: SongTableScroller?
    /// Gets the distance from the visible top to the end of the first row, each time that the list moves.
    var onScroll: (CGFloat) -> Void = { _ in }

    func makeUIViewController(context: Context) -> SongTableController {
        SongTableController(self, context.environment, room, navigation)
    }

    func updateUIViewController(_ controller: SongTableController, context: Context) {
        controller.update(self, context.environment)
    }
}

/// Moves a `SongTable` from a view beside it.
@MainActor final class SongTableScroller {
    fileprivate weak var table: UITableView?

    func scroll(to row: Int) {
        table?.scrollToRow(at: IndexPath(row: row, section: 0), at: .top, animated: false)
    }
}

final class SongTableController: UITableViewController {
    fileprivate let room: RequestRoom
    private let navigation: RequestNavigation
    private var content: SongTable
    private var environment: EnvironmentValues
    fileprivate var canRequest = false
    /// The cells of the SwiftUI rows, which keep the state of their views while they are off screen.
    private var hosts: [String: HostCell] = [:]
    /// Of the SwiftUI rows, so that the list keeps its place when it reads its rows again.
    private var heights: [String: CGFloat] = [:]
    private var loadingCovers: Set<URL> = []
    private var failedCovers: Set<URL> = []
    private var willLoadCovers = false
    private var lastOffset: CGFloat = 0
    private var movesUp = false

    init(_ content: SongTable, _ environment: EnvironmentValues, _ room: RequestRoom, _ navigation: RequestNavigation) {
        self.content = content
        self.environment = environment
        self.room = room
        self.navigation = navigation
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.keyboardDismissMode = .onDrag
        tableView.showsVerticalScrollIndicator = content.scroller == nil
        tableView.register(SongCell.self, forCellReuseIdentifier: SongCell.name)
        tableView.register(LetterCell.self, forCellReuseIdentifier: LetterCell.name)
        if content.startsBehindBar { tableView.contentInsetAdjustmentBehavior = .never }
        if #available(iOS 26, *) {
            tableView.topEdgeEffect.style = .soft
            tableView.topEdgeEffect.isHidden = content.startsBehindBar
        }
        content.scroller?.table = tableView
        followRequests()
    }

    func update(_ content: SongTable, _ environment: EnvironmentValues) {
        let old = self.content
        self.content = content
        self.environment = environment
        content.scroller?.table = tableView
        if content.id != old.id {
            tableView.reloadData()
        } else {
            for path in tableView.indexPathsForVisibleRows ?? [] {
                if case .view(let id, let view) = content.row(path.row) { _ = host(id, view) }
            }
        }
        if content.startTrigger != old.startTrigger {
            tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        guard content.startsBehindBar else { return }
        tableView.contentInset.bottom = view.safeAreaInsets.bottom
    }

    /// Updates only the cells whose song has changed, because each vote of a listener comes here.
    private func followRequests() {
        withObservationTracking {
            canRequest = room.canRequest
            _ = room.openRequests
        } onChange: { [weak self] in
            // The change comes after this call.
            Task { @MainActor in
                self?.followRequests()
                self?.updateStates()
            }
        }
    }

    private func updateStates() {
        for case let cell as SongCell in tableView.visibleCells { cell.updateState(in: self) }
    }

    // MARK: Rows

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { content.count }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let row = content.row(path.row)
        switch row {
        case .song, .artist:
            let cell = tableView.dequeueReusableCell(withIdentifier: SongCell.name, for: path) as! SongCell
            if case .song(let song) = row { cell.show(song, trailing: content.trailing) }
            if case .artist(let artist) = row { cell.show(artist, trailing: content.trailing) }
            cell.updateState(in: self)
            // A cover that failed gets another try each time that its row comes back.
            if let url = cell.coverURL { failedCovers.remove(url) }
            return cell
        case .letter(let letter):
            let cell = tableView.dequeueReusableCell(withIdentifier: LetterCell.name, for: path) as! LetterCell
            cell.label.text = letter
            return cell
        case .view(let id, let view):
            return host(id, view)
        }
    }

    private func host(_ id: String, _ view: AnyView) -> UITableViewCell {
        let cell = hosts[id] ?? HostCell(in: self)
        hosts[id] = cell
        cell.show(view.environment(\.self, environment))
        return cell
    }

    /// Not `UIHostingConfiguration`, which moves the view away from the bars that the row scrolls under.
    fileprivate func makeHost() -> UIHostingController<AnyView> {
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        addChild(host)
        host.didMove(toParent: self)
        return host
    }

    override func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
        switch content.row(path.row) {
        case .song, .artist: SongCell.height
        case .letter: LetterCell.height
        case .view: UITableView.automaticDimension
        }
    }

    override func tableView(_ tableView: UITableView, estimatedHeightForRowAt path: IndexPath) -> CGFloat {
        switch content.row(path.row) {
        case .song, .artist: SongCell.height
        case .letter: LetterCell.height
        case .view(let id, _): heights[id] ?? 300
        }
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt path: IndexPath) {
        loadCoversSoon()
    }

    override func tableView(
        _ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt path: IndexPath
    ) {
        if let id = hosts.first(where: { $0.value === cell })?.key { heights[id] = cell.bounds.height }
    }

    override func tableView(_ tableView: UITableView, shouldHighlightRowAt path: IndexPath) -> Bool {
        tableView.cellForRow(at: path) is SongCell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: false)
        switch content.row(path.row) {
        case .song(let song): navigation.open(song)
        case .artist(let artist): navigation.open(.artist(artist))
        case .letter, .view: break
        }
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y
        if offset != lastOffset { movesUp = offset < lastOffset }
        lastOffset = offset
        guard content.count > 0 else { return }
        let end = tableView.rectForRow(at: IndexPath(row: 0, section: 0)).maxY
        content.onScroll(end - offset - scrollView.adjustedContentInset.top)
    }

    // MARK: Covers

    /// Once for all rows that come on screen together.
    private func loadCoversSoon() {
        guard !willLoadCovers else { return }
        willLoadCovers = true
        Task {
            willLoadCovers = false
            loadCovers()
        }
    }

    /// First for the rows on screen, then for the next rows. Each call starts at the current place, so a fast scroll skips
    /// the covers that it has passed.
    private func loadCovers() {
        guard let visible = tableView.indexPathsForVisibleRows, let first = visible.first?.row, let last = visible.last?.row,
              last < content.count
        else { return }
        let next = movesUp
            ? Array((max(0, first - 40)..<first).reversed()) : Array((last + 1)..<max(last + 1, min(content.count, last + 41)))
        for row in Array(first...last) + next {
            guard loadingCovers.count < 12 else { return }
            guard let url = coverURL(of: row), !failedCovers.contains(url), !SongCell.hasCover(url),
                  loadingCovers.insert(url).inserted
            else { continue }
            Task {
                await RemotePhoto.prepare(url, maxPixels: Artwork.Size.row.pixels)
                loadingCovers.remove(url)
                if !SongCell.hasCover(url) { failedCovers.insert(url) }
                for case let cell as SongCell in tableView.visibleCells where cell.coverURL == url {
                    cell.showCover(hasFailed: failedCovers.contains(url))
                }
                loadCoversSoon()
            }
        }
    }

    private func coverURL(of row: Int) -> URL? {
        switch content.row(row) {
        case .song(let song): song.artwork?.url(.row)
        case .artist(let artist): artist.artwork?.url(.row)
        case .letter, .view: nil
        }
    }
}

/// Looks like `SongRow` or `ArtistRow`. The table opens the song or the artist, also for a tap on the +.
private final class SongCell: UITableViewCell {
    static let name = "song"
    static let height: CGFloat = 64
    private static let coverSide: CGFloat = 48
    private static let plus = image(of: PlusBadge())
    private static let chevron = image(of: Symbol("chevron.right", size: 13).foregroundStyle(Theme.muted))
    /// Without its color, so that one image is enough for all songs.
    private static let placeholder = image(of: CoverPlaceholder(color: .clear, side: coverSide))

    private(set) var coverURL: URL?
    private var song: Song?
    private var state: RequestRoom.SongState?
    private var trailing: CGFloat = 0
    private let cover = UIImageView()
    private let title = UILabel()
    private let detail = UILabel()
    /// The + or the chevron.
    private let mark = UIImageView()
    /// The votes, or that the user has requested the song. Few songs have it.
    private var badge: UIHostingController<AnyView>?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        // Without transparency, the system has less to draw.
        backgroundColor = UIColor(Theme.background)
        selectionStyle = .none
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerCurve = .continuous
        cover.layer.borderWidth = 1
        cover.layer.borderColor = UIColor.white.withAlphaComponent(0.1).cgColor
        title.font = .systemFont(ofSize: 16, weight: .medium)
        title.textColor = .white
        detail.font = .systemFont(ofSize: 14)
        detail.textColor = UIColor(Theme.muted)
        for view in [cover, title, detail, mark] { contentView.addSubview(view) }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func image(of view: some View) -> UIImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = UITraitCollection.current.displayScale
        return renderer.uiImage
    }

    func show(_ song: Song, trailing: CGFloat) {
        self.song = song
        show(
            title: song.title, detail: song.detail, artwork: song.artwork, key: song.colorKey,
            isRound: song.target.isArtist, trailing: trailing)
    }

    func show(_ artist: SongArtist, trailing: CGFloat) {
        song = nil
        show(
            title: artist.name, detail: "Artist · \(artist.songCount)", artwork: artist.artwork, key: artist.name,
            isRound: true, trailing: trailing + 8)
    }

    private func show(title: String, detail: String, artwork: Artwork?, key: String, isRound: Bool, trailing: CGFloat) {
        self.title.text = title
        self.detail.text = detail
        self.trailing = trailing
        state = nil
        coverURL = artwork?.url(.row)
        cover.backgroundColor = UIColor(Theme.coverColor(artwork, key: key))
        cover.layer.cornerRadius = isRound ? Self.coverSide / 2 : 6
        showCover(hasFailed: coverURL == nil)
        setNeedsLayout()
    }

    static func hasCover(_ url: URL) -> Bool { RemotePhoto.isLoaded(url, maxPixels: Artwork.Size.row.pixels) }

    func showCover(hasFailed: Bool) {
        cover.image = coverURL.flatMap { RemotePhoto.image($0, maxPixels: Artwork.Size.row.pixels) }.map { UIImage(cgImage: $0) }
            ?? (hasFailed ? Self.placeholder : nil)
    }

    func updateState(in table: SongTableController) {
        let new = song.map { table.room.state(of: $0) }
        mark.image = song == nil ? Self.chevron : new == .available && table.canRequest ? Self.plus : nil
        if new != state || new == nil {
            state = new
            showBadge(in: table)
            accessibilityLabel = [title.text, detail.text, spokenState].compactMap { $0 }.joined(separator: ", ")
        }
        setNeedsLayout()
    }

    private func showBadge(in table: SongTableController) {
        accessibilityCustomActions = nil
        guard let song, let state, state != .available else {
            badge?.view.isHidden = true
            return
        }
        let room = table.room
        let badge = badge ?? table.makeHost()
        if self.badge == nil {
            contentView.addSubview(badge.view)
            self.badge = badge
        }
        badge.rootView = AnyView(SongBadge(song: song).environment(room))
        badge.view.isHidden = false
        // Its touches go to the row.
        badge.view.isUserInteractionEnabled = state != .requested
        guard case .wanted(_, let hasVoted) = state else { return }
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: hasVoted ? "Remove vote" : "Vote") { _ in
                guard let request = room.request(for: song) else { return false }
                Task { await room.toggleVote(request) }
                return true
            }
        ]
    }

    private var spokenState: String? {
        switch state {
        case .requested: "Requested"
        case .wanted(let votes, _): votes == 1 ? "1 vote" : "\(votes) votes"
        case .available, nil: nil
        }
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        contentView.alpha = highlighted ? 0.5 : 1
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = contentView.bounds
        let middle = area.midY
        cover.frame = CGRect(
            x: 16, y: middle - Self.coverSide / 2, width: Self.coverSide, height: Self.coverSide)
        var end = area.width - trailing
        if let badge, !badge.view.isHidden {
            let size = badge.sizeThatFits(in: UIView.layoutFittingExpandedSize)
            badge.view.frame = CGRect(x: end - size.width, y: middle - size.height / 2, width: size.width, height: size.height)
            end = badge.view.frame.minX - 4
        } else if let image = mark.image {
            mark.frame = CGRect(
                x: end - image.size.width, y: middle - image.size.height / 2, width: image.size.width,
                height: image.size.height)
            end = mark.frame.minX - 12
        }
        let start = cover.frame.maxX + 12
        let titleHeight = title.font.lineHeight.rounded(.up)
        let detailHeight = detail.text?.isEmpty == false ? detail.font.lineHeight.rounded(.up) : 0
        let height = titleHeight + (detailHeight > 0 ? detailHeight + 2 : 0)
        title.frame = CGRect(x: start, y: middle - height / 2, width: end - start, height: titleHeight)
        detail.frame = CGRect(x: start, y: title.frame.maxY + 2, width: end - start, height: detailHeight)
    }
}

/// A row with a SwiftUI view.
private final class HostCell: UITableViewCell {
    let host: UIHostingController<AnyView>

    init(in table: SongTableController) {
        host = table.makeHost()
        super.init(style: .default, reuseIdentifier: nil)
        backgroundColor = .clear
        selectionStyle = .none
        contentView.addSubview(host.view)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ view: some View) {
        host.rootView = AnyView(
            view
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { [weak self] _ in
                    // The table then measures the row again.
                    self?.invalidateIntrinsicContentSize()
                })
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.view.frame = contentView.bounds
    }

    override func systemLayoutSizeFitting(
        _ size: CGSize, withHorizontalFittingPriority: UILayoutPriority, verticalFittingPriority: UILayoutPriority
    ) -> CGSize {
        host.sizeThatFits(in: CGSize(width: size.width, height: UIView.layoutFittingExpandedSize.height))
    }
}

private final class LetterCell: UITableViewCell {
    static let name = "letter"
    static let height: CGFloat = 36
    let label = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = UIColor(Theme.background)
        selectionStyle = .none
        label.font = .systemFont(ofSize: 15, weight: .bold)
        label.textColor = UIColor(Theme.link)
        label.accessibilityTraits = .header
        contentView.addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: 16, y: 14, width: contentView.bounds.width - 32, height: 18)
    }
}
#endif
