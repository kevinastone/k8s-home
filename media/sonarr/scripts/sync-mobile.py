#!/usr/bin/env python3
"""Syncs 'mobile'-tagged series from primary Sonarr to sonarr-mobile.

- Mirrors strict 1:1 monitored status (series, seasons, and episodes).
- Triggers searches only for newly monitored aired missing episodes.
- Deletes series (and their files) from sonarr-mobile when untagged in primary.
"""

from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from typing import Any


class SonarrClient:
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


def find_tag_id(client: SonarrClient, label: str) -> int | None:
    for tag in client.get("/api/v3/tag"):
        if tag.get("label", "").lower() == label.lower():
            return int(tag["id"])
    return None


def ensure_tag_id(client: SonarrClient, label: str) -> int:
    tag_id = find_tag_id(client, label)
    if tag_id is not None:
        return tag_id
    created = client.post("/api/v3/tag", {"label": label.lower()})
    return int(created["id"])


def find_quality_profile_id(client: SonarrClient, name: str) -> int | None:
    for profile in client.get("/api/v3/qualityprofile"):
        if profile.get("name") == name:
            return int(profile["id"])
    return None


def is_aired(episode: dict[str, Any]) -> bool:
    air_date = episode.get("airDateUtc")
    if not air_date:
        return False
    try:
        dt = datetime.fromisoformat(air_date.replace("Z", "+00:00"))
        return dt <= datetime.now(timezone.utc)
    except ValueError:
        return False


def main() -> int:
    primary = SonarrClient(
        os.environ["SONARR_URL"], os.environ["SONARR_API_KEY"], "sonarr"
    )
    mobile = SonarrClient(
        os.environ["SONARR_MOBILE_URL"],
        os.environ["SONARR_MOBILE_API_KEY"],
        "sonarr-mobile",
    )
    tag_label = os.environ.get("SYNC_TAG", "mobile")
    managed_tag_label = os.environ.get("MANAGED_TAG", "synced")
    quality_profile_name = os.environ.get("QUALITY_PROFILE", "Mobile (x265)")
    root_folder = os.environ.get("SONARR_MOBILE_ROOT", "/storage/media/tv-mobile")

    tag_id = find_tag_id(primary, tag_label)
    if tag_id is None:
        print(f"[sonarr] tag '{tag_label}' not found in primary; skipping sync")
        return 0

    profile_id = find_quality_profile_id(mobile, quality_profile_name)
    if profile_id is None:
        print(
            f"[sonarr] quality profile '{quality_profile_name}' not found in mobile; skipping sync"
        )
        return 0

    managed_tag_id = ensure_tag_id(mobile, managed_tag_label)

    primary_all = primary.get("/api/v3/series")
    primary_tagged = {
        s["tvdbId"]: s
        for s in primary_all
        if tag_id in (s.get("tags") or []) and s.get("tvdbId")
    }
    mobile_all = mobile.get("/api/v3/series")
    mobile_by_tvdb = {s["tvdbId"]: s for s in mobile_all if s.get("tvdbId")}

    print(
        f"[sonarr] primary tagged={len(primary_tagged)}, mobile existing={len(mobile_by_tvdb)}"
    )

    # Only delete synced (managed) series no longer tagged in primary; leave manually-added mobile-only series untouched
    for tvdb_id, mob in mobile_by_tvdb.items():
        if tvdb_id not in primary_tagged and managed_tag_id in (mob.get("tags") or []):
            print(
                f"[sonarr] deleting untagged synced series '{mob['title']}' (id={mob['id']}, tvdb={tvdb_id})"
            )
            mobile.delete(
                f"/api/v3/series/{mob['id']}",
                params={"deleteFiles": "true", "addImportListExclusion": "false"},
            )

    # Add or reconcile each tagged series
    for tvdb_id, prim in primary_tagged.items():
        prim_eps = primary.get("/api/v3/episode", params={"seriesId": prim["id"]})
        prim_ep_monitored = {
            (ep["seasonNumber"], ep["episodeNumber"]): bool(ep.get("monitored", False))
            for ep in prim_eps
        }
        prim_seasons_monitored = {
            s["seasonNumber"]: bool(s.get("monitored", False))
            for s in (prim.get("seasons") or [])
        }

        mob = mobile_by_tvdb.get(tvdb_id)
        if mob is None:
            print(f"[sonarr] adding series '{prim['title']}' (tvdb={tvdb_id})")
            payload = {
                "tvdbId": tvdb_id,
                "title": prim["title"],
                "qualityProfileId": profile_id,
                "rootFolderPath": root_folder,
                "seasonFolder": True,
                "seriesType": prim.get("seriesType", "standard"),
                "monitored": bool(prim.get("monitored", True)),
                "tags": [managed_tag_id],
                "seasons": [
                    {
                        "seasonNumber": s["seasonNumber"],
                        "monitored": bool(s.get("monitored", False)),
                    }
                    for s in (prim.get("seasons") or [])
                ],
                "addOptions": {
                    "monitor": "none",
                    "searchForMissingEpisodes": False,
                },
            }
            mob = mobile.post("/api/v3/series", payload)
        else:
            needs_update = False
            mob_tags = list(mob.get("tags") or [])
            if managed_tag_id not in mob_tags:
                mob_tags.append(managed_tag_id)
                mob["tags"] = mob_tags
                needs_update = True
            if bool(mob.get("monitored")) != bool(prim.get("monitored")):
                mob["monitored"] = bool(prim.get("monitored"))
                needs_update = True
            for season in mob.get("seasons") or []:
                snum = season["seasonNumber"]
                desired = prim_seasons_monitored.get(snum, False)
                if bool(season.get("monitored")) != desired:
                    season["monitored"] = desired
                    needs_update = True
            if needs_update:
                print(
                    f"[sonarr] updating series/season monitoring for '{mob['title']}'"
                )
                mob = mobile.put(f"/api/v3/series/{mob['id']}", mob)

        mob_eps = mobile.get("/api/v3/episode", params={"seriesId": mob["id"]})
        to_monitor: list[dict[str, Any]] = []
        to_unmonitor_ids: list[int] = []

        for ep in mob_eps:
            key = (ep["seasonNumber"], ep["episodeNumber"])
            desired = prim_ep_monitored.get(key, False)
            current = bool(ep.get("monitored", False))
            if desired and not current:
                to_monitor.append(ep)
            elif not desired and current:
                to_unmonitor_ids.append(ep["id"])

        if to_unmonitor_ids:
            print(
                f"[sonarr] unmonitoring {len(to_unmonitor_ids)} episodes for '{mob['title']}'"
            )
            mobile.put(
                "/api/v3/episode/monitor",
                {"episodeIds": to_unmonitor_ids, "monitored": False},
            )

        if to_monitor:
            monitor_ids = [ep["id"] for ep in to_monitor]
            print(
                f"[sonarr] monitoring {len(monitor_ids)} episodes for '{mob['title']}'"
            )
            mobile.put(
                "/api/v3/episode/monitor",
                {"episodeIds": monitor_ids, "monitored": True},
            )

            missing_by_season: dict[int, list[int]] = {}
            for ep in to_monitor:
                if not ep.get("hasFile", False) and is_aired(ep):
                    missing_by_season.setdefault(ep["seasonNumber"], []).append(
                        ep["id"]
                    )

            for snum, ep_ids in sorted(missing_by_season.items()):
                season_monitored_aired = [
                    ep["id"]
                    for ep in mob_eps
                    if ep["seasonNumber"] == snum
                    and prim_ep_monitored.get(
                        (ep["seasonNumber"], ep["episodeNumber"]), False
                    )
                    and is_aired(ep)
                ]
                if len(ep_ids) >= 3 and len(ep_ids) == len(season_monitored_aired):
                    print(
                        f"[sonarr] triggering SeasonSearch for '{mob['title']}' S{snum:02d}"
                    )
                    mobile.post(
                        "/api/v3/command",
                        {
                            "name": "SeasonSearch",
                            "seriesId": mob["id"],
                            "seasonNumber": snum,
                        },
                    )
                else:
                    print(
                        f"[sonarr] triggering EpisodeSearch for '{mob['title']}' S{snum:02d} ({len(ep_ids)} eps)"
                    )
                    mobile.post(
                        "/api/v3/command",
                        {"name": "EpisodeSearch", "episodeIds": ep_ids},
                    )

    return 0


if __name__ == "__main__":
    sys.exit(main())
