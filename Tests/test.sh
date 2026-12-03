#!/bin/sh
set -eu
root=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
target="$root/build/tests"
mkdir -p "$target"
if [ "$#" -eq 0 ]; then
    /usr/bin/python3 "$root/Tests/make-fixtures.py" "$target/fixtures"
    set -- "$target/fixtures/demo.v4backup" "$target/fixtures/legacy.zip"
fi
/usr/bin/xcrun clang -Wall -Wextra -Werror -O2 -c "$root/Sources/HIDBridge.c" -o "$target/HIDBridge.o"
/usr/bin/xcrun clang -Wall -Wextra -Werror -O2 -c "$root/Sources/WhitePipe.c" -o "$target/WhitePipe.o"
/usr/bin/xcrun swiftc -swift-version 5 -import-objc-header "$root/Sources/HIDBridge.h" \
    "$root/Sources/Board.swift" "$root/Sources/Library.swift" "$root/Sources/Profile.swift" "$root/Sources/Lighting.swift" \
    "$root/Sources/WhiteReports.swift" "$root/Tests/TestLink.swift" "$root/Tests/Regression.swift" "$target/HIDBridge.o" "$target/WhitePipe.o" -framework IOKit -framework CoreFoundation -framework Security -o "$target/regression"
"$target/regression" "$@"
/usr/bin/xcrun swiftc -swift-version 5 -import-objc-header "$root/Sources/HIDBridge.h" \
    "$root/Sources/Board.swift" "$root/Sources/Library.swift" "$root/Sources/Profile.swift" \
    "$root/Sources/StudioModel.swift" "$root/Sources/DesktopSession.swift" "$root/Sources/WhiteReports.swift" "$root/Sources/Lighting.swift" \
    "$root/Tests/TestLink.swift" "$root/Tests/WorkspaceRegression.swift" "$target/HIDBridge.o" "$target/WhitePipe.o" \
    -framework IOKit -framework CoreFoundation -framework AppKit -framework Security -o "$target/workspace-regression"
"$target/workspace-regression" "$1"
