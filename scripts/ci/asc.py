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

Drops: the repo is public, so files for Apple (like the demo video) are encrypted to a
key only this workflow can derive (X25519 + AES-GCM, see `seal`). Output never includes
the review contact details.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH.
"""
import base64
import hashlib
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
from asc_signing import call  # noqa: E402

from cryptography.hazmat.primitives import hashes, serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey  # noqa: E402
from cryptography.hazmat.primitives.ciphers.aead import AESGCM  # noqa: E402
from cryptography.hazmat.primitives.kdf.hkdf import HKDF  # noqa: E402

APP_ID = "6840447044"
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
        sys.exit("Not a Gatekeeper drop file.")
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
        print(a["version"], a["processingState"], a["uploadedDate"], "expired" if a.get("expired") else "")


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


def main():
    cmd, args = (sys.argv[1] if len(sys.argv) > 1 else "status"), sys.argv[2:]
    if cmd == "seal":  # local only: seal PUBKEY IN OUT
        open(args[2], "wb").write(seal(open(args[1], "rb").read(), args[0]))
        return
    if cmd == "pubkey":
        print("Drop public key:", base64.b64encode(_raw(_drop_private().public_key())).decode())
        return
    {"status": status, "builds": builds, "set-build": set_build, "set-notes": set_notes,
     "attach": attach, "add-for-review": add_for_review, "submit": submit}[cmd](*args)


if __name__ == "__main__":
    main()
