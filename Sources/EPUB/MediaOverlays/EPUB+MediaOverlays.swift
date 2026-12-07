extension EPUB {
    /// Controls when media overlays are checked.
    public enum MediaOverlayValidation: Sendable {
        /// Defers validation until the relevant content is requested or the publication is written.
        case onDemand
        /// Validates the relevant content while opening the publication.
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

        /// Creates a `MediaOverlayMetadata` value.
        ///
        /// - Parameters:
        ///   - duration: Total playback duration to declare for the publication.
        ///   - overlayDurations: Durations for individual media overlays keyed by their IDs.
        ///   - narrators: Names of the audio narrators.
        ///   - activeClass: CSS class applied to the active text fragment.
        ///   - playbackActiveClass: CSS class applied while media-overlay playback is active.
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

            /// Creates a `TextTarget` value.
            ///
            /// - Parameters:
            ///   - resourceID: Manifest or resource ID used to find the target.
            ///   - fragment: Fragment ID of the target element, without the leading number sign.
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

            /// Creates a `AudioClip` value.
            ///
            /// - Parameters:
            ///   - resourceID: Manifest or resource ID used to find the target.
            ///   - clipBegin: Start time of the clip relative to the audio resource.
            ///   - clipEnd: End time of the clip relative to the audio resource.
            ///   - id: Identifier used to address this item.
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

            /// Creates a `Segment` value.
            ///
            /// - Parameters:
            ///   - text: Text or textual reference carried by the element.
            ///   - audio: Audio clip synchronized with the text segment.
            ///   - id: Identifier used to address this item.
            ///   - textID: ID to write on the SMIL text element.
            ///   - types: Semantic type tokens associated with the media-overlay element.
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

            /// Creates a `Sequence` value.
            ///
            /// - Parameters:
            ///   - text: Text or textual reference carried by the element.
            ///   - nodes: Ordered synchronization nodes in the SMIL structure.
            ///   - id: Identifier used to address this item.
            ///   - types: Semantic type tokens associated with the media-overlay element.
            public init(text: TextTarget, nodes: [Node], id: String? = nil, types: [String] = []) {
                self.text = text
                self.nodes = nodes
                self.id = id
                self.types = types
            }
        }

        /// A node in `EPUB.MediaOverlay`.
        public enum Node: Equatable, Sendable {
            /// An ordered group of synchronization nodes.
            case sequence(Sequence)
            /// A synchronized text target and optional audio clip.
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

        /// Creates a `MediaOverlay` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - path: File or resource path, relative to the publication root where applicable.
        ///   - nodes: Ordered synchronization nodes in the SMIL structure.
        ///   - rootID: ID of the SMIL root element.
        ///   - bodyID: ID of the SMIL body element.
        ///   - bodyText: Reference to the XHTML text associated with the SMIL body.
        ///   - bodyTypes: Semantic types to write on the SMIL body.
        ///   - vocabularyPrefixes: Vocabulary prefix declarations for the SMIL document.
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
