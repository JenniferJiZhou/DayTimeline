#!/bin/bash
# Compiles and runs every standalone test in Tests/.
# Each Swift test is a top-level script; its dependencies from Shared/ are
# picked by matching the type names it uses. Source tests (*SourceTests) read
# project files relative to the project root, so always run from there.
set -u
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/daytimeline-tests"
mkdir -p "$OUT"
if [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi

pass=0; fail=0
for test in Tests/*.swift; do
  name=$(basename "$test" .swift)
  deps=$(/usr/bin/python3 - "$test" <<'PY'
import re, sys, glob
test = open(sys.argv[1]).read()
shared = glob.glob("Shared/**/*.swift", recursive=True)
decl = re.compile(r"^\s*(?:public |private |fileprivate |internal )?(?:final |indirect )?(?:struct|class|enum|protocol|actor|typealias) ([A-Za-z0-9_]+)", re.M)
types = {f: set(decl.findall(open(f).read())) for f in shared}
def deps(text, acc):
    words = set(re.findall(r"[A-Z][A-Za-z0-9_]+", text))
    for f, ts in types.items():
        if f not in acc and ts & words:
            acc.add(f); deps(open(f).read(), acc)
    return acc
# Source tests only read files; compile them alone.
print(" ".join(sorted(deps(test, set()))) if "SourceTests" not in sys.argv[1] else "")
PY
)
  flags=""
  /usr/bin/grep -q '^@main' "$test" && flags="-parse-as-library"
  # shellcheck disable=SC2086
  if xcrun swiftc $flags -module-cache-path "$OUT/mc" $deps "$test" -o "$OUT/$name" 2>"$OUT/$name.err"; then
    if "$OUT/$name" >"$OUT/$name.log" 2>&1; then
      echo "PASS  $name"; pass=$((pass+1))
    else
      echo "FAIL  $name  (see $OUT/$name.log)"; fail=$((fail+1))
    fi
  else
    echo "COMPILE FAIL  $name  (see $OUT/$name.err)"; fail=$((fail+1))
  fi
done

echo "--- Python plugin tests"
if /usr/bin/python3 -m unittest Tests.test_daytimeline_plugin_bridge Tests.test_daytimeline_plugin_schema 2>&1 | tail -1 | /usr/bin/grep -q '^OK'; then
  echo "PASS  python plugin tests"; pass=$((pass+1))
else
  echo "FAIL  python plugin tests"; fail=$((fail+1))
fi

echo "--- $pass passed, $fail failed"
[ "$fail" -eq 0 ]
