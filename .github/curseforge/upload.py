"""Sends the addon to CurseForge: zips addon/GuildBankWatch exactly as it is in this repository and uploads it
with the notes of its version, taken from .github/curseforge/CHANGELOG.md. Run by the CurseForge workflow
when a tag v<version> is pushed; the API token comes from the repository secret CF_API_KEY.

Standard library only. CF_BASE (default https://wow.curseforge.com) points it at another server for tests.
"""
import io
import json
import os
import re
import sys
import urllib.error
import urllib.request
import uuid
import zipfile

PROJECT = 1865803
BASE = os.environ.get("CF_BASE", "https://wow.curseforge.com").rstrip("/")
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
ADDON = os.path.join(ROOT, "addon", "GuildBankWatch")
CHANGELOG = os.path.join(HERE, "CHANGELOG.md")


def fail(message):
    print("::error::" + message)
    sys.exit(1)


# ---------------------------------------------------------------- the version, from the .toc
toc = open(os.path.join(ADDON, "GuildBankWatch.toc"), encoding="utf-8").read()
found = re.search(r"^## Version:\s*(\S+)", toc, re.M)
interface = re.search(r"^## Interface:\s*(\d+)", toc, re.M)
if not found or not interface:
    fail("no version or interface in GuildBankWatch.toc")
version = found.group(1)
interface = int(interface.group(1))
game = "%d.%d.%d" % (interface // 10000, interface // 100 % 100, interface % 100)   # 16001 -> 1.60.1

ref = os.environ.get("GITHUB_REF", "")
if ref.startswith("refs/tags/") and ref[len("refs/tags/"):] != "v" + version:
    fail("tag %s does not match the addon version %s" % (ref[len("refs/tags/"):], version))

# ---------------------------------------------------------------- the notes of this version
log = open(CHANGELOG, encoding="utf-8").read()
notes = re.search(r"^## %s[ \t]*\n(.*?)(?=^## |\Z)" % re.escape(version), log, re.M | re.S)
if not notes or not notes.group(1).strip():
    fail("no notes for %s in .github/curseforge/CHANGELOG.md" % version)
notes = notes.group(1).strip()

# ---------------------------------------------------------------- the zip: one GuildBankWatch folder
buffer = io.BytesIO()
count = 0
with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as z:
    for root, dirs, files in os.walk(ADDON):
        dirs.sort()
        for name in sorted(files):
            path = os.path.join(root, name)
            z.write(path, "GuildBankWatch/" + os.path.relpath(path, ADDON).replace(os.sep, "/"))
            count += 1
archive = buffer.getvalue()
print("GuildBankWatch %s, interface %d, %d files, %d bytes" % (version, interface, count, len(archive)))

# ---------------------------------------------------------------- the API
token = os.environ.get("CF_API_KEY")
if not token:
    fail("the repository secret CF_API_KEY is missing")


def call(path, body=None, content_type=None):
    headers = {"X-Api-Token": token, "User-Agent": "GuildBankWatch-upload"}
    if content_type:
        headers["Content-Type"] = content_type
    request = urllib.request.Request(BASE + path, data=body, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=120) as answer:
            return json.loads(answer.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        fail("%s answered %d: %s" % (path, error.code, error.read().decode("utf-8", "replace")[:800]))


# the game version CurseForge knows for this interface (WoW Forever 16001 is 1.60.1)
matches = [v for v in call("/api/game/versions") if v.get("name") == game]
types = {}
if len(matches) != 1:
    types = {t.get("id"): "%s %s" % (t.get("name", ""), t.get("slug", "")) for t in call("/api/game/version-types")}
    if len(matches) > 1:
        matches = [v for v in matches if "forever" in types.get(v.get("gameVersionTypeID"), "").lower()]
if len(matches) != 1:
    fail("game version %s (interface %d): %d matches %s"
         % (game, interface, len(matches), [(v.get("id"), types.get(v.get("gameVersionTypeID"))) for v in matches]))
game_id = matches[0]["id"]
print("game version %s: id %d (type %s)" % (game, game_id, matches[0].get("gameVersionTypeID")))

metadata = {
    "changelog": notes,
    "changelogType": "markdown",
    "displayName": version,
    "gameVersions": [game_id],
    "releaseType": "release",
}
boundary = uuid.uuid4().hex
body = b"".join([
    b"--" + boundary.encode() + b"\r\n",
    b'Content-Disposition: form-data; name="metadata"\r\n',
    b"Content-Type: application/json\r\n\r\n",
    json.dumps(metadata).encode("utf-8") + b"\r\n",
    b"--" + boundary.encode() + b"\r\n",
    ('Content-Disposition: form-data; name="file"; filename="GuildBankWatch-%s.zip"\r\n' % version).encode(),
    b"Content-Type: application/zip\r\n\r\n",
    archive + b"\r\n",
    b"--" + boundary.encode() + b"--\r\n",
])
answer = call("/api/projects/%d/upload-file" % PROJECT, body, "multipart/form-data; boundary=" + boundary)
if not isinstance(answer, dict) or not answer.get("id"):
    fail("unexpected answer: %r" % (answer,))
print("uploaded to CurseForge: file id %s" % answer["id"])
