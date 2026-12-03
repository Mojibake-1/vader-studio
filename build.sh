#!/bin/sh
set -eu
root=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
outdir="$root/build/Product"
if [ "$#" -gt 0 ]; then outdir="$1"; fi
mkdir -p "$outdir" "$root/build"
app="$outdir/黑武士配置台.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$root/Resources/Protocol-credits.txt" "$root/Resources/ThirdPartyNotices.txt" "$app/Contents/Resources/"
# Extra compiler flags, for example SWIFT_FLAGS="-module-cache-path /tmp/cache" in a restricted shell.
swift_flags=${SWIFT_FLAGS:-}
if [ ! -f "$root/build/StudioIcon.icns" ] || [ "$root/Resources/Icon.swift" -nt "$root/build/StudioIcon.icns" ] || [ "$root/Resources/Art/icon-art.png" -nt "$root/build/StudioIcon.icns" ]; then
    rm -rf "$root/build/StudioIcon.iconset"
    # shellcheck disable=SC2086
    /usr/bin/xcrun swift $swift_flags "$root/Resources/Icon.swift" "$root/build/StudioIcon.iconset" "$root/Resources/Art/icon-art.png"
    /usr/bin/iconutil -c icns "$root/build/StudioIcon.iconset" -o "$root/build/StudioIcon.icns"
fi
cp "$root/build/StudioIcon.icns" "$app/Contents/Resources/"
cp "$root/Resources/Art/pad-front.jpg" "$root/Resources/Art/pad-back.jpg" "$app/Contents/Resources/"
for machine in arm64 x86_64; do
    /usr/bin/xcrun clang -Wall -Wextra -Werror -O2 -target "$machine-apple-macosx14.0" -c "$root/Sources/HIDBridge.c" -o "$root/build/HIDBridge-$machine.o"
    /usr/bin/xcrun clang -Wall -Wextra -Werror -O2 -target "$machine-apple-macosx14.0" -c "$root/Sources/WhitePipe.c" -o "$root/build/WhitePipe-$machine.o"
    /usr/bin/xcrun clang -Wall -Wextra -Werror -O2 -target "$machine-apple-macosx14.0" "$root/Helper/WhiteUSB.c" -framework IOKit -framework CoreFoundation -o "$root/build/VaderUSB-$machine"
    # shellcheck disable=SC2086
    /usr/bin/xcrun swiftc $swift_flags -swift-version 5 -O -whole-module-optimization -target "$machine-apple-macosx14.0" \
        -import-objc-header "$root/Sources/HIDBridge.h" "$root"/Sources/*.swift "$root/build/HIDBridge-$machine.o" "$root/build/WhitePipe-$machine.o" \
        -framework IOKit -framework CoreFoundation -framework AppKit -framework Security -o "$root/build/VaderStudio-$machine"
done
/usr/bin/lipo -create "$root/build/VaderUSB-arm64" "$root/build/VaderUSB-x86_64" -output "$app/Contents/MacOS/VaderUSB"
/usr/bin/codesign --force --sign - --identifier local.vaderstudio.usb "$app/Contents/MacOS/VaderUSB"
/usr/bin/lipo -create "$root/build/VaderStudio-arm64" "$root/build/VaderStudio-x86_64" -output "$app/Contents/MacOS/VaderStudio"
/usr/bin/codesign --force --sign - --identifier local.vaderstudio.mac "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/lipo -archs "$app/Contents/MacOS/VaderStudio"
