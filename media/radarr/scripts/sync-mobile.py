#!/usr/bin/env python3
"""Syncs 'mobile'-tagged movies from primary Radarr to radarr-mobile.

- Mirrors strict 1:1 monitored status.
- Triggers searches only for newly monitored missing movies.
- Deletes movies (and their files) from radarr-mobile when untagged in primary.
"""

from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any


class RadarrClient:
    def __init__(self, base_url: str, api_key: str, name: str) -> None:
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key
        self.name = name

    def request(
        self,
        method: str,
        path: str,
        body: Any = None,
        params: dict[str, Any] | None = None,
    ) -> Any:
        url = f"{self.base_url}{path}"
        if params:
            url = f"{url}?{urllib.parse.urlencode(params)}"
        data = json.dumps(body).encode("utf-8") if body is not None else None
        headers = {
            "X-Api-Key": self.api_key,
            "Accept": "application/json",
        }
        if data is not None:
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read()
                if not raw:
                    return None
                return json.loads(raw.decode("utf-8"))
        except urllib.error.HTTPError as exc:
            err_body = exc.read().decode("utf-8", errors="replace")
            raise RuntimeError(
                f"{self.name} {method} {path} failed ({exc.code}): {err_body}"
            ) from exc

    def get(self, path: str, params: dict[str, Any] | None = None) -> Any:
        return self.request("GET", path, params=params)

    def post(self, path: str, body: Any) -> Any:
        return self.request("POST", path, body=body)

    def put(self, path: str, body: Any) -> Any:
        return self.request("PUT", path, body=body)

    def delete(self, path: str, params: dict[str, Any] | None = None) -> Any:
        return self.request("DELETE", path, params=params)


def find_tag_id(client: RadarrClient, label: str) -> int | None:
    for tag in client.get("/api/v3/tag"):
        if tag.get("label", "").lower() == label.lower():
            return int(tag["id"])
    return None


def ensure_tag_id(client: RadarrClient, label: str) -> int:
    tag_id = find_tag_id(client, label)
    if tag_id is not None:
        return tag_id
    created = client.post("/api/v3/tag", {"label": label.lower()})
    return int(created["id"])


def find_quality_profile_id(client: RadarrClient, name: str) -> int | None:
    for profile in client.get("/api/v3/qualityprofile"):
        if profile.get("name") == name:
            return int(profile["id"])
    return None


def main() -> int:
    primary = RadarrClient(
        os.environ["RADARR_URL"], os.environ["RADARR_API_KEY"], "radarr"
    )
    mobile = RadarrClient(
        os.environ["RADARR_MOBILE_URL"],
        os.environ["RADARR_MOBILE_API_KEY"],
        "radarr-mobile",
    )
    tag_label = os.environ.get("SYNC_TAG", "mobile")
    managed_tag_label = os.environ.get("MANAGED_TAG", "synced")
    quality_profile_name = os.environ.get("QUALITY_PROFILE", "Mobile (x265)")
    root_folder = os.environ.get("RADARR_MOBILE_ROOT", "/storage/media/movies-mobile")

    tag_id = find_tag_id(primary, tag_label)
    if tag_id is None:
        print(f"[radarr] tag '{tag_label}' not found in primary; skipping sync")
        return 0

    profile_id = find_quality_profile_id(mobile, quality_profile_name)
    if profile_id is None:
        print(
            f"[radarr] quality profile '{quality_profile_name}' not found in mobile; skipping sync"
        )
        return 0

    managed_tag_id = ensure_tag_id(mobile, managed_tag_label)

    primary_all = primary.get("/api/v3/movie")
    primary_tagged = {
        m["tmdbId"]: m
        for m in primary_all
        if tag_id in (m.get("tags") or []) and m.get("tmdbId")
    }
    mobile_all = mobile.get("/api/v3/movie")
    mobile_by_tmdb = {m["tmdbId"]: m for m in mobile_all if m.get("tmdbId")}

    print(
        f"[radarr] primary tagged={len(primary_tagged)}, mobile existing={len(mobile_by_tmdb)}"
    )

    # Only delete synced (managed) movies no longer tagged in primary; leave manually-added mobile-only movies untouched
    for tmdb_id, mob in mobile_by_tmdb.items():
        if tmdb_id not in primary_tagged and managed_tag_id in (mob.get("tags") or []):
            print(
                f"[radarr] deleting untagged synced movie '{mob['title']}' (id={mob['id']}, tmdb={tmdb_id})"
            )
            mobile.delete(
                f"/api/v3/movie/{mob['id']}",
                params={"deleteFiles": "true", "addImportExclusion": "false"},
            )

    # Add or reconcile each tagged movie
    for tmdb_id, prim in primary_tagged.items():
        mob = mobile_by_tmdb.get(tmdb_id)
        desired_monitored = bool(prim.get("monitored", True))

        if mob is None:
            print(f"[radarr] adding movie '{prim['title']}' (tmdb={tmdb_id})")
            payload = {
                "tmdbId": tmdb_id,
                "title": prim["title"],
                "qualityProfileId": profile_id,
                "rootFolderPath": root_folder,
                "monitored": desired_monitored,
                "tags": [managed_tag_id],
                "minimumAvailability": prim.get("minimumAvailability", "released"),
                "addOptions": {
                    "searchForMovie": desired_monitored,
                },
            }
            mobile.post("/api/v3/movie", payload)
        else:
            needs_update = False
            monitored_changed = bool(mob.get("monitored")) != desired_monitored
            if monitored_changed:
                mob["monitored"] = desired_monitored
                needs_update = True
            mob_tags = list(mob.get("tags") or [])
            if managed_tag_id not in mob_tags:
                mob_tags.append(managed_tag_id)
                mob["tags"] = mob_tags
                needs_update = True
            if needs_update:
                print(
                    f"[radarr] updating movie '{mob['title']}' (monitored={desired_monitored})"
                )
                mobile.put(f"/api/v3/movie/{mob['id']}", mob)
                if monitored_changed and desired_monitored and not mob.get("hasFile", False):
                    print(f"[radarr] triggering MoviesSearch for '{mob['title']}'")
                    mobile.post(
                        "/api/v3/command",
                        {"name": "MoviesSearch", "movieIds": [mob["id"]]},
                    )

    return 0


if __name__ == "__main__":
    sys.exit(main())
