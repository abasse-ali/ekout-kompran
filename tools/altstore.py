"""The catalog AltStore reads to offer the app, then its new versions, on the iPhone itself. It is
published next to MesApplis.ipa with each version, and describes that file only.
Format: https://faq.altstore.io/developers/make-a-source

    python3 tools/altstore.py MesApplis.ipa v57 notes.md > altstore.json
"""
import datetime
import hashlib
import json
import os
import plistlib
import re
import sys
import zipfile

REPOSITORY = "abasse-ali/ekout-kompran"

ipa, tag, notes = sys.argv[1:4]
with zipfile.ZipFile(ipa) as archive:
    path = next(name for name in archive.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name))
    info = plistlib.loads(archive.read(path))
with open(ipa, "rb") as file:
    sha256 = hashlib.sha256(file.read()).hexdigest()
with open(notes, encoding="utf-8") as file:
    # Without the number of the change on GitHub: "… (#12)".
    news = re.sub(r"\s*\(#\d+\)$", "", file.read().strip(), count=1, flags=re.M)

catalog = {
    "name": "Mes Applis",
    "subtitle": "Ekout Kompran et WebTrad",
    "website": f"https://github.com/{REPOSITORY}",
    "tintColor": "#2F6BFF",
    "apps": [{
        "name": info["CFBundleDisplayName"],
        # AltStore adds the team's identifier to it, as Sideloadly does: with the same Apple ID,
        # the app replaces the one already there and keeps what it contains.
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": REPOSITORY.split("/")[0],
        "subtitle": "Ekout Kompran et WebTrad",
        "localizedDescription": "Deux apps en une : Ekout Kompran (transcription en direct, résumé et rédaction par IA) "
                                "et WebTrad (traduction de webtoons, manhwa et mangas).",
        "iconURL": f"https://raw.githubusercontent.com/{REPOSITORY}/main/EkoutKompran/Assets.xcassets/AppIcon.appiconset/icon.png",
        "tintColor": "#2F6BFF",
        "category": "utilities",
        # AltStore refuses a file that does not match these exactly.
        "versions": [{
            "version": info["CFBundleShortVersionString"],
            "buildVersion": info["CFBundleVersion"],
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": news,
            "downloadURL": f"https://github.com/{REPOSITORY}/releases/download/{tag}/{os.path.basename(ipa)}",
            "size": os.path.getsize(ipa),
            "sha256": sha256,
            "minOSVersion": info["MinimumOSVersion"],
        }],
        # Everything the app may ask for: AltStore warns when one is missing.
        "appPermissions": {
            "entitlements": [],
            "privacy": {key: text for key, text in info.items() if re.fullmatch(r"NS\w+UsageDescription", key)},
        },
    }],
    "news": [],
}
sys.stdout.reconfigure(encoding="utf-8")
json.dump(catalog, sys.stdout, ensure_ascii=False, indent=2)
print()
