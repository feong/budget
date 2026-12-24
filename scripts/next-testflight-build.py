#!/usr/bin/env python3
"""Print the next TestFlight CFBundleVersion for this app.

Uses only the Python 3 standard library and the openssl CLI. Logs go to
stderr; stdout is the next build number (or "ok" for --self-test).

Required environment (never a default App ID):
  APP_STORE_CONNECT_KEY_ID
  APP_STORE_CONNECT_ISSUER_ID
  APP_STORE_CONNECT_AUTH_KEY_PATH
  APP_STORE_CONNECT_APP_ID

Optional:
  MARKETING_VERSION   filter App Store Connect builds to this version
  --fallback <num>    next = max(latest + 1, fallback); default 1
  --self-test         offline checks; does not call Apple
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Callable, Iterable

ASC_BASE = "https://api.appstoreconnect.apple.com"
JWT_TTL_SECONDS = 19 * 60  # Apple rejects tokens that live 20 minutes or more.


def log(message: str) -> None:
    print(message, file=sys.stderr)


def die(message: str, code: int = 1) -> None:
    log(message)
    raise SystemExit(code)


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def b64url_decode(text: str) -> bytes:
    pad = "=" * ((4 - len(text) % 4) % 4)
    return base64.urlsafe_b64decode(text + pad)


def _read_len(buf: bytes, i: int) -> tuple[int, int]:
    if i >= len(buf):
        raise ValueError("truncated DER length")
    first = buf[i]
    i += 1
    if first < 0x80:
        return first, i
    nbytes = first & 0x7F
    if nbytes == 0 or i + nbytes > len(buf):
        raise ValueError("invalid DER length")
    length = int.from_bytes(buf[i : i + nbytes], "big")
    return length, i + nbytes


def der_ecdsa_to_jose(der: bytes) -> bytes:
    """Convert an openssl DER ECDSA signature to JWT ES256 R||S (64 bytes)."""
    if not der or der[0] != 0x30:
        raise ValueError("ECDSA signature is not a DER SEQUENCE")
    seq_len, i = _read_len(der, 1)
    end = i + seq_len
    if end > len(der):
        raise ValueError("truncated DER SEQUENCE")

    def read_int(pos: int) -> tuple[bytes, int]:
        if pos >= end or der[pos] != 0x02:
            raise ValueError("expected DER INTEGER")
        n, pos = _read_len(der, pos + 1)
        if pos + n > end:
            raise ValueError("truncated DER INTEGER")
        raw = der[pos : pos + n]
        pos += n
        raw = raw.lstrip(b"\x00") or b"\x00"
        if len(raw) > 32:
            raise ValueError("ECDSA integer longer than 32 bytes")
        return raw.rjust(32, b"\x00"), pos

    r, i = read_int(i)
    s, i = read_int(i)
    if i != end:
        raise ValueError("trailing data in DER signature")
    return r + s


def jose_to_der_ecdsa(jose: bytes) -> bytes:
    if len(jose) != 64:
        raise ValueError("JOSE ES256 signature must be 64 bytes")

    def encode_int(raw: bytes) -> bytes:
        raw = raw.lstrip(b"\x00") or b"\x00"
        if raw[0] & 0x80:
            raw = b"\x00" + raw
        if len(raw) < 0x80:
            return b"\x02" + bytes([len(raw)]) + raw
        raise ValueError("INTEGER too long")

    body = encode_int(jose[:32]) + encode_int(jose[32:])
    if len(body) < 0x80:
        return b"\x30" + bytes([len(body)]) + body
    raise ValueError("SEQUENCE too long")


def openssl_sign_es256(key_path: str, message: bytes) -> bytes:
    try:
        proc = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_path],
            input=message,
            capture_output=True,
            check=False,
        )
    except FileNotFoundError:
        die("openssl is required but was not found on PATH")
    if proc.returncode != 0:
        die("openssl failed to sign the App Store Connect token")
    try:
        return der_ecdsa_to_jose(proc.stdout)
    except ValueError as exc:
        die(f"could not convert ECDSA signature: {exc}")
    raise AssertionError("unreachable")


def make_jwt(key_id: str, issuer_id: str, key_path: str, now: int | None = None) -> str:
    issued = int(time.time() if now is None else now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": issued,
        "exp": issued + JWT_TTL_SECONDS,
        "aud": "appstoreconnect-v1",
    }
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode("utf-8"))
        + "."
        + b64url(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    )
    signature = openssl_sign_es256(key_path, signing_input.encode("ascii"))
    return signing_input + "." + b64url(signature)


def parse_build_version(value: str) -> tuple[int, ...] | None:
    text = (value or "").strip()
    if not text:
        return None
    parts = text.split(".")
    if not parts or any(not p.isdigit() for p in parts):
        return None
    return tuple(int(p) for p in parts)


def format_build_version(parts: tuple[int, ...]) -> str:
    return ".".join(str(p) for p in parts)


def increment_build(parts: tuple[int, ...]) -> tuple[int, ...]:
    items = list(parts)
    items[-1] += 1
    return tuple(items)


def next_build_number(versions: Iterable[str], fallback: int) -> str:
    latest: tuple[int, ...] | None = None
    for raw in versions:
        parsed = parse_build_version(str(raw))
        if parsed is None:
            log(f"skipping non-numeric CFBundleVersion {raw!r}")
            continue
        if latest is None or parsed > latest:
            latest = parsed
    fallback_parts = (fallback,)
    if latest is None:
        chosen = fallback_parts
    else:
        candidate = increment_build(latest)
        chosen = candidate if candidate >= fallback_parts else fallback_parts
    return format_build_version(chosen)


def require_env(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        die(f"missing required environment variable {name}")
    return value


def asc_get(url: str, token: str) -> dict:
    request = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        },
        method="GET",
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            body = response.read()
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")
        die(f"App Store Connect API HTTP {exc.code}: {detail[:500]}")
    except urllib.error.URLError as exc:
        die(f"App Store Connect API request failed: {exc.reason}")
    try:
        payload = json.loads(body.decode("utf-8"))
    except json.JSONDecodeError:
        die("App Store Connect API returned non-JSON")
    if not isinstance(payload, dict):
        die("App Store Connect API returned an unexpected payload")
    return payload


def list_attribute(url: str, token: str, name: str, get: Callable[[str, str], dict]) -> list[str]:
    """Collect one attribute from every page of an App Store Connect list."""
    values: list[str] = []
    pages = 0
    while url:
        pages += 1
        if pages > 50:
            die("App Store Connect API pagination exceeded 50 pages")
        payload = get(url, token)
        for item in payload.get("data") or []:
            if not isinstance(item, dict):
                continue
            attrs = item.get("attributes") or {}
            value = attrs.get(name)
            if value is not None:
                values.append(str(value))
        next_url = (payload.get("links") or {}).get("next")
        url = next_url if isinstance(next_url, str) and next_url else ""
    return values


def list_build_versions(
    token: str,
    app_id: str,
    marketing_version: str | None,
    get: Callable[[str, str], dict] = asc_get,
) -> tuple[list[str], list[str]]:
    """Build numbers Apple already has: (builds, uploads).

    A new upload takes a few minutes to reach /v1/builds. Until then only buildUploads
    lists it, and a run started in between would get the same number again. A failed upload
    counts too; that only skips a number.
    """
    builds = {
        "filter[app]": app_id,
        "fields[builds]": "version",
        "limit": "200",
        "sort": "-version",
    }
    uploads = {
        "fields[buildUploads]": "cfBundleVersion",
        "limit": "200",
    }
    if marketing_version:
        builds["filter[preReleaseVersion.version]"] = marketing_version
        builds["filter[preReleaseVersion.platform]"] = "IOS"
        uploads["filter[cfBundleShortVersionString]"] = marketing_version
        uploads["filter[platform]"] = "IOS"
    app_path = f"/v1/apps/{urllib.parse.quote(app_id, safe='')}/buildUploads"
    return (
        list_attribute(f"{ASC_BASE}/v1/builds?{urllib.parse.urlencode(builds)}", token, "version", get),
        list_attribute(f"{ASC_BASE}{app_path}?{urllib.parse.urlencode(uploads)}", token, "cfBundleVersion", get),
    )


def resolve_next(fallback: int) -> str:
    key_id = require_env("APP_STORE_CONNECT_KEY_ID")
    issuer_id = require_env("APP_STORE_CONNECT_ISSUER_ID")
    key_path = require_env("APP_STORE_CONNECT_AUTH_KEY_PATH")
    app_id = require_env("APP_STORE_CONNECT_APP_ID")
    if not os.path.isfile(key_path):
        die("APP_STORE_CONNECT_AUTH_KEY_PATH does not point to a readable file")
    marketing = os.environ.get("MARKETING_VERSION", "").strip() or None
    token = make_jwt(key_id, issuer_id, key_path)
    builds, uploads = list_build_versions(token, app_id, marketing)
    scope = f" for marketing version {marketing}" if marketing else ""
    log(f"found {len(builds)} build(s) and {len(uploads)} upload(s) on App Store Connect{scope}")
    nxt = next_build_number(builds + uploads, fallback)
    log(f"next CFBundleVersion is {nxt} (fallback {fallback})")
    return nxt


def _openssl_gen_p256(path: str) -> None:
    proc = subprocess.run(
        [
            "openssl",
            "genpkey",
            "-algorithm",
            "EC",
            "-pkeyopt",
            "ec_paramgen_curve:P-256",
            "-out",
            path,
        ],
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        die("self-test could not generate an ephemeral P-256 key")
    os.chmod(path, 0o600)


def _openssl_verify(key_path: str, message: bytes, der_sig: bytes) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        pub = os.path.join(tmp, "pub.pem")
        sig = os.path.join(tmp, "sig.der")
        msg = os.path.join(tmp, "msg.bin")
        extract = subprocess.run(
            ["openssl", "pkey", "-in", key_path, "-pubout", "-out", pub],
            capture_output=True,
            check=False,
        )
        if extract.returncode != 0:
            die("self-test could not extract a public key")
        with open(sig, "wb") as fh:
            fh.write(der_sig)
        with open(msg, "wb") as fh:
            fh.write(message)
        verify = subprocess.run(
            ["openssl", "dgst", "-sha256", "-verify", pub, "-signature", sig, msg],
            capture_output=True,
            check=False,
        )
        if verify.returncode != 0:
            die("self-test JWT signature did not verify")


def self_test() -> None:
    if next_build_number([], 1) != "1":
        die("self-test failed: empty build list should use fallback")
    if next_build_number(["1", "2", "5"], 1) != "6":
        die("self-test failed: next should be latest + 1")
    if next_build_number(["3"], 10) != "10":
        die("self-test failed: fallback should win when larger")
    if next_build_number(["9"], 10) != "10":
        die("self-test failed: max(latest + 1, fallback)")
    if next_build_number(["1.2.3"], 1) != "1.2.4":
        die("self-test failed: dotted CFBundleVersion should increment")
    if parse_build_version("nope") is not None:
        die("self-test failed: non-numeric versions must be ignored")

    # 8 has just been uploaded and is not in /v1/builds yet; 7 sits on the second page.
    pages = {
        "/v1/builds": {"data": [{"attributes": {"version": "6"}}], "links": {"next": f"{ASC_BASE}/page2"}},
        "/page2": {"data": [{"attributes": {"version": "7"}}]},
        "/v1/apps/42/buildUploads": {
            "data": [{"attributes": {"cfBundleVersion": "7"}}, {"attributes": {"cfBundleVersion": "8"}}]
        },
    }
    builds, uploads = list_build_versions(
        "token", "42", "1.0.0", get=lambda url, _: pages[urllib.parse.urlsplit(url).path]
    )
    if (builds, uploads) != (["6", "7"], ["7", "8"]):
        die("self-test failed: builds and uploads should both be read, on every page")
    if next_build_number(builds + uploads, 1) != "9":
        die("self-test failed: an upload still being processed should count")

    der = jose_to_der_ecdsa(bytes(range(64)))
    if der_ecdsa_to_jose(der) != bytes(range(64)):
        die("self-test failed: DER/JOSE round trip")

    with tempfile.TemporaryDirectory() as tmp:
        key_path = os.path.join(tmp, "AuthKey_TEST.p8")
        _openssl_gen_p256(key_path)
        token = make_jwt("TESTKEYID", "00000000-0000-0000-0000-000000000000", key_path, now=1_700_000_000)
        parts = token.split(".")
        if len(parts) != 3:
            die("self-test failed: JWT must have three segments")
        header = json.loads(b64url_decode(parts[0]))
        payload = json.loads(b64url_decode(parts[1]))
        if header.get("alg") != "ES256" or header.get("typ") != "JWT" or header.get("kid") != "TESTKEYID":
            die("self-test failed: JWT header")
        if payload.get("aud") != "appstoreconnect-v1" or payload.get("iss") != "00000000-0000-0000-0000-000000000000":
            die("self-test failed: JWT payload")
        if payload.get("exp") - payload.get("iat") >= 20 * 60:
            die("self-test failed: JWT lifetime must be under 20 minutes")
        signing_input = f"{parts[0]}.{parts[1]}".encode("ascii")
        jose = b64url_decode(parts[2])
        _openssl_verify(key_path, signing_input, jose_to_der_ecdsa(jose))

        env = os.environ.copy()
        for name in (
            "APP_STORE_CONNECT_KEY_ID",
            "APP_STORE_CONNECT_ISSUER_ID",
            "APP_STORE_CONNECT_AUTH_KEY_PATH",
            "APP_STORE_CONNECT_APP_ID",
        ):
            env.pop(name, None)
        missing = subprocess.run(
            [sys.executable, os.path.abspath(__file__), "--fallback", "1"],
            capture_output=True,
            env=env,
            check=False,
        )
        combined = (missing.stdout + missing.stderr).decode("utf-8", "replace")
        if missing.returncode == 0:
            die("self-test failed: missing env vars should exit non-zero")
        if "BEGIN" in combined or "PRIVATE KEY" in combined:
            die("self-test failed: error output leaked key material")
        if missing.stdout.decode("utf-8", "replace").strip():
            die("self-test failed: errors must not print a build number on stdout")

        env["APP_STORE_CONNECT_KEY_ID"] = "TESTKEYID"
        env["APP_STORE_CONNECT_ISSUER_ID"] = "00000000-0000-0000-0000-000000000000"
        env["APP_STORE_CONNECT_AUTH_KEY_PATH"] = key_path
        # APP_STORE_CONNECT_APP_ID intentionally unset: there is no default App ID.
        no_app = subprocess.run(
            [sys.executable, os.path.abspath(__file__)],
            capture_output=True,
            env=env,
            check=False,
        )
        leaked = (no_app.stdout + no_app.stderr).decode("utf-8", "replace")
        key_text = open(key_path, encoding="utf-8").read()
        if no_app.returncode == 0:
            die("self-test failed: missing App ID should exit non-zero")
        if "APP_STORE_CONNECT_APP_ID" not in leaked:
            die("self-test failed: missing App ID should be named")
        if key_text.strip() and key_text.strip() in leaked:
            die("self-test failed: private key contents were printed")
        if "BEGIN PRIVATE KEY" in leaked:
            die("self-test failed: private key PEM header was printed")

    print("ok")


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Print the next TestFlight CFBundleVersion.")
    parser.add_argument("--fallback", type=int, default=1, help="minimum next build number (default 1)")
    parser.add_argument("--self-test", action="store_true", help="run offline checks and exit")
    parser.add_argument(
        "--marketing-version",
        default=None,
        help="filter builds to this marketing version (default: MARKETING_VERSION env)",
    )
    args = parser.parse_args(argv)
    if args.fallback < 0:
        parser.error("--fallback must be >= 0")
    return args


def main(argv: list[str] | None = None) -> None:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    if args.self_test:
        self_test()
        return
    if args.marketing_version:
        os.environ["MARKETING_VERSION"] = args.marketing_version
    print(resolve_next(args.fallback))


if __name__ == "__main__":
    main()
