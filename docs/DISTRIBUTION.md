# Donner Bobby à un autre Mac

**Voie simple (choisie) : par GitHub.** Ton associé donne le lien du dépôt à Claude Code, qui suit le README (« Installer Bobby sur un nouveau Mac ») : un certificat local est créé sur son Mac, rien à payer. La voie ci-dessous (Developer ID et notarisation) ne sert que pour envoyer un fichier .dmg tout prêt.

Aujourd'hui, Bobby est signé avec « Bobby Local Signing », un certificat qui n'existe que sur ton Mac. Sur un autre Mac, macOS le bloque. Pour que ton associé l'ouvre normalement, il faut le signer avec un **Developer ID** d'Apple et le faire **notariser** (vérifier par Apple). Le script `scripts/release-bobby.sh` fait tout ; il te manque seulement le compte.

## 1. Ce que toi seul peux faire (une fois)

1. **Compte Apple Developer** : <https://developer.apple.com/programs/> → « Enroll ». 99 $ par an. C'est un achat : à faire toi-même.
2. **Le certificat** : Xcode → Réglages → Comptes → ton Apple ID → « Gérer les certificats » → **+** → « Developer ID Application ». Son nom ressemble à `Developer ID Application: Damien … (ABCDE12345)`.
3. **Le mot de passe pour la notarisation** : sur <https://account.apple.com>, « Mots de passe pour app » → en créer un nommé « bobby-notary ». Puis, dans le Terminal, tape toi-même (le mot de passe ne doit jamais être écrit ailleurs) :

   ```
   xcrun notarytool store-credentials bobby-notary --apple-id TON@EMAIL --team-id ABCDE12345
   ```

   Il te demande le mot de passe d'app et le garde dans ton trousseau.

## 2. Fabriquer la version à envoyer (à chaque version)

```
IDENTITY="Developer ID Application: Damien … (ABCDE12345)" NOTARY_PROFILE=bobby-notary ./scripts/release-bobby.sh
```

Il compile, signe (l'app, la voix locale et le cerveau de l'appel), envoie à Apple, attend sa réponse (quelques minutes) et produit **`build/Bobby.dmg`**.

Essai sans Apple (déjà vérifié avec ton certificat local) : `IDENTITY="Bobby Local Signing" SKIP_NOTARIZE=1 ./scripts/release-bobby.sh`.

## 3. Chez ton associé

1. Ouvrir `Bobby.dmg`, glisser Bobby dans Applications, l'ouvrir.
2. Le **premier lancement** le guide : profil, permissions, touches, modèles (à télécharger depuis l'app, environ 4,8 Go en tout), voix.
3. Il lui faut **Claude Code** (et/ou Codex) installé et connecté à **son** abonnement : Bobby s'en sert pour la touche fn, les agents et les sous-agents.
4. Les hooks (le suivi de ses sessions dans l'encoche) s'installent depuis Réglages → Agents.

## Ce qui ne part pas avec l'app

Ton profil, tes agents, ta voix clonée, tes modèles et ton historique restent sur ton Mac (dossier `~/Library/Application Support/NotchBuddy`). Ton associé part de zéro.
