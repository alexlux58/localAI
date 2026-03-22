#!/usr/bin/env python3
"""
Refresh local knowledge files from RSS, NIST NVD (CVEs), and configured HTTP(S) URLs.

This does not crawl arbitrary websites; add RSS feeds and explicit URLs you have
permission to fetch. See config/knowledge_sources.yaml.
"""

from __future__ import annotations

import argparse
import html
import json
import logging
import os
import re
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

import feedparser
import requests
import yaml

LOG = logging.getLogger("refresh_kb")
TAG_RE = re.compile(r"<[^>]+>", re.DOTALL)
WS_RE = re.compile(r"\s+")


def strip_html(text: str) -> str:
    if not text:
        return ""
    plain = TAG_RE.sub(" ", text)
    plain = html.unescape(plain)
    return WS_RE.sub(" ", plain).strip()


def load_config(path: Path) -> dict[str, Any]:
    with path.open(encoding="utf-8") as f:
        return yaml.safe_load(f)


def atomic_write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(content, encoding="utf-8")
    tmp.replace(path)


def session_from_config(cfg: dict[str, Any]) -> requests.Session:
    s = requests.Session()
    ua = (cfg.get("settings") or {}).get("user_agent") or "LuxOps-KB-Ingest/1.0"
    s.headers.update({"User-Agent": ua})
    return s


def run_rss(
    cfg: dict[str, Any],
    sess: requests.Session,
    out_root: Path,
    day_stamp: str,
) -> None:
    feeds = cfg.get("rss_feeds") or []
    timeout = int((cfg.get("settings") or {}).get("request_timeout_seconds") or 60)
    for feed in feeds:
        fid = feed.get("id") or "feed"
        url = feed.get("url")
        if not url:
            continue
        max_entries = int(feed.get("max_entries") or 20)
        try:
            resp = sess.get(url, timeout=timeout)
            resp.raise_for_status()
        except requests.RequestException as e:
            LOG.warning("RSS fetch failed %s: %s", url, e)
            continue
        parsed = feedparser.parse(resp.content)
        lines = [
            f"# RSS snapshot: {fid}",
            f"**Source:** {url}",
            f"**Fetched (UTC):** {datetime.now(timezone.utc).isoformat()}",
            "",
        ]
        for ent in (parsed.entries or [])[:max_entries]:
            title = strip_html(getattr(ent, "title", "") or "Untitled")
            link = getattr(ent, "link", "") or ""
            published = (
                getattr(ent, "published", None)
                or getattr(ent, "updated", None)
                or ""
            )
            summary = strip_html(
                getattr(ent, "summary", None) or getattr(ent, "description", "") or ""
            )
            lines.append(f"## {title}")
            if published:
                lines.append(f"**Date:** {published}")
            if link:
                lines.append(f"**Link:** {link}")
            if summary:
                lines.append("")
                lines.append(summary[:8000])
            lines.append("")
        dest = out_root / "rss" / f"{fid}_{day_stamp}.md"
        atomic_write(dest, "\n".join(lines))
        LOG.info("Wrote %s (%d entries)", dest, min(len(parsed.entries or []), max_entries))


def nvd_cvss_line(cve_block: dict[str, Any]) -> str:
    metrics = (cve_block.get("metrics") or {})
    for key in ("cvssMetricV31", "cvssMetricV30", "cvssMetricV2"):
        arr = metrics.get(key)
        if not arr:
            continue
        try:
            data = arr[0].get("cvssData") or {}
            score = data.get("baseScore")
            sev = data.get("baseSeverity") or data.get("version")
            if score is not None:
                return f"**CVSS:** {score} ({sev or key})"
        except (IndexError, KeyError, TypeError):
            continue
    return ""


def run_nvd(cfg: dict[str, Any], sess: requests.Session, out_root: Path, day_stamp: str) -> None:
    nvd = cfg.get("nvd") or {}
    if not nvd.get("enabled", True):
        return
    hours_back = int(nvd.get("hours_back") or 48)
    results = int(nvd.get("results_per_page") or 30)
    end = datetime.now(timezone.utc)
    start = end - timedelta(hours=hours_back)
    # NVD 2.0 accepts Zulu timestamps (see https://nvd.nist.gov/developers/v2 )
    fmt = "%Y-%m-%dT%H:%M:%S.000"
    start_s = start.strftime(fmt) + "Z"
    end_s = end.strftime(fmt) + "Z"

    api_key = os.environ.get("NVD_API_KEY", "").strip()
    headers = {}
    if api_key:
        headers["apiKey"] = api_key
    # Public tier: max 5 requests / 30s without key — we only issue one call per run.
    if not api_key:
        time.sleep(6)

    params = {
        "lastModStartDate": start_s,
        "lastModEndDate": end_s,
        "resultsPerPage": min(results, 2000),
        "startIndex": 0,
    }
    url = "https://services.nvd.nist.gov/rest/json/cves/2.0"
    timeout = int((cfg.get("settings") or {}).get("request_timeout_seconds") or 90)
    try:
        r = sess.get(url, params=params, headers=headers, timeout=timeout)
        r.raise_for_status()
        data = r.json()
    except (requests.RequestException, json.JSONDecodeError) as e:
        LOG.warning("NVD request failed: %s", e)
        return

    vulns = data.get("vulnerabilities") or []
    lines = [
        "# CVE snapshot (NIST NVD)",
        f"**Window:** {start_s} → {end_s}",
        f"**Fetched (UTC):** {datetime.now(timezone.utc).isoformat()}",
        f"**Total in response:** {len(vulns)}",
        "",
        "_Source: https://nvd.nist.gov/ — verify details before acting._",
        "",
    ]
    for item in vulns:
        cve = (item.get("cve") or {})
        cid = cve.get("id") or "UNKNOWN"
        published = cve.get("published") or ""
        descriptions = cve.get("descriptions") or []
        desc_en = next(
            (d.get("value", "") for d in descriptions if d.get("lang") == "en"),
            descriptions[0].get("value", "") if descriptions else "",
        )
        cvss = nvd_cvss_line(cve)
        lines.append(f"## {cid}")
        if published:
            lines.append(f"**Published:** {published}")
        if cvss:
            lines.append(cvss)
        lines.append("")
        lines.append(strip_html(desc_en)[:12000])
        lines.append("")
    dest = out_root / "cves" / f"nvd_{day_stamp}.md"
    atomic_write(dest, "\n".join(lines))
    LOG.info("Wrote %s (%d CVEs)", dest, len(vulns))


def allowed_download_ct(ct: str) -> bool:
    if not ct:
        return False
    ct_l = ct.split(";")[0].strip().lower()
    return ct_l in {
        "text/plain",
        "text/markdown",
        "text/x-markdown",
        "application/json",
        "application/xml",
        "text/xml",
        "application/x-yaml",
        "text/yaml",
    } or ct_l.startswith("text/")


def run_url_downloads(cfg: dict[str, Any], sess: requests.Session, out_root: Path) -> None:
    settings = cfg.get("settings") or {}
    timeout = int(settings.get("request_timeout_seconds") or 90)
    max_bytes = int(settings.get("max_download_bytes") or 2_000_000)
    for item in cfg.get("url_downloads") or []:
        url = (item or {}).get("url")
        sub = (item or {}).get("subpath")
        if not url or not sub:
            continue
        sub_path = Path(sub)
        if sub_path.is_absolute() or ".." in sub_path.parts:
            LOG.warning("Skipped unsafe subpath: %s", sub)
            continue
        ext = sub_path.suffix.lower()
        if ext not in {".md", ".txt", ".yaml", ".yml", ".json", ".xml", ".csv"}:
            LOG.warning("Skipped download (unsupported extension): %s", sub)
            continue
        try:
            host = urlparse(url).hostname or ""
            if host.endswith("github.com") and "/raw/" not in url:
                LOG.warning(
                    "For GitHub files prefer raw.githubusercontent.com URLs: %s", url
                )
            r = sess.get(url, timeout=timeout, stream=True)
            r.raise_for_status()
            ct = r.headers.get("Content-Type", "")
            cl = int(r.headers.get("Content-Length") or 0)
            if cl and cl > max_bytes:
                LOG.warning("Skipped %s (Content-Length too large)", url)
                continue
            chunks: list[bytes] = []
            total = 0
            for chunk in r.iter_content(chunk_size=65536):
                if not chunk:
                    continue
                total += len(chunk)
                if total > max_bytes:
                    LOG.warning("Truncated/over limit: %s", url)
                    break
                chunks.append(chunk)
            body = b"".join(chunks)
            if not allowed_download_ct(ct) and ext not in {".md", ".txt"}:
                # Allow unknown CT for markdown/text extensions
                if ext not in {".md", ".txt", ".yaml", ".yml", ".json"}:
                    LOG.warning("Skipped %s (Content-Type %s)", url, ct)
                    continue
            text = body.decode("utf-8", errors="replace")
            header = (
                f"<!-- source: {url} | fetched_utc: {datetime.now(timezone.utc).isoformat()} -->\n\n"
            )
            dest = out_root / "downloads" / sub_path
            atomic_write(dest, header + text)
            LOG.info("Wrote %s", dest)
        except requests.RequestException as e:
            LOG.warning("Download failed %s: %s", url, e)


def main() -> int:
    parser = argparse.ArgumentParser(description="Refresh LuxOps knowledge files.")
    parser.add_argument(
        "--config",
        type=Path,
        default=Path("config/knowledge_sources.yaml"),
        help="Path to YAML config (repo root relative or absolute).",
    )
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(levelname)s %(message)s",
    )
    root = Path.cwd()
    cfg_path = args.config if args.config.is_absolute() else root / args.config
    if not cfg_path.is_file():
        LOG.error("Config not found: %s", cfg_path)
        return 1
    cfg = load_config(cfg_path)
    out_rel = (cfg.get("settings") or {}).get("output_root") or "knowledge/ingested"
    out_root = root / out_rel
    day_stamp = datetime.now(timezone.utc).strftime("%Y%m%d")
    sess = session_from_config(cfg)

    run_rss(cfg, sess, out_root, day_stamp)
    run_nvd(cfg, sess, out_root, day_stamp)
    run_url_downloads(cfg, sess, out_root)

    LOG.info("Done. Output under %s", out_root)
    return 0


if __name__ == "__main__":
    sys.exit(main())
