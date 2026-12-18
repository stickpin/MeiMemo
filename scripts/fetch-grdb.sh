#!/bin/bash
# Fetches GRDB.swift and switches it to SQLCipher (an encrypted SQLite), the way GRDB's own
# Package.swift describes ("GRDB+SQLCipher"). The project uses it from build/deps/GRDB.swift.
# Usage: scripts/fetch-grdb.sh   (xcodegen generate runs it too, if it is missing)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="v7.12.1"
DEST="build/deps/GRDB.swift"
if [ -f "$DEST/.meimemo-$VERSION" ]; then exit 0; fi
rm -rf "$DEST"
mkdir -p build/deps
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$VERSION" https://github.com/groue/GRDB.swift "$DEST"
python3 - "$DEST/Package.swift" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
# Uncomment the SQLCipher lines.
for line in ['dependencies.append(.package(url: "https://github.com/sqlcipher/SQLCipher.swift.git", from: "4.11.0"))',
             'cSettings.append(.define("SQLITE_HAS_CODEC"))',
             'swiftSettings.append(.define("SQLITE_HAS_CODEC"))',
             'swiftSettings.append(.define("SQLCipher"))']:
    assert "//" + line in s, line
    s = s.replace("//" + line, line)
s = s.replace('        .library(name: "GRDBSQLite", targets: ["GRDBSQLite"]),\n', '')
s = re.sub(r'        \.systemLibrary\(\n            name: "GRDBSQLite",\n            providers: \[\.apt\(\["libsqlite3-dev"\]\)\]\),\n', '', s)
s = s.replace('''        //.target(
        //    name: "GRDBSQLCipher",
        //    dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")]
        //),''', '''        .target(
            name: "GRDBSQLCipher",
            dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")]
        ),''')
s = s.replace('                .target(name: "GRDBSQLite"),\n', '')
s = s.replace('''                //.product(name: "SQLCipher", package: "SQLCipher.swift"),
                //.target(name: "GRDBSQLCipher"),''', '''                .product(name: "SQLCipher", package: "SQLCipher.swift"),
                .target(name: "GRDBSQLCipher"),''')
assert 'GRDBSQLite"' not in s.split("let package")[1].split("testTarget")[0], "GRDBSQLite still referenced"
open(p, "w").write(s)
PY
touch "$DEST/.meimemo-$VERSION"
echo "GRDB $VERSION with SQLCipher in $DEST"
