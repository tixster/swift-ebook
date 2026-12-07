extension EPUB {
    public enum MediaOverlayValidation: Sendable {
        case onDemand
        case onOpen
    }

    public struct MediaOverlayMetadata: Equatable, Sendable {
        /// Duration of the publication's known audio clips, in seconds.
        public let duration: Double?
        /// Durations in seconds, keyed by SMIL manifest ID.
        public let overlayDurations: [String: Double]
        public let narrators: [String]
        public let activeClass: String?
        public let playbackActiveClass: String?

        public init(
            duration: Double? = nil,
            overlayDurations: [String: Double] = [:],
            narrators: [String] = [],
            activeClass: String? = nil,
            playbackActiveClass: String? = nil
        ) {
            self.duration = duration
            self.overlayDurations = overlayDurations
            self.narrators = narrators
            self.activeClass = activeClass
            self.playbackActiveClass = playbackActiveClass
        }
    }

    public struct MediaOverlay: Equatable, Sendable {
        public struct TextTarget: Equatable, Sendable {
            public let resourceID: String
            /// The decoded fragment. Nil or an empty string addresses the whole document.
            public let fragment: String?

            public init(resourceID: String, fragment: String? = nil) {
                self.resourceID = resourceID
                self.fragment = fragment
            }
        }

        public struct AudioClip: Equatable, Sendable {
            public let resourceID: String
            public let id: String?
            /// Start time in seconds. Nil starts at the beginning of the resource.
            public let clipBegin: Double?
            /// End time in seconds. Nil plays through the end of the resource.
            public let clipEnd: Double?

            public init(resourceID: String, clipBegin: Double? = nil, clipEnd: Double? = nil, id: String? = nil) {
                self.resourceID = resourceID
                self.id = id
                self.clipBegin = clipBegin
                self.clipEnd = clipEnd
            }
        }

        public struct Segment: Equatable, Sendable {
            public let text: TextTarget
            public let audio: AudioClip?
            public let id: String?
            public let textID: String?
            public let types: [String]

            public init(
                text: TextTarget,
                audio: AudioClip? = nil,
                id: String? = nil,
                textID: String? = nil,
                types: [String] = []
            ) {
                self.text = text
                self.audio = audio
                self.id = id
                self.textID = textID
                self.types = types
            }
        }

        public struct Sequence: Equatable, Sendable {
            public let text: TextTarget
            public let nodes: [Node]
            public let id: String?
            public let types: [String]

            public init(text: TextTarget, nodes: [Node], id: String? = nil, types: [String] = []) {
                self.text = text
                self.nodes = nodes
                self.id = id
                self.types = types
            }
        }

        public enum Node: Equatable, Sendable {
            case sequence(Sequence)
            case segment(Segment)
        }

        /// The SMIL manifest ID.
        public let id: String
        /// The unescaped archive path of the SMIL document.
        public let path: String
        public let nodes: [Node]
        public let rootID: String?
        public let bodyID: String?
        public let bodyText: TextTarget?
        public let bodyTypes: [String]
        public let vocabularyPrefixes: String?

        public init(
            id: String,
            path: String,
            nodes: [Node],
            rootID: String? = nil,
            bodyID: String? = nil,
            bodyText: TextTarget? = nil,
            bodyTypes: [String] = [],
            vocabularyPrefixes: String? = nil
        ) {
            self.id = id
            self.path = path
            self.nodes = nodes
            self.rootID = rootID
            self.bodyID = bodyID
            self.bodyText = bodyText
            self.bodyTypes = bodyTypes
            self.vocabularyPrefixes = vocabularyPrefixes
        }

        /// The segments in playback order, including text-only segments.
        public var segments: [Segment] {
            var result: [Segment] = []
            func visit(_ nodes: [Node]) {
                for node in nodes {
                    switch node {
                    case let .sequence(sequence): visit(sequence.nodes)
                    case let .segment(segment): result.append(segment)
                    }
                }
            }
            visit(nodes)
            return result
        }
    }
}
