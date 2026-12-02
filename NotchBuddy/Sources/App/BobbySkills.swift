#if !APPSTORE
import Foundation

// MARK: - Bobby's skills (for the local brain)
//
// Written instructions the local model loads when a job needs them, the way Claude Code loads its
// skills: ~/Documents/Bobby/Skills/<name>/SKILL.md, with a `name` and a `description` up top. Only
// the names and descriptions sit in the model's tools; the body comes when it calls use_skill.

struct BobbySkill: Equatable {
    let name: String
    let description: String
    let body: String

    /// A SKILL.md: front matter between two `---` lines, then the instructions. Nil without a name.
    static func parse(_ text: String, fallbackName: String) -> BobbySkill? {
        var name = fallbackName, description = "", body = text
        let lines = text.components(separatedBy: "\n")
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            for line in lines[1..<end] {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let key = line[..<colon].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\"'")))
                if key == "name", !value.isEmpty { name = value }
                if key == "description" { description = value }
            }
            body = lines[(end + 1)...].joined(separator: "\n")
        }
        body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || body.isEmpty ? nil : BobbySkill(name: name, description: description, body: body)
    }
}

enum BobbySkills {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Bobby/Skills", isDirectory: true)
    }

    /// Every skill in the folder (the built-in ones written the first time).
    static func all() -> [BobbySkill] {
        installDefaults()
        let dirs = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return dirs.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { dir in
            guard let text = try? String(contentsOf: dir.appendingPathComponent("SKILL.md"), encoding: .utf8) else { return nil }
            return BobbySkill.parse(text, fallbackName: dir.lastPathComponent)
        }
    }

    /// The SKILL.md of a skill (its folder is usually its name).
    static func file(for skill: BobbySkill) -> URL {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let dir = dirs.first { d in
            (try? String(contentsOf: d.appendingPathComponent("SKILL.md"), encoding: .utf8))
                .flatMap { BobbySkill.parse($0, fallbackName: d.lastPathComponent) }?.name == skill.name
        } ?? folder.appendingPathComponent(skill.name)
        return dir.appendingPathComponent("SKILL.md")
    }

    static func named(_ name: String) -> BobbySkill? {
        let wanted = name.lowercased().trimmingCharacters(in: .whitespaces)
        return all().first { $0.name.lowercased() == wanted }
    }

    /// The skills Bobby ships with, written once; the user's edits are never overwritten.
    private static func installDefaults() {
        for (name, text) in defaults {
            let file = folder.appendingPathComponent(name, isDirectory: true).appendingPathComponent("SKILL.md")
            guard !FileManager.default.fileExists(atPath: file.path) else { continue }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? text.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    static let defaults: [(String, String)] = [("traduction", """
        ---
        name: traduction
        description: Traduire un texte (souvent le texte surligné) entre le français et l'anglais, ou vers une langue demandée.
        ---
        Tu traduis le texte donné.

        - Langue : texte en français → anglais américain ; texte dans une autre langue → français. Si une langue est demandée, celle-là.
        - Garde le sens, le ton et le niveau de langue. Phrases naturelles, comme écrites par quelqu'un dont c'est la langue maternelle, pas mot à mot.
        - Garde la mise en forme : retours à la ligne, listes, emojis, liens, chiffres, prix et noms de marque ou de produit tels quels.
        - Anglais américain : orthographe US (color, organize), prix en $ (USD), dates « December 2 ».
        - Réponds uniquement par la traduction : pas de phrase d'introduction, pas de guillemets autour, pas de note.
        """)]
}
#endif
