# BOBBY

Bobby lives in the MacBook notch and follows your AI coding agents (Claude Code, Codex and more): what they are doing, when they need your OK, and when they are done. Mac only, for personal use.

## Installer Bobby sur un nouveau Mac

Donner ce lien à son agent (Claude Code, Codex…) et lui dire « installe Bobby ». Il fait tout seul : il télécharge Xcode, Homebrew, xcodegen et cmake s'il le faut, compile Bobby, l'installe et active la mise à jour automatique (instructions pour l'agent : CLAUDE.md, aussi lu comme AGENTS.md).

La personne n'intervient que là où macOS l'exige, et l'agent lui dit quoi faire :
- **Xcode** : cliquer sur « Obtenir » dans l'App Store qu'il ouvre (gratuit, environ 10 Go), puis ouvrir Xcode une fois.
- **Mot de passe du Mac** : coller une ligne dans l'app Terminal et taper son mot de passe (pour Homebrew et le réglage de Xcode).

À la main, c'est la même chose :
```
git clone https://github.com/damien522/bobby.git ~/Developer/bobby && cd ~/Developer/bobby
./scripts/install-bobby.sh && ./scripts/setup-auto-update.sh
```
Au premier lancement, Bobby guide pour le profil, les permissions, les touches, les modèles (environ 4,8 Go) et la voix ; puis Réglages → Agents installe les hooks de Claude Code (et de Codex). Claude Code et/ou Codex doivent être installés et connectés au compte de la personne.

Tout le réglage après l'installation (premier lancement, agents, raccourcis, Meet, données) : **[docs/CONFIGURATION.md](docs/CONFIGURATION.md)**.

Mises à jour : chaque nuit à 4 h, toutes seules (`./scripts/auto-update.sh` pour le faire tout de suite).

Rien de personnel n'est dans le dépôt : le profil, les agents, la voix clonée, les modèles et l'historique restent dans `~/Library/Application Support/NotchBuddy` sur chaque Mac.

## License

The source code is under the MIT License: see [LICENSE](LICENSE). Bobby's name, character, icons and sounds: see [LICENSE-ASSETS.md](LICENSE-ASSETS.md).
