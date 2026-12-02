#!/bin/sh
# Gets a new Mac ready to build Bobby: Xcode, Homebrew, xcodegen, cmake. Installs what it can by
# itself; when a step needs the person (the App Store, their password), it says exactly what to do
# and exits with code 2. Run it again afterwards: it picks up where it stopped.
# install-bobby.sh calls it first, so « ./scripts/install-bobby.sh » is the only command to know.
set -e
cd "$(dirname "$0")/.."
REPO="$(pwd)"
HUMAN="Ouvre l'app Terminal, colle cette ligne et tape ton mot de passe du Mac quand il le demande :
    cd \"$REPO\" && ./scripts/install-bobby.sh"
need_human() { printf '\n👉 ACTION NÉCESSAIRE\n%s\n\nPuis relance l'"'"'installation.\n' "$1"; exit 2; }
# Started by a person in Terminal (we can ask for the password) or by an agent (we cannot).
interactive() { [ -t 0 ] && [ -t 1 ]; }

# 1. The Mac itself.
[ "$(uname -m)" = arm64 ] || { echo "Bobby demande un Mac Apple silicon (M1 ou plus récent)."; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ] || { echo "Bobby demande macOS 15 ou plus récent : fais la mise à jour dans Réglages Système → Général."; exit 1; }

# 2. Xcode (the full app, not only the command line tools).
if ! xcodebuild -version >/dev/null 2>&1; then
  if [ -d /Applications/Xcode.app ]; then
    if interactive; then
      echo "Xcode est installé : je le règle (mot de passe du Mac demandé)."
      sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
      sudo xcodebuild -license accept
      xcodebuild -runFirstLaunch
    else
      need_human "Xcode est installé mais pas encore réglé. $HUMAN"
    fi
  else
    open "macappstore://apps.apple.com/app/id497799835" 2>/dev/null || true
    need_human "Installe Xcode : l'App Store vient de s'ouvrir sur sa page (gratuit, environ 10 Go, compte 20 à 40 min).
Une fois installé, ouvre Xcode une fois et accepte ce qu'il propose."
  fi
fi

# 3. Homebrew.
[ -x /opt/homebrew/bin/brew ] || {
  if interactive; then
    echo "J'installe Homebrew (mot de passe du Mac demandé)."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  else
    need_human "Il faut installer Homebrew. $HUMAN"
  fi
}
eval "$(/opt/homebrew/bin/brew shellenv)"

# 4. The two build tools (no password needed).
for tool in xcodegen cmake; do
  command -v "$tool" >/dev/null || { echo "J'installe $tool…"; brew install --quiet "$tool"; }
done
echo "✓ Le Mac est prêt pour compiler Bobby."
