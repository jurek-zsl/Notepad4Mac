#!/bin/bash
# Writes an update feed Sparkle reads for one DMG that Scripts/release.sh built.
#   Scripts/make-appcast.sh [build/Notepad4Mac-<version>[-arch].dmg [build/appcast[-arch].xml [product name]]]
# The DMG is signed with the Sparkle EdDSA key in your login keychain (the public half is SUPublicEDKey in Info.plist).
# Attach the feed to the GitHub release next to the DMG: the app fetches releases/latest/download/appcast-<arch>.xml.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(tr -d '[:space:]' < VERSION)"
DMG="${1:-build/Notepad4Mac-$VERSION.dmg}"
OUT="${2:-build/appcast.xml}"
NAME="${3:-Notepad4Mac}"
[ -f "$DMG" ] || { echo "make-appcast: $DMG not found; run Scripts/release.sh first" >&2; exit 1; }
SIGN="$(find .build/artifacts/sparkle -type f -name sign_update -not -path '*old_dsa*' | head -1)"
[ -n "$SIGN" ] || { echo "make-appcast: Sparkle's sign_update not found; run swift build first" >&2; exit 1; }
ATTRS="$("$SIGN" "$DMG")"   # sparkle:edSignature="..." length="..."
[[ "$ATTRS" == *edSignature=* ]] || { echo "make-appcast: signing failed: $ATTRS" >&2; exit 1; }
URL="https://github.com/jurek-zsl/Notepad4Mac/releases/download/v$VERSION/$(basename "$DMG")"
NOTES="$(VERSION="$VERSION" python3 - <<'PY'
import os, re, html
v = os.environ["VERSION"]
text = open("CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## %s\s*\n(.*?)(?=^## |\Z)" % re.escape(v), text, re.S | re.M)
items = re.findall(r"^- (.*?)(?=^- |\Z)", m.group(1), re.S | re.M) if m else []
def inline(s):
    s = html.escape(" ".join(s.split()), quote=False)
    s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
    s = re.sub(r"`(.+?)`", r"<code>\1</code>", s)
    return re.sub(r"\[(.+?)\]\((.+?)\)", r'<a href="\2">\1</a>', s)
print("<ul>" + "".join("<li>%s</li>" % inline(i) for i in items) + "</ul>" if items else "")
PY
)"
cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$NAME</title>
    <link>https://github.com/jurek-zsl/Notepad4Mac</link>
    <description>$NAME updates</description>
    <language>en</language>
    <item>
      <title>Version $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/jurek-zsl/Notepad4Mac/blob/main/CHANGELOG.md</sparkle:fullReleaseNotesLink>
      <description><![CDATA[$NOTES]]></description>
      <enclosure url="$URL" type="application/octet-stream" $ATTRS />
    </item>
  </channel>
</rss>
XML
xmllint --noout "$OUT"
echo "Wrote $OUT for $VERSION"
