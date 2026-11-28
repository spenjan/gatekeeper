#!/usr/bin/env python3
"""Throwaway App Store signing for CI, driven by the App Store Connect API.

Copied from spenjan/hew (itself adapted from listen). Each CI run creates one throwaway Apple
Distribution certificate plus one App Store provisioning profile per bundle id
(the app and every embedded extension), and deletes them all afterwards.
Nothing has to be exported from a Mac. Revoking a distribution certificate
does not affect builds already uploaded to TestFlight.

  setup   --bundle-id ID [--bundle-id ID ...] --team TEAM --out DIR
          writes DIR/dist.p12, DIR/profiles/<uuid>.mobileprovision,
          DIR/ExportOptions.plist and DIR/signing.env (P12_PASSWORD=...)
  cleanup revoke every cert/profile this script made (profiles named
          "gatekeeper store ..."), including leftovers from a run that died early

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (path to the .p8 file).
"""
import argparse
import base64
import json
import os
import plistlib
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

API = "https://api.appstoreconnect.apple.com/v1"
# Distinct from listen and hew prefixes (and from gatekeeper's dev "gatekeeper CI ") so they never delete each other's profiles.
PROFILE_PREFIX = "gatekeeper store "


def token():
    with open(os.environ["ASC_KEY_PATH"]) as f:
        key = f.read()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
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
    res = call("GET", f"/bundleIds?filter[identifier]={identifier}&limit=200")
    for item in res.get("data", []):
        if item["attributes"]["identifier"] == identifier:
            return item["id"]
    # Gatekeeper's bundle ids are registered once; a missing one means a typo
    # or a new extension. Never register silently: a wrong app id would orphan data.
    sys.exit(f"Bundle ID {identifier} is not registered on this team. Register it at "
             "developer.apple.com → Identifiers, then re-run.")


def new_certificate():
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = (x509.CertificateSigningRequestBuilder()
           .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "gatekeeper store")]))
           .sign(key, hashes.SHA256()))
    csr_pem = csr.public_bytes(serialization.Encoding.PEM).decode()
    res = call("POST", "/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": csr_pem}}})
    cert_id = res["data"]["id"]
    cert = x509.load_der_x509_certificate(base64.b64decode(res["data"]["attributes"]["certificateContent"]))
    print(f"Created distribution certificate {cert_id} ({cert.subject.rfc4514_string()})")
    return cert_id, key, cert


def p12_bytes(key, cert, password):
    # Legacy PKCS#12 encryption: macOS `security import` can't read the modern default.
    enc = (serialization.PrivateFormat.PKCS12.encryption_builder()
           .kdf_rounds(50000)
           .key_cert_algorithm(pkcs12.PBES.PBESv1SHA1And3KeyTripleDESCBC)
           .hmac_hash(hashes.SHA1())
           .build(password.encode()))
    return pkcs12.serialize_key_and_certificates(b"gatekeeper store", key, cert, None, enc)


def setup(bundle_ids, team, out):
    os.makedirs(os.path.join(out, "profiles"), exist_ok=True)
    cert_id, key, cert = new_certificate()
    env_path = os.path.join(out, "signing.env")
    # Written before anything else can fail, so cleanup can still revoke this certificate.
    with open(env_path, "w") as f:
        f.write(f"THROWAWAY_CERT_ID={cert_id}\n")
    stamp = time.strftime("%Y%m%d-%H%M%S", time.gmtime())
    mapping = {}
    for identifier in bundle_ids:
        bid = find_bundle_id(identifier)
        name = f"{PROFILE_PREFIX}{identifier} {stamp}"
        res = call("POST", "/profiles", {"data": {
            "type": "profiles",
            "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bid}},
                "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
            }}})
        profile = res["data"]
        uuid = profile["attributes"]["uuid"]
        with open(os.path.join(out, "profiles", f"{uuid}.mobileprovision"), "wb") as f:
            f.write(base64.b64decode(profile["attributes"]["profileContent"]))
        mapping[identifier] = name
        print(f"Created provisioning profile {profile['id']} ({name})")

    password = secrets.token_urlsafe(24)
    with open(os.path.join(out, "dist.p12"), "wb") as f:
        f.write(p12_bytes(key, cert, password))

    with open(os.path.join(out, "ExportOptions.plist"), "wb") as f:
        plistlib.dump({
            "method": "app-store-connect",
            "destination": "export",
            "teamID": team,
            "signingStyle": "manual",
            "signingCertificate": "Apple Distribution",
            "provisioningProfiles": mapping,
            "manageAppVersionAndBuildNumber": False,
            "uploadSymbols": True,
        }, f)

    with open(env_path, "a") as f:
        f.write(f"P12_PASSWORD={password}\n")


def cleanup():
    """Delete this script's profiles and revoke their certificates."""
    res = call("GET", "/profiles?limit=200&include=certificates")
    revoke = set()
    for p in res.get("data", []):
        if not p["attributes"]["name"].startswith(PROFILE_PREFIX):
            continue
        for c in p.get("relationships", {}).get("certificates", {}).get("data", []) or []:
            revoke.add(c["id"])
        call("DELETE", f"/profiles/{p['id']}", missing_ok=True)
        print(f"Deleted profile {p['attributes']['name']}")
    # A run that died between creating the certificate and its first profile.
    if os.environ.get("THROWAWAY_CERT_ID"):
        revoke.add(os.environ["THROWAWAY_CERT_ID"])
    for cid in revoke:
        call("DELETE", f"/certificates/{cid}", missing_ok=True)
        print(f"Revoked certificate {cid}")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("setup")
    s.add_argument("--bundle-id", action="append", required=True)
    s.add_argument("--team", required=True)
    s.add_argument("--out", required=True)
    sub.add_parser("cleanup")
    a = ap.parse_args()
    if a.cmd == "setup":
        setup(a.bundle_id, a.team, a.out)
    else:
        cleanup()


if __name__ == "__main__":
    main()
