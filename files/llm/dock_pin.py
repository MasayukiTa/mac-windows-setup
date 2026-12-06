"""Dock への固定・解除（Hammerspoon の Dock 右クリックメニューから呼ぶ）。
使い方: python3 dock_pin.py status|add|remove /Applications/Foo.app
add / remove のあとは Dock を再起動して反映する（一瞬 Dock が消えて戻る）。"""
import plistlib
import subprocess
import sys
import urllib.parse

cmd, path = sys.argv[1], sys.argv[2].rstrip("/")
url = "file://" + urllib.parse.quote(path) + "/"
raw = subprocess.run(["defaults", "export", "com.apple.dock", "-"], capture_output=True).stdout
d = plistlib.loads(raw)
apps = d.get("persistent-apps", [])


def url_of(a):
    return a.get("tile-data", {}).get("file-data", {}).get("_CFURLString", "").rstrip("/")


pinned = any(url_of(a) == url.rstrip("/") for a in apps)
if cmd == "status":
    print("pinned" if pinned else "not")
    sys.exit(0)
if cmd == "add" and not pinned:
    apps.append({"tile-data": {"file-data": {"_CFURLString": url, "_CFURLStringType": 15}}})
elif cmd == "remove" and pinned:
    apps = [a for a in apps if url_of(a) != url.rstrip("/")]
else:
    sys.exit(0)
d["persistent-apps"] = apps
subprocess.run(["defaults", "import", "com.apple.dock", "-"], input=plistlib.dumps(d), check=True)
subprocess.run(["killall", "Dock"])
