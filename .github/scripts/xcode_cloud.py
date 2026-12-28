#!/usr/bin/env python3
"""Start an Xcode Cloud build of this app through the App Store Connect API.

  xcode_cloud.py start --bundle-id ID --branch BRANCH [--workflow NAME]

Finds the app's Xcode Cloud product, picks the workflow (by name if given, otherwise the first
enabled one), finds the branch in the connected repository and starts a build of it. The
workflow's own settings (its archive and TestFlight actions) decide what the build does.

Exit codes: 0 started, 4 Xcode Cloud isn't set up for this app yet (no product, no workflow, or
the branch isn't in the connected repository). Anything else is an error.

Uses the same API key as asc.py (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH). Starting builds
needs a key with the App Manager or Admin role.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import call, find_app, make_token  # noqa: E402

NOT_SET_UP = 4


def not_set_up(message: str) -> int:
    print(message, file=sys.stderr)
    return NOT_SET_UP


def start(args) -> int:
    token = make_token()
    app = find_app(args.bundle_id, token)
    if not app:
        return not_set_up("App Store Connect has no app for {}".format(args.bundle_id))
    try:
        product = call("GET", "/apps/{}/ciProduct".format(app["id"]), token).get("data")
    except SystemExit as error:
        if "404" not in str(error):
            raise
        product = None
    if not product:
        listed = call("GET", "/ciProducts?include=app&limit=200", token)
        apps = {a["id"]: (a.get("attributes") or {}).get("bundleId") for a in listed.get("included", [])
                if a.get("type") == "apps"}
        names = ["{} ({})".format((p.get("attributes") or {}).get("name"),
                 apps.get((((p.get("relationships") or {}).get("app") or {}).get("data") or {}).get("id"), "?"))
                 for p in listed.get("data", [])]
        print("Xcode Cloud products this key can see: {}".format(", ".join(names) or "none"), file=sys.stderr)
        return not_set_up("Xcode Cloud isn't set up for this app (no Xcode Cloud product)")
    workflows = call("GET", "/ciProducts/{}/workflows?limit=200".format(product["id"]), token).get("data", [])
    enabled = [w for w in workflows if (w.get("attributes") or {}).get("isEnabled", True)]
    if args.workflow:
        enabled = [w for w in enabled if (w.get("attributes") or {}).get("name") == args.workflow]
    if not enabled:
        return not_set_up("No enabled Xcode Cloud workflow{} for this app".format(
            " named " + args.workflow if args.workflow else ""))
    workflow = enabled[0]
    repos = call("GET", "/ciProducts/{}/primaryRepositories?limit=10".format(product["id"]), token).get("data", [])
    if not repos:
        return not_set_up("Xcode Cloud has no repository connected for this app")
    ref_id = None
    for repo in repos:
        url = "/scmRepositories/{}/gitReferences?limit=200".format(repo["id"])
        while url and not ref_id:
            page = call("GET", url, token)
            for ref in page.get("data", []):
                attributes = ref.get("attributes") or {}
                if attributes.get("kind") == "BRANCH" and attributes.get("name") == args.branch \
                        and not attributes.get("isDeleted"):
                    ref_id = ref["id"]
                    break
            nxt = (page.get("links") or {}).get("next")
            url = nxt.split("/v1", 1)[1] if nxt else None
        if ref_id:
            break
    if not ref_id:
        return not_set_up("Xcode Cloud can't see branch {} in the connected repository".format(args.branch))
    run = call("POST", "/ciBuildRuns", token, {"data": {
        "type": "ciBuildRuns",
        "attributes": {},
        "relationships": {
            "workflow": {"data": {"type": "ciWorkflows", "id": workflow["id"]}},
            "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": ref_id}},
        },
    }})
    number = ((run.get("data") or {}).get("attributes") or {}).get("number")
    print("Started Xcode Cloud build {} of {} with workflow \"{}\"".format(
        number or "", args.branch, (workflow.get("attributes") or {}).get("name")), file=sys.stderr)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("start")
    p.add_argument("--bundle-id", required=True)
    p.add_argument("--branch", required=True)
    p.add_argument("--workflow", default="")
    p.set_defaults(func=start)
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
