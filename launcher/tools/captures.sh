#!/bin/bash
# Photographs the launcher window in each state, off screen (Debug build only), against a local Worker
# (wrangler dev on 127.0.0.1:8787) and fake game folders. Usage: bash tools/captures.sh <output folder>
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$HERE/out/captures}"
EXE="$HERE/src/Launcher.App/bin/Debug/net10.0-windows/win-x64/GuildBankWatchLauncher.exe"
KEY="BCDzzsaTrfTTofWLsMpbnCf4B9SOyfk9HAIz1f/BtlhkC5LrPmYgVHyB+7QjLzQXkgWbHEjXhpzSjZtYg6KX1oY="
WORK="$(mktemp -d)"
mkdir -p "$OUT"

game() {   # game <drive> <addon version or empty> [officer|member : what the addon's save says]
  local f="$WORK/$1/World of Warcraft/_forever_"
  mkdir -p "$f/Interface/AddOns/AutreAddon" "$f/WTF/Account/COMPTE/SavedVariables" "$f/Logs"
  echo "## Title: Autre" > "$f/Interface/AddOns/AutreAddon/AutreAddon.toc"
  echo "faux jeu" > "$f/Wow.exe"
  if [ -n "$2" ]; then
    mkdir -p "$f/Interface/AddOns/GuildBankWatch"
    printf '## Interface: 16001\n## Version: %s\n' "$2" > "$f/Interface/AddOns/GuildBankWatch/GuildBankWatch.toc"
    echo "-- sauvegarde" > "$f/WTF/Account/COMPTE/SavedVariables/GuildBankWatch.lua"
  fi
  if [ "$3" = officer ] || [ "$3" = member ]; then
    local seen=true; [ "$3" = member ] && seen=false
    printf 'GuildBankWatchDB = {\n["viewers"] = {\n["Perso-Realm"] = %s,\n},\n}\n' "$seen" > "$f/WTF/Account/COMPTE/SavedVariables/GuildBankWatch.lua"
  fi
}

shot() {   # shot <name> <drive> [action]
  mkdir -p "$WORK/data-$1" "$WORK/desk-$1"
  GBW_TEST_SERVER="http://127.0.0.1:8787/" GBW_TEST_KEY="$KEY" GBW_TEST_ROOTS="$(cygpath -w "$WORK/$2")" \
  GBW_TEST_DESKTOP="$(cygpath -w "$WORK/desk-$1")" GBW_TEST_DATA="$(cygpath -w "$WORK/data-$1")" \
  GBW_TEST_CAPTURE="$(cygpath -w "$OUT/$1.png")" GBW_TEST_ACTION="${3:-}" "$EXE"
  echo "capture : $1"
}

game install ""; game update "2.2.1"; game uptodate "2.2.2"; mkdir -p "$WORK/vide/Jeux"
game officer "2.4.0" officer; game member "2.4.0" member
shot 1_installer install
shot 2_mise_a_jour update
shot 3_en_cours update busy
shot 4_a_jour uptodate
shot 5_logs uptodate logs
shot 6_introuvable vide
shot 7_desinstaller uptodate uninstall-dialog
shot 8_installe install install
shot 9_theme_point_rouge officer
shot 10_theme_page officer theme
shot 11_theme_choisi officer theme-chosen
shot 12_membre_sans_theme member
rm -rf "$WORK"
