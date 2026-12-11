pkgname=noctalia-greeter-radova
pkgver=1
pkgrel=1
pkgdesc='Noctalia Greeter with Radova customizations'
arch=('x86_64')
options=('!debug')
url='https://github.com/noctalia-dev/noctalia-greeter'
license=('MIT')
depends=(
  cairo
  dbus
  fontconfig
  freetype2
  glib2
  greetd
  harfbuzz
  libglvnd
  libinput
  libjxl
  libwebp
  libxkbcommon
  librsvg
  libxml2
  nlohmann-json
  pango
  stb
  tomlplusplus
  wayland
  wlroots0.20
)
makedepends=(
  gcc
  git
  make
  meson
  ninja
  pkgconf
  wayland-protocols
)
source=(
  "noctalia-greeter::git+${NOCTALIA_GREETER_UPSTREAM_URL:-https://github.com/noctalia-dev/noctalia-greeter.git}#branch=${NOCTALIA_GREETER_BRANCH:-main}"
  'noctalia-greeter-radova.patch'
  'radova-wallpaper-greeter.png'
)
sha256sums=('SKIP' 'SKIP' 'SKIP')

pkgver() {
  cd "$srcdir/noctalia-greeter"
  printf '1.r%s.g%s\n' "$(git rev-list --count HEAD)" "$(git rev-parse --short HEAD)"
}

prepare() {
  cd "$srcdir/noctalia-greeter"
  git apply --3way --whitespace=nowarn "$srcdir/noctalia-greeter-radova.patch"
}

build() {
  meson setup "$srcdir/noctalia-greeter/build" "$srcdir/noctalia-greeter" \
    --prefix=/usr \
    --buildtype=release
  ninja -C "$srcdir/noctalia-greeter/build"
}

check() {
  meson test -C "$srcdir/noctalia-greeter/build" --print-errorlogs
}

package() {
  DESTDIR="$pkgdir" meson install -C "$srcdir/noctalia-greeter/build"
  install -Dm644 "$srcdir/radova-wallpaper-greeter.png" \
    "$pkgdir/usr/share/noctalia-greeter/radova-wallpaper-greeter.png"
  install -Dm644 "$srcdir/noctalia-greeter/LICENSE" \
    "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
}
