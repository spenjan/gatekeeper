#!/usr/bin/env python3
"""Publish an ad hoc .ipa for tap-to-install (itms-services) on Backblaze B2.

  ota_publish.py --ipa build/adhoc/gatekeeper.ipa --build 2611280420 \
      --version 1.0 --bundle-id com.spencerjanis.gatekeeper --note "commit message"

Env: B2_KEY_ID, B2_APP_KEY (see b2.py). Files, under the unguessable folder:
  <secret>/index.html          install page (always the latest build)
  <secret>/manifest.plist      manifest for the latest build
  <secret>/gatekeeper.ipa           the latest build (older ones are deleted)
"""
import argparse
import html
import os
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import b2  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ipa", required=True)
    ap.add_argument("--build", required=True)
    ap.add_argument("--version", required=True)
    ap.add_argument("--bundle-id", required=True)
    ap.add_argument("--title", default="Gatekeeper")
    ap.add_argument("--note", default="")
    a = ap.parse_args()

    bucket = b2.Bucket()
    put = bucket.put
    with open(a.ipa, "rb") as f:
        ipa_url = put("gatekeeper.ipa", f.read(), "application/octet-stream")

    manifest = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>items</key><array><dict>
  <key>assets</key><array><dict>
    <key>kind</key><string>software-package</string>
    <key>url</key><string>{html.escape(ipa_url)}</string>
  </dict></array>
  <key>metadata</key><dict>
    <key>bundle-identifier</key><string>{a.bundle_id}</string>
    <key>bundle-version</key><string>{a.version}</string>
    <key>kind</key><string>software</string>
    <key>title</key><string>{html.escape(a.title)} ({a.build})</string>
  </dict>
</dict></array></dict></plist>
"""
    manifest_url = put("manifest.plist", manifest.encode(), "application/xml")
    install = "itms-services://?action=download-manifest&url=" + urllib.parse.quote(manifest_url, safe="")
    note = html.escape(a.note.splitlines()[0] if a.note else "")
    page = f"""<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Install Gatekeeper</title>
<style>body{{font:17px -apple-system,system-ui;margin:0;padding:48px 20px;text-align:center;background:#e6ebf0;color:#1b2a44}}
@media(prefers-color-scheme:dark){{body{{background:#10172a;color:#e6ebf0}}}}
a.b{{display:inline-block;margin:24px 0;padding:16px 28px;border-radius:14px;background:#1b2a44;color:#fff;text-decoration:none;font-weight:600}}
p{{opacity:.7;margin:6px 0}}</style></head><body>
<h1>Gatekeeper</h1><p>Build {a.build}</p><p>{note}</p>
<a class="b" href="{html.escape(install)}">Install</a>
<p>Installs over the current app and keeps your data.</p></body></html>
"""
    page_url = put("index.html", page.encode(), "text/html; charset=utf-8")
    # The repo is public, so its logs are too: never print the page URL (its folder also
    # holds the encrypted signing identity). The URL is stable; it lives in project notes.
    print("Published the install page")
    try:
        kept, deleted = bucket.prune()
        print(f"B2: kept {kept} files, deleted {deleted} old versions")
    except b2.B2Error as e:
        print(f"::warning::Could not delete old B2 file versions: {e}")
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(f"### Development build {a.build} published to the install page\n")


if __name__ == "__main__":
    main()
