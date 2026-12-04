#!/bin/sh
# gbos-catalog: catalogo delle app grafiche di Debian per il launcher di Googlebook OS (eseguito DENTRO Debian, come
# root, da gbos-linux.sh apps). Scrive in $1 (cartella): apps.tsv (id<TAB>nome) e icons/<id>.png (192x192).
# Solo app vere: Type=Application, non NoDisplay/Hidden, non da terminale (Terminal=true), con Exec.
OUT=${1:-/tmp/gbos-catalog}
rm -rf "$OUT"; mkdir -p "$OUT/icons"
: > "$OUT/apps.tsv"

icon_png() {   # icon_png <nome o percorso> <destinazione.png>
  i=$1; d=$2
  case $i in
    /*) f=$i ;;
    *) f=""
       # icone delle app Flatpak (Flathub): cartelle esportate dell'utente e di sistema
       for dir in /usr/share/icons/hicolor /home/*/.local/share/flatpak/exports/share/icons/hicolor \
                  /var/lib/flatpak/exports/share/icons/hicolor /usr/share/icons/Adwaita /usr/share/icons/AdwaitaLegacy \
                  /usr/share/pixmaps; do
         [ -d "$dir" ] || continue
         for s in scalable 512x512 256x256 192x192 128x128 96x96 64x64 48x48 32x32; do
           for e in svg png xpm; do
             c=$(find "$dir" -path "*$s*" -name "$i.$e" 2>/dev/null | head -1)
             [ -n "$c" ] && { f=$c; break 3; }
           done
         done
         c=$(find "$dir" -maxdepth 1 -name "$i.*" 2>/dev/null | head -1); [ -n "$c" ] && { f=$c; break; }
       done ;;
  esac
  [ -n "$f" ] && [ -f "$f" ] || return 1
  case $f in
    *.svg|*.svgz) rsvg-convert -w 192 -h 192 -o "$d" "$f" 2>/dev/null ;;
    *.png) cp "$f" "$d" ;;
    *) return 1 ;;
  esac
}

# dal più specifico: una versione in /usr/local o nella home sostituisce quella di sistema (stesso id)
seen=" "
for f in /home/*/.local/share/applications/*.desktop /usr/local/share/applications/*.desktop \
         /home/*/.local/share/flatpak/exports/share/applications/*.desktop \
         /var/lib/flatpak/exports/share/applications/*.desktop /usr/share/applications/*.desktop; do
  [ -f "$f" ] || continue
  case "$seen" in *" $(basename "$f" .desktop) "*) continue ;; esac
  seen="$seen$(basename "$f" .desktop) "
  # solo la sezione [Desktop Entry]
  sec=$(sed -n '/^\[Desktop Entry\]/,/^\[/p' "$f")
  get() { printf '%s\n' "$sec" | sed -n "s/^$1=//p" | head -1; }
  [ "$(get Type)" = Application ] || continue
  [ "$(get NoDisplay)" = true ] && continue
  [ "$(get Hidden)" = true ] && continue
  [ "$(get Terminal)" = true ] && continue
  [ -n "$(get Exec)" ] || continue
  id=$(basename "$f" .desktop)
  name=$(get Name); [ -n "$name" ] || name=$id
  icon_png "$(get Icon)" "$OUT/icons/$id.png" || rm -f "$OUT/icons/$id.png"
  printf '%s\t%s\n' "$id" "$name" >> "$OUT/apps.tsv"
done
sort -t "$(printf '\t')" -k2 -f "$OUT/apps.tsv" -o "$OUT/apps.tsv"
