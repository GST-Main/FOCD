import Cocoa
import InputMethodKit

@MainActor
enum InputSourceManager {
    static var currentInputSource: Language {
        if Language.korean.inputSource!.isSelected {
            return .korean
        } else if Language.english.inputSource!.isSelected {
            return .english
        } else if Language.japanese.inputSource?.isSelected == true {
            return .japanese
        } else if Language.chinese.inputSource?.isSelected == true {
            return .chinese
        } else {
            logger.error("Failed to retrieve current input source.")
            return .english
        }
    }
    
    static func setInputSource(to language: Language) {
        if language == .japanese {
            guard Language.japanese.inputSource != nil else {
                logger.error("Attempted to set to Japanese input source but could not find it.")
                return
            }
        }
        
        // Workaround for TISSelectInputSource KCJV issue
        if language != .english {
            Language.select(language: .english)
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.001) { // 씹힘 방지를 위해 딜레이
            Language.select(language: .english)
            Language.select(inputSource: language.inputSource!)
            
            if language == .korean {
                if !language.isGuremTIS {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        // 씹혔는지 확인하고 다시시도
                        let currentTIS = TISInputSource.current
                        logger.debug("Found ID: \(currentTIS.id)")
                        if !currentTIS.id.hasSuffix("Hangul") &&
                            currentTIS.id != language.inputSource!.id {
                            logger.info("씹힘 감지 다시시도")
                            Language.select(language: .english)
                            Language.select(inputSource: language.inputSource!)
                        }
                    }
                }
            }
        }
    }
    
    /// 빠르게 다른 언어로 전환했다 돌아오기.
    ///
    /// 팝업 픽스 전용
    static func rapidDummyAction() {
        let current = currentInputSource
        if current == .english {
            Language.select(language: .korean)
            Language.select(language: .english)
        } else {
            Language.select(language: .english)
            Language.select(inputSource: current.inputSource!)
        }
    }
    
    @MainActor
    struct Language: @MainActor Equatable {
        let inputSource: TISInputSource?
        
        /// A cache to avoid to repeating `String.contain(_:)`
        var isGuremTIS: Bool = false
        
        private init(_ inputSource: TISInputSource?) {
            self.inputSource = inputSource
        }
        
        private static let inputSources = {
            let inputSources = TISCreateInputSourceList(nil, false).takeRetainedValue() as! [TISInputSource]
            return inputSources
        }()
        
        // NOTE: Do not call `TISSelectInputSource` directly <- system framework may check running queue
        /// Assure run in main actor
        static func select(inputSource: TISInputSource) {
            TISSelectInputSource(inputSource)
        }
        
        /// Assure run in main actor
        static func select(language: Language) {
            TISSelectInputSource(language.inputSource!)
        }
        
        static let korean = {
            for source in inputSources {
                logger.debug("Available Kor-TIS ID: \(source.id)")
            }
            
            guard let inputSource = inputSources.first(where: {
                $0.id.hasPrefix("com.apple.inputmethod.Korean.")
                || $0.id.hasPrefix("org.youknowone.inputmethod.Gureum.")
            }) else {
                logger.error("Failed to find Korean input source from list.")
                fatalError("Failed to find Korean input source from list.")
            }
            var lang = Language(inputSource)
            
            if lang.inputSource!.id.hasPrefix("org.youknowone.inputmethod.Gureum.") {
                lang.isGuremTIS = true
            }
            
            return lang
        }()
        static let english = {
            guard let inputSource = inputSources.first(where: { $0.id == "com.apple.keylayout.ABC" }) else {
                logger.error("Failed to find English input source from list.")
                fatalError("Failed to find English input source from list.")
            }
            return Language(inputSource)
        }()
        static let japanese = {
            let inputSource = inputSources.first { $0.id == "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese" }
            if inputSource == nil {
                logger.info("No Japanese input source in list.")
            }
            return Language(inputSource)
        }()
        static let chinese = {
            let inputSource = inputSources.first { $0.id == "com.apple.inputmethod.SCIM.ITABC" }
            if inputSource == nil {
                logger.info("No Chinese input source in list.")
            }
            return Language(inputSource)
        }()
    }
}

@MainActor
extension TISInputSource {
    private func getProperty(_ key: CFString) -> AnyObject? {
        guard let cfType = TISGetInputSourceProperty(self, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(cfType).takeUnretainedValue()
    }
    
    static var current: TISInputSource {
        return TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
    }

    var id: String {
        return getProperty(kTISPropertyInputSourceID) as! String
    }

    var category: String {
        return getProperty(kTISPropertyInputSourceCategory) as! String
    }

    var isKeyboardInputSource: Bool {
        return category == (kTISCategoryKeyboardInputSource as String)
    }

    var isSelectable: Bool {
        return getProperty(kTISPropertyInputSourceIsSelectCapable) as! Bool
    }

    var isSelected: Bool {
        return getProperty(kTISPropertyInputSourceIsSelected) as! Bool
    }

    var sourceLanguages: [String] {
        return getProperty(kTISPropertyInputSourceLanguages) as! [String]
    }
}
