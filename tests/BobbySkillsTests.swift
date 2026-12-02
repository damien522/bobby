import Foundation

@main
enum BobbySkillsTests {
    static func main() {
        let s = BobbySkill.parse("---\nname: traduction\ndescription: \"Traduire un texte\"\n---\nTu traduis.", fallbackName: "x")!
        assert(s.name == "traduction" && s.description == "Traduire un texte" && s.body == "Tu traduis.")
        // No front matter: the folder's name, the whole text as instructions.
        let bare = BobbySkill.parse("Juste des consignes.", fallbackName: "dossier")!
        assert(bare.name == "dossier" && bare.body == "Juste des consignes.")
        // No instructions: no skill.
        assert(BobbySkill.parse("---\nname: vide\n---\n", fallbackName: "v") == nil)
        let builtIn = BobbySkill.parse(BobbySkills.defaults[0].1, fallbackName: "?")!
        assert(builtIn.name == "traduction" && builtIn.body.hasPrefix("Tu traduis"))
        print("BobbySkills tests: all passed")
    }
}
