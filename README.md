# BOBBY

Bobby lives in the MacBook notch and follows your AI coding agents (Claude Code, Codex and more): what they are doing, when they need your OK, and when they are done. Mac only, for personal use.

## Installer Bobby sur un nouveau Mac

Le plus simple : donner le lien de ce dépôt à Claude Code et lui dire « installe Bobby » ; il suit ces étapes (voir aussi CLAUDE.md).

1. **Prérequis** (une fois) : macOS 15 ou plus récent, un Mac Apple silicon, **Xcode** (App Store, ouvert une fois pour accepter la licence), puis `brew install xcodegen cmake`.
2. **Cloner et installer** :
   ```
   git clone <ce dépôt> bobby && cd bobby
   ./scripts/install-bobby.sh
   ```
   Le script crée une fois un certificat local « Bobby Local Signing » dans le trousseau (pour que macOS garde les permissions de Bobby d'une version à l'autre), compile Bobby, sa voix locale et le cerveau de l'appel (quelques minutes la première fois), l'installe dans /Applications et le lance.
3. **Premier lancement** : Bobby guide pour le profil, les permissions, les touches, les modèles (téléchargés depuis l'app, environ 4,8 Go) et la voix.
4. **Le suivi des sessions** : Réglages → Agents → installer les hooks de Claude Code (et de Codex si utilisé).
5. **Abonnements** : Claude Code (et/ou Codex) installé et connecté au compte de la personne ; Bobby s'en sert pour la touche fn, les agents et les sous-agents.

Mettre à jour plus tard : `git pull && ./scripts/install-bobby.sh`.

Rien de personnel n'est dans le dépôt : le profil, les agents, la voix clonée, les modèles et l'historique restent dans `~/Library/Application Support/NotchBuddy` sur chaque Mac.

## License

The source code is under the MIT License: see [LICENSE](LICENSE). Bobby's name, character, icons and sounds: see [LICENSE-ASSETS.md](LICENSE-ASSETS.md).
