"""SpamReporter build: check the add-on's files, then install them to WoW Forever's test folder.

usage: python build.py            check only
       python build.py install    check, then copy SpamReporter/ to the game's AddOns\\SpamReporter and verify sha256

Checks (any failure stops the build, exit status 1):
  - every file is ASCII; line endings are made CRLF in place (the game's add-on files are CRLF);
  - every .lua compiles on Lua 5.1 (lupa's lua51, the C VM the game's Lua is built from), with no unknown escape;
  - the TOC lists exactly the .lua files in the folder, and every file it lists exists.
Install writes only to AddOns\\SpamReporter. It never deletes: a file in the game folder that the build does not have is
named, for the user to remove.
"""
import hashlib
import os
import re
import shutil
import sys

REPO = os.path.dirname(os.path.abspath(__file__))
NAME = "SpamReporter"
SRC = os.path.join(REPO, NAME)
GAME_ADDONS = r"G:\battlenet\wow\World of Warcraft\_forever_\Interface\AddOns"
DEST = os.path.join(GAME_ADDONS, NAME)

BACKSLASH = 0x5C
# What may follow a backslash in a Lua 5.1 string: \a \b \f \n \r \t \v \\ \" \' \ddd, or a line end.
GOOD_ESCAPES = set(b"abfnrtv\"'0123456789") | {BACKSLASH, 0x0D, 0x0A}
ESCAPE = re.compile(re.escape(bytes([BACKSLASH])) + b"(.)", re.S)


def fail(msg):
    print("FAIL: " + msg)
    sys.exit(1)


def files():
    out = []
    for root, _, names in os.walk(SRC):
        for n in sorted(names):
            out.append(os.path.join(root, n))
    return out


def normalize(path):
    data = open(path, "rb").read()
    for i, line in enumerate(data.split(b"\n"), 1):
        bad = [b for b in line if b > 127]
        if bad:
            fail("%s:%d is not ASCII" % (os.path.relpath(path, REPO), i))
    crlf = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
    if crlf != data:
        open(path, "wb").write(crlf)
        print("made CRLF: " + os.path.relpath(path, REPO))


def compile_lua(paths):
    from lupa import lua51
    lua = lua51.LuaRuntime()
    loadstring = lua.eval("loadstring")
    for p in paths:
        src = open(p, "rb").read()
        res = loadstring(src, "@" + os.path.relpath(p, REPO))
        err = res[1] if isinstance(res, tuple) else None
        if err:
            fail("Lua 5.1 does not compile it: " + str(err))


def check_escapes(paths):
    """Lua 5.1 reads an unknown escape (a backslash and a T) as a plain T without a word, so a texture path written
    with single backslashes compiles and then points nowhere. Every backslash in a Lua file must start a real escape.
    The escapes are read left to right a pair at a time, so a doubled backslash and the letter after it pass."""
    for p in paths:
        for i, line in enumerate(open(p, "rb").read().split(b"\n"), 1):
            for m in ESCAPE.finditer(line):
                if m.group(1)[0] not in GOOD_ESCAPES:
                    fail("%s:%d has the escape %s (a path needs two backslashes)" % (
                        os.path.relpath(p, REPO), i, m.group().decode("ascii")))


def toc_files():
    toc = os.path.join(SRC, NAME + ".toc")
    listed = []
    for line in open(toc, "r", encoding="ascii").read().splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            listed.append(line.replace("\\", "/"))
    return listed


def check():
    all_files = files()
    for p in all_files:
        normalize(p)
    lua = [p for p in all_files if p.endswith(".lua")]
    compile_lua(lua)
    check_escapes(lua)
    listed = toc_files()
    for f in listed:
        if not os.path.isfile(os.path.join(SRC, f)):
            fail("the TOC lists %s, which does not exist" % f)
    rel_lua = sorted(os.path.relpath(p, SRC).replace("\\", "/") for p in lua)
    missing = [f for f in rel_lua if f not in listed]
    if missing:
        fail("not in the TOC: " + ", ".join(missing))
    print("checked %d files (%d Lua): ASCII, CRLF, Lua 5.1, escapes, TOC" % (len(all_files), len(lua)))


def sha(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


def install():
    if os.path.basename(DEST) != NAME or os.path.dirname(DEST) != GAME_ADDONS:
        fail("refusing to install anywhere but AddOns\\" + NAME)
    if not os.path.isdir(GAME_ADDONS):
        fail("no game AddOns folder at " + GAME_ADDONS)
    for p in files():
        rel = os.path.relpath(p, SRC)
        target = os.path.join(DEST, rel)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copyfile(p, target)
        if sha(p) != sha(target):
            fail("sha256 differs after copying " + rel)
        print("installed %s  sha256 %s" % (rel, sha(target)[:16]))
    ours = set(os.path.relpath(p, SRC) for p in files())
    for root, _, names in os.walk(DEST):
        for n in names:
            rel = os.path.relpath(os.path.join(root, n), DEST)
            if rel not in ours:
                print("NOTE: %s is in the game folder but not in this build - remove it by hand" % rel)
    print("installed to " + DEST)


if __name__ == "__main__":
    check()
    if len(sys.argv) > 1 and sys.argv[1] == "install":
        install()
