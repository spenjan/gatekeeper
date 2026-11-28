#!/usr/bin/env python3
"""Upload App Store screenshots through the App Store Connect API.

Replaces every screenshot in the iPhone 6.9" set of the editable version's
en-US localization with the given PNGs, in the order given.

  asc_screenshots.py --app-id 6840447044 shots/light-*.png

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (path to the .p8 file).
"""
import argparse
import hashlib
import os
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
from asc_signing import call  # noqa: E402  (same JWT + error handling)

DISPLAY_TYPE = "APP_IPHONE_67"  # the 6.9" slot: 1320x2868 and 1290x2796
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"}


def editable_localization(app_id, locale):
    versions = call("GET", f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=20")["data"]
    version = next((v for v in versions if v["attributes"]["appStoreState"] in EDITABLE), None)
    if not version:
        sys.exit("No editable iOS version on this app.")
    locs = call("GET", f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"]
    loc = next((l for l in locs if l["attributes"]["locale"] == locale), None)
    if not loc:
        sys.exit(f"Version {version['attributes']['versionString']} has no {locale} localization.")
    print(f"Version {version['attributes']['versionString']}, localization {locale}")
    return loc["id"]


def screenshot_set(loc_id):
    sets = call("GET", f"/appStoreVersionLocalizations/{loc_id}/appScreenshotSets")["data"]
    found = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == DISPLAY_TYPE), None)
    if found:
        return found["id"]
    res = call("POST", "/appScreenshotSets", {"data": {
        "type": "appScreenshotSets",
        "attributes": {"screenshotDisplayType": DISPLAY_TYPE},
        "relationships": {"appStoreVersionLocalization": {
            "data": {"type": "appStoreVersionLocalizations", "id": loc_id}}}}})
    return res["data"]["id"]


def upload(set_id, path):
    data = open(path, "rb").read()
    name = os.path.basename(path)
    res = call("POST", "/appScreenshots", {"data": {
        "type": "appScreenshots",
        "attributes": {"fileName": name, "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})
    shot = res["data"]
    for op in shot["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
        for h in op.get("requestHeaders") or []:
            req.add_header(h["name"], h["value"])
        urllib.request.urlopen(req).read()
    call("PATCH", f"/appScreenshots/{shot['id']}", {"data": {
        "type": "appScreenshots", "id": shot["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    return shot["id"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--app-id", required=True)
    ap.add_argument("--locale", default="en-US")
    ap.add_argument("files", nargs="+")
    a = ap.parse_args()
    if len(a.files) > 10:
        sys.exit("App Store Connect takes at most 10 screenshots per set.")

    set_id = screenshot_set(editable_localization(a.app_id, a.locale))
    for old in call("GET", f"/appScreenshotSets/{set_id}/appScreenshots")["data"]:
        call("DELETE", f"/appScreenshots/{old['id']}", missing_ok=True)
        print(f"Removed {old['attributes']['fileName']}")
    ids = []
    for path in a.files:
        ids.append(upload(set_id, path))
        print(f"Uploaded {os.path.basename(path)}")

    # Wait for Apple to process them, then report.
    for _ in range(30):
        states = [call("GET", f"/appScreenshots/{i}")["data"]["attributes"]["assetDeliveryState"]["state"]
                  for i in ids]
        if all(s in ("COMPLETE", "FAILED") for s in states):
            break
        time.sleep(4)
    print("States:", ", ".join(states))
    if any(s != "COMPLETE" for s in states):
        sys.exit("Some screenshots did not process; check App Store Connect.")


if __name__ == "__main__":
    main()
