#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs tests/mudlet.lua inside a real Mudlet (macOS), offline, with a throwaway HOME so the player's
# profiles and settings are neither read nor written.
#   tests/mudlet.sh [workdir]          MUDLET=path to the binary, KEEP=1 to leave Mudlet open
set -euo pipefail
cairn="$(cd "$(dirname "$0")/.." && pwd)"
app="${MUDLET:-/Applications/mudlet.app/Contents/MacOS/mudlet}"
work="${1:-$(mktemp -d)}"
profile="$work/home/.config/mudlet/profiles/cairn-test"
mkdir -p "$profile/current"
rm -f "$work/result.txt"
# Without these a fresh Mudlet stops on a native prompt before it opens the profile.
printf '%s\n' '[General]' 'firstLaunchDate=2026-01-01T00:00:00Z' 'telnetHandlerAsked=true' 'telnetHandlerDontAsk=true' \
  'telnetHandlerEnabled=false' 'uiTourShown=true' 'mcpServerEnabled=false' 'interfaceLanguage=en_US' > "$work/home/.config/mudlet/Mudlet.ini"
cat > "$profile/current/2026-01-01#00-00-00.xml" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE MudletPackage>
<MudletPackage version="1.001"><ScriptPackage><Script isActive="yes" isFolder="no"><name>cairn test</name><packageName></packageName>
<script>if not CAIRN_TEST then
  CAIRN_TEST = true
  tempTimer(3, function()
    local out = io.open("$work/result.txt", "w")
    local ok, err = pcall(function()
      dofile("$cairn/tests/mudlet-load.lua")("$cairn")
      dofile("$cairn/tests/mudlet.lua")(function(r)
        for _, l in ipairs(r.lines) do out:write(l .. "\n") end
        out:write(string.format("cairn host: %d passed, %d failed\nDONE\n", r.passed, r.failed))
        out:close()
      end)
    end)
    if not ok then out:write("ERROR " .. tostring(err) .. "\nDONE\n"); out:close() end
  end)
end</script>
<eventHandlerList/></Script></ScriptPackage></MudletPackage>
X
HOME="$work/home" nohup "$app" --offline --profile=cairn-test > "$work/mudlet.log" 2>&1 &
pid=$!
echo "$pid" > "$work/pid"
for _ in $(seq 90); do
  grep -q '^DONE' "$work/result.txt" 2>/dev/null && break
  kill -0 "$pid" 2>/dev/null || break
  perl -e 'select(undef,undef,undef,1)'
done
cat "$work/result.txt" 2>/dev/null || echo "no result; see $work/mudlet.log"
[ "${KEEP:-0}" = 1 ] || kill "$pid" 2>/dev/null || true
grep -q 'cairn host: [0-9]* passed, 0 failed' "$work/result.txt"
