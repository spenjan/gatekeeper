#!/usr/bin/env python3
"""Development signing for Ask Okie in CI, driven by the App Store Connect API.

A development-signed build installs over the air on any iPhone registered to the team,
and can carry the test screen that App Store builds never do.

  setup --out DIR   find the four bundle ids, create one development profile per id
                    (covering every registered iPhone), and write dev.p12,
                    <target>.mobileprovision and signing.env
  cleanup           delete every profile this script made (names start "okie CI")

The Apple Development certificate is made once and kept encrypted in Backblaze B2
(the same bucket listen uses, under this app's own folder), because revoking it would
stop installed builds from launching. It is never revoked here. listen's own cleanup only
touches profiles named "listen CI", so the two pipelines can't break each other.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, B2_KEY_ID, B2_APP_KEY.
"""
import argparse
import base64
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.request

import jwt
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import b2  # noqa: E402

API = "https://api.appstoreconnect.apple.com/v1"
PROFILE_PREFIX = "okie CI "
# The stored certificate is found under the names it was first saved with ("gatekeeper-..."
# in b2.derive below). Changing them would orphan it, so they stay.
IDENTITY_FILE = "signing/dev-identity.json"

# Target name (as used in project.yml's OKIE_PROFILE_* settings) -> bundle id.
TARGETS = {
    "APP": "com.spencerjanis.okie",
    "SHIELDCONFIG": "com.spencerjanis.okie.shieldconfig",
    "SHIELDACTION": "com.spencerjanis.okie.shieldaction",
    "MONITOR": "com.spencerjanis.okie.monitor",
}

# Ids this script registers itself if missing, with the capabilities they need. A capability
# missing from an id that already exists is switched on too. The App Group itself
# (group.com.spencerjanis.okie) has to be made and ticked at developer.apple.com: the API
# can switch App Groups on for an id but can't say which group.
_SCREEN_TIME = ["FAMILY_CONTROLS", "APP_GROUPS"]
CREATABLE = {
    "com.spencerjanis.okie": ("Ask Okie", _SCREEN_TIME + ["IN_APP_PURCHASE", "USERNOTIFICATIONS_TIMESENSITIVE"]),
    "com.spencerjanis.okie.shieldconfig": ("Ask Okie Shield", _SCREEN_TIME),
    "com.spencerjanis.okie.shieldaction": ("Ask Okie Shield Action", _SCREEN_TIME),
    "com.spencerjanis.okie.monitor": ("Ask Okie Monitor", _SCREEN_TIME),
}


def token():
    with open(os.environ["ASC_KEY_PATH"]) as f:
        key = f.read()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
        key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(method, path, body=None, missing_ok=False):
    url = path if path.startswith("http") else API + path
    req = urllib.request.Request(url, method=method)
    req.add_header("Authorization", "Bearer " + token())
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, data) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        if missing_ok and e.code == 404:
            return None
        sys.exit(f"App Store Connect API {method} {path} failed: HTTP {e.code}\n{detail}")


def find_bundle_id(identifier):
    res = call("GET", f"/bundleIds?filter[identifier]={identifier}&limit=200&include=bundleIdCapabilities")
    for item in res.get("data", []):
        if item["attributes"]["identifier"] == identifier:
            caps = sorted(c["attributes"].get("capabilityType", "?") for c in res.get("included", [])
                          if c.get("type") == "bundleIdCapabilities")
            print(f"{identifier}: capabilities {', '.join(caps) or 'none'}")
            for needed in CREATABLE.get(identifier, ("", []))[1]:
                if needed not in caps:
                    enable(item["id"], needed)
            return item["id"]
    if identifier in CREATABLE:
        name, caps = CREATABLE[identifier]
        res = call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": identifier, "name": name, "platform": "IOS"}}})
        bid = res["data"]["id"]
        print(f"Registered {identifier}")
        for cap in caps:
            enable(bid, cap)
        return bid
    sys.exit(f"Bundle id {identifier} isn't registered. Register it with Family Controls and "
             "App Groups at developer.apple.com.")


def enable(bid, capability):
    # One capability the API refuses must not stop the rest: say so and carry on.
    try:
        call("POST", "/bundleIdCapabilities", {"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": capability},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}})
        print(f"Enabled {capability}")
    except SystemExit as e:
        print(f"COULD NOT enable {capability}: {str(e)[:300]}")


def p12_bytes(key, cert, password):
    # Legacy PKCS#12 encryption: macOS `security import` can't read the modern default.
    enc = (serialization.PrivateFormat.PKCS12.encryption_builder()
           .kdf_rounds(50000)
           .key_cert_algorithm(pkcs12.PBES.PBESv1SHA1And3KeyTripleDESCBC)
           .hmac_hash(hashes.SHA1())
           .build(password.encode()))
    return pkcs12.serialize_key_and_certificates(b"okie CI", key, cert, None, enc)


def stored_identity(bucket):
    raw = bucket.get(IDENTITY_FILE)
    if not raw:
        return None
    ident = json.loads(raw)
    res = call("GET", f"/certificates/{ident['cert_id']}", missing_ok=True)
    if not res:
        print("Stored development certificate no longer exists; making a new one")
        return None
    expires = res["data"]["attributes"].get("expirationDate", "")
    if expires and expires[:10] <= time.strftime("%Y-%m-%d", time.gmtime(time.time() + 7 * 86400)):
        print(f"Stored development certificate expires {expires}; making a new one")
        return None
    key, cert, _ = pkcs12.load_key_and_certificates(
        base64.b64decode(ident["p12"]), b2.derive("gatekeeper-signing").encode())
    print(f"Using stored development certificate {ident['cert_id']} (expires {expires[:10]})")
    return ident["cert_id"], key, cert


def new_certificate(bucket):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = (x509.CertificateSigningRequestBuilder()
           .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "okie CI")]))
           .sign(key, hashes.SHA256()))
    res = call("POST", "/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DEVELOPMENT",
        "csrContent": csr.public_bytes(serialization.Encoding.PEM).decode()}}})
    cert_id = res["data"]["id"]
    cert = x509.load_der_x509_certificate(base64.b64decode(res["data"]["attributes"]["certificateContent"]))
    print(f"Created development certificate {cert_id}")
    p12 = p12_bytes(key, cert, b2.derive("gatekeeper-signing"))
    bucket.put(IDENTITY_FILE, json.dumps({"cert_id": cert_id, "p12": base64.b64encode(p12).decode()}).encode(),
               "application/json")
    print("Stored the development certificate (encrypted) for future runs")
    return cert_id, key, cert


def setup(out):
    os.makedirs(out, exist_ok=True)
    if not b2.configured():
        sys.exit("B2_KEY_ID and B2_APP_KEY are required: the install page and the signing certificate live there.")
    bucket = b2.Bucket()
    cert_id, key, cert = stored_identity(bucket) or new_certificate(bucket)

    devices = call("GET", "/devices?filter[platform]=IOS&filter[status]=ENABLED&limit=200").get("data", [])
    iphones = [d for d in devices if d["attributes"].get("deviceClass") in ("IPHONE", "IPAD", "IPOD")] or devices
    if not iphones:
        sys.exit("No registered iPhone on the team. Register its UDID at developer.apple.com/account/resources/devices.")
    print(f"Registered iPhones: {len(iphones)}")

    stamp = time.strftime("%Y%m%d-%H%M%S", time.gmtime())
    env = []
    for target, identifier in TARGETS.items():
        bid = find_bundle_id(identifier)
        name = f"{PROFILE_PREFIX}{target.lower()} {stamp}"
        res = call("POST", "/profiles", {"data": {
            "type": "profiles",
            "attributes": {"name": name, "profileType": "IOS_APP_DEVELOPMENT"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bid}},
                "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
                "devices": {"data": [{"type": "devices", "id": d["id"]} for d in iphones]},
            }}})
        prof = res["data"]["attributes"]
        path = os.path.join(out, f"{target.lower()}.mobileprovision")
        with open(path, "wb") as f:
            f.write(base64.b64decode(prof["profileContent"]))
        print(f"Created development profile {name}")
        env += [f"OKIE_PROFILE_{target}={name}", f"OKIE_UUID_{target}={prof['uuid']}", f"OKIE_BUNDLE_{target}={identifier}"]

    password = secrets.token_urlsafe(24)
    with open(os.path.join(out, "dev.p12"), "wb") as f:
        f.write(p12_bytes(key, cert, password))
    with open(os.path.join(out, "signing.env"), "w") as f:
        f.write("\n".join([f"P12_PASSWORD={password}"] + env) + "\n")


def cleanup():
    res = call("GET", "/profiles?limit=200")
    for p in res.get("data", []):
        if p["attributes"]["name"].startswith(PROFILE_PREFIX):
            call("DELETE", f"/profiles/{p['id']}", missing_ok=True)
            print(f"Deleted profile {p['attributes']['name']}")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("setup")
    s.add_argument("--out", required=True)
    sub.add_parser("cleanup")
    a = ap.parse_args()
    setup(a.out) if a.cmd == "setup" else cleanup()


if __name__ == "__main__":
    main()
