import Foundation

// MARK: - WakePhrase tests (pure functions, no concurrency)

@main
enum WakePhraseTests {

    static var failures = 0

    static func main() {
        // MARK: split — should match

        // Basic wake phrases (no command)
        checkMatch("ok bobby",              WakePhrase.split("ok bobby"),              cmd: "")
        checkMatch("OK BOBBY",              WakePhrase.split("OK BOBBY"),              cmd: "")
        checkMatch("okay bobby",            WakePhrase.split("okay bobby"),            cmd: "")
        checkMatch("ok kuku",                WakePhrase.split("ok kuku"),                cmd: "")
        checkMatch("ok cou cou",             WakePhrase.split("ok cou cou"),             cmd: "")
        checkMatch("hey bobby",             WakePhrase.split("hey bobby"),             cmd: "")
        checkMatch("Hey Bobby",             WakePhrase.split("Hey Bobby"),             cmd: "")

        // Command extracted from original text (casing/punctuation preserved)
        checkMatch("Okay, Bobby, ajoute GitHub",
                   WakePhrase.split("Okay, Bobby, ajoute GitHub"),             cmd: "ajoute GitHub")
        checkMatch("ok cuckoo add github",
                   WakePhrase.split("ok cuckoo add github"),                    cmd: "add github")
        checkMatch("ok bobby ouvre figma",
                   WakePhrase.split("ok bobby ouvre figma"),                   cmd: "ouvre figma")

        // Apostrophes, hyphens and accents preserved in command
        checkMatch("OK Bobby, mets l'album de Daft Punk",
                   WakePhrase.split("OK Bobby, mets l'album de Daft Punk"),   cmd: "mets l'album de Daft Punk")
        checkMatch("ok bobby qu'est-ce que fait Claude ?",
                   WakePhrase.split("ok bobby qu'est-ce que fait Claude ?"),  cmd: "qu'est-ce que fait Claude ?")

        // Wake anywhere in transcript (word-boundary search)
        checkMatch("euh ok bobby mets de la musique",
                   WakePhrase.split("euh ok bobby mets de la musique"),        cmd: "mets de la musique")
        checkMatch("la chanson dit ok bobby",
                   WakePhrase.split("la chanson dit ok bobby"),                cmd: "") // accepted false positive

        // LAST occurrence wins
        checkMatch("ok bobby search ok bobby play music",
                   WakePhrase.split("ok bobby search ok bobby play music"),   cmd: "play music")

        // Partial word-by-word delivery
        checkNoMatch("ok alone",             WakePhrase.split("ok"))
        checkMatch("ok bobby partial",      WakePhrase.split("ok bobby"),              cmd: "")
        checkMatch("ok bobby with more",    WakePhrase.split("ok bobby mets"),         cmd: "mets")

        // MARK: split — should NOT match
        checkNoMatch("standalone bobby",    WakePhrase.split("bobby"))
        checkNoMatch("standalone BOBBY",    WakePhrase.split("BOBBY"))
        checkNoMatch("partial bobby ça va", WakePhrase.split("bobby ça va"))
        checkNoMatch("bobby comment",       WakePhrase.split("bobby comment tu vas"))
        checkNoMatch("ok google",            WakePhrase.split("ok google"))
        checkNoMatch("hey siri",             WakePhrase.split("hey siri"))
        checkNoMatch("okkkk bobby",         WakePhrase.split("okkkk bobby"))
        checkNoMatch("empty",                WakePhrase.split(""))

        // Summary
        if failures == 0 { print("\n\(total)/\(total) tests passed.") }
        else { print("\n\(failures) test(s) FAILED."); exit(1) }
    }

    static var total = 0

    static func checkMatch(_ label: String, _ r: WakePhrase.SplitResult, cmd: String) {
        total += 1
        if !r.matched {
            print("✗  \(label) — expected match, got no match"); failures += 1; return
        }
        if r.command != cmd {
            print("✗  \(label) — matched ✓ but command \"\(r.command)\" ≠ \"\(cmd)\""); failures += 1; return
        }
        print("✓  \(label)")
    }

    static func checkNoMatch(_ label: String, _ r: WakePhrase.SplitResult) {
        total += 1
        if r.matched { print("✗  \(label) — expected no match, got matched (cmd: \"\(r.command)\")"); failures += 1 }
        else         { print("✓  \(label)") }
    }
}
