import Foundation
import Observation
import SkipFuse

/// The public page of an artist.
struct ArtistDetail: Decodable {
    struct Meta: Decodable {
        let photoUrl: String?
        let homepageUrl: String?
        let facebookUrl: String?
        let instagramUrl: String?
        let youtubeUrl: String?
        let twitterHandle: String?
        let mixcloudUrl: String?
        let bandcampUrl: String?
    }

    let id: String
    var followerCount: Int
    let meta: Meta

    var links: [ServiceLink] {
        // Artists save a handle or a full address in this field.
        let x = meta.twitterHandle.flatMap { handle in
            handle.isEmpty || handle.hasPrefix("http") ? handle : "https://x.com/\(handle.replacing("@", with: ""))"
        }
        let sites = [
            ("homepage", meta.homepageUrl), ("facebook", meta.facebookUrl), ("instagram", meta.instagramUrl),
            ("youtube", meta.youtubeUrl), ("x", x), ("mixcloud", meta.mixcloudUrl), ("bandcamp", meta.bandcampUrl),
        ]
        return sites.compactMap { kind, text in
            URL(web: text?.trimmingCharacters(in: .whitespaces)).map {
                ServiceLink(service: nil, kind: kind, url: $0.absoluteString)
            }
        }
    }
}

/// The artists whom the user follows.
@MainActor @Observable final class FollowStore {
    /// By slug.
    private(set) var artists: [String: ArtistDetail] = [:]
    private var followedSlugs: Set<String> = []
    private(set) var isSaving = false
    /// Grows with each change of the user. An answer that was on its way at that time is too old.
    @ObservationIgnored private var revision = 0
    private let api: API

    init(api: API) {
        self.api = api
    }

    /// `nil` until it is known.
    func isFollowing(_ slug: String) -> Bool? {
        artists[slug] == nil ? nil : followedSlugs.contains(slug)
    }

    func load(_ slug: String) async throws {
        let revision = revision
        async let artist: ArtistDetail = API.decode(api.get("artist/\(slug)/"))
        async let slugs: [String] = API.decode(api.get("account/followed-artists/"))
        let loaded = try await (artist: artist, slugs: slugs)
        guard !isSaving, revision == self.revision else { return }
        followedSlugs = Set(loaded.slugs)
        artists[slug] = loaded.artist
    }

    /// Shows the change at once, and takes it back if the server refuses it. A new follower also joins the channel of
    /// the artist, which comes over the socket.
    func setFollowing(_ isFollowing: Bool, _ slug: String) async throws {
        struct Reply: Decodable {
            let followerCount: Int
        }
        guard !isSaving, let artist = artists[slug] else { return }
        isSaving = true
        defer {
            isSaving = false
            revision += 1
        }
        show(isFollowing, slug, count: artist.followerCount + (isFollowing ? 1 : -1))
        do {
            let path = "account/follow/\(artist.id)/"
            let reply: Reply = try await API.decode(
                isFollowing ? api.post(path, [String: String]()) : api.delete(path))
            artists[slug]?.followerCount = reply.followerCount
        } catch {
            show(!isFollowing, slug, count: artist.followerCount)
            throw error
        }
    }

    private func show(_ isFollowing: Bool, _ slug: String, count: Int) {
        if isFollowing { followedSlugs.insert(slug) } else { followedSlugs.remove(slug) }
        artists[slug]?.followerCount = count
    }
}
