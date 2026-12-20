import Foundation
import NaturalLanguage

/// Icon search by meaning, not just by name. Symbol names are terse (`tools-kitchen-2`,
/// `device-gamepad`), so searching "food" or "games" by name alone misses the obvious icons.
/// Three layers, best first:
/// 1. `concepts` — a short hand-written list of everyday words (English + Spanish) → icons.
/// 2. Name words — the symbol's own words (compound words split: `pianokeys` → piano, keys).
/// 3. Meaning — Apple's on-device English word embedding relates the query to name words and tags
///    ("instruments" ≈ piano, guitar; "animal" ≈ dog, tortoise) for the thousands of symbols
///    no list covers.
nonisolated final class IconSearch: @unchecked Sendable {

    /// Everyday words → the main words of the icons they should find. Keys and values are
    /// lowercase without accents; a value is the first word of a symbol name, or a full name
    /// with dashes (`shopping-cart`) for one symbol and its variants (checked by
    /// `IconCatalogTests`). Listed order is the result order (an icon named like the word goes first).
    static let concepts: [(keys: [String], icons: [String])] = [
        (["clock", "time", "alarm", "timer", "hour", "reloj", "hora", "alarma", "temporizador"],
         ["alarm", "clock", "hourglass", "stopwatch", "calendar"]),
        (["music", "instrument", "instruments", "song", "songs", "musica", "instrumento", "instrumentos", "cancion", "canciones"],
         ["guitar", "piano", "violin", "saxophone", "trumpet", "drum", "keyboard-music", "music", "metronome", "headphones", "vinyl", "microphone"]),
        (["notation", "score", "scores", "clef", "partitura", "partituras", "solfeo"],
         ["clef-treble", "clef", "clef-bass", "music-note", "music-notes", "music-note-quarter", "music-sharp"]),
        (["singing", "karaoke", "concert", "concerts", "cantar", "concierto", "conciertos"],
         ["microphone-stage", "microphone", "music", "disco-ball"]),
        (["record", "records", "turntable", "dj", "discos"],
         ["record-player", "turntable", "vinyl", "disc", "cassette"]),
        (["money", "cash", "finance", "finances", "bank", "savings", "dinero", "finanzas", "banco", "ahorro", "plata"],
         ["cash", "coin", "coins", "currency-dollar", "currency-euro", "credit-card", "wallet", "pig-money", "building-bank", "report-money"]),
        (["shopping", "shop", "store", "buy", "purchase", "compras", "comprar", "tienda"],
         ["shopping-cart", "shopping-bag", "basket", "building-store", "credit-card", "gift-card", "tag", "receipt", "discount"]),
        (["travel", "trip", "vacation", "holiday", "holidays", "viaje", "viajes", "vacaciones"],
         ["plane", "luggage", "map", "world", "train", "bus", "ship", "sailboat", "tent", "beach", "mountain", "car"]),
        (["work", "job", "office", "business", "career", "trabajo", "oficina", "negocio", "negocios"],
         ["briefcase", "device-laptop", "device-desktop", "building", "calendar", "folder", "file", "clipboard", "printer"]),
        (["food", "eat", "cooking", "cook", "kitchen", "recipe", "recipes", "comida", "cocina", "cocinar", "receta", "recetas"],
         ["tools-kitchen-2", "chef-hat", "carrot", "pizza", "fridge", "meat", "fish", "cup", "salad", "bread"]),
        (["drink", "drinks", "coffee", "tea", "wine", "bebida", "bebidas", "cafe", "vino"],
         ["coffee", "cup", "mug", "glass-full", "bottle", "beer"]),
        (["home", "house", "casa", "hogar"],
         ["home", "sofa", "bed", "lamp", "armchair", "door", "key", "bulb"]),
        (["kitchen", "appliance", "appliances", "electrodomestico", "electrodomesticos"],
         ["fridge", "oven", "stove", "microwave", "kettle", "toaster", "coffee-maker", "blender", "dishwasher", "cooking-pot"]),
        (["bathroom", "bath", "bano", "banos"],
         ["bath", "shower", "toilet", "towel", "sink", "soap", "toothbrush"]),
        (["bedroom", "sleep", "dormitorio", "cama"],
         ["bed", "bed-double", "pillow", "lamp", "wardrobe"]),
        (["book", "books", "read", "reading", "library", "libro", "libros", "leer", "lectura", "biblioteca"],
         ["book", "books", "notebook", "news", "bookmark"]),
        (["school", "study", "education", "learn", "learning", "university", "escuela", "colegio", "estudio", "estudiar", "educacion", "aprender", "universidad"],
         ["school", "backpack", "book", "pencil", "brain"]),
        (["health", "medical", "medicine", "doctor", "hospital", "salud", "medico", "medicina"],
         ["first-aid-kit", "pill", "pills", "vaccine", "stethoscope", "heartbeat", "medical-cross", "mask"]),
        (["sport", "sports", "fitness", "gym", "exercise", "workout", "deporte", "deportes", "gimnasio", "ejercicio"],
         ["run", "barbell", "dumbbell", "ball-football", "ball-basketball", "tennis-racket", "ball-tennis", "yoga-mat", "bike", "swimming"]),
        (["animal", "animals", "pet", "pets", "animales", "mascota", "mascotas", "perro", "gato"],
         ["dog", "cat", "paw", "feather", "fish", "butterfly", "spider", "bug"]),
        (["nature", "plant", "plants", "garden", "outdoors", "naturaleza", "planta", "plantas", "jardin"],
         ["leaf", "tree", "trees", "plant", "plant-2", "flower", "seedling", "mountain"]),
        (["weather", "rain", "sun", "snow", "clima", "lluvia", "sol", "nieve"],
         ["cloud", "sun", "snowflake", "umbrella", "temperature", "wind", "tornado", "moon"]),
        (["photo", "photos", "picture", "pictures", "camera", "image", "foto", "fotos", "camara", "imagen", "imagenes"],
         ["photo", "camera", "movie"]),
        (["movie", "movies", "film", "video", "tv", "series", "show", "cine", "pelicula", "peliculas", "serie"],
         ["movie", "device-tv", "player-play", "video", "theater"]),
        (["game", "games", "gaming", "play", "juego", "juegos", "jugar"],
         ["device-gamepad-2", "device-gamepad", "dice", "puzzle", "chess"]),
        (["art", "design", "drawing", "draw", "paint", "painting", "arte", "diseno", "dibujo", "dibujar", "pintura"],
         ["palette", "brush", "pencil", "color-picker", "photo"]),
        (["code", "coding", "programming", "developer", "tech", "technology", "computer", "codigo", "programacion", "tecnologia", "computadora", "ordenador"],
         ["code", "device-laptop", "device-desktop", "cpu", "keyboard", "server"]),
        (["idea", "ideas", "inspiration", "creative", "inspiracion", "creatividad"],
         ["bulb", "sparkles", "star", "wand", "brain"]),
        (["love", "favorite", "favourite", "favorites", "like", "amor", "favorito", "favoritos"],
         ["heart", "star", "thumb-up"]),
        (["people", "person", "friends", "family", "social", "community", "personas", "persona", "amigos", "familia", "gente"],
         ["users", "user", "friends"]),
        (["chat", "message", "messages", "talk", "conversation", "mensaje", "mensajes", "conversacion", "hablar"],
         ["message", "messages", "phone", "mail"]),
        (["mail", "email", "letter", "correo", "carta"],
         ["mail", "send", "inbox"]),
        (["location", "place", "places", "map", "maps", "address", "ubicacion", "lugar", "lugares", "mapa", "mapas", "direccion"],
         ["map", "map-pin", "world", "road-sign"]),
        (["transport", "vehicle", "vehicles", "transporte", "vehiculo", "coche", "auto", "carro"],
         ["car", "bus", "train", "bike", "scooter", "plane", "ship", "truck", "motorbike"]),
        (["tool", "tools", "repair", "fix", "diy", "herramienta", "herramientas", "arreglar", "reparar"],
         ["hammer", "tool", "tools", "ruler"]),
        (["settings", "preferences", "configuration", "configuracion", "ajustes", "preferencias"],
         ["settings", "adjustments", "toggle-left"]),
        (["security", "password", "passwords", "privacy", "seguridad", "contrasena", "contrasenas", "privacidad"],
         ["lock", "key", "shield", "fingerprint"]),
        (["news", "noticias", "diario", "periodico"],
         ["news", "world", "speakerphone", "antenna"]),
        (["baby", "kids", "children", "child", "bebe", "ninos", "hijos", "hijo", "hija"],
         ["baby-carriage", "baby-bottle", "crib", "teddy-bear", "rocking-horse", "horse-toy", "balloon"]),
        (["toy", "toys", "juguete", "juguetes"],
         ["teddy-bear", "lego", "puzzle", "rocking-horse", "toy-train", "horse-toy", "robot", "kite"]),
        (["party", "celebration", "birthday", "gift", "gifts", "fiesta", "cumpleanos", "regalo", "regalos", "celebracion"],
         ["cake", "gift", "party-popper", "balloon", "confetti", "champagne", "sparkles"]),
        (["wishlist", "wish", "wishes", "want", "deseo", "deseos"],
         ["gift", "heart", "star", "sparkles", "shopping-bag"]),
        (["gadget", "gadgets", "electronics", "devices", "electronica"],
         ["device-mobile", "device-laptop", "device-tablet", "device-watch", "headphones", "camera", "drone", "device-gamepad-2"]),
        (["science", "lab", "chemistry", "ciencia", "laboratorio", "quimica"],
         ["flask", "atom", "test-pipe", "brain"]),
        (["event", "events", "date", "schedule", "agenda", "evento", "eventos", "fecha", "calendario"],
         ["calendar-event", "calendar", "clock", "bell"]),
        (["note", "notes", "write", "writing", "journal", "nota", "notas", "escribir", "apuntes", "diario"],
         ["notes", "note", "pencil", "writing", "notebook"]),
        (["todo", "task", "tasks", "checklist", "tarea", "tareas", "pendientes", "lista"],
         ["checklist", "list-check", "checkbox"]),
        (["clothes", "fashion", "clothing", "style", "outfit", "outfits", "wardrobe", "ropa", "moda"],
         ["shirt", "pants", "dress", "hanger", "jacket", "hoodie", "shoe", "sneaker", "sock", "wardrobe"]),
        (["tops", "shirt", "shirts", "blouse", "blouses", "sweater", "sweaters", "hoodie", "hoodies", "camiseta", "camisetas", "camisa", "camisas"],
         ["shirt", "long-sleeve-shirt", "tank-top", "hoodie", "shirt-sport", "jacket"]),
        (["coat", "coats", "jacket", "jackets", "abrigo", "abrigos", "chaqueta", "chaquetas"],
         ["jacket", "suit", "vest", "hanger"]),
        (["pants", "trousers", "jeans", "sweatpants", "joggers", "leggings", "pantalon", "pantalones", "vaqueros"],
         ["pants", "jogger-pants", "shorts"]),
        (["shorts"], ["shorts", "pants"]),
        (["underwear", "lingerie", "pajamas", "bra", "bras", "bikini", "swimwear", "calzoncillos", "bragas"],
         ["underwear", "lingerie"]),
        (["socks", "calcetines"], ["sock"]),
        (["shoes", "sneakers", "trainers", "boots", "heels", "sandals", "zapatos", "zapatillas", "botas"],
         ["shoe", "sneaker", "boot", "high-heel", "sandals"]),
        (["dress", "dresses", "gown", "gowns", "skirt", "skirts", "vestido", "vestidos", "falda", "faldas"],
         ["dress", "gown", "dress-kids"]),
        (["hat", "hats", "cap", "caps", "sombrero", "sombreros", "gorra", "gorras", "gorro"],
         ["hat", "cap", "beanie", "cowboy-hat"]),
        (["winter", "invierno"],
         ["scarf", "beanie", "gloves", "jacket", "snowflake"]),
        (["accessories", "accesorios", "bag", "bags", "bolso", "bolsos"],
         ["handbag", "backpack", "sunglasses", "device-watch", "necklace", "ring", "hat", "scarf", "wallet"]),
        (["jewelry", "jewellery", "jewels", "joyas", "joyeria"],
         ["ring", "necklace", "diamond", "crown", "device-watch"]),
        (["beauty", "makeup", "cosmetics", "skincare", "belleza", "maquillaje", "cosmetica"],
         ["lipstick", "lotion", "makeup-brush", "perfume", "mirror", "hair-dryer"]),
        (["laundry", "washing", "wash"],
         ["wash", "wash-machine", "tumble-dryer", "ironing", "ironing-board", "hanger"]),
        (["cleaning", "clean", "cleaner", "housework", "chores", "vacuum", "limpieza", "limpiar"],
         ["vacuum-cleaner", "robot-vacuum", "broom", "mop", "spray", "bucket", "sparkles", "wash-machine"]),
        (["solar", "energy", "electricity", "power"],
         ["solar-panel", "solar-electricity", "sun", "bolt", "plug", "battery", "bulb"]),
        (["plugin", "plugins", "vst", "vsts", "synth", "synthesizer", "daw", "audio", "production", "mixing"],
         ["piano", "adjustments-horizontal", "wave-sine", "music", "device-speaker", "headphones"]),
        (["interior", "decor", "decoration", "furniture", "muebles", "decoracion"],
         ["sofa", "armchair", "lamp", "rug", "curtains", "bed", "bookshelf", "cabinet", "dining-table"]),
        (["rug", "rugs", "carpet", "carpets", "alfombra", "alfombras"],
         ["rug", "sofa"]),
        (["lighting", "lights", "lamps", "luces", "lamparas"],
         ["lamp", "lamp-floor", "lamp-ceiling", "lamp-desk", "chandelier", "lamp-2", "bulb"]),
        (["phone", "call", "calls", "mobile", "telefono", "llamada", "llamadas", "movil", "celular"],
         ["phone", "phone-call", "device-mobile"]),
    ]

    /// Between the words of a symbol name (Tabler: `shopping-cart`).
    static let separator: Character = "-"

    /// Name parts that describe a variant or decoration rather than what the icon shows.
    private static let modifiers: Set<String> = [
        "and", "fill", "left", "right", "up", "down", "forward", "backward", "circle", "square",
        "rectangle", "slash", "badge", "plus", "minus", "dashed", "dotted", "inverse", "the", "of",
        "on", "in", "with", "to", "from", "x", "i",
    ]

    /// Joining words in folder names ("Rugs and Carpets", "Plugins & VSTs") — not searched for.
    private static let stopWords: Set<String> = ["and", "&", "or", "of", "the", "for", "my", "a", "y", "de", "la", "el"]

    /// Search terms of a query: its words minus joining words (all of them if that's all there is).
    static func terms(of query: String) -> [String] {
        let words = query.split(separator: " ").map(String.init)
        let meaningful = words.filter { !stopWords.contains($0) }
        return meaningful.isEmpty ? words : meaningful
    }

    /// Meaning matches beyond this distance are mostly noise (measured on the catalogue:
    /// related pairs sit around 0.9–1.09, unrelated ones above 1.2).
    private static let meaningThreshold = 1.1

    /// The weakest tier: the query only appears inside a name ("car" in "creditcard").
    private static let insideWordScore = 2.5

    private let names: [String]
    /// The words that say what each symbol shows: its first name part (and the part after
    /// it, unless that's a modifier), split into words, plus Apple's keywords.
    private let mainWords: [[String]]
    /// The first name part's words only — what the icon *is* (`ball-football` is a ball).
    private let subjectWords: [[String]]
    /// Name parts minus one, capped: ranks `clock` before `clock.badge.checkmark` within a tier.
    private let complexity: [Double]
    /// Every word of every name part, for "only as a badge" matches (`envelope.badge.clock`).
    private let allWords: [Set<String>]
    private let conceptIndex: [String: [String]]
    private let emojiWords: [[String]]
    private let embedding = NLEmbedding.wordEmbedding(for: .english)
    private let vocabulary: Set<String>

    /// Typing re-renders the picker several times per keystroke; repeat queries are free.
    private var lastQuery: (query: String, symbols: [String])?
    private let lastQueryLock = NSLock()

    init(symbols: [String], keywords: [String: [String]], emojiNames: [String]) {
        let embedding = self.embedding
        func split(_ part: String) -> [String] {
            // `pianokeys` → piano + keys when the whole isn't a known word.
            guard let embedding, part.count >= 6, !embedding.contains(part) else { return [part] }
            let chars = Array(part)
            for cut in stride(from: chars.count - 3, through: 3, by: -1) {
                let head = String(chars[..<cut]), tail = String(chars[cut...])
                if embedding.contains(head), embedding.contains(tail) { return [part, head, tail] }
            }
            return [part]
        }
        names = symbols
        var main: [[String]] = [], all: [Set<String>] = [], subjects: [[String]] = [], complexity: [Double] = []
        for name in symbols {
            let parts = name.split(separator: Self.separator).map(String.init)
            subjects.append(split(parts[0]))
            complexity.append(Double(min(parts.count - 1, 4)))
            var words = split(parts[0])
            if parts.count > 1, !Self.modifiers.contains(parts[1]), Int(parts[1]) == nil {
                words += split(parts[1])
            }
            main.append(words + keywords[name, default: []])
            all.append(Set(parts.flatMap(split)))
        }
        mainWords = main
        allWords = all
        subjectWords = subjects
        self.complexity = complexity
        var index: [String: [String]] = [:]
        for concept in Self.concepts {
            for key in concept.keys {
                // The word's own icon leads its concept: "sun" → sun before clouds.
                let own = concept.icons.filter { $0 == key || $0.hasPrefix(key + String(Self.separator)) }
                let icons = own + concept.icons.filter { !own.contains($0) }
                index[key, default: []] += icons
            }
        }
        conceptIndex = index
        // Normalized like queries: "Christmas tree", "flag: Spain" were unfindable by name.
        emojiWords = emojiNames.map { Self.normalize($0).split(separator: " ").map(String.init) }
        vocabulary = Set(main.joined()).union(emojiWords.joined()).subtracting(Self.modifiers)
    }

    /// Lowercased, accents removed ("Música" → "musica"), trimmed.
    static func normalize(_ query: String) -> String {
        query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    /// The best rank `icons` gives symbol `i`, and how many name parts the matched entry
    /// already spells out: 0 for a word (`shopping`), 1 for `shopping-cart`.
    private func conceptMatch(_ i: Int, _ name: String, _ icons: [String: Int]) -> (rank: Int, depth: Double)? {
        guard !icons.isEmpty else { return nil }
        var best: (rank: Int, depth: Double)?
        func consider(_ rank: Int?, _ depth: Double) {
            if let rank, rank < (best?.rank ?? .max) { best = (rank, depth) }
        }
        for word in subjectWords[i] { consider(icons[word], 0) }
        let parts = name.split(separator: Self.separator)
        if parts.count > 1 {
            for count in 2...parts.count {
                consider(icons[parts.prefix(count).joined(separator: String(Self.separator))], Double(count - 1))
            }
        }
        return best
    }

    /// Distances from `query` to every name word that means something similar.
    private func related(to query: String) -> [String: Double] {
        guard let embedding, query.count >= 3, embedding.contains(query) else { return [:] }
        var result: [String: Double] = [:]
        for word in vocabulary where word.count >= 3 {
            let distance = embedding.distance(between: query, and: word)
            if distance < Self.meaningThreshold { result[word] = distance }
        }
        return result
    }

    /// Matching symbols, best first (ties keep catalogue order). Lower score = better.
    func symbols(matching rawQuery: String) -> [String] {
        let query = Self.normalize(rawQuery)
        guard !query.isEmpty else { return [] }
        if let last = lastQueryLock.withLock({ lastQuery }), last.query == query { return last.symbols }
        let terms = Self.terms(of: query)
        let meanings = terms.map { related(to: $0) }
        let isWord = terms.map { embedding?.contains($0) == true }
        let conceptIcons = terms.map { term in
            Dictionary(conceptIndex[term, default: []].enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        }

        var scored: [(index: Int, score: Double)] = []
        for (i, name) in names.enumerated() {
            var best = Double.infinity
            for (t, term) in terms.enumerated() {
                let main = mainWords[i]
                let score: Double
                if let (rank, depth) = conceptMatch(i, name, conceptIcons[t]) {
                    // Hand-picked for this word: plain icons first (in list order), then variants.
                    // A full name in the list (`shopping-cart`) counts as plain.
                    score = (complexity[i] - depth) * 0.1 + Double(rank) * 0.005
                } else if main.first == term {
                    score = 0.5
                } else if main.contains(term) {
                    score = 0.6
                } else if !isWord[t], main.contains(where: { $0.hasPrefix(term) }) {
                    score = 0.7                                       // still typing: "clo" → clock
                } else if let distance = main.compactMap({ meanings[t][$0] }).min() {
                    score = 1 + distance                              // similar meaning
                } else if main.contains(where: { $0.hasPrefix(term) }) {
                    score = 2.2                                       // "clock" → clockwise
                } else if allWords[i].contains(term) {
                    score = 2.3                                       // only as a badge
                } else if name.contains(term) {
                    score = Self.insideWordScore
                } else {
                    continue
                }
                // Within a tier (tiers are ≥ 0.1 apart), simpler names first.
                best = min(best, score < 0.5 ? score : score + complexity[i] * 0.02)
            }
            if best.isFinite { scored.append((i, best)) }
        }
        // Hits inside unrelated words ("car" in "creditcard") only when nothing better matched.
        if scored.contains(where: { $0.score < Self.insideWordScore }) {
            scored.removeAll { $0.score >= Self.insideWordScore }
        }
        let result = scored.sorted { ($0.score, $0.index) < ($1.score, $1.index) }.map { names[$0.index] }
        lastQueryLock.withLock { lastQuery = (query, result) }
        return result
    }

    /// Indices of matching emoji names, best first: name contains the query, then similar meaning.
    func emoji(matching rawQuery: String) -> [Int] {
        let query = Self.normalize(rawQuery)
        guard !query.isEmpty else { return [] }
        // Each word on its own too, so a folder name like "Cleaning Supplies" still finds emoji.
        let terms = Self.terms(of: query)
        let meanings = terms.map { related(to: $0) }
        var scored: [(index: Int, score: Double)] = []
        for (i, words) in emojiWords.enumerated() {
            let name = words.joined(separator: " ")
            if name.contains(query) {
                scored.append((i, 0))
            } else if terms.count > 1, terms.contains(where: { name.contains($0) }) {
                scored.append((i, 0.5))
            } else if let distance = meanings.flatMap({ m in words.compactMap { m[$0] } }).min() {
                scored.append((i, 1 + distance))
            }
        }
        return scored.sorted { ($0.score, $0.index) < ($1.score, $1.index) }.map(\.index)
    }
}
