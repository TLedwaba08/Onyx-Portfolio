//
//  SpeechFormatter.swift
//  Onyx
//
//  Created on 2026/06/17.
//

import Foundation

struct SpeechFormatter {

    static func format(_ text: String) -> String {
        var output = text

        // Remove markdown
        output = output.replacingOccurrences(
            of: #"[*_`#]"#,
            with: "",
            options: .regularExpression
        )

        // Strip em dashes / dashes used as punctuation — backstop in case
        // the model slips past the system prompt instruction. Replace with
        // a comma so the sentence still reads naturally rather than jamming
        // two clauses together.
        output = output.replacingOccurrences(of: "—", with: ",")
        output = output.replacingOccurrences(of: " -- ", with: ", ")

        // Remove line breaks
        output = output.replacingOccurrences(of: "\n", with: " ")

        // Collapse spaces
        output = output.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )

        // Make lists speak naturally
        output = output.replacingOccurrences(of: "• ", with: "")

        // Replace ellipsis with a real pause — "…" and "..." should land
        // as a genuine beat, not get swallowed or spoken literally.
        output = output.replacingOccurrences(of: "…", with: ",")
        output = output.replacingOccurrences(of: "...", with: ",")

        // Apply Onyx-specific timing shaping.
        // DISABLED for cloud TTS — this was built specifically to
        // compensate for AVSpeechSynthesizer's tendency to rush through
        // sentence transitions. Chirp 3: HD and Neural2 are both
        // LLM-driven neural models trained on natural conversational
        // speech, and likely already pace short statements and pre-
        // question pauses reasonably well on their own. Manually
        // inserting extra commas on top of an engine that already
        // handles pacing risks over-punctuating — exaggerated pauses
        // that weren't needed. Re-enable this one line if real listening
        // tests show Onyx's comedic timing is actually being lost.
        // output = applyOnyxTiming(output)

        // Fix pronunciation of slang/abbreviations that AVSpeechSynthesizer
        // reads letter-by-letter or gets wrong by default. This only affects
        // the spoken version — the text bubble still shows the original slang.
        output = applyPronunciationFixes(output)

        // Ensure clean terminal punctuation. AVSpeechSynthesizer sometimes
        // produces a warble or rushed/clipped sound on the last syllable
        // when an utterance doesn't end with clear punctuation — the engine's
        // prosody model doesn't get a clean "this sentence is ending" signal.
        // A trailing period gives it that landing point.
        output = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = output.last, !".!?".contains(last) {
            output += "."
        }

        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Pronunciation fixes
    /// AVSpeechSynthesizer doesn't know slang/abbreviations by default and
    /// often spells them out letter by letter ("fr" becomes "F R") instead
    /// of speaking them naturally. This maps common terms to their spoken
    /// phonetic form so voice output matches what a person would actually
    /// say out loud, not what's typed. Word-boundary matching so this
    /// doesn't corrupt substrings inside other words.
    private static func applyPronunciationFixes(_ text: String) -> String {
        var output = text

        let replacements: [(String, String)] = [
            ("fr fr", "for real for real"),
            ("fr", "for real"),
            ("fw", "mess with"),
            ("ngl", "not gonna lie"),
            ("ong", "on god"),
            ("idk", "I don't know"),
            ("idc", "I don't care"),
            ("tbh", "to be honest"),
            ("rn", "right now"),
            ("smh", "shaking my head"),
            ("lmao", "laughing"),
            ("lol", "laughing"),
            ("nvm", "never mind"),
            ("wyd", "what are you doing"),
            ("hbu", "how about you"),
            ("btw", "by the way"),
        ]

        for (slang, spoken) in replacements {
            let pattern = #"\b\#(NSRegularExpression.escapedPattern(for: slang))\b"#
            output = output.replacingOccurrences(
                of: pattern,
                with: spoken,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return output
    }

    // MARK: - Onyx timing shaping
    /// Inserts pause cues that shape AVSpeechSynthesizer's delivery to
    /// match Onyx's comedic timing — specifically:
    /// 1. Weight after short sharp statements before a redirect question.
    /// 2. A beat after dry one-liners so they land before the next line.
    /// 3. Slight pause before "What" redirects so they don't blur into
    ///    the preceding dismissal.
    private static func applyOnyxTiming(_ text: String) -> String {
        var output = text

        // Split into sentences and process each transition.
        // The key insight: Onyx's lines are often two parts —
        // a dismissal/statement + a redirect. The pause between them
        // is where the personality lives.

        // Pattern: short sentence (≤5 words) followed by a question.
        // Insert a breath comma after the period so TTS pauses there.
        // e.g. "Not today. What do you need?"
        //   → "Not today,. What do you need?"  (comma forces a dip)
        // Actually AVSpeechSynthesizer pauses more on ", " than "."
        // so we replace ". " between a short stmt and a question with ", "
        output = replaceShortStatementPeriods(output)

        // "And yet." / "Obviously." / "Fine." — iconic one-word responses
        // that need silence after them. Add a comma before the period so
        // TTS doesn't rush past them.
        let punchWords = ["And yet", "Obviously", "Fine", "Sure", "Still here", "Noted"]
        for word in punchWords {
            // "And yet." → "And yet,."
            output = output.replacingOccurrences(
                of: "\(word).",
                with: "\(word),."
            )
        }

        // "Talk." on its own — needs weight, not a rush.
        output = output.replacingOccurrences(of: " Talk.", with: " Talk,.")

        // Questions that are really redirects ("What do you need?",
        // "What happened?" etc) — slight softening comma before "What"
        // when it follows a period, so TTS drops pitch before the question.
        output = output.replacingOccurrences(of: ". What", with: ", what")
        output = output.replacingOccurrences(of: ". Pick", with: ", pick")
        output = output.replacingOccurrences(of: ". Say", with: ", say")
        output = output.replacingOccurrences(of: ". Try", with: ", try")

        return output
    }

    // Replaces ". " between a short statement (≤5 words) and the next
    // sentence with ", " to get AVSpeechSynthesizer to dip and pause
    // rather than rushing the transition.
    private static func replaceShortStatementPeriods(_ text: String) -> String {
        let sentencePattern = try? NSRegularExpression(
            pattern: #"(\b(?:\w+ ){0,4}\w+)\. ([A-Z])"#,
            options: []
        )
        guard let regex = sentencePattern else { return text }

        var result = text
        let range = NSRange(result.startIndex..., in: result)
        // Work through matches in reverse so replacement indices stay valid.
        let matches = regex.matches(in: result, range: range).reversed()

        for match in matches {
            guard let statementRange = Range(match.range(at: 1), in: result),
                  let fullRange = Range(match.range, in: result) else { continue }

            let statement = String(result[statementRange])
            let wordCount = statement.split(separator: " ").count

            // Only reshape short punchy statements — longer ones have
            // natural flow already and don't need the comma treatment.
            if wordCount <= 4 {
                let fullMatch = String(result[fullRange])
                // Replace ". X" with ", X" (lowercase next word for flow)
                let reshaped = fullMatch.replacingOccurrences(
                    of: ". ",
                    with: ", ",
                    range: fullMatch.range(
                        of: ". ",
                        options: .backwards
                    )
                )
                result.replaceSubrange(fullRange, with: reshaped)
            }
        }
        return result
    }
}
