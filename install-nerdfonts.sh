#!/usr/bin/env bash
set -euo pipefail

# termux first: it reports uname Linux, so Linux must never win there.
OS=""
case "${PREFIX:-}" in
  *com.termux*) OS=termux ;;
esac
if [[ -z $OS ]]; then
  case "$(uname -s)" in
    Darwin) OS=macos ;;
    Linux) OS=linux ;;
    *)
      echo "error: unsupported OS: $(uname -s) (supported: termux, macos, linux)" >&2
      exit 1
      ;;
  esac
fi

termux_pkg() {
  case "$1" in
    unzip) echo unzip ;;
    mkdir | find | cp | mv | mktemp) echo coreutils ;;
    *) echo "$1" ;;
  esac
}

require_cmd() {
  local cmd
  for cmd in "$@"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      echo "error: required command not found: $cmd" >&2
      if [[ $OS == termux ]]; then
        echo "hint: pkg install $(termux_pkg "$cmd")" >&2
      fi
      exit 1
    fi
  done
}

require_download() {
  if command -v curl >/dev/null 2>&1; then
    DOWNLOAD_CMD=curl
  elif command -v wget >/dev/null 2>&1; then
    DOWNLOAD_CMD=wget
  else
    echo "error: required command not found: curl or wget" >&2
    exit 1
  fi
}

download() {
  local url=$1
  local dest=$2
  case "$DOWNLOAD_CMD" in
    curl) curl -fsSL "$url" -o "$dest" ;;
    wget) wget -q "$url" -O "$dest" ;;
  esac
}

declare -a fonts=(
  AnonymousPro
  FiraCode
  Hack
  InconsolataGo
  NerdFontsSymbolsOnly
  UbuntuMono
)

fonts_dir=""
conf_dir=""
font_dst=""
case "$OS" in
  termux)
    # Termux loads exactly one font file, so install the first entry only.
    fonts=("${fonts[0]}")
    font_dst="${HOME}/.termux/font.ttf"
    ;;
  macos)
    fonts_dir="${HOME}/Library/Fonts"
    ;;
  linux)
    fonts_dir="${HOME}/.local/share/fonts"
    # fontconfig only loads .conf files from its conf.d directories, not from font dirs.
    conf_dir="${XDG_CONFIG_HOME:-${HOME}/.config}/fontconfig/conf.d"
    ;;
esac

require_cmd mkdir mktemp mv cp find unzip
if [[ $OS == linux ]]; then
  require_cmd fc-cache
fi
require_download

# Prefer a single-width regular face: Termux has no fontconfig to pick one.
pick_regular() {
  local dir=$1 font=$2 pattern f
  for pattern in '*NerdFontMono-Regular.ttf' '*NerdFont-Regular.ttf' '*-Regular.ttf'; do
    for f in "$dir"/$pattern; do
      [[ -e $f ]] || continue
      printf '%s\n' "$f"
      return 0
    done
  done
  for f in "$dir"/*.ttf; do
    [[ -e $f ]] || continue
    case "$f" in *'Windows Compatible'*) continue ;; esac
    printf '%s\n' "$f"
    return 0
  done
  echo "error: no regular TTF in ${font}.zip" >&2
  return 1
}

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

case "$OS" in
  termux) mkdir -p "$(dirname "$font_dst")" ;;
  macos) mkdir -p "$fonts_dir" ;;
  linux) mkdir -p "$fonts_dir" "$conf_dir" ;;
esac

for font in "${fonts[@]}"; do
  echo "Installing $font"
  zip_file="${tmp_dir}/${font}.zip"
  download_url="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/${font}.zip"
  download "$download_url" "$zip_file"

  if [[ $OS == termux ]]; then
    extract_dir="${tmp_dir}/${font}"
    mkdir -p "$extract_dir"
    rc=0
    unzip -oq "$zip_file" -d "$extract_dir" '*.ttf' 2>"${tmp_dir}/unzip.err" || rc=$?
    if [[ $rc -ne 0 && $rc -ne 11 ]]; then
      cat "${tmp_dir}/unzip.err" >&2
      exit 1
    fi
    cp -f "$(pick_regular "$extract_dir" "$font")" "$font_dst"
    continue
  fi

  # Extract only what belongs in the font dir. Exit 11 means a pattern had no
  # match in this archive (e.g. no .otf or .conf), which is expected.
  if [[ $OS == linux ]]; then
    patterns=('*.ttf' '*.otf' '*.conf')
  else
    patterns=('*.ttf' '*.otf')
  fi
  rc=0
  unzip -oq "$zip_file" -d "$fonts_dir" "${patterns[@]}" 2>"${tmp_dir}/unzip.err" || rc=$?
  if [[ $rc -ne 0 && $rc -ne 11 ]]; then
    cat "${tmp_dir}/unzip.err" >&2
    exit 1
  fi
done

if [[ $OS == termux ]]; then
  if command -v termux-reload-settings >/dev/null 2>&1; then
    termux-reload-settings
  fi
  echo "Nerd Font installed: $font_dst"
  exit 0
fi

find "$fonts_dir" -name '*Windows Compatible*' -delete

if [[ $OS == linux ]]; then
  for conf in "$fonts_dir"/*.conf; do
    [[ -e $conf ]] || continue
    mv -f "$conf" "$conf_dir/"
  done
  fc-cache -f "$fonts_dir"
fi

echo "Nerd Fonts installed in $fonts_dir"
