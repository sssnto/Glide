#!/usr/bin/env python3
"""Unattended TestFlight archive & upload script using local ~/.appstoreconnect/zoet_asc.json."""
from __future__ import annotations
import argparse
import base64
import datetime
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CONFIG = Path.home() / ".appstoreconnect" / "zoet_asc.json"
APP_ADAM_ID = "6814679647"


def _b64u(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _parse_der_ecdsa(der: bytes) -> bytes:
    idx = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    r_len = der[idx + 1]
    r = int.from_bytes(der[idx + 2 : idx + 2 + r_len], "big")
    idx += 2 + r_len
    s_len = der[idx + 1]
    s = int.from_bytes(der[idx + 2 : idx + 2 + s_len], "big")
    return r.to_bytes(32, "big") + s.to_bytes(32, "big")


def asc_jwt(creds: dict) -> str:
    now = int(time.time())
    hdr = _b64u(json.dumps({"alg": "ES256", "kid": creds["key_id"], "typ": "JWT"}).encode())
    pay = _b64u(json.dumps({
        "iss": creds["issuer_id"],
        "iat": now,
        "exp": now + 900,
        "aud": "appstoreconnect-v1",
    }).encode())
    msg = f"{hdr}.{pay}".encode()
    der = subprocess.run(
        ["/usr/bin/openssl", "dgst", "-sha256", "-sign", creds["key_path"]],
        input=msg, capture_output=True, check=True,
    ).stdout
    return f"{hdr}.{pay}.{_b64u(_parse_der_ecdsa(der))}"


def asc_request(creds: dict, path: str, method: str = "GET", payload: dict | None = None) -> dict:
    body = json.dumps(payload).encode() if payload is not None else None
    headers = {"Authorization": f"Bearer {asc_jwt(creds)}"}
    if body is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(
        "https://api.appstoreconnect.apple.com" + path,
        data=body, headers=headers, method=method,
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        raw = resp.read()
        return json.loads(raw.decode()) if raw else {}


def finalize_testflight_build(creds: dict, build_number: str, timeout_seconds: int = 600) -> None:
    deadline = time.time() + timeout_seconds
    build = None
    while time.time() < deadline:
        res = asc_request(
            creds,
            f"/v1/builds?filter[app]={APP_ADAM_ID}&filter[version]={build_number}&limit=5",
        )
        items = res.get("data", [])
        if items:
            build = items[0]
            state = build["attributes"].get("processingState")
            print(f"Build {build_number} processingState = {state}", flush=True)
            if state == "VALID":
                break
            if state in ("FAILED", "INVALID"):
                raise SystemExit(f"App Store Connect rejected build {build_number}: {state}")
        else:
            print(f"Waiting for App Store Connect to index build {build_number}...", flush=True)
        time.sleep(15)

    if not build or build["attributes"].get("processingState") != "VALID":
        print(f"Build {build_number} is still processing on Apple servers; "
              "automatic internal group '自动分发' will distribute it once VALID.")
        return

    build_id = build["id"]
    if build["attributes"].get("usesNonExemptEncryption") is None:
        asc_request(creds, f"/v1/builds/{build_id}", method="PATCH", payload={
            "data": {
                "type": "builds",
                "id": build_id,
                "attributes": {"usesNonExemptEncryption": False},
            }
        })
        print(f"Cleared export compliance (usesNonExemptEncryption=false) for build {build_number}.")

    groups = asc_request(creds, f"/v1/apps/{APP_ADAM_ID}/betaGroups?limit=20").get("data", [])
    for group in groups:
        attrs = group.get("attributes", {})
        if attrs.get("isInternalGroup") and not attrs.get("hasAccessToAllBuilds"):
            try:
                asc_request(
                    creds,
                    f"/v1/betaGroups/{group['id']}/relationships/builds",
                    method="POST",
                    payload={"data": [{"type": "builds", "id": build_id}]},
                )
                print(f"Attached build {build_number} to internal group: {attrs.get('name')}")
            except urllib.error.HTTPError as err:
                print(f"Note: could not attach to group {attrs.get('name')}: HTTP {err.code}")


def load_credentials(config_path: Path) -> dict:
    if not config_path.is_file():
        raise SystemExit(f"Missing local App Store Connect config: {config_path}")
    data = json.loads(config_path.read_text())
    for field in ("issuer_id", "key_id", "key_path", "team_id"):
        if not data.get(field):
            raise SystemExit(f"Missing '{field}' in {config_path}")
    key_file = Path(data["key_path"]).expanduser().resolve()
    if not key_file.is_file():
        raise SystemExit(f"Missing API private key file: {key_file}")
    data["key_path"] = str(key_file)
    return data


def build_archive(creds: dict, archive_path: Path) -> None:
    subprocess.run([sys.executable, str(ROOT / "Scripts/release_preflight.py")], check=True)
    archive_path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([
        "xcodebuild",
        "-project", str(ROOT / "Zoet.xcodeproj"),
        "-scheme", "Zoet",
        "-configuration", "Release",
        "-destination", "generic/platform=iOS",
        "-archivePath", str(archive_path),
        "-allowProvisioningUpdates",
        "-authenticationKeyPath", creds["key_path"],
        "-authenticationKeyID", creds["key_id"],
        "-authenticationKeyIssuerID", creds["issuer_id"],
        "archive",
    ], check=True)


def verify_and_upload(creds: dict, archive_path: Path, internal_only: bool) -> None:
    subprocess.run([
        sys.executable,
        str(ROOT / "Scripts/release_preflight.py"),
        "--archive", str(archive_path),
    ], check=True)

    export_options = {
        "destination": "upload",
        "manageAppVersionAndBuildNumber": False,
        "method": "app-store-connect",
        "signingStyle": "automatic",
        "teamID": creds["team_id"],
        "testFlightInternalTestingOnly": internal_only,
        "uploadSymbols": True,
    }
    with tempfile.TemporaryDirectory(prefix="zoet-tf-upload-") as tmp:
        tmp_dir = Path(tmp)
        plist_path = tmp_dir / "ExportOptions.plist"
        plist_path.write_bytes(plistlib.dumps(export_options))
        export_dir = tmp_dir / "export"
        subprocess.run([
            "xcodebuild",
            "-exportArchive",
            "-archivePath", str(archive_path),
            "-exportPath", str(export_dir),
            "-exportOptionsPlist", str(plist_path),
            "-allowProvisioningUpdates",
            "-authenticationKeyPath", creds["key_path"],
            "-authenticationKeyID", creds["key_id"],
            "-authenticationKeyIssuerID", creds["issuer_id"],
        ], check=True)


def archive_build_number(archive_path: Path) -> str:
    info = plistlib.loads((archive_path / "Info.plist").read_bytes())
    return str(info["ApplicationProperties"]["CFBundleVersion"])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("--archive", type=Path, help="Upload an existing .xcarchive instead of archiving anew")
    parser.add_argument("--finalize-only", metavar="BUILD_NUMBER",
                        help="Wait for an already-uploaded build number to become VALID, clear compliance, and attach to internal groups")
    parser.add_argument("--allow-external", action="store_true",
                        help="Allow external TestFlight / App Store distribution (default: internal TestFlight only)")
    args = parser.parse_args()

    creds = load_credentials(args.config.expanduser())
    if args.finalize_only:
        finalize_testflight_build(creds, args.finalize_only)
        return

    if args.archive:
        archive_path = args.archive.expanduser().resolve()
    else:
        today = datetime.date.today().isoformat()
        stamp = datetime.datetime.now().strftime("%H.%M.%S")
        archive_path = (Path.home() / "Library/Developer/Xcode/Archives" / today / f"Zoet-{stamp}.xcarchive")
        build_archive(creds, archive_path)

    verify_and_upload(creds, archive_path, internal_only=not args.allow_external)
    print(f"Uploaded archive to App Store Connect TestFlight: {archive_path}", flush=True)
    finalize_testflight_build(creds, archive_build_number(archive_path))


if __name__ == "__main__":
    main()
