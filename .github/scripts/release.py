"""Chat Spam Reporter: one tag, one release. Runs in GitHub Actions (.github/workflows/release.yml).

Pushing a tag v<version> (the TOC's ## Version) does it all:
  1. checks and tests the add-on and builds the zip (build.py package: SpamReporter-Forever-<version>.zip)
  2. publishes the GitHub Release for the tag, with the zip and the version's notes
  3. uploads the same zip to CurseForge (project 1854942) for the game version the TOC names
     (## Interface: 16001 -> WoW Forever 1.60.1)
A tag with a "-" (v0.2.0-beta1) is a GitHub pre-release and a CurseForge beta.

The notes: curseforge/changelogs/<version>.md if there is one, else the "## <version>" section of CHANGELOG.md. They go
to CurseForge as HTML, made by GitHub's Markdown renderer (what the release page shows) - Endless Map's lesson: its first
Markdown changelogs showed up empty on CurseForge's page.

By hand (Actions > Release > Run workflow) with a tag and "upload" unticked: the smoke test. Everything is built,
checked and prepared as for a real release - the token is tried, the game version looked up - and nothing is published
or sent. The CurseForge token is the repository's Actions secret CURSEFORGE_API_TOKEN; it is never printed (GitHub
masks it in the log too). Ported from Endless Map's .github/scripts/curseforge.py."""
import io
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
import uuid
import zipfile

PROJECT = 1854942
CF = "https://wow.curseforge.com/api"
REPO = os.environ.get("GITHUB_REPOSITORY", "HardR1176/SpamReporter")
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GAME_TYPE = "Forever"   # the CurseForge version type the zip goes under (named like "WoW Forever")


def run(*args):
    print("$ " + " ".join(args), flush=True)
    subprocess.run(args, cwd=ROOT, check=True)


def http(url, headers, data=None, method=None):
    req = urllib.request.Request(url, headers=headers, data=data, method=method)
    with urllib.request.urlopen(req) as r:
        raw = r.read()
        return json.loads(raw) if raw.strip() else None


def cf_get(path, token):
    try:
        return http(CF + path, {"X-Api-Token": token})
    except urllib.error.HTTPError as e:
        sys.exit("CurseForge answered %s %s for %s - is the token right?" % (e.code, e.reason, path))


def toc():
    text = open(os.path.join(ROOT, "SpamReporter", "SpamReporter.toc"), encoding="ascii").read()
    version = re.search(r"^## Version:\s*(\S+)", text, re.M).group(1)
    interfaces = re.search(r"^## Interface:\s*(.+)$", text, re.M).group(1)
    return version, [x.strip() for x in interfaces.split(",") if x.strip()]


def version_name(interface):
    """A TOC interface number as CurseForge names the game version: 16001 -> 1.60.1."""
    i = int(interface)
    return "%d.%d.%d" % (i // 10000, i // 100 % 100, i % 100)


def notes(version):
    own = os.path.join(ROOT, "curseforge", "changelogs", version + ".md")
    if os.path.isfile(own):
        return open(own, encoding="utf-8").read().replace("\r\n", "\n").strip()
    text = open(os.path.join(ROOT, "CHANGELOG.md"), encoding="utf-8").read().replace("\r\n", "\n")
    m = re.search(r"^## %s *\n(.*?)(?=^## |\Z)" % re.escape(version), text, re.M | re.S)
    if not m or not m.group(1).strip():
        sys.exit("CHANGELOG.md has no \"## %s\" section (and there is no curseforge/changelogs/%s.md)"
                 % (version, version))
    return m.group(1).strip()


def to_html(md, gh):
    req =urllib.request.Request("https://api.github.com/markdown", method="POST",
                                 data=json.dumps({"text": md, "mode": "gfm"}).encode(),
                                 headers=dict(gh, **{"Content-Type": "application/json"}))
    with urllib.request.urlopen(req) as r:
        out = r.read().decode("utf-8")
    return re.sub(r' class="[^"]*"', "", out).strip()


def github_release(tag, version, body, pre, name, data, gh):
    """The tag's release with the zip: made if missing; a re-run reuses it and leaves a zip already there."""
    api = "https://api.github.com/repos/" + REPO
    try:
        rel = http("%s/releases/tags/%s" % (api, tag), gh)
        print("The release for %s exists already: %s" % (tag, rel["html_url"]))
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise
        rel = http(api + "/releases", dict(gh, **{"Content-Type": "application/json"}), method="POST",
                   data=json.dumps({"tag_name": tag, "name": "Chat Spam Reporter %s - WoW Forever" % version,
                                    "body": body, "draft": False, "prerelease": pre,
                                    "make_latest": "false" if pre else "true"}).encode())
        print("Published the release: " + rel["html_url"])
    if any(a["name"] == name for a in rel.get("assets", [])):
        print("  %s is attached already" % name)
        return
    up = "https://uploads.github.com/repos/%s/releases/%d/assets?name=%s" % (REPO, rel["id"], name)
    a = http(up, dict(gh, **{"Content-Type": "application/zip"}), data=data, method="POST")
    print("  attached %s (%s bytes, %s)" % (a["name"], a["size"], a.get("digest")))


def cf_upload(token, meta, name, data):
    b = uuid.uuid4().hex
    body = (("--%s\r\nContent-Disposition: form-data; name=\"metadata\"\r\n\r\n%s\r\n" % (b, json.dumps(meta))).encode()
            + ("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"%s\"\r\nContent-Type: application/zip"
               "\r\n\r\n" % (b, name)).encode() + data + ("\r\n--%s--\r\n" % b).encode())
    req = urllib.request.Request("%s/projects/%d/upload-file" % (CF, PROJECT), data=body, method="POST",
                                 headers={"X-Api-Token": token, "Content-Type": "multipart/form-data; boundary=" + b})
    try:
        with urllib.request.urlopen(req) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        sys.exit("CurseForge refused %s: %s %s %s" % (name, e.code, e.reason, e.read()[:500]))


def main():
    token = os.environ.get("CURSEFORGE_API_TOKEN", "")
    tag = os.environ.get("TAG", "")
    send = os.environ.get("UPLOAD", "") == "true"
    if not tag:
        sys.exit("no tag given")
    if send and not token:
        sys.exit("no CurseForge token: the Actions secret CURSEFORGE_API_TOKEN is missing or empty")
    version, interfaces = toc()
    if tag != "v" + version:
        sys.exit("the tag %s is not the TOC's version %s (tag v%s)" % (tag, version, version))
    pre = "-" in version
    print("Tag %s - %s" % (tag, "RELEASE: GitHub and CurseForge" if send else "smoke test: nothing will be published"))

    # 1. check, test and build - the same commands as on the author's machine
    run(sys.executable, "tests/run_tests.py")
    run(sys.executable, "build.py", "package")
    name = "SpamReporter-Forever-%s.zip" % version
    data = open(os.path.join(ROOT, "out", name), "rb").read()
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        if z.read("SpamReporter/SpamReporter.toc").decode("ascii").find("## Version: " + version) < 0:
            sys.exit("the zip's TOC is not version " + version)

    # 2. the notes, and CurseForge's game version for the TOC's interface - all checked before anything is sent
    gh = {"Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"}
    if os.environ.get("GITHUB_TOKEN"):
        gh["Authorization"] = "Bearer " + os.environ["GITHUB_TOKEN"]
    body = notes(version)
    html = to_html(body, gh)
    print("Notes (%d characters of HTML for CurseForge):\n    %s" % (len(html), body.replace("\n", "\n    ")))
    if not token:   # a smoke test before the secret is set: all but CurseForge checked
        sys.exit("\nThe zip and the notes are ready, but there is no CurseForge token yet: add the Actions secret "
                 "CURSEFORGE_API_TOKEN. Nothing was published or sent.")
    types = cf_get("/game/version-types", token)
    versions = cf_get("/game/versions", token)
    hits = [t for t in types if GAME_TYPE.lower() in t["name"].lower()]
    if len(hits) != 1:
        sys.exit("not exactly one CurseForge version type named like \"%s\": %s" % (GAME_TYPE, [t["name"] for t in hits]))
    wanted = {version_name(i) for i in interfaces}
    ids = [v for v in versions if v["gameVersionTypeID"] == hits[0]["id"] and v["name"] in wanted]
    if not ids:
        sys.exit("CurseForge lists none of %s under \"%s\"" % (sorted(wanted), hits[0]["name"]))
    meta = {"changelog": html, "changelogType": "html", "displayName": name,
            "gameVersions": [v["id"] for v in ids], "releaseType": "beta" if pre else "release"}
    print("\n%s (%d bytes): TOC interface %s -> %s %s; CurseForge release type %s" % (
        name, len(data), ", ".join(interfaces), hits[0]["name"],
        ", ".join("%s (id %s)" % (v["name"], v["id"]) for v in ids), meta["releaseType"]))

    if not send:
        print("\nSmoke test passed: the zip, the notes and the game version are ready. Nothing was published or sent.")
        return
    # 3. publish: the GitHub Release, then CurseForge
    github_release(tag, version, body, pre, name, data, gh)
    r = cf_upload(token, meta, name, data)
    print("Uploaded %s to CurseForge project %d: file id %s" % (name, PROJECT, r.get("id")))


if __name__ == "__main__":
    main()
