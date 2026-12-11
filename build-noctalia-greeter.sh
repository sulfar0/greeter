#!/usr/bin/env bash
set -Eeuo pipefail

UPSTREAM_URL="${NOCTALIA_GREETER_UPSTREAM_URL:-https://github.com/noctalia-dev/noctalia-greeter.git}"
UPSTREAM_BRANCH="${NOCTALIA_GREETER_BRANCH:-main}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
OVERLAY_PATCH="$SCRIPT_DIR/noctalia-greeter-radova.patch"
WALLPAPER_FILE="$SCRIPT_DIR/radova-wallpaper-greeter.png"
PKGBUILD_FILE="$SCRIPT_DIR/PKGBUILD"

if [[ ! -f "$OVERLAY_PATCH" ]]; then
  printf 'ERROR: Local changes patch not found: %s\n' "$OVERLAY_PATCH" >&2
  exit 1
fi

if [[ ! -f "$WALLPAPER_FILE" ]]; then
  printf 'ERROR: Radova wallpaper not found: %s\n' "$WALLPAPER_FILE" >&2
  exit 1
fi

if [[ ! -f "$PKGBUILD_FILE" ]]; then
  printf 'ERROR: PKGBUILD not found: %s\n' "$PKGBUILD_FILE" >&2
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
  printf '==> Installing the fallback wallpaper and enabling synced appearance...\n'
  run_privileged bash -s -- "$WALLPAPER_FILE" <<'ROOT_SCRIPT'
set -Eeuo pipefail

wallpaper_file="$1"
state_dir="/var/lib/noctalia-greeter"
apply_appearance="/usr/bin/noctalia-greeter-apply-appearance"
config_file="$state_dir/greeter.toml"
sync_file="$state_dir/sync.toml"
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

awk '
  function finish_appearance() {
    if (!hide_logo_set) {
      print "hide_logo = true"
      hide_logo_set = 1
    }
    if (!scheme_set) {
      print "scheme = \"Synced\""
      scheme_set = 1
    }
  }
  /^[[:space:]]*\[/ {
    if (in_appearance) {
      finish_appearance()
    }
    in_appearance = ($0 ~ /^[[:space:]]*\[appearance\][[:space:]]*(#.*)?$/)
    if (in_appearance) {
      found_appearance = 1
    }
    in_skip = ($0 ~ /^[[:space:]]*\[appearance\.palette\][[:space:]]*(#.*)?$/ || $0 ~ /^[[:space:]]*\[appearance\.wallpaper\][[:space:]]*(#.*)?$/)
    if (!in_skip) {
      print
    }
    next
  }
  in_skip {
    next
  }
  in_appearance && /^[[:space:]]*hide_logo[[:space:]]*=/ {
    if (!hide_logo_set) {
      print "hide_logo = true"
      hide_logo_set = 1
    }
    next
  }
  in_appearance && /^[[:space:]]*scheme[[:space:]]*=/ {
    if (!scheme_set) {
      print "scheme = \"Synced\""
      scheme_set = 1
    }
    next
  }
  { print }
  END {
    if (in_appearance) {
      finish_appearance()
    } else if (!found_appearance) {
      print ""
      print "[appearance]"
      print "hide_logo = true"
      print "scheme = \"Synced\""
    }
  }
' "$config_file" > "$temporary_file"

if ! cmp -s "$config_file" "$temporary_file"; then
  backup_file="${config_file}.bak.$(date +%Y%m%d%H%M%S).$$"
  chown --reference="$config_file" "$temporary_file"
  chmod --reference="$config_file" "$temporary_file"
  cp -a -- "$config_file" "$backup_file"
  mv -f -- "$temporary_file" "$config_file"
  printf '==> Enabled the Synced scheme and removed declarative palette/wallpaper overrides in %s (backup: %s).\n' "$config_file" "$backup_file"
fi

temporary_file="$(mktemp "${sync_file}.tmp.XXXXXX")"
trap 'rm -f -- "$temporary_file"' EXIT

awk -v wallpaper_path="$wallpaper_path" '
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
  /^[[:space:]]*\[/ {
    if (in_wallpaper) {
      add_missing_wallpaper_keys()
      in_wallpaper = 0
    }
    if ($0 ~ /^[[:space:]]*\[appearance\.wallpaper\][[:space:]]*(#.*)?$/) {
      in_wallpaper = 1
      found_wallpaper = 1
    }
    print
    next
  }
  in_wallpaper && /^[[:space:]]*path[[:space:]]*=/ {
    path_set = 1
    print
    next
  }
  in_wallpaper && /^[[:space:]]*fill_mode[[:space:]]*=/ {
    fill_mode_set = 1
    print
    next
  }
  { print }
  END {
    if (in_wallpaper) {
      add_missing_wallpaper_keys()
    } else if (!found_wallpaper) {
      print ""
      print "[appearance.wallpaper]"
      print "path = \"" wallpaper_path "\""
      print "fill_mode = \"crop\""
    }
  }
' "$sync_file" > "$temporary_file"

if ! cmp -s "$sync_file" "$temporary_file"; then
  backup_file="${sync_file}.bak.$(date +%Y%m%d%H%M%S).$$"
  chown --reference="$sync_file" "$temporary_file"
  chmod --reference="$sync_file" "$temporary_file"
  cp -a -- "$sync_file" "$backup_file"
  mv -f -- "$temporary_file" "$sync_file"
  printf '==> Installed the Radova fallback wallpaper in %s (backup: %s).\n' "$sync_file" "$backup_file"
fi
ROOT_SCRIPT
}

for command_name in makepkg pacman; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    printf 'ERROR: Required command not found: %s\n' "$command_name" >&2
    exit 1
  fi
done

if (( EUID == 0 )); then
  printf 'ERROR: makepkg must not be run as root. Run this script as a regular user.\n' >&2
  exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/noctalia-greeter-build.XXXXXX")"

cleanup() {
  if [[ "${NOCTALIA_GREETER_KEEP_BUILD:-0}" == 1 ]]; then
    printf 'Build files kept at: %s\n' "$WORK_DIR"
  else
    rm -rf -- "$WORK_DIR"
  fi
}
trap cleanup EXIT

export NOCTALIA_GREETER_UPSTREAM_URL="$UPSTREAM_URL"
export NOCTALIA_GREETER_BRANCH="$UPSTREAM_BRANCH"
cp -- "$PKGBUILD_FILE" "$OVERLAY_PATCH" "$WALLPAPER_FILE" "$WORK_DIR/"

printf '==> Building the Noctalia Greeter Arch package with makepkg...\n'
(
  cd "$WORK_DIR"
  makepkg --syncdeps --noconfirm --force --cleanbuild
)

package_files=("$WORK_DIR"/noctalia-greeter-radova-[0-9]*.pkg.tar.zst)
if ((${#package_files[@]} != 1)) || [[ ! -f "${package_files[0]}" ]]; then
  printf 'ERROR: Expected one .pkg.tar.zst package from makepkg.\n' >&2
  exit 1
fi

PACKAGE_FILE="$SCRIPT_DIR/noctalia-greeter-radova-1-$(uname -m).pkg.tar.zst"
cp -f -- "${package_files[0]}" "$PACKAGE_FILE"
printf '==> Installing package: %s\n' "$PACKAGE_FILE"
run_privileged pacman -U --noconfirm \
  --overwrite '/usr/bin/noctalia-greeter*' \
  --overwrite '/usr/lib/tmpfiles.d/noctalia-greeter.conf' \
  --overwrite '/usr/share/noctalia-greeter/*' \
  --overwrite '/usr/share/polkit-1/actions/org.noctalia.greeter.apply-appearance.policy' \
  "$PACKAGE_FILE"

configure_greetd_session
WALLPAPER_FILE="/usr/share/noctalia-greeter/radova-wallpaper-greeter.png"
configure_greeter_wallpaper

printf '==> Built %s, installed and configured greetd. PAM and greetd service state were not changed.\n' "$PACKAGE_FILE"
