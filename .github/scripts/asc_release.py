#!/usr/bin/env python3
"""App Store Connect release automation for Symbiotic (stdlib + openssl only).

Commands:
  audit     Print a non-PII status report of the app, builds, versions, metadata,
            screenshots, pricing, availability, and review submission state.
  prepare   Populate all App Store Connect metadata, categories, age rating, pricing,
            availability, review details, attached build, and screenshots.
  submit    Submit the prepared iOS App Store version for Apple App Review.

Security note: This repo may be public. Never print personal contact PII (email, phone,
names) or private keys to stdout/stderr.
"""

import argparse
import base64
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://api.appstoreconnect.apple.com"

EDITABLE_STATES = {
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "METADATA_REJECTED",
    "INVALID_BINARY",
}

LIVE_OR_PAST_STATES = {
    "READY_FOR_SALE",
    "READY_FOR_DISTRIBUTION",
    "DEVELOPER_REMOVED_FROM_SALE",
    "REMOVED_FROM_SALE",
    "REPLACED_WITH_NEW_VERSION",
}


def b64u(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_jose(der: bytes, size: int = 32) -> bytes:
    if not der or der[0] != 0x30:
        raise ValueError("signature is not a DER sequence")
    i = 2 + (der[1] & 0x7F) if der[1] & 0x80 else 2
    out = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError("expected a DER integer in the signature")
        length = der[i + 1]
        value = der[i + 2 : i + 2 + length].lstrip(b"\x00")
        out += value.rjust(size, b"\x00")
        i += 2 + length
    return out


class ASCClient:
    def __init__(self):
        self.key_id = os.environ["ASC_KEY_ID"]
        self.issuer_id = os.environ["ASC_ISSUER_ID"]
        self.key_path = os.environ["ASC_KEY_PATH"]
        self._token = None
        self._token_exp = 0

    def token(self) -> str:
        now = int(time.time())
        if self._token and now < self._token_exp - 60:
            return self._token
        header = {"alg": "ES256", "kid": self.key_id, "typ": "JWT"}
        payload = {"iss": self.issuer_id, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}
        signing_input = "{}.{}".format(
            b64u(json.dumps(header, separators=(",", ":")).encode()),
            b64u(json.dumps(payload, separators=(",", ":")).encode()),
        )
        res = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", self.key_path],
            input=signing_input.encode(),
            capture_output=True,
        )
        if res.returncode != 0:
            sys.exit("openssl signing failed: " + res.stderr.decode().strip())
        self._token = "{}.{}".format(signing_input, b64u(der_to_jose(res.stdout)))
        self._token_exp = now + 900
        return self._token

    def call(self, method: str, path: str, body=None, allow_error=False):
        url = path if path.startswith("http") else API + path
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(
            url,
            data=data,
            method=method,
            headers={
                "Authorization": "Bearer " + self.token(),
                "Content-Type": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=45) as resp:
                raw = resp.read()
                return resp.status, (json.loads(raw) if raw else {})
        except urllib.error.HTTPError as err:
            raw = err.read().decode(errors="replace")
            try:
                parsed = json.loads(raw)
            except Exception:
                parsed = {"raw": raw[:800]}
            if allow_error:
                return err.code, parsed
            sys.exit(f"ASC HTTP {err.code} for {method} {path}\n{json.dumps(parsed, indent=2)}")

    def find_app(self, bundle_id: str):
        _, res = self.call("GET", f"/v1/apps?filter[bundleId]={urllib.parse.quote(bundle_id)}&limit=1")
        data = res.get("data") or []
        if not data:
            sys.exit(f"App not found for bundle ID {bundle_id}")
        return data[0]

    def find_reusable_contact_and_copyright(self, skip_app_id: str):
        """Checks other apps on the same ASC team in memory for reusable review contact info."""
        status, res = self.call("GET", "/v1/apps?limit=25", allow_error=True)
        if status != 200:
            return None, None
        found_contact = None
        found_copyright = None
        for app in res.get("data") or []:
            aid = app["id"]
            if aid == skip_app_id:
                continue
            st, vers = self.call(
                "GET",
                f"/v1/apps/{aid}/appStoreVersions?include=appStoreReviewDetail&limit=5",
                allow_error=True,
            )
            if st != 200:
                continue
            if not found_copyright:
                for v in vers.get("data") or []:
                    cp = (v.get("attributes") or {}).get("copyright")
                    if cp:
                        found_copyright = cp
                        break
            if not found_contact:
                for inc in vers.get("included") or []:
                    if inc.get("type") == "appStoreReviewDetails":
                        a = inc.get("attributes") or {}
                        if a.get("contactFirstName") and a.get("contactLastName") and a.get("contactEmail") and a.get("contactPhone"):
                            found_contact = {
                                "contactFirstName": a["contactFirstName"],
                                "contactLastName": a["contactLastName"],
                                "contactEmail": a["contactEmail"],
                                "contactPhone": a["contactPhone"],
                            }
                            break
            if found_contact and found_copyright:
                break
        return found_contact, found_copyright


def cmd_audit(client: ASCClient, args) -> int:
    app = client.find_app(args.bundle_id)
    app_id = app["id"]
    attrs = app.get("attributes") or {}

    summary = {
        "app": {
            "id": app_id,
            "bundleId": attrs.get("bundleId"),
            "name": attrs.get("name"),
            "primaryLocale": attrs.get("primaryLocale"),
            "contentRightsDeclaration": attrs.get("contentRightsDeclaration"),
        },
        "builds": [],
        "appInfos": [],
        "versions": [],
        "pricing": {},
        "availability": {},
        "reviewSubmissions": [],
    }

    # Builds
    _, builds = client.call(
        "GET",
        f"/v1/builds?filter[app]={app_id}&include=preReleaseVersion&sort=-uploadedDate&limit=8",
    )
    pre_map = {
        inc["id"]: (inc.get("attributes") or {}).get("version")
        for inc in (builds.get("included") or [])
        if inc.get("type") == "preReleaseVersions"
    }
    for b in builds.get("data") or []:
        ba = b.get("attributes") or {}
        pre_rel = ((b.get("relationships") or {}).get("preReleaseVersion") or {}).get("data") or {}
        summary["builds"].append({
            "id": b["id"],
            "marketingVersion": pre_map.get(pre_rel.get("id")),
            "buildNumber": ba.get("version"),
            "processingState": ba.get("processingState"),
            "usesNonExemptEncryption": ba.get("usesNonExemptEncryption"),
            "expired": ba.get("expired"),
            "minOsVersion": ba.get("minOsVersion"),
        })

    # App Infos
    _, infos = client.call(
        "GET",
        f"/v1/apps/{app_id}/appInfos?include=appInfoLocalizations,primaryCategory,primarySubcategoryOne,primarySubcategoryTwo,secondaryCategory,ageRatingDeclaration",
    )
    inc_by_key = {(i["type"], i["id"]): i for i in (infos.get("included") or [])}
    for info in infos.get("data") or []:
        ia = info.get("attributes") or {}
        rels = info.get("relationships") or {}
        locs = []
        for lref in ((rels.get("appInfoLocalizations") or {}).get("data") or []):
            l = inc_by_key.get(("appInfoLocalizations", lref["id"]), {})
            la = l.get("attributes") or {}
            locs.append({
                "id": lref["id"],
                "locale": la.get("locale"),
                "name": la.get("name"),
                "subtitle": la.get("subtitle"),
                "privacyPolicyUrl": la.get("privacyPolicyUrl"),
            })
        age_ref = ((rels.get("ageRatingDeclaration") or {}).get("data") or {})
        age_obj = inc_by_key.get(("ageRatingDeclarations", age_ref.get("id")), {})
        summary["appInfos"].append({
            "id": info["id"],
            "appStoreState": ia.get("appStoreState"),
            "primaryCategory": ((rels.get("primaryCategory") or {}).get("data") or {}).get("id"),
            "primarySubcategoryOne": ((rels.get("primarySubcategoryOne") or {}).get("data") or {}).get("id"),
            "primarySubcategoryTwo": ((rels.get("primarySubcategoryTwo") or {}).get("data") or {}).get("id"),
            "secondaryCategory": ((rels.get("secondaryCategory") or {}).get("data") or {}).get("id"),
            "localizations": locs,
            "ageRatingDeclarationId": age_ref.get("id"),
            "ageRatingAttributes": age_obj.get("attributes") or {},
        })

    # App Store Versions
    _, vers = client.call(
        "GET",
        f"/v1/apps/{app_id}/appStoreVersions?include=appStoreVersionLocalizations,build,appStoreReviewDetail&limit=10",
    )
    v_inc = {(i["type"], i["id"]): i for i in (vers.get("included") or [])}
    for v in vers.get("data") or []:
        va = v.get("attributes") or {}
        rels = v.get("relationships") or {}
        b_ref = ((rels.get("build") or {}).get("data") or {})
        b_obj = v_inc.get(("builds", b_ref.get("id")), {})
        rd_ref = ((rels.get("appStoreReviewDetail") or {}).get("data") or {})
        rd_obj = v_inc.get(("appStoreReviewDetails", rd_ref.get("id")), {})
        rd_a = rd_obj.get("attributes") or {}

        v_locs = []
        for lref in ((rels.get("appStoreVersionLocalizations") or {}).get("data") or []):
            l = v_inc.get(("appStoreVersionLocalizations", lref["id"]), {})
            la = l.get("attributes") or {}
            # Check screenshot sets for editable versions
            ss_summary = {}
            if va.get("appStoreState") in EDITABLE_STATES:
                st_ss, ss_res = client.call(
                    "GET",
                    f"/v1/appStoreVersionLocalizations/{lref['id']}/appScreenshotSets?include=appScreenshots",
                    allow_error=True,
                )
                if st_ss == 200:
                    s_inc = {(i["type"], i["id"]): i for i in (ss_res.get("included") or [])}
                    for sset in ss_res.get("data") or []:
                        dt = (sset.get("attributes") or {}).get("screenshotDisplayType")
                        items = ((sset.get("relationships") or {}).get("appScreenshots") or {}).get("data") or []
                        states = [
                            ((s_inc.get(("appScreenshots", it["id"]), {}).get("attributes") or {}).get("assetDeliveryState") or {}).get("state")
                            for it in items
                        ]
                        ss_summary[dt] = {"count": len(items), "states": states}
            v_locs.append({
                "id": lref["id"],
                "locale": la.get("locale"),
                "descriptionLen": len(la.get("description") or ""),
                "keywords": la.get("keywords"),
                "promotionalTextLen": len(la.get("promotionalText") or ""),
                "supportUrl": la.get("supportUrl"),
                "marketingUrl": la.get("marketingUrl"),
                "whatsNewLen": len(la.get("whatsNew") or ""),
                "screenshotSets": ss_summary,
            })

        summary["versions"].append({
            "id": v["id"],
            "platform": va.get("platform"),
            "versionString": va.get("versionString"),
            "appStoreState": va.get("appStoreState"),
            "releaseType": va.get("releaseType"),
            "hasCopyright": bool(va.get("copyright")),
            "attachedBuild": (b_obj.get("attributes") or {}).get("version") if b_obj else None,
            "reviewDetail": {
                "id": rd_ref.get("id"),
                "hasFirstName": bool(rd_a.get("contactFirstName")),
                "hasLastName": bool(rd_a.get("contactLastName")),
                "hasEmail": bool(rd_a.get("contactEmail")),
                "hasPhone": bool(rd_a.get("contactPhone")),
                "demoAccountRequired": rd_a.get("demoAccountRequired"),
                "hasNotes": bool(rd_a.get("notes")),
            },
            "localizations": v_locs,
        })

    # Price schedule
    st_p, p_res = client.call(
        "GET",
        f"/v1/apps/{app_id}/appPriceSchedule?include=baseTerritory,manualPrices",
        allow_error=True,
    )
    summary["pricing"] = {
        "httpStatus": st_p,
        "hasSchedule": st_p == 200 and bool(p_res.get("data")),
        "manualPricesCount": len((((p_res.get("data") or {}).get("relationships") or {}).get("manualPrices") or {}).get("data") or []) if st_p == 200 else 0,
    }

    # Availability v2
    st_a, a_res = client.call(
        "GET",
        f"/v1/apps/{app_id}/appAvailabilityV2?include=territoryAvailabilities&limit[territoryAvailabilities]=5",
        allow_error=True,
    )
    summary["availability"] = {
        "httpStatus": st_a,
        "availableInNewTerritories": ((a_res.get("data") or {}).get("attributes") or {}).get("availableInNewTerritories") if st_a == 200 else None,
    }

    # Review submissions
    st_r, r_res = client.call(
        "GET",
        f"/v1/apps/{app_id}/reviewSubmissions?limit=5",
        allow_error=True,
    )
    if st_r == 200:
        for rs in r_res.get("data") or []:
            ra = rs.get("attributes") or {}
            summary["reviewSubmissions"].append({
                "id": rs["id"],
                "platform": ra.get("platform"),
                "state": ra.get("state"),
                "submittedDate": ra.get("submittedDate"),
            })

    # Check if team has reusable review contact & copyright on another app (NEVER print values!)
    reusable_contact, reusable_copyright = client.find_reusable_contact_and_copyright(app_id)
    summary["teamReusable"] = {
        "hasContact": reusable_contact is not None,
        "hasCopyright": reusable_copyright is not None,
    }

    print(json.dumps(summary, indent=2))
    return 0


def ensure_price_free(client: ASCClient, app_id: str):
    st, res = client.call(
        "GET",
        f"/v1/apps/{app_id}/appPriceSchedule?include=manualPrices",
        allow_error=True,
    )
    manual = ((((res.get("data") or {}).get("relationships") or {}).get("manualPrices") or {}).get("data") or []) if st == 200 else []
    if st == 200 and manual:
        print(f"Price schedule already configured ({len(manual)} manual prices); keeping existing schedule.")
        return
    # Look up the USA $0.00 price point
    free_id = None
    next_url = f"/v1/apps/{app_id}/appPricePoints?filter[territory]=USA&limit=200"
    while next_url and not free_id:
        _, pts = client.call("GET", next_url)
        for p in pts.get("data") or []:
            cp = str((p.get("attributes") or {}).get("customerPrice") or "")
            if cp in ("0", "0.0", "0.00"):
                free_id = p["id"]
                break
        next_url = (pts.get("links") or {}).get("next")
    if not free_id:
        sys.exit("Could not locate Free ($0.00) price point for USA")
    body = {
        "data": {
            "type": "appPriceSchedules",
            "relationships": {
                "app": {"data": {"type": "apps", "id": app_id}},
                "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                "manualPrices": {"data": [{"type": "appPrices", "id": "${price1}"}]},
            },
        },
        "included": [
            {
                "type": "appPrices",
                "id": "${price1}",
                "attributes": {"startDate": None},
                "relationships": {
                    "appPricePoint": {"data": {"type": "appPricePoints", "id": free_id}},
                },
            }
        ],
    }
    client.call("POST", "/v1/appPriceSchedules", body)
    print(f"Set app price schedule to Free ($0.00) worldwide (pricePoint={free_id}).")


def ensure_availability_all(client: ASCClient, app_id: str):
    # Exclude mainland China (CHN): Apple requires separate China game licensing &
    # web-only China compliance forms (SECURITYASF395E / AIGENERATEFD1DE) when CHN is enabled.
    excluded = {"CHN"}
    st, res = client.call("GET", f"/v1/apps/{app_id}/appAvailabilityV2", allow_error=True)
    if st == 200 and res.get("data"):
        avail_id = res["data"]["id"]
        next_url = f"/v2/appAvailabilities/{avail_id}/territoryAvailabilities?include=territory&limit=200"
        patched = 0
        while next_url:
            _, ta_res = client.call("GET", next_url)
            for ta in ta_res.get("data") or []:
                tid = (((ta.get("relationships") or {}).get("territory") or {}).get("data") or {}).get("id")
                is_avail = (ta.get("attributes") or {}).get("available")
                if tid in excluded and is_avail:
                    client.call(
                        "PATCH",
                        f"/v1/territoryAvailabilities/{ta['id']}",
                        {"data": {"type": "territoryAvailabilities", "id": ta["id"], "attributes": {"available": False}}},
                    )
                    patched += 1
            next_url = (ta_res.get("links") or {}).get("next")
        print(f"App availability already configured (patched {patched} excluded territories: {sorted(excluded)}).")
        return

    territories = []
    next_url = "/v1/territories?limit=200"
    while next_url:
        _, t_res = client.call("GET", next_url)
        territories.extend([t["id"] for t in (t_res.get("data") or [])])
        next_url = (t_res.get("links") or {}).get("next")
    included = []
    rel_data = []
    for i, tid in enumerate(territories):
        ref_id = f"${{terr{i}}}"
        rel_data.append({"type": "territoryAvailabilities", "id": ref_id})
        included.append({
            "type": "territoryAvailabilities",
            "id": ref_id,
            "attributes": {"available": tid not in excluded},
            "relationships": {"territory": {"data": {"type": "territories", "id": tid}}},
        })
    body = {
        "data": {
            "type": "appAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {
                "app": {"data": {"type": "apps", "id": app_id}},
                "territoryAvailabilities": {"data": rel_data},
            },
        },
        "included": included,
    }
    client.call("POST", "/v2/appAvailabilities", body)
    print(f"Configured worldwide availability ({len(territories) - len(excluded)} territories; excluded {sorted(excluded)}).")


def upload_screenshots(client: ASCClient, loc_id: str, screenshots_dir: Path):
    """Uploads screenshots organized in subdirectories named by display type, e.g.:
    screenshots_dir/APP_IPHONE_67/*.png
    screenshots_dir/APP_IPAD_PRO_3GEN_129/*.png
    """
    if not screenshots_dir or not screenshots_dir.exists():
        print("No screenshots directory provided; skipping screenshot upload.")
        return

    _, existing_sets = client.call(
        "GET",
        f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets?include=appScreenshots",
    )
    inc_ss = {(i["type"], i["id"]): i for i in (existing_sets.get("included") or [])}
    set_by_type = {}
    for s in existing_sets.get("data") or []:
        dt = (s.get("attributes") or {}).get("screenshotDisplayType")
        set_by_type[dt] = s

    for subdir in sorted(p for p in screenshots_dir.iterdir() if p.is_dir()):
        display_type = subdir.name
        files = sorted(
            p for p in subdir.iterdir() if p.is_file() and p.suffix.lower() in (".png", ".jpg", ".jpeg")
        )
        if not files:
            continue

        sset = set_by_type.get(display_type)
        if not sset:
            _, created = client.call(
                "POST",
                "/v1/appScreenshotSets",
                {
                    "data": {
                        "type": "appScreenshotSets",
                        "attributes": {"screenshotDisplayType": display_type},
                        "relationships": {
                            "appStoreVersionLocalization": {
                                "data": {"type": "appStoreVersionLocalizations", "id": loc_id}
                            }
                        },
                    }
                },
            )
            sset = created["data"]
        else:
            old_items = ((sset.get("relationships") or {}).get("appScreenshots") or {}).get("data") or []
            all_complete = len(old_items) == len(files) and all(
                (((inc_ss.get(("appScreenshots", it["id"]), {}).get("attributes") or {}).get("assetDeliveryState") or {}).get("state") == "COMPLETE")
                for it in old_items
            )
            if all_complete:
                print(f"Screenshots for {display_type} already COMPLETE ({len(old_items)} files); keeping.")
                continue
            # Remove existing screenshots in this set so order & assets are clean
            for item in old_items:
                client.call("DELETE", f"/v1/appScreenshots/{item['id']}", allow_error=True)

        set_id = sset["id"]
        print(f"Uploading {len(files)} screenshots for {display_type} (set {set_id})...")
        uploaded_ids = []
        for fpath in files:
            raw = fpath.read_bytes()
            md5 = hashlib.md5(raw).hexdigest()
            _, resv = client.call(
                "POST",
                "/v1/appScreenshots",
                {
                    "data": {
                        "type": "appScreenshots",
                        "attributes": {"fileSize": len(raw), "fileName": fpath.name},
                        "relationships": {
                            "appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}
                        },
                    }
                },
            )
            ss_id = resv["data"]["id"]
            ops = (resv["data"].get("attributes") or {}).get("uploadOperations") or []
            for op in ops:
                chunk = raw[op["offset"] : op["offset"] + op["length"]]
                headers = {h["name"]: h["value"] for h in (op.get("requestHeaders") or [])}
                req = urllib.request.Request(op["url"], data=chunk, method=op["method"], headers=headers)
                with urllib.request.urlopen(req, timeout=60) as uresp:
                    if uresp.status not in (200, 201, 204):
                        sys.exit(f"Chunk upload failed for {fpath.name}: HTTP {uresp.status}")
            client.call(
                "PATCH",
                f"/v1/appScreenshots/{ss_id}",
                {
                    "data": {
                        "type": "appScreenshots",
                        "id": ss_id,
                        "attributes": {"uploaded": True, "sourceFileChecksum": md5},
                    }
                },
            )
            uploaded_ids.append(ss_id)

        # Poll until Apple finishes processing every uploaded screenshot
        deadline = time.time() + 240
        while time.time() < deadline:
            pending = 0
            for ss_id in uploaded_ids:
                _, st_res = client.call("GET", f"/v1/appScreenshots/{ss_id}")
                state = (((st_res.get("data") or {}).get("attributes") or {}).get("assetDeliveryState") or {})
                s = state.get("state")
                if s == "FAILED":
                    sys.exit(f"Screenshot {ss_id} FAILED processing: {json.dumps(state)}")
                if s != "COMPLETE":
                    pending += 1
            if pending == 0:
                print(f"All {len(uploaded_ids)} screenshots for {display_type} reached COMPLETE.")
                break
            time.sleep(5)
        else:
            sys.exit(f"Timed out waiting for screenshots in {display_type} to finish processing.")


def cmd_prepare(client: ASCClient, args) -> int:
    app = client.find_app(args.bundle_id)
    app_id = app["id"]
    app_attrs = app.get("attributes") or {}

    # 1. Content Rights Declaration
    if not app_attrs.get("contentRightsDeclaration"):
        client.call(
            "PATCH",
            f"/v1/apps/{app_id}",
            {
                "data": {
                    "type": "apps",
                    "id": app_id,
                    "attributes": {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"},
                }
            },
        )
        print("Set contentRightsDeclaration = DOES_NOT_USE_THIRD_PARTY_CONTENT.")

    # 2. Load metadata JSON
    meta = json.loads(Path(args.metadata).read_text())

    # 3. Find target build
    _, builds_res = client.call(
        "GET",
        f"/v1/builds?filter[app]={app_id}&include=preReleaseVersion&sort=-uploadedDate&limit=20",
    )
    pre_map = {
        inc["id"]: (inc.get("attributes") or {}).get("version")
        for inc in (builds_res.get("included") or [])
        if inc.get("type") == "preReleaseVersions"
    }
    target_build = None
    for b in builds_res.get("data") or []:
        ba = b.get("attributes") or {}
        if ba.get("processingState") != "VALID" or ba.get("expired"):
            continue
        pre_rel = ((b.get("relationships") or {}).get("preReleaseVersion") or {}).get("data") or {}
        mv = pre_map.get(pre_rel.get("id"))
        if args.version and mv != args.version:
            continue
        if args.build_number and str(ba.get("version")) != str(args.build_number):
            continue
        target_build = b
        break
    if not target_build:
        sys.exit(f"No VALID non-expired build found matching version={args.version} build={args.build_number}")
    target_build_id = target_build["id"]
    target_build_num = (target_build.get("attributes") or {}).get("version")
    print(f"Selected VALID build {args.version} ({target_build_num}) [id={target_build_id}].")

    # 4. Find or create editable App Store Version
    _, vers_res = client.call("GET", f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=20")
    versions = vers_res.get("data") or []
    has_prior_live = any((v.get("attributes") or {}).get("appStoreState") in LIVE_OR_PAST_STATES for v in versions)
    editable = next(
        (v for v in versions if (v.get("attributes") or {}).get("appStoreState") in EDITABLE_STATES),
        None,
    )

    reusable_contact, reusable_copyright = client.find_reusable_contact_and_copyright(app_id)
    copyright_str = (
        args.copyright
        or (editable and (editable.get("attributes") or {}).get("copyright"))
        or reusable_copyright
        or meta.get("copyright")
        or "2026 Lightwave"
    )
    release_type = args.release_type or meta.get("releaseType") or "AFTER_APPROVAL"

    if editable:
        ver_id = editable["id"]
        client.call(
            "PATCH",
            f"/v1/appStoreVersions/{ver_id}",
            {
                "data": {
                    "type": "appStoreVersions",
                    "id": ver_id,
                    "attributes": {
                        "versionString": args.version,
                        "copyright": copyright_str,
                        "releaseType": release_type,
                    },
                }
            },
        )
        print(f"Updated existing editable App Store version {ver_id} to {args.version} (releaseType={release_type}).")
    else:
        _, created = client.call(
            "POST",
            "/v1/appStoreVersions",
            {
                "data": {
                    "type": "appStoreVersions",
                    "attributes": {
                        "platform": "IOS",
                        "versionString": args.version,
                        "copyright": copyright_str,
                        "releaseType": release_type,
                    },
                    "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
                }
            },
        )
        ver_id = created["data"]["id"]
        print(f"Created new App Store version {ver_id} for {args.version} (releaseType={release_type}).")

    # Attach build
    client.call(
        "PATCH",
        f"/v1/appStoreVersions/{ver_id}/relationships/build",
        {"data": {"type": "builds", "id": target_build_id}},
    )
    print(f"Attached build {target_build_num} to version {ver_id}.")

    # 5. App Info: Categories, Age Rating, and AppInfoLocalization (en-US)
    _, infos_res = client.call(
        "GET",
        f"/v1/apps/{app_id}/appInfos?include=appInfoLocalizations,ageRatingDeclaration",
    )
    infos = infos_res.get("data") or []
    inc_map = {(i["type"], i["id"]): i for i in (infos_res.get("included") or [])}
    editable_info = next(
        (i for i in infos if (i.get("attributes") or {}).get("appStoreState") in EDITABLE_STATES),
        infos[0] if infos else None,
    )
    if editable_info:
        info_id = editable_info["id"]
        # Categories
        cat_rels = {
            "primaryCategory": {"data": {"type": "appCategories", "id": meta["primaryCategory"]}},
        }
        if meta.get("primarySubcategoryOne"):
            cat_rels["primarySubcategoryOne"] = {"data": {"type": "appCategories", "id": meta["primarySubcategoryOne"]}}
        if meta.get("primarySubcategoryTwo"):
            cat_rels["primarySubcategoryTwo"] = {"data": {"type": "appCategories", "id": meta["primarySubcategoryTwo"]}}
        client.call(
            "PATCH",
            f"/v1/appInfos/{info_id}",
            {"data": {"type": "appInfos", "id": info_id, "relationships": cat_rels}},
        )
        print(f"Updated categories on appInfo {info_id}.")

        # AppInfoLocalization en-US
        loc_refs = ((editable_info.get("relationships") or {}).get("appInfoLocalizations") or {}).get("data") or []
        en_info_loc = None
        for lr in loc_refs:
            obj = inc_map.get(("appInfoLocalizations", lr["id"]), {})
            if (obj.get("attributes") or {}).get("locale") == "en-US":
                en_info_loc = obj
                break
        info_loc_attrs = {
            "name": meta["name"],
            "subtitle": meta["subtitle"],
            "privacyPolicyUrl": meta["privacyPolicyUrl"],
        }
        if en_info_loc:
            client.call(
                "PATCH",
                f"/v1/appInfoLocalizations/{en_info_loc['id']}",
                {"data": {"type": "appInfoLocalizations", "id": en_info_loc["id"], "attributes": info_loc_attrs}},
            )
            print("Updated en-US appInfoLocalization (name, subtitle, privacyPolicyUrl).")
        else:
            info_loc_attrs["locale"] = "en-US"
            client.call(
                "POST",
                "/v1/appInfoLocalizations",
                {
                    "data": {
                        "type": "appInfoLocalizations",
                        "attributes": info_loc_attrs,
                        "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info_id}}},
                    }
                },
            )
            print("Created en-US appInfoLocalization.")

        # Age Rating Declaration (4+)
        age_ref = ((editable_info.get("relationships") or {}).get("ageRatingDeclaration") or {}).get("data") or {}
        if age_ref.get("id"):
            age_id = age_ref["id"]
            age_obj = inc_map.get(("ageRatingDeclarations", age_id), {})
            existing_age_keys = set((age_obj.get("attributes") or {}).keys())
            desired_age = {
                "alcoholTobaccoOrDrugUseOrReferences": "NONE",
                "contests": "NONE",
                "gambling": False,
                "gamblingSimulated": "NONE",
                "gunsOrOtherWeapons": "NONE",
                "horrorOrFearThemes": "NONE",
                "matureOrSuggestiveThemes": "NONE",
                "medicalOrTreatmentInformation": "NONE",
                "profanityOrCrudeHumor": "NONE",
                "sexualContentGraphicAndNudity": "NONE",
                "sexualContentOrNudity": "NONE",
                "violenceCartoonOrFantasy": "NONE",
                "violenceRealistic": "NONE",
                "violenceRealisticProlongedGraphicOrSadistic": "NONE",
                "unrestrictedWebAccess": False,
                "advertising": False,
                "ageAssurance": False,
                "datingAndRelationships": False,
                "healthOrWellnessTopics": False,
                "lootBox": False,
                "messagingAndChat": False,
                "parentalControls": False,
                "sharedLocation": False,
                "socialMedia": False,
                "socialMediaAgeRestricted": False,
                "userGeneratedContent": False,
                "koreaAgeRatingOverride": "NONE",
            }
            # Only patch fields supported by this API schema (present in GET response)
            age_patch = {k: v for k, v in desired_age.items() if k in existing_age_keys}
            if age_patch:
                st_age, age_err = client.call(
                    "PATCH",
                    f"/v1/ageRatingDeclarations/{age_id}",
                    {"data": {"type": "ageRatingDeclarations", "id": age_id, "attributes": age_patch}},
                    allow_error=True,
                )
                if st_age in (200, 201):
                    print(f"Updated ageRatingDeclaration {age_id} ({len(age_patch)} fields -> 4+).")
                else:
                    print(f"Warning: ageRatingDeclaration patch returned {st_age}: {json.dumps(age_err)}")

    # 6. App Store Version Localization (en-US)
    _, vlocs_res = client.call("GET", f"/v1/appStoreVersions/{ver_id}/appStoreVersionLocalizations")
    en_vloc = next(
        (l for l in (vlocs_res.get("data") or []) if (l.get("attributes") or {}).get("locale") == "en-US"),
        None,
    )
    vloc_attrs = {
        "description": meta["description"],
        "keywords": meta["keywords"],
        "promotionalText": meta["promotionalText"],
        "supportUrl": meta["supportUrl"],
    }
    if meta.get("marketingUrl"):
        vloc_attrs["marketingUrl"] = meta["marketingUrl"]
    if has_prior_live and meta.get("whatsNew"):
        vloc_attrs["whatsNew"] = meta["whatsNew"]

    if en_vloc:
        vloc_id = en_vloc["id"]
        client.call(
            "PATCH",
            f"/v1/appStoreVersionLocalizations/{vloc_id}",
            {"data": {"type": "appStoreVersionLocalizations", "id": vloc_id, "attributes": vloc_attrs}},
        )
        print(f"Updated en-US appStoreVersionLocalization {vloc_id}.")
    else:
        vloc_attrs["locale"] = "en-US"
        _, created_vl = client.call(
            "POST",
            "/v1/appStoreVersionLocalizations",
            {
                "data": {
                    "type": "appStoreVersionLocalizations",
                    "attributes": vloc_attrs,
                    "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver_id}}},
                }
            },
        )
        vloc_id = created_vl["data"]["id"]
        print(f"Created en-US appStoreVersionLocalization {vloc_id}.")

    # 7. Pricing & Availability
    ensure_price_free(client, app_id)
    ensure_availability_all(client, app_id)

    # 8. App Review Details (no PII printed!)
    st_rd, rd_res = client.call("GET", f"/v1/appStoreVersions/{ver_id}/appStoreReviewDetail", allow_error=True)
    existing_rd = rd_res.get("data") if st_rd == 200 else None
    ex_a = (existing_rd.get("attributes") or {}) if existing_rd else {}
    contact = {
        "contactFirstName": os.environ.get("REVIEW_FIRST_NAME") or ex_a.get("contactFirstName") or (reusable_contact or {}).get("contactFirstName"),
        "contactLastName": os.environ.get("REVIEW_LAST_NAME") or ex_a.get("contactLastName") or (reusable_contact or {}).get("contactLastName"),
        "contactEmail": os.environ.get("REVIEW_EMAIL") or ex_a.get("contactEmail") or (reusable_contact or {}).get("contactEmail"),
        "contactPhone": os.environ.get("REVIEW_PHONE") or ex_a.get("contactPhone") or (reusable_contact or {}).get("contactPhone"),
    }
    rd_attrs = {
        "demoAccountRequired": False,
        "notes": meta["reviewNotes"],
    }
    for k, v in contact.items():
        if v:
            rd_attrs[k] = v

    if existing_rd:
        client.call(
            "PATCH",
            f"/v1/appStoreReviewDetails/{existing_rd['id']}",
            {"data": {"type": "appStoreReviewDetails", "id": existing_rd["id"], "attributes": rd_attrs}},
        )
        print(f"Updated appStoreReviewDetail (complete_contact={all(contact.values())}).")
    elif all(contact.values()):
        client.call(
            "POST",
            "/v1/appStoreReviewDetails",
            {
                "data": {
                    "type": "appStoreReviewDetails",
                    "attributes": rd_attrs,
                    "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver_id}}},
                }
            },
        )
        print("Created appStoreReviewDetail with complete contact info.")
    else:
        print("Warning: missing App Review contact info (contactFirstName/LastName/Email/Phone).")

    # 9. Screenshots
    if args.screenshots_dir:
        upload_screenshots(client, vloc_id, Path(args.screenshots_dir))

    print("Prepare step completed successfully.")
    return 0


def cmd_submit(client: ASCClient, args) -> int:
    app = client.find_app(args.bundle_id)
    app_id = app["id"]

    _, vers_res = client.call("GET", f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10")
    editable = next(
        (v for v in (vers_res.get("data") or []) if (v.get("attributes") or {}).get("appStoreState") in EDITABLE_STATES),
        None,
    )
    if not editable:
        states = [(v.get("attributes") or {}).get("appStoreState") for v in (vers_res.get("data") or [])]
        print(f"No editable iOS App Store version found. Current states: {states}")
        if any(s in ("WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "READY_FOR_SALE", "READY_FOR_DISTRIBUTION") for s in states):
            print("Version is already submitted or live!")
            return 0
        return 1

    ver_id = editable["id"]
    ver_str = (editable.get("attributes") or {}).get("versionString")

    # Reuse an existing READY_FOR_REVIEW submission if one is open, else create one
    _, subs_res = client.call(
        "GET",
        f"/v1/apps/{app_id}/reviewSubmissions?filter[platform]=IOS&filter[state]=READY_FOR_REVIEW&include=items",
    )
    sub = (subs_res.get("data") or [None])[0]
    if sub:
        sub_id = sub["id"]
        print(f"Reusing open reviewSubmission {sub_id}.")
    else:
        _, created = client.call(
            "POST",
            "/v1/reviewSubmissions",
            {
                "data": {
                    "type": "reviewSubmissions",
                    "attributes": {"platform": "IOS"},
                    "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
                }
            },
        )
        sub_id = created["data"]["id"]
        print(f"Created reviewSubmission {sub_id}.")

    # Ensure version is attached as a reviewSubmissionItem
    _, items_res = client.call("GET", f"/v1/reviewSubmissions/{sub_id}/items")
    already_attached = any(
        (((it.get("relationships") or {}).get("appStoreVersion") or {}).get("data") or {}).get("id") == ver_id
        for it in (items_res.get("data") or [])
    )
    if not already_attached:
        st_item, item_res = client.call(
            "POST",
            "/v1/reviewSubmissionItems",
            {
                "data": {
                    "type": "reviewSubmissionItems",
                    "relationships": {
                        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
                        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver_id}},
                    },
                }
            },
            allow_error=True,
        )
        if st_item not in (200, 201):
            print(f"Failed to attach version {ver_str} to review submission (HTTP {st_item}):")
            print(json.dumps(item_res, indent=2))
            return 2
        print(f"Added version {ver_str} ({ver_id}) to review submission {sub_id}.")

    # Submit!
    st_sub, sub_res = client.call(
        "PATCH",
        f"/v1/reviewSubmissions/{sub_id}",
        {
            "data": {
                "type": "reviewSubmissions",
                "id": sub_id,
                "attributes": {"submitted": True},
            }
        },
        allow_error=True,
    )
    if st_sub not in (200, 201):
        print(f"Submission blocked by App Store Connect (HTTP {st_sub}):")
        print(json.dumps(sub_res, indent=2))
        return 3

    final_state = ((sub_res.get("data") or {}).get("attributes") or {}).get("state")
    print(f"SUCCESS! Submitted Symbiotic {ver_str} for App Review. Submission state: {final_state}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_audit = sub.add_parser("audit")
    p_audit.add_argument("--bundle-id", required=True)
    p_audit.set_defaults(func=cmd_audit)

    p_prep = sub.add_parser("prepare")
    p_prep.add_argument("--bundle-id", required=True)
    p_prep.add_argument("--version", required=True)
    p_prep.add_argument("--build-number", default="")
    p_prep.add_argument("--metadata", required=True)
    p_prep.add_argument("--screenshots-dir", default="")
    p_prep.add_argument("--copyright", default="")
    p_prep.add_argument("--release-type", default="AFTER_APPROVAL")
    p_prep.set_defaults(func=cmd_prepare)

    p_sub = sub.add_parser("submit")
    p_sub.add_argument("--bundle-id", required=True)
    p_sub.set_defaults(func=cmd_submit)

    args = parser.parse_args()
    client = ASCClient()
    return args.func(client, args)


if __name__ == "__main__":
    raise SystemExit(main())
