#!/usr/bin/env python3
"""App Store Connect chores through the API, so nobody has to sign in to the website.

  asc.py status                    version state, build, notes, review attachments
  asc.py builds                    recent builds and their processing state
  asc.py set-build 2611291835      attach a build to the editable version
  asc.py set-notes FILE            replace the App Review notes with FILE's text
  asc.py attach FILE.enc           decrypt a drop (see `pubkey`) and attach it to App Review Information
  asc.py add-for-review            put the version in a draft review submission (does NOT submit)
  asc.py submit                    submit the draft for review
  asc.py pubkey                    print the drop public key (stable; derived from the ASC key)
  asc.py cancel                    pull a waiting submission back out of review
  asc.py subs                      create or update the subscription group, both plans, US prices
  asc.py subs-shot FILE            set FILE as the App Review screenshot for both plans
  asc.py subs-submit               put both plans in for review alongside the version
  asc.py ids                       register the bundle ids and their capabilities, and show what's missing
  asc.py app                       show the app record for the bundle id, if it exists yet

Drops: the repo is public, so files for Apple (like the demo video) are encrypted to a
key only this workflow can derive (X25519 + AES-GCM, see `seal`). Output never includes
the review contact details.

Which app: ASC_BUNDLE_ID (default com.spencerjanis.okie, Ask Okie). The earlier app,
com.spencerjanis.gatekeeper, is still reachable by setting it.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH.
"""
import base64
import hashlib
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
from store_signing import call  # noqa: E402

from cryptography.hazmat.primitives import hashes, serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey  # noqa: E402
from cryptography.hazmat.primitives.ciphers.aead import AESGCM  # noqa: E402
from cryptography.hazmat.primitives.kdf.hkdf import HKDF  # noqa: E402

BUNDLE_ID = os.environ.get("ASC_BUNDLE_ID") or "com.spencerjanis.okie"
OKIE = BUNDLE_ID == "com.spencerjanis.okie"
APP_NAME = "Ask Okie" if OKIE else "Gatekeeper"
# Looked up from the bundle id in main(), so nothing here is tied to one app record.
APP_ID = None


def find_app():
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE_ID}&limit=10")["data"]
    return next((a for a in apps if a["attributes"]["bundleId"] == BUNDLE_ID), None)
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"}
# Once a version is in a draft submission it reads READY_FOR_REVIEW; status and submit still need it.
PENDING = EDITABLE | {"READY_FOR_REVIEW", "WAITING_FOR_REVIEW", "IN_REVIEW"}
MAGIC = b"GKDROP1"


# --- drops -------------------------------------------------------------------

def _drop_private():
    with open(os.environ["ASC_KEY_PATH"], "rb") as f:
        seed = hashlib.sha256(b"gatekeeper-drop:" + f.read().strip()).digest()
    return X25519PrivateKey.from_private_bytes(seed)


def _raw(pub):
    return pub.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)


def _aes_key(shared, eph_pub):
    return HKDF(hashes.SHA256(), 32, salt=eph_pub, info=b"gatekeeper-drop").derive(shared)


def seal(data, recipient_pub_b64):
    """Encrypt for the workflow. Used locally: python3 asc.py seal PUBKEY IN OUT."""
    recipient = X25519PublicKey.from_public_bytes(base64.b64decode(recipient_pub_b64))
    eph = X25519PrivateKey.generate()
    eph_pub = _raw(eph.public_key())
    nonce = os.urandom(12)
    ct = AESGCM(_aes_key(eph.exchange(recipient), eph_pub)).encrypt(nonce, data, MAGIC)
    return MAGIC + eph_pub + nonce + ct


def unseal(blob):
    if not blob.startswith(MAGIC):
        sys.exit("Not a drop file made for this workflow.")
    eph_pub, nonce, ct = blob[7:39], blob[39:51], blob[51:]
    shared = _drop_private().exchange(X25519PublicKey.from_public_bytes(eph_pub))
    return AESGCM(_aes_key(shared, eph_pub)).decrypt(nonce, ct, MAGIC)


# --- lookups -----------------------------------------------------------------

def version(states=EDITABLE):
    vs = call("GET", f"/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS&limit=20")["data"]
    v = next((v for v in vs if v["attributes"]["appStoreState"] in states), None)
    if not v:
        sys.exit("No editable iOS version. States: " + ", ".join(
            f"{x['attributes']['versionString']}={x['attributes']['appStoreState']}" for x in vs))
    return v


def review_detail(vid):
    res = call("GET", f"/appStoreVersions/{vid}/appStoreReviewDetail", missing_ok=True)
    if res and res.get("data"):
        return res["data"]
    return call("POST", "/appStoreReviewDetails", {"data": {
        "type": "appStoreReviewDetails",
        "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})["data"]


def draft_submission():
    subs = call("GET", f"/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&limit=20")["data"]
    return next((s for s in subs if s["attributes"]["state"] == "READY_FOR_REVIEW"), None)


# --- commands ----------------------------------------------------------------

def status():
    v = version(PENDING)
    a = v["attributes"]
    print(f"Version {a['versionString']}: {a['appStoreState']}")
    b = call("GET", f"/appStoreVersions/{v['id']}/build", missing_ok=True)
    print("Build:", b["data"]["attributes"]["version"] if b and b.get("data") else "none")
    rd = review_detail(v["id"])
    notes = rd["attributes"].get("notes") or ""
    print(f"Review notes: {len(notes)} characters")
    print("  " + notes.replace("\n", "\n  "))
    atts = call("GET", f"/appStoreReviewDetails/{rd['id']}/appStoreReviewAttachments")["data"]
    print("Review attachments:", ", ".join(
        f"{x['attributes']['fileName']} ({x['attributes'].get('assetDeliveryState', {}).get('state')})"
        for x in atts) or "none")
    sub = draft_submission()
    if sub:
        items = call("GET", f"/reviewSubmissions/{sub['id']}/items")["data"]
        print(f"Draft review submission: {len(items)} item(s), not submitted")
    else:
        print("Draft review submission: none")


def builds():
    res = call("GET", f"/builds?filter[app]={APP_ID}&sort=-uploadedDate&limit=8")["data"]
    for b in res:
        a = b["attributes"]
        print(a["version"], a["processingState"], a["uploadedDate"], "expired" if a.get("expired") else "",
              f"encryption={a.get('usesNonExemptEncryption')}")


def set_build(number):
    res = call("GET", f"/builds?filter[app]={APP_ID}&filter[version]={number}")["data"]
    if not res:
        sys.exit(f"No build {number}.")
    if res[0]["attributes"]["processingState"] != "VALID":
        sys.exit(f"Build {number} is {res[0]['attributes']['processingState']}, not ready yet.")
    v = version()
    call("PATCH", f"/appStoreVersions/{v['id']}/relationships/build",
         {"data": {"type": "builds", "id": res[0]["id"]}})
    print(f"Version {v['attributes']['versionString']} now uses build {number}.")


def set_notes(path):
    text = open(path).read().strip()
    if len(text) > 4000:
        sys.exit(f"Notes are {len(text)} characters; App Store Connect allows 4000.")
    rd = review_detail(version()["id"])
    call("PATCH", f"/appStoreReviewDetails/{rd['id']}", {"data": {
        "type": "appStoreReviewDetails", "id": rd["id"], "attributes": {"notes": text}}})
    print(f"Review notes updated ({len(text)} characters).")


def attach(path):
    blob = open(path, "rb").read()
    data = unseal(blob) if path.endswith(".enc") else blob
    name = os.path.basename(path).removesuffix(".enc")
    rd = review_detail(version()["id"])
    for old in call("GET", f"/appStoreReviewDetails/{rd['id']}/appStoreReviewAttachments")["data"]:
        if old["attributes"]["fileName"] == name:
            call("DELETE", f"/appStoreReviewAttachments/{old['id']}")
            print(f"Replaced the earlier {name}.")
    att = call("POST", "/appStoreReviewAttachments", {"data": {
        "type": "appStoreReviewAttachments",
        "attributes": {"fileName": name, "fileSize": len(data)},
        "relationships": {"appStoreReviewDetail": {"data": {"type": "appStoreReviewDetails", "id": rd["id"]}}}}})["data"]
    for op in att["attributes"]["uploadOperations"]:
        req = urllib.request.Request(op["url"], data=data[op["offset"]:op["offset"] + op["length"]], method=op["method"])
        for h in op.get("requestHeaders") or []:
            req.add_header(h["name"], h["value"])
        urllib.request.urlopen(req).read()
    call("PATCH", f"/appStoreReviewAttachments/{att['id']}", {"data": {
        "type": "appStoreReviewAttachments", "id": att["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    print(f"Attached {name} ({len(data) // 1024} KB) to App Review Information.")


def add_for_review():
    v = version(EDITABLE | {"READY_FOR_REVIEW"})
    if v["attributes"]["appStoreState"] == "READY_FOR_REVIEW" and draft_submission():
        print("Version is already in the draft submission.")
        return draft_submission()
    sub = draft_submission() or call("POST", "/reviewSubmissions", {"data": {
        "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
    items = call("GET", f"/reviewSubmissions/{sub['id']}/items?include=appStoreVersion")["data"]
    if any((i["relationships"].get("appStoreVersion") or {}).get("data", {}) and
           i["relationships"]["appStoreVersion"]["data"]["id"] == v["id"] for i in items):
        print("Version is already in the draft submission.")
        return sub
    call("POST", "/reviewSubmissionItems", {"data": {
        "type": "reviewSubmissionItems",
        "relationships": {
            "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
            "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    print(f"Version {v['attributes']['versionString']} added to the draft submission (not submitted).")
    return sub


def submit():
    sub = add_for_review()
    call("PATCH", f"/reviewSubmissions/{sub['id']}", {"data": {
        "type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}})
    print("Submitted for App Review.")



# --- subscriptions -----------------------------------------------------------

GROUP_NAME = APP_NAME
PLANS = [
    # productId, name, period, level (1 = highest), US price, description (max 55 chars)
    (f"{BUNDLE_ID}.yearly", f"{APP_NAME} Yearly", "ONE_YEAR", 1, "9.99",
     "Okie holds your apps, all year." if OKIE else "Every case heard, all year."),
    (f"{BUNDLE_ID}.monthly", f"{APP_NAME} Monthly", "ONE_MONTH", 2, "0.99",
     "Okie holds your apps, month to month." if OKIE else "Every case heard, month to month."),
]


def _all(path):
    out, url = [], path
    while url:
        res = call("GET", url)
        out += res.get("data", [])
        url = (res.get("links") or {}).get("next")
    return out


def _group():
    groups = _all(f"/apps/{APP_ID}/subscriptionGroups")
    g = next((g for g in groups if g["attributes"]["referenceName"] == GROUP_NAME), None)
    if not g:
        g = call("POST", "/subscriptionGroups", {"data": {
            "type": "subscriptionGroups", "attributes": {"referenceName": GROUP_NAME},
            "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
        print("Created subscription group.")
    locs = _all(f"/subscriptionGroups/{g['id']}/subscriptionGroupLocalizations")
    if not any(l["attributes"]["locale"] == "en-US" for l in locs):
        call("POST", "/subscriptionGroupLocalizations", {"data": {
            "type": "subscriptionGroupLocalizations",
            "attributes": {"locale": "en-US", "name": APP_NAME, "customAppName": APP_NAME},
            "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": g["id"]}}}}})
        print("Added group display name.")
    return g


def _plans():
    g = _group()
    existing = {x["attributes"]["productId"]: x for x in _all(f"/subscriptionGroups/{g['id']}/subscriptions")}
    return g, existing


def subs():
    g, existing = _plans()
    for pid, name, period, level, price, desc in PLANS:
        sub = existing.get(pid)
        if not sub:
            sub = call("POST", "/subscriptions", {"data": {
                "type": "subscriptions",
                "attributes": {"name": name, "productId": pid, "subscriptionPeriod": period,
                               "groupLevel": level, "familySharable": False,
                               "reviewNote": "Auto-renewing subscription. The app shows the paywall after setup; "
                                             "without an active subscription it holds no apps."},
                "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": g["id"]}}}}})["data"]
            print(f"Created {pid}.")
        sid = sub["id"]
        locs = _all(f"/subscriptions/{sid}/subscriptionLocalizations")
        en = next((l for l in locs if l["attributes"]["locale"] == "en-US"), None)
        if en and en["attributes"].get("description") != desc:
            call("PATCH", f"/subscriptionLocalizations/{en['id']}", {"data": {
                "type": "subscriptionLocalizations", "id": en["id"],
                "attributes": {"description": desc}}})
            print(f"  updated {pid} description.")  # Apple locks this while the plan is in review
        if not en:
            call("POST", "/subscriptionLocalizations", {"data": {
                "type": "subscriptionLocalizations",
                "attributes": {"locale": "en-US", "name": name.replace(APP_NAME + " ", ""), "description": desc},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}}}}})
            print(f"  localized {pid}.")
        avail = call("GET", f"/subscriptions/{sid}/subscriptionAvailability", missing_ok=True)
        if not (avail and avail.get("data")):
            call("POST", "/subscriptionAvailabilities", {"data": {
                "type": "subscriptionAvailabilities", "attributes": {"availableInNewTerritories": False},
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": sid}},
                    "availableTerritories": {"data": [{"type": "territories", "id": "USA"}]}}}})
            print("  available in the US only.")
        prices = _all(f"/subscriptions/{sid}/prices?filter[territory]=USA&include=subscriptionPricePoint")
        if not prices:
            points = _all(f"/subscriptions/{sid}/pricePoints?filter[territory]=USA&limit=200")
            point = next((p for p in points if p["attributes"]["customerPrice"] == price), None)
            if not point:
                near = sorted({p["attributes"]["customerPrice"] for p in points}, key=float)
                sys.exit(f"No US price point at {price}. Nearby: {[x for x in near if 0.5 < float(x) < 12]}")
            call("POST", "/subscriptionPrices", {"data": {
                "type": "subscriptionPrices", "attributes": {"preserveCurrentPrice": False},
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": sid}},
                    "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": point["id"]}},
                    "territory": {"data": {"type": "territories", "id": "USA"}}}}})
            print(f"  priced at ${price} in the US.")
        _fill_prices(sid)
    subs_status()


def _fill_prices(sid):
    """Apple wants a price in every territory before review, even with US-only availability.
    Use Apple's own equalized equivalents of the US price."""
    have = {p["relationships"]["territory"]["data"]["id"] for p in
            _all(f"/subscriptions/{sid}/prices?include=territory&limit=200")
            if (p.get("relationships") or {}).get("territory", {}).get("data")}
    us = _all(f"/subscriptions/{sid}/prices?filter[territory]=USA&include=subscriptionPricePoint")
    point_id = us[0]["relationships"]["subscriptionPricePoint"]["data"]["id"]
    added = 0
    for eq in _all(f"/subscriptionPricePoints/{point_id}/equalizations?limit=200&include=territory"):
        terr = eq["relationships"]["territory"]["data"]["id"]
        if terr in have:
            continue
        call("POST", "/subscriptionPrices", {"data": {
            "type": "subscriptionPrices", "attributes": {"preserveCurrentPrice": False},
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": sid}},
                "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": eq["id"]}},
                "territory": {"data": {"type": "territories", "id": terr}}}}})
        added += 1
    print(f"  equivalent prices added in {added} more territories (still sold in the US only).")


def subs_status():
    g, existing = _plans()
    for pid, *_ in PLANS:
        sub = existing.get(pid)
        if not sub:
            print(f"{pid}: missing")
            continue
        sid = sub["id"]
        shot = call("GET", f"/subscriptions/{sid}/appStoreReviewScreenshot", missing_ok=True)
        shot_state = ((shot or {}).get("data") or {}).get("attributes", {}).get("assetDeliveryState", {}) or {}
        locs = [(l["attributes"]["locale"], l["attributes"].get("state")) for l in
                _all(f"/subscriptions/{sid}/subscriptionLocalizations")]
        prices = len(_all(f"/subscriptions/{sid}/prices?limit=200"))
        avail = call("GET", f"/subscriptions/{sid}/subscriptionAvailability", missing_ok=True)
        print(f"{pid}: {sub['attributes'].get('state')}; screenshot {shot_state.get('state')} "
              f"{shot_state.get('errors') or ''}; localizations {locs}; prices {prices}; "
              f"availability {'set' if avail and avail.get('data') else 'none'}")
    glocs = [(l["attributes"]["locale"], l["attributes"].get("state")) for l in
             _all(f"/subscriptionGroups/{g['id']}/subscriptionGroupLocalizations")]
    print(f"group localizations {glocs}")


def subs_shot(path):
    data = open(path, "rb").read()
    _, existing = _plans()
    for pid, *_ in PLANS:
        sid = existing[pid]["id"]
        old = call("GET", f"/subscriptions/{sid}/appStoreReviewScreenshot", missing_ok=True)
        if old and old.get("data"):
            call("DELETE", f"/subscriptionAppStoreReviewScreenshots/{old['data']['id']}")
        shot = call("POST", "/subscriptionAppStoreReviewScreenshots", {"data": {
            "type": "subscriptionAppStoreReviewScreenshots",
            "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}}}}})["data"]
        for op in shot["attributes"]["uploadOperations"]:
            req = urllib.request.Request(op["url"], data=data[op["offset"]:op["offset"] + op["length"]], method=op["method"])
            for h in op.get("requestHeaders") or []:
                req.add_header(h["name"], h["value"])
            urllib.request.urlopen(req).read()
        call("PATCH", f"/subscriptionAppStoreReviewScreenshots/{shot['id']}", {"data": {
            "type": "subscriptionAppStoreReviewScreenshots", "id": shot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
        print(f"Review screenshot set for {pid}.")


def subs_submit():
    _, existing = _plans()
    for pid, *_ in PLANS:
        sub = existing[pid]
        if sub["attributes"].get("state") in {"WAITING_FOR_REVIEW", "IN_REVIEW", "APPROVED"}:
            print(f"{pid}: already {sub['attributes']['state']}")
            continue
        call("POST", "/subscriptionSubmissions", {"data": {
            "type": "subscriptionSubmissions",
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}}}}})
        print(f"{pid}: submitted for review with the version.")


def cancel():
    subs_ = call("GET", f"/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&limit=20")["data"]
    live = [x for x in subs_ if x["attributes"]["state"] in {"WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"}]
    if not live:
        print("Nothing in review to cancel.")
        return
    for x in live:
        call("PATCH", f"/reviewSubmissions/{x['id']}", {"data": {
            "type": "reviewSubmissions", "id": x["id"], "attributes": {"canceled": True}}})
        print(f"Canceled the {x['attributes']['state']} submission. It can take a minute to clear.")


def _localization(states=EDITABLE):
    v = version(states)
    locs = call("GET", f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]
    return next(l for l in locs if l["attributes"]["locale"] == "en-US")


def show_description():
    print(_localization(PENDING)["attributes"].get("description") or "")


def set_description(path):
    text = open(path).read().strip()
    loc = _localization()
    call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", {"data": {
        "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"description": text}}})
    print(f"Description updated ({len(text)} characters).")


def submissions():
    subs_ = call("GET", f"/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&limit=20")["data"]
    for x in subs_:
        st = x["attributes"]["state"]
        if st in {"COMPLETE", "CANCELING"}:
            continue
        items = call("GET", f"/reviewSubmissions/{x['id']}/items?limit=50")["data"]
        kinds = []
        for i in items:
            rel = {k: v.get("data") for k, v in (i.get("relationships") or {}).items() if isinstance(v, dict)}
            kinds.append(f"{i['attributes'].get('state')}:" + ",".join(k for k, v in rel.items() if v))
        print(f"{x['id']} {st} items={len(items)} {kinds}")


def resubmit():
    subs_ = call("GET", f"/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&limit=20")["data"]
    open_ = next((x for x in subs_ if x["attributes"]["state"] == "UNRESOLVED_ISSUES"), None)
    if not open_:
        sys.exit("No submission with unresolved issues.")
    call("PATCH", f"/reviewSubmissions/{open_['id']}", {"data": {
        "type": "reviewSubmissions", "id": open_["id"], "attributes": {"submitted": True}}})
    print("Resubmitted the rejected submission with its current items.")


def readd_version():
    """After a rejection with a new build: swap the rejected version item in the open
    submission for a fresh one, keeping the subscription items, then resubmit."""
    v = version(EDITABLE)
    subs_ = call("GET", f"/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&limit=20")["data"]
    for x in subs_:
        if x["attributes"]["state"] == "READY_FOR_REVIEW":
            pass  # an empty draft can't be canceled; it's harmless and gets reused later
    open_ = next((x for x in subs_ if x["attributes"]["state"] == "UNRESOLVED_ISSUES"), None)
    if not open_:
        sys.exit("No submission with unresolved issues.")
    items = call("GET", f"/reviewSubmissions/{open_['id']}/items?include=appStoreVersion&limit=50")["data"]
    for i in items:
        if i["attributes"].get("state") == "REJECTED":
            call("DELETE", f"/reviewSubmissionItems/{i['id']}")
            print("Removed the rejected version item.")
    call("POST", "/reviewSubmissionItems", {"data": {
        "type": "reviewSubmissionItems",
        "relationships": {
            "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": open_["id"]}},
            "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    print("Added version 1.0 back to the submission.")
    call("PATCH", f"/reviewSubmissions/{open_['id']}", {"data": {
        "type": "reviewSubmissions", "id": open_["id"], "attributes": {"submitted": True}}})
    print("Resubmitted for App Review.")

# --- a new app's identifiers --------------------------------------------------

def ids():
    """Registers the app's bundle ids with the capabilities the API can switch on. The
    App Group itself can only be made and ticked at developer.apple.com."""
    import dev_signing
    for target, identifier in dev_signing.TARGETS.items():
        dev_signing.find_bundle_id(identifier)
    print("Still to do at developer.apple.com, which the API can't: on each id tick Family Controls "
          "and App Groups with group." + BUNDLE_ID + "; on the app id also tick Time Sensitive Notifications.")


def app():
    a = find_app()
    if not a:
        print(f"No app record for {BUNDLE_ID} yet. It has to be created on the App Store Connect website.")
        return
    at = a["attributes"]
    print(f"{at['name']} · Apple ID {a['id']} · SKU {at['sku']} · {at['bundleId']}")


def main():
    global APP_ID
    cmd, args = (sys.argv[1] if len(sys.argv) > 1 else "status"), sys.argv[2:]
    if cmd == "seal":  # local only: seal PUBKEY IN OUT
        open(args[2], "wb").write(seal(open(args[1], "rb").read(), args[0]))
        return
    if cmd == "pubkey":
        print("Drop public key:", base64.b64encode(_raw(_drop_private().public_key())).decode())
        return
    if cmd == "ids":
        return ids()
    found = find_app()
    if cmd == "app":
        return app()
    if not found:
        sys.exit(f"No app record for {BUNDLE_ID} yet. Create it on the App Store Connect website first.")
    APP_ID = found["id"]
    {"status": status, "builds": builds, "set-build": set_build, "set-notes": set_notes,
     "attach": attach, "add-for-review": add_for_review, "submit": submit, "cancel": cancel,
     "subs": subs, "subs-status": subs_status, "subs-shot": subs_shot, "subs-submit": subs_submit,
     "show-description": show_description, "set-description": set_description,
     "submissions": submissions, "resubmit": resubmit, "readd-version": readd_version}[cmd](*args)


if __name__ == "__main__":
    main()
