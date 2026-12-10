# radova greeter

## requirement

1. Download `build-noctalia-greeter.sh`, `noctalia-greeter-radova.patch`, and
   `radova-wallpaper-greeter.png`.
2. Place all three files in the same folder. Do not rename the patch.
3. Open a terminal in that folder.

## package

Radova is Arch Linux based. The build script checks for and installs missing
build/runtime dependencies with `pacman`. It does **not** install the
`noctalia-greeter` package; it builds Noctalia Greeter from source and installs
the compiled result.

The dependency packages used by the script are:

```text
gcc make pkgconf git meson ninja greetd dbus
wayland wayland-protocols wlroots0.20 libinput libglvnd
freetype2 fontconfig cairo pango harfbuzz libxkbcommon glib2
tomlplusplus nlohmann-json stb libwebp libjxl librsvg libxml2
```

You do not need to install these manually first when `pacman` is available;
the script will do that. To install or verify them beforehand, run:

```sh
sudo pacman -S --needed \
  gcc make pkgconf git meson ninja greetd dbus \
  wayland wayland-protocols wlroots0.20 libinput libglvnd \
  freetype2 fontconfig cairo pango harfbuzz libxkbcommon glib2 \
  tomlplusplus nlohmann-json stb libwebp libjxl librsvg libxml2
```

## run shellscript

Run the script as your regular user, not with `sudo`:

```sh
chmod +x build-noctalia-greeter.sh
./build-noctalia-greeter.sh
```

It clones upstream `main`, applies the Radova patch, compiles a release build,
runs the tests, then installs the result under `/usr`. The script requests
administrator access only when needed. After installation, it backs up
`/etc/greetd/config.toml` and changes the `[default_session]` command from
`agreety` to `/usr/bin/noctalia-greeter-session`, preserving the other settings.
It does not change PAM or enable/restart the greetd service. If it finds a
custom greetd command, it stops instead of overwriting it.

The script also initializes the system greeter state, installs
`radova-wallpaper-greeter.png` under `/var/lib/noctalia-greeter`, and sets it as
the global wallpaper in `greeter.toml`. Existing greeter settings are preserved;
the script backs up `greeter.toml` before updating the wallpaper configuration.

If greetd is already running, restart it from another TTY or administrator
shell to apply the wallpaper:

```sh
sudo systemctl restart greetd
```

For a first-time start, when the config and state are ready, switch to a TTY,
disable the current display manager if there is one, then enable greetd:

```sh
sudo systemctl enable --now greetd
```

Keep a TTY or another administrator shell available while testing the new
login screen so you can recover if greetd does not start correctly.
