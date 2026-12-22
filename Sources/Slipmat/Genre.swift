import SwiftUI

/// The genres that listeners browse. The music services use more than a thousand names for them.
enum Genre: Int, CaseIterable, Identifiable, Sendable {
    case house, techno, trance, drumAndBass, breaks, disco, eurodance, electronic, chill, pop, rock, indie, newWave, punk,
         metal, hipHop, soul, funk, jazz, blues, reggae, latin, folk, country, classical, soundtrack, finnish

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .drumAndBass: "Drum & Bass"
        case .chill: "Chill & Ambient"
        case .indie: "Indie & Alternative"
        case .newWave: "New Wave & Synth"
        case .hipHop: "Hip-Hop"
        case .soul: "R&B & Soul"
        case .folk: "Folk & Acoustic"
        default: "\(self)".capitalized
        }
    }

    var color: Color {
        let colors = [
            0xE0457B, 0x3D6BE8, 0x7A4DE8, 0x1F9E78, 0xD9692B, 0xC93BC0, 0xE8413C, 0x2A86D8, 0x2B9C9C, 0xE0559A, 0xB8402F,
            0x5B8C3A, 0x5A55D6, 0xD13A5E, 0x5C6878, 0xC77B1E, 0xA8456E, 0xD0571F, 0x9A6B2F, 0x3A6EA8, 0x2F9150, 0xD98A1E,
            0x7D8B3A, 0xA9743F, 0x7C5AA6, 0x4B6C8F, 0x2C74C9,
        ]
        return Color(hex: colors[rawValue])
    }

    /// The parts of names that mean this genre.
    private var marks: [String] {
        switch self {
        case .house: ["house"]
        case .techno: ["techno"]
        case .trance: ["trance"]
        case .drumAndBass: ["drum n bass", "drum and bass", "drum & bass", "drum'n'bass", "dnb", "jungle", "liquid funk"]
        case .breaks: ["breakbeat", "breaks", "big beat", "uk garage"]
        case .disco: ["disco", "boogie"]
        case .eurodance: ["eurodance", "euro house", "eurobeat", "italodance", "hands up", "euro-dance"]
        case .electronic: ["electronic", "electronica", "electro", "edm", "dance"]
        case .chill: ["chill", "downtempo", "trip hop", "trip-hop", "lounge", "ambient"]
        case .pop: ["pop"]
        case .rock: ["rock"]
        case .indie: ["indie", "alternative"]
        case .newWave: ["new wave", "synth", "darkwave", "dark wave", "coldwave", "cold wave", "minimal wave"]
        case .punk: ["punk"]
        case .metal: ["metal"]
        case .hipHop: ["hip hop", "hip-hop", "rap", "trap"]
        case .soul: ["soul", "r&b", "rhythm and blues", "motown"]
        case .funk: ["funk"]
        case .jazz: ["jazz", "swing", "bebop", "big band"]
        case .blues: ["blues"]
        case .reggae: ["reggae", "dub", "dancehall", "ska"]
        case .latin: ["latin", "salsa", "bossa nova", "samba", "cumbia", "tango"]
        case .folk: ["folk", "singer/songwriter", "singer-songwriter", "acoustic"]
        case .country: ["country", "bluegrass", "americana"]
        case .classical: ["classical", "opera", "baroque", "orchestral"]
        case .soundtrack: ["soundtrack", "stage & screen", "musical", "score"]
        case .finnish: ["finnish", "suomi", "iskelmä"]
        }
    }

    /// The genres that a music service means with a name, such as `nu disco` or `hip-hop/rap`.
    static func named(_ name: String) -> GenreSet {
        // The other names contain these by accident.
        let name = name.lowercased()
            .replacingOccurrences(of: "pop rap", with: "rap")
            .replacingOccurrences(of: "folk, world, & country", with: "folk")
            .replacingOccurrences(of: "rhythm and blues", with: "r&b")
            .replacingOccurrences(of: "electropop", with: "electro pop")
        let words = Set(name.split { !$0.isLetter && !$0.isNumber && $0 != "&" && $0 != "-" }.map(String.init))
        return allCases.reduce(into: GenreSet()) { set, genre in
            let isMeant = genre.marks.contains { mark in
                // Short names are also parts of other words: `ska` is in `skate punk`, `dub` in `dubstep`.
                mark.count > 4 || mark == "pop" || mark == "rock" || mark == "funk" ? name.contains(mark) : words.contains(mark)
            }
            if isMeant { set.insert(GenreSet(genre)) }
        }
    }
}

struct GenreSet: OptionSet, Hashable, Sendable {
    let rawValue: UInt32

    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    init(_ genre: Genre) {
        rawValue = 1 << UInt32(genre.rawValue)
    }

    func contains(_ genre: Genre) -> Bool { rawValue & (1 << UInt32(genre.rawValue)) != 0 }
}
