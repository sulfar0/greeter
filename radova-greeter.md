# radova greeter

## requirement

1. Download `build-noctalia-greeter.sh`, `PKGBUILD`,
   `noctalia-greeter-radova.patch`, and `radova-wallpaper-greeter.png`.
2. Place all four files in the same folder. Do not rename the patch.
3. Open a terminal in that folder.

## package

Radova is Arch Linux based. The `PKGBUILD` builds a package with `makepkg`,
including the compiled greeter and fallback wallpaper. The script installs
the resulting `.pkg.tar.zst` with `pacman`; `makepkg` resolves the declared
build and runtime dependencies.

## run shellscript

Run the script as your regular user, not with `sudo`:

```sh
chmod +x build-noctalia-greeter.sh
./build-noctalia-greeter.sh
```

It clones upstream `main`, applies the Radova patch, compiles and tests the
package, and saves the resulting `.pkg.tar.zst` beside the script before
installing it, using a short filename such as
`noctalia-greeter-radova-1-x86_64.pkg.tar.zst`. The package metadata still
records the upstream revision. Run the script as a regular user, not with `sudo`. The script
requests administrator access only when needed. After installation, it backs up
`/etc/greetd/config.toml` and changes the `[default_session]` command from
`agreety` to `/usr/bin/noctalia-greeter-session`, preserving the other settings.
It does not change PAM or enable/restart the greetd service. If it finds a
custom greetd command, it stops instead of overwriting it.

The login card uses the synced theme surface with partial transparency and a
subtle outline, allowing the wallpaper to show through for a glass-like look.

The script also initializes the system greeter state, installs
`radova-wallpaper-greeter.png` under `/var/lib/noctalia-greeter` as the initial
wallpaper, and selects the **Synced** color scheme. The image is stored in
`sync.toml` as a fallback; a Noctalia appearance sync replaces it with the
current Noctalia wallpaper. The script removes declarative palette and
wallpaper overrides from `greeter.toml` so they cannot block synced values.
Other greeter settings are preserved, and both TOML files are backed up before
being updated.

To make the greeter follow the current Noctalia wallpaper and its colors, open
Noctalia Shell and select **Settings → Security → Noctalia Greeter → Sync Now**.
Enable **Auto-Sync Greeter** on that page to keep the wallpaper and palette
updated when they change. This requires a compatible, up-to-date Noctalia Shell
and Greeter installation. Until the first successful sync, the Radova fallback
wallpaper is shown and the greeter uses its built-in colors.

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
