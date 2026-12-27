#!/usr/bin/env bash
# Builds the application for Linux, for the processor of this computer:
#   build/AI-Guardian-Linux-x86_64.AppImage   one file for every distribution
#   build/AI-Guardian-Linux-x86_64.deb        Debian, Ubuntu, Linux Mint
#   build/AI-Guardian-Linux-x86_64.rpm        Fedora, openSUSE
#   build/AI-Guardian-Linux-x86_64.tar.gz     a folder that needs no installation
# They work on systems at least as new as the one that built them, so GitHub builds
# them on Ubuntu 22.04.
source "$(dirname "$0")/common.sh"

[ "$(uname)" = Linux ] || fail "A Linux application can only be built on Linux."
arch=$(uname -m)
case $arch in
  x86_64)
    kind=x64 debian=amd64
    runtime_sum=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d ;;
  aarch64)
    kind=arm64 debian=arm64
    runtime_sum=00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444 ;;
  *) fail "Flutter has no Linux build for $arch." ;;
esac
packages="clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev binutils squashfs-tools rpm curl"
for program in clang cmake ninja pkg-config objdump mksquashfs dpkg-deb rpmbuild curl; do
  need "$program" "On Debian and Ubuntu: sudo apt install $packages"
done
pkg-config --exists gtk+-3.0 libsecret-1 ||
  fail "GTK 3 or libsecret is missing. On Debian and Ubuntu: sudo apt install $packages"
prepare

flutter build linux --release
bundle="$PWD/build/linux/$kind/release/bundle"
expect "$bundle" ai_guardian data/icudtl.dat data/icon.png lib/libapp.so lib/libflutter_linux_gtk.so \
  data/flutter_assets/assets/data/security_rules.json
cd "$root"
id=com.aiguardian.desktop
packaging="$root/apps/mobile/linux/packaging"
name="AI-Guardian-Linux-$arch"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# --- The folder without an installation ---
mkdir "$work/AI Guardian"
cp -R "$bundle/." "$packaging/README.txt" "$work/AI Guardian/"
tar -C "$work" --owner=0 --group=0 -czf "build/$name.tar.gz" "AI Guardian"

# --- The files as they lie in an installed system ---
tree="$work/tree"
mkdir -p "$tree"/usr/{bin,lib/ai-guardian,share/{applications,metainfo,doc/ai-guardian}}
cp -R "$bundle/." "$tree/usr/lib/ai-guardian/"
ln -s ../lib/ai-guardian/ai_guardian "$tree/usr/bin/ai-guardian"
cp "$packaging/$id.desktop" "$tree/usr/share/applications/"
sed "s/@VERSION@/$version/; s/@DATE@/$(git log -1 --format=%cs)/" "$packaging/$id.metainfo.xml" \
  > "$tree/usr/share/metainfo/$id.metainfo.xml"
for size in 128x128 256x256 512x512; do
  install -Dm 644 "$packaging/icons/$size/$id.png" "$tree/usr/share/icons/hicolor/$size/apps/$id.png"
done
cp LICENSE "$tree/usr/share/doc/ai-guardian/copyright"
chmod -R u=rwX,go=rX "$tree"

# --- DEB ---
glibc=$(find "$tree" -type f \( -name '*.so' -o -name ai_guardian \) -exec objdump -T {} + |
  grep -o 'GLIBC_2[0-9.]*' | sort -uV | tail -1)
mkdir "$work/deb"
cp -a "$tree/usr" "$work/deb/"
mkdir "$work/deb/DEBIAN"
cat > "$work/deb/DEBIAN/control" <<CONTROL
Package: ai-guardian
Version: $version
Architecture: $debian
Maintainer: AI Guardian contributors
Installed-Size: $(du -sk "$tree/usr" | cut -f 1)
Depends: libc6 (>= ${glibc#GLIBC_}), libstdc++6, libgtk-3-0, libsecret-1-0, libegl1, libgles2
Suggests: gnome-keyring
Section: utils
Priority: optional
Homepage: https://github.com/sashaserhiienko231-wq/AI-Guardian
Description: Checks links, messages and QR codes for signs of fraud
 AI Guardian explains which signs of fraud a link, a message, a QR code or a
 password has and what to do next. Checks work without a server and without the
 internet.
CONTROL
dpkg-deb --root-owner-group --build "$work/deb" "build/$name.deb"

# --- RPM ---
cat > "$work/ai-guardian.spec" <<SPEC
Name: ai-guardian
Version: $version
Release: 1
Summary: Checks links, messages and QR codes for signs of fraud
License: MIT
URL: https://github.com/sashaserhiienko231-wq/AI-Guardian
# GTK opens these two by name, so rpmbuild does not find them itself.
Requires: libEGL.so.1()(64bit), libGLESv2.so.2()(64bit)
%global debug_package %{nil}
%global __os_install_post %{nil}
# The parts of the application itself are not packages of the system.
%global __provides_exclude_from ^/usr/lib/ai-guardian/.*$
%global __requires_exclude ^lib(app|flutter_linux_gtk|.*_plugin)\\\\.so
%description
AI Guardian explains which signs of fraud a link, a message, a QR code or a
password has and what to do next. Checks work without a server and without the
internet.
%install
cp -a "$tree/usr" "%{buildroot}/"
%files
/usr/bin/ai-guardian
/usr/lib/ai-guardian
/usr/share/applications/$id.desktop
/usr/share/metainfo/$id.metainfo.xml
/usr/share/icons/hicolor/*/apps/$id.png
/usr/share/doc/ai-guardian
SPEC
rpmbuild --quiet -bb --target "$arch" --define "_topdir $work/rpm" "$work/ai-guardian.spec"
cp "$work"/rpm/RPMS/*/*.rpm "build/$name.rpm"

# --- AppImage: a program that opens the packed folder behind it ---
app="$work/app"
cp -a "$tree" "$app"
cp "$packaging/AppRun" "$packaging/$id.desktop" "$packaging/icons/256x256/$id.png" "$app/"
ln -s "$id.png" "$app/.DirIcon"
chmod 755 "$app/AppRun"
mkdir "$app/usr/lib/fallback"
for library in libsecret-1.so.0 libgcrypt.so.20 libgpg-error.so.0; do
  found=$(PATH="$PATH:/usr/sbin:/sbin" ldconfig -p | awk -v name="$library" '$1 == name { print $NF; exit }')
  [ -n "$found" ] || fail "$library was not found on this computer."
  cp -L "$found" "$app/usr/lib/fallback/"
done
curl --fail --silent --show-error --location --retry 3 --output "$work/runtime" \
  "https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-$arch"
echo "$runtime_sum  $work/runtime" | sha256sum --check --quiet
mksquashfs "$app" "$work/app.squashfs" -root-owned -noappend -comp zstd -quiet -no-progress
cat "$work/runtime" "$work/app.squashfs" > "build/$name.AppImage"
chmod 755 "build/$name.AppImage"

finish "$name.AppImage" "$name.deb" "$name.rpm" "$name.tar.gz"
