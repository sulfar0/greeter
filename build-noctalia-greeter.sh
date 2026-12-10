#!/usr/bin/env bash
set -Eeuo pipefail

UPSTREAM_URL="${NOCTALIA_GREETER_UPSTREAM_URL:-https://github.com/noctalia-dev/noctalia-greeter.git}"
UPSTREAM_BRANCH="${NOCTALIA_GREETER_BRANCH:-main}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
OVERLAY_PATCH="$SCRIPT_DIR/noctalia-greeter-radova.patch"
WALLPAPER_FILE="$SCRIPT_DIR/radova-wallpaper-greeter.png"

if [[ ! -f "$OVERLAY_PATCH" ]]; then
  printf 'ERROR: Local changes patch not found: %s\n' "$OVERLAY_PATCH" >&2
  exit 1
fi

if [[ ! -f "$WALLPAPER_FILE" ]]; then
  printf 'ERROR: Radova wallpaper not found: %s\n' "$WALLPAPER_FILE" >&2
  exit 1
fi

if (( EUID != 0 )) && ! command -v sudo >/dev/null 2>&1; then
  printf 'ERROR: sudo is required to install Noctalia Greeter.\n' >&2
  exit 1
fi

run_privileged() {
  if (( EUID == 0 )); then
    "$@"
  elif [[ -n "${SUDO_ASKPASS:-}" && -x "$SUDO_ASKPASS" ]]; then
    sudo -A "$@"
  elif [[ -t 0 || -t 2 ]]; then
    sudo "$@"
  else
    printf 'ERROR: Run this script from an interactive terminal or configure SUDO_ASKPASS.\n' >&2
    return 1
  fi
}

configure_greetd_session() {
  local config_file="/etc/greetd/config.toml"
  local session_bin="/usr/bin/noctalia-greeter-session"

  printf '==> Configuring greetd to use Noctalia Greeter...\n'
  run_privileged bash -s -- "$config_file" "$session_bin" <<'ROOT_SCRIPT'
set -Eeuo pipefail

config_file="$1"
session_bin="$2"

if [[ ! -f "$config_file" || -L "$config_file" ]]; then
  printf 'ERROR: greetd config not found or is not a regular file: %s\n' "$config_file" >&2
  exit 1
fi

if [[ ! -x "$session_bin" ]]; then
  printf 'ERROR: Noctalia Greeter session launcher not found: %s\n' "$session_bin" >&2
  exit 1
fi

temporary_file="$(mktemp "${config_file}.tmp.XXXXXX")"
trap 'rm -f -- "$temporary_file"' EXIT

if ! awk -v session_bin="$session_bin" '
  /^[[:space:]]*\[default_session\][[:space:]]*([#].*)?$/ {
    in_default = 1
    found_section = 1
    print
    next
  }
  in_default && /^[[:space:]]*\[/ {
    in_default = 0
  }
  in_default && /^[[:space:]]*command[[:space:]]*=/ {
    if ($0 ~ /agreety|noctalia-greeter-session/) {
      print "command = \"" session_bin "\""
      updated = 1
      next
    }
    incompatible_command = 1
  }
  { print }
  END {
    if (!found_section) {
      print "ERROR: [default_session] was not found in greetd config." > "/dev/stderr"
      exit 1
    }
    if (incompatible_command) {
      print "ERROR: The existing greetd command is custom; refusing to replace it automatically." > "/dev/stderr"
      exit 1
    }
    if (!updated) {
      print "ERROR: No agreety or Noctalia command was found in [default_session]." > "/dev/stderr"
      exit 1
    }
  }
' "$config_file" > "$temporary_file"; then
  exit 1
fi

if cmp -s "$config_file" "$temporary_file"; then
  printf '==> greetd already uses Noctalia Greeter.\n'
  exit 0
fi

backup_file="${config_file}.bak.$(date +%Y%m%d%H%M%S).$$"
chown --reference="$config_file" "$temporary_file"
chmod --reference="$config_file" "$temporary_file"
cp -a -- "$config_file" "$backup_file"
mv -f -- "$temporary_file" "$config_file"
trap - EXIT
printf '==> Updated %s (backup: %s).\n' "$config_file" "$backup_file"
ROOT_SCRIPT
}

configure_greeter_wallpaper() {
  printf '==> Installing Radova wallpaper and configuring the greeter...\n'
  run_privileged bash -s -- "$WALLPAPER_FILE" <<'ROOT_SCRIPT'
set -Eeuo pipefail

wallpaper_file="$1"
state_dir="/var/lib/noctalia-greeter"
apply_appearance="/usr/bin/noctalia-greeter-apply-appearance"
config_file="$state_dir/greeter.toml"
wallpaper_path="$state_dir/radova-wallpaper-greeter.png"

"$apply_appearance" --setup-system
greeter_user="$("$apply_appearance" --print-greeter-user)"
if ! id "$greeter_user" >/dev/null 2>&1; then
  printf 'ERROR: Greeter account does not exist: %s\n' "$greeter_user" >&2
  exit 1
fi
greeter_group="$(id -gn "$greeter_user")"

install -o "$greeter_user" -g "$greeter_group" -m 0644 -- "$wallpaper_file" "$wallpaper_path"

temporary_file="$(mktemp "${config_file}.tmp.XXXXXX")"
trap 'rm -f -- "$temporary_file"' EXIT

awk -v wallpaper_path="$wallpaper_path" '
  function add_missing_hide_logo() {
    if (!hide_logo_set) {
      print "hide_logo = true"
      hide_logo_set = 1
    }
  }
  function add_missing_wallpaper_keys() {
    if (!path_set) {
      print "path = \"" wallpaper_path "\""
      path_set = 1
    }
    if (!fill_mode_set) {
      print "fill_mode = \"crop\""
      fill_mode_set = 1
    }
  }
  /^[[:space:]]*\[appearance\][[:space:]]*(#.*)?$/ {
    if (in_appearance) {
      add_missing_hide_logo()
    }
    in_appearance = 1
    found_appearance = 1
    print
    next
  }
  /^[[:space:]]*\[appearance\.wallpaper\][[:space:]]*(#.*)?$/ {
    if (in_appearance) {
      add_missing_hide_logo()
    }
    if (!found_appearance) {
      print "[appearance]"
      print "hide_logo = true"
      found_appearance = 1
    }
    in_appearance = 0
    in_wallpaper = 1
    found_wallpaper = 1
    print
    next
  }
  /^[[:space:]]*\[/ {
    if (in_appearance) {
      add_missing_hide_logo()
      in_appearance = 0
    }
    if (!found_appearance && $0 ~ /^[[:space:]]*\[appearance\./) {
      print "[appearance]"
      print "hide_logo = true"
      found_appearance = 1
      hide_logo_set = 1
    }
  }
  in_appearance && /^[[:space:]]*hide_logo[[:space:]]*=/ {
    if (!hide_logo_set) {
      print "hide_logo = true"
      hide_logo_set = 1
    }
    next
  }
  in_wallpaper && /^[[:space:]]*\[/ {
    add_missing_wallpaper_keys()
    in_wallpaper = 0
  }
  in_wallpaper && /^[[:space:]]*path[[:space:]]*=/ {
    if (!path_set) {
      print "path = \"" wallpaper_path "\""
      path_set = 1
    }
    next
  }
  in_wallpaper && /^[[:space:]]*fill_mode[[:space:]]*=/ {
    if (!fill_mode_set) {
      print "fill_mode = \"crop\""
      fill_mode_set = 1
    }
    next
  }
  { print }
  END {
    if (in_appearance) {
      add_missing_hide_logo()
    } else if (!found_appearance) {
      print ""
      print "[appearance]"
      print "hide_logo = true"
    }
    if (in_wallpaper) {
      add_missing_wallpaper_keys()
    } else if (!found_wallpaper) {
      print ""
      print "[appearance.wallpaper]"
      print "path = \"" wallpaper_path "\""
      print "fill_mode = \"crop\""
    }
  }
' "$config_file" > "$temporary_file"

if cmp -s "$config_file" "$temporary_file"; then
  printf '==> Radova wallpaper is configured and the Noctalia logo is hidden.\n'
  exit 0
fi

backup_file="${config_file}.bak.$(date +%Y%m%d%H%M%S).$$"
chown --reference="$config_file" "$temporary_file"
chmod --reference="$config_file" "$temporary_file"
cp -a -- "$config_file" "$backup_file"
mv -f -- "$temporary_file" "$config_file"
trap - EXIT
printf '==> Configured Radova wallpaper and hid the Noctalia logo in %s (backup: %s).\n' "$config_file" "$backup_file"
ROOT_SCRIPT
}

if command -v pacman >/dev/null 2>&1; then
  # Upstream build/runtime packages plus the tools used by this script.
  arch_dependencies=(
    gcc make pkgconf git meson ninja
    greetd dbus
    wayland wayland-protocols wlroots0.20 libinput libglvnd
    freetype2 fontconfig cairo pango harfbuzz libxkbcommon glib2
    tomlplusplus nlohmann-json stb libwebp libjxl librsvg libxml2
  )
  missing_dependencies=()
  for package in "${arch_dependencies[@]}"; do
    if ! pacman -Qq "$package" >/dev/null 2>&1; then
      missing_dependencies+=("$package")
    fi
  done
  if ((${#missing_dependencies[@]})); then
    printf '==> Installing required Arch packages: %s\n' "${missing_dependencies[*]}"
    run_privileged pacman -S --needed "${missing_dependencies[@]}"
  fi
fi

for command_name in git meson ninja pkg-config; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    printf 'ERROR: Required command not found: %s\n' "$command_name" >&2
    exit 1
  fi
done

if ! pkg-config --exists wlroots-0.20; then
  printf 'ERROR: Required build dependency wlroots-0.20 was not found by pkg-config.\n' >&2
  printf 'Arch: sudo pacman -S --needed wlroots0.20\n' >&2
  printf 'Debian/Ubuntu: sudo apt install libwlroots-0.20-dev\n' >&2
  printf 'The CMake message from Meson is a fallback lookup; installing CMake alone does not provide wlroots.\n' >&2
  exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/noctalia-greeter-build.XXXXXX")"
SOURCE_DIR="$WORK_DIR/source"
BUILD_DIR="$WORK_DIR/build"

cleanup() {
  if [[ "${NOCTALIA_GREETER_KEEP_BUILD:-0}" == 1 ]]; then
    printf 'Build files kept at: %s\n' "$WORK_DIR"
  else
    rm -rf -- "$WORK_DIR"
  fi
}
trap cleanup EXIT

printf '==> Cloning Noctalia Greeter %s from %s...\n' "$UPSTREAM_BRANCH" "$UPSTREAM_URL"
git clone --branch "$UPSTREAM_BRANCH" "$UPSTREAM_URL" "$SOURCE_DIR"

printf '==> Reapplying local greeter changes...\n'
if ! git -C "$SOURCE_DIR" apply --3way --index --quiet --whitespace=nowarn "$OVERLAY_PATCH"; then
  printf 'ERROR: Local changes conflict with the upstream update.\n' >&2
  printf 'Review %s against the new upstream version before rebuilding.\n' "$OVERLAY_PATCH" >&2
  exit 1
fi

printf '==> Configuring and building a release version...\n'
meson setup "$BUILD_DIR" "$SOURCE_DIR" --prefix=/usr --buildtype=release
ninja -C "$BUILD_DIR"

printf '==> Running the upstream test suite...\n'
meson test -C "$BUILD_DIR" --print-errorlogs

printf '==> Installing Noctalia Greeter...\n'
run_privileged meson install -C "$BUILD_DIR"

configure_greetd_session
configure_greeter_wallpaper

printf '==> Installed and configured greetd. PAM and greetd service state were not changed.\n'
