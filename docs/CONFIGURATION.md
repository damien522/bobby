# Configurer Bobby

Ce guide suit Bobby après l'installation : le premier lancement, puis les réglages utiles. Rien n'est obligatoire en dehors du premier lancement : chaque option se change plus tard.

## 1. Le premier lancement (6 étapes)

Bobby ouvre une fenêtre de bienvenue une seule fois. Pour la revoir : Hub → Profil → « Show again ».

1. **Salut, moi c'est Bobby** : présentation. Il n'y a pas de compte à créer : Bobby utilise les abonnements Claude et Codex déjà connectés sur le Mac.
2. **Qui es-tu ?** : ton prénom, ce que tu fais, et comment Bobby doit te répondre (ton, longueur). Il s'en sert pour toutes ses réponses.
3. **Ce que j'ai le droit de faire** : clique « Autoriser » pour chaque permission. macOS affiche sa propre fenêtre, c'est à toi de valider.
   - **Micro** : pour parler à Bobby et dicter (obligatoire).
   - **Accessibilité** : pour taper le texte dicté là où tu écris et lire la touche fn (obligatoire).
   - **Reconnaissance vocale** : pour « Hey Bobby ».
   - **Calendrier** et **Enregistrement de l'écran** : optionnels (agenda, captures).
4. **Sur quelles touches ?**
   - **Assistant** (réponse dans l'encoche) : fn, par défaut.
   - **Dictée** (le texte s'écrit là où tu es) : ⌥ droite, par défaut.
   - Autres choix : ⌘ droite, ⌃ droite, fn.
5. **Ce qui tourne sur ton Mac** : télécharge les modèles locaux (rien ne part sur Internet quand ils tournent).
   - **Dictée Parakeet** : environ 650 Mo.
   - **Voix de Bobby, OmniVoice** : 1,4 Go, sert aussi à cloner ta voix.
   - **Cerveau de l'appel, Qwen 3.5 4B** : 2,7 Go, sert aussi aux résumés de fin de session, aux explications des autorisations et aux skills.
   - Plus tard, ces modèles se gèrent dans Hub → Models.
6. **Je parle avec quelle voix ?** : enregistre 6 secondes de ta voix, importe une voix ElevenLabs, ou garde la voix du Mac. Le clonage demande le modèle OmniVoice de l'étape 5.

À la fin : maintiens fn et pose ta question.

## 2. Brancher les agents de code (à faire juste après)

Réglages → **Agents**.

- **Claude Code** : « Installer » pose un petit relais (`~/Library/Application Support/NotchBuddy/nb-hook`) et ajoute les hooks dans `~/.claude/settings.json`. Bobby montre le changement avant de l'écrire : relis-le et confirme.
- **Codex, Gemini, Antigravity, Copilot, OpenCode, Amp, Hermes, Muse** : même principe, un bouton par outil, uniquement pour ceux que tu utilises.
- Une fois branché, Bobby montre chaque session dans l'encoche :
  - ce que l'agent est en train de faire ;
  - les **autorisations** à valider, avec les boutons Autoriser ou Refuser et une explication en mots simples, y compris pour les sessions de l'app Claude ;
  - les **questions** de l'agent ;
  - le **rapport de fin** : ce qui a été fait et les fichiers produits, affiché 45 secondes.
- **Usage du forfait** : « Afficher dans l'encoche ». L'usage Claude (sur 5 heures et sur 7 jours) se lit directement sur ton compte, dès que Claude Code est connecté. Pas besoin du « relais status line » : il reste optionnel. L'usage Codex a son propre interrupteur.

## 3. Les autres réglages

| Onglet | Ce qu'on y règle |
|---|---|
| **Général** | Sons et volume, ouverture au survol, alertes de toutes les sessions, fermeture automatique de l'encoche (15 s par défaut), écran et position, lancement au démarrage du Mac, historique local des sessions (12 semaines), langue (dont français) |
| **Onglets actifs** | Les outils affichés dans l'encoche et celui qui s'affiche en premier |
| **Chat** | Le modèle pour discuter avec Bobby : ton abonnement Claude ou Codex, une clé API (Google, OpenAI, DeepSeek, Qwen, Moonshot), ou un modèle local (Ollama, LM Studio) |
| **Intégrations** | Resend (emails), n8n, Vercel, GitHub, Stripe, Cal.com, Notion, crypto et portefeuille, WhatsApp, Bobbydoro : seulement si tu t'en sers |
| **Voix** | « Hey Bobby », langue d'écoute et de réponse, voix du Mac ou voix locale de Bobby, réglages ElevenLabs, bouton de test |
| **Raccourcis** | Les raccourcis clavier ci-dessous, modifiables |

### Hub (la fenêtre principale)

- **Permissions** : l'état de chaque permission, pour en redonner une.
- **Connectors** : les connecteurs branchés.
- **Skills** : les instructions que le cerveau local charge pour une tâche, comme la traduction. Chaque skill est un fichier `~/Documents/Bobby/Skills/<nom>/SKILL.md` ; le bouton « Edit » l'ouvre.
- **Profil** : ton profil, et la relance de la fenêtre de bienvenue.
- **Models** : les modèles locaux.
- Les pages Dictée, Notes, Insights, Dictionnaire, Snippets et Styles.

## 4. Raccourcis par défaut

| Raccourci | Action |
|---|---|
| fn maintenue | Poser une question à Bobby |
| ⌥ droite maintenue | Dicter du texte |
| ⌃⌥Espace | Chat |
| ⌃⌥N | Nouvelle session Claude Code |
| ⌃⌥] / ⌃⌥[ | Session suivante / précédente |
| ⌃⌥M | Couper le son |
| ⌃⌥T | Ouvrir le terminal de la session |
| ⌘⇧S / ⌘⇧2 | Capture / capture plein écran |

## 5. Google Meet : couper ton micro pendant que tu parles à Bobby

Quand tu maintiens fn pendant un Meet dans Chrome, Bobby coupe ton micro Meet, puis le rallume quand tu relâches. Les autres ne t'entendent pas parler à Bobby.

Ça marche avec Chrome seulement. Il faut une fois activer ce réglage dans Chrome : menu Affichage → Options pour les développeurs → « Autoriser JavaScript à partir des Apple Events ». Ensuite, macOS demande une fois si Bobby peut contrôler Chrome : réponds OK.

## 6. Mises à jour

Si l'agent a lancé `./scripts/setup-auto-update.sh`, Bobby se met à jour seul chaque nuit à 4 h (ou au réveil du Mac).
- Pour mettre à jour tout de suite : `./scripts/auto-update.sh`.
- Le journal de mise à jour est dans `~/Library/Logs/NotchBuddy/auto-update.log`.
- Pour couper la mise à jour automatique : `./scripts/setup-auto-update.sh --remove`.

## 7. Où sont tes données

Tout reste sur ton Mac, et rien n'est dans le dépôt GitHub.

- **Profil, agents, notes, historique** : `~/Library/Application Support/NotchBuddy/`.
- **Fichiers de l'agent et skills** : `~/Documents/Bobby/`.
- **Journaux** : `~/Library/Logs/NotchBuddy/` (fichier principal `nb.log`).
- **Clés API et jetons** : dans le trousseau macOS (service `fr.damien.bobby`), jamais dans un fichier.

## En cas de souci

- **L'encoche ne réagit plus** : quitte et relance Bobby depuis /Applications.
- **Une permission ne marche plus après une mise à jour** : Hub → Permissions, puis redonne-la.
- **L'usage Claude ne s'affiche pas** : lance Claude Code une fois pour qu'il renouvelle sa connexion, puis attends 2 minutes.
- **Envoyer un problème à Damien** : joins `~/Library/Logs/NotchBuddy/nb.log`.
