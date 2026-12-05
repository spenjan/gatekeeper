"""Minimal Backblaze B2 client (stdlib only) for the CI scripts.

Env: B2_KEY_ID, B2_APP_KEY — an application key restricted to one public bucket.
Everything goes under an unguessable folder derived from the app key, so the
bucket can be public without anyone being able to find or list our files.
"""
import base64
import hashlib
import json
import os
import urllib.error
import urllib.parse
import urllib.request


class B2Error(Exception):
    pass


def configured():
    return bool(os.environ.get("B2_KEY_ID", "").strip() and os.environ.get("B2_APP_KEY", "").strip())


def derive(label):
    """A secret string derived from the B2 app key (stable across runs)."""
    return hashlib.sha256((label + ":" + os.environ["B2_APP_KEY"].strip()).encode()).hexdigest()


def _json(url, token=None, body=None, basic=None):
    req = urllib.request.Request(url, method="POST" if body is not None else "GET")
    if basic:
        req.add_header("Authorization", "Basic " + base64.b64encode(basic.encode()).decode())
    elif token:
        req.add_header("Authorization", token)
    data = json.dumps(body).encode() if body is not None else None
    try:
        with urllib.request.urlopen(req, data) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise B2Error(f"B2 {url} failed: HTTP {e.code} {e.read().decode(errors='replace')}")
    except urllib.error.URLError as e:
        raise B2Error(f"B2 {url} failed: {e.reason}")


class Bucket:
    def __init__(self):
        key_id, app_key = os.environ["B2_KEY_ID"].strip(), os.environ["B2_APP_KEY"].strip()
        auth = _json("https://api.backblazeb2.com/b2api/v2/b2_authorize_account", basic=f"{key_id}:{app_key}")
        self.api, self.token = auth["apiUrl"], auth["authorizationToken"]
        self.account_id, self.download_url = auth["accountId"], auth["downloadUrl"]
        self.s3_url = auth.get("s3ApiUrl", "")
        self.capabilities = auth["allowed"].get("capabilities", [])
        self.bucket_id, self.bucket = auth["allowed"].get("bucketId"), auth["allowed"].get("bucketName")
        if not self.bucket_id:
            buckets = _json(self.api + "/b2api/v2/b2_list_buckets", self.token, {"accountId": auth["accountId"]})["buckets"]
            public = [b for b in buckets if b["bucketType"] == "allPublic"]
            if len(public) != 1:
                raise B2Error("Restrict the B2 key to one public bucket (found %d public buckets)" % len(public))
            self.bucket_id, self.bucket = public[0]["bucketId"], public[0]["bucketName"]
        # The install page keeps its address: this name is part of how it is derived.
        self.prefix = derive("gatekeeper-ota")[:32]
        self.base = f"{auth['downloadUrl']}/file/{self.bucket}/{self.prefix}"

    def put(self, name, data, ctype, cache="no-cache"):
        self.put_name(f"{self.prefix}/{name}", data, ctype, cache)
        return f"{self.base}/{name}"

    def put_name(self, full_name, data, ctype, cache="no-cache"):
        """Upload under an exact bucket path (no OTA prefix)."""
        name = full_name.split("/", 1)[-1]  # keep the unguessable folder out of logs
        up = _json(self.api + "/b2api/v2/b2_get_upload_url", self.token, {"bucketId": self.bucket_id})
        req = urllib.request.Request(up["uploadUrl"], data=data, method="POST")
        req.add_header("Authorization", up["authorizationToken"])
        req.add_header("X-Bz-File-Name", urllib.parse.quote(full_name))
        req.add_header("Content-Type", ctype)
        req.add_header("X-Bz-Content-Sha1", hashlib.sha1(data).hexdigest())
        req.add_header("X-Bz-Info-b2-cache-control", urllib.parse.quote(cache))
        try:
            urllib.request.urlopen(req).read()
        except urllib.error.HTTPError as e:
            raise B2Error(f"B2 upload {name} failed: HTTP {e.code} {e.read().decode(errors='replace')}")

    def get(self, name):
        """Returns the file's bytes, or None if it doesn't exist."""
        req = urllib.request.Request(f"{self.base}/{name}", headers={"Cache-Control": "no-cache"})
        try:
            with urllib.request.urlopen(req) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            raise B2Error(f"B2 download {name} failed: HTTP {e.code}")

    def prune(self):
        """Keep only the newest version of each file under our folder: B2 keeps every
        overwritten version by default, so without this old builds pile up.
        Returns (kept, deleted) counts."""
        start_name, start_id, kept, deleted = None, None, 0, 0
        seen = set()
        while True:
            body = {"bucketId": self.bucket_id, "prefix": self.prefix + "/", "maxFileCount": 1000}
            if start_name:
                body["startFileName"] = start_name
                body["startFileId"] = start_id
            res = _json(self.api + "/b2api/v2/b2_list_file_versions", self.token, body)
            for f in res["files"]:  # sorted by name, newest version first
                name = f["fileName"]
                if name not in seen and f["action"] == "upload" and not name.startswith(self.prefix + "/builds/"):
                    seen.add(name)
                    kept += 1
                    continue
                _json(self.api + "/b2api/v2/b2_delete_file_version", self.token,
                      {"fileName": name, "fileId": f["fileId"]})
                deleted += 1
            start_name, start_id = res.get("nextFileName"), res.get("nextFileId")
            if not start_name:
                return kept, deleted


    # --- Used by the testing-only "Send to Claude" feature (claude_share_config.py, sessions_fetch.py) ---

    def call(self, op, body):
        return _json(f"{self.api}/b2api/v2/{op}", self.token, body)

    def list_names(self, prefix):
        """All current file names (with ids and sizes) under prefix."""
        out, start = [], None
        while True:
            body = {"bucketId": self.bucket_id, "prefix": prefix, "maxFileCount": 1000}
            if start:
                body["startFileName"] = start
            res = self.call("b2_list_file_names", body)
            out += res["files"]
            start = res.get("nextFileName")
            if not start:
                return out

    def download(self, name):
        req = urllib.request.Request(f"{self.download_url}/file/{self.bucket}/{urllib.parse.quote(name)}",
                                     headers={"Authorization": self.token})
        try:
            with urllib.request.urlopen(req) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            raise B2Error(f"B2 download {name} failed: HTTP {e.code}")

    def delete_all_versions(self, name):
        res = self.call("b2_list_file_versions", {"bucketId": self.bucket_id, "startFileName": name,
                                                  "prefix": name, "maxFileCount": 100})
        for f in res["files"]:
            if f["fileName"] == name:
                self.call("b2_delete_file_version", {"fileName": name, "fileId": f["fileId"]})

    def presign_put(self, name, expires=604800, now=None):
        """S3 SigV4 presigned PUT URL for exactly one object name (B2 allows up to 7 days)."""
        return presign_put(self.s3_url, os.environ["B2_KEY_ID"].strip(), os.environ["B2_APP_KEY"].strip(),
                           self.bucket, name, expires, now)


def presign_put(s3_url, key_id, secret, bucket, name, expires=604800, now=None):
    import datetime
    import hmac
    host = urllib.parse.urlparse(s3_url).netloc
    region = host.split(".")[1]  # s3.us-west-004.backblazeb2.com
    t = now or datetime.datetime.now(datetime.timezone.utc)
    amzdate, day = t.strftime("%Y%m%dT%H%M%SZ"), t.strftime("%Y%m%d")
    scope = f"{day}/{region}/s3/aws4_request"
    uri = "/" + urllib.parse.quote(bucket, safe="") + "/" + urllib.parse.quote(name, safe="/~")
    q = {"X-Amz-Algorithm": "AWS4-HMAC-SHA256", "X-Amz-Credential": f"{key_id}/{scope}",
         "X-Amz-Date": amzdate, "X-Amz-Expires": str(expires), "X-Amz-SignedHeaders": "host"}
    cq = "&".join(f"{urllib.parse.quote(k, safe='~')}={urllib.parse.quote(v, safe='~')}" for k, v in sorted(q.items()))
    creq = "\n".join(["PUT", uri, cq, f"host:{host}\n", "host", "UNSIGNED-PAYLOAD"])
    sts = "\n".join(["AWS4-HMAC-SHA256", amzdate, scope, hashlib.sha256(creq.encode()).hexdigest()])

    def h(k, m):
        return hmac.new(k, m.encode(), hashlib.sha256).digest()
    k = h(h(h(h(("AWS4" + secret).encode(), day), region), "s3"), "aws4_request")
    sig = hmac.new(k, sts.encode(), hashlib.sha256).hexdigest()
    return f"https://{host}{uri}?{cq}&X-Amz-Signature={sig}"
