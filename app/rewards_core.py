"""Dashboard parsing kept separate from browser automation."""
from __future__ import annotations
import json
import re
from datetime import date, datetime
from urllib.parse import urlparse


def microsoft_url(url: str) -> bool:
    parsed = urlparse(url)
    host = (parsed.hostname or '').lower()
    return parsed.scheme == 'https' and any(
        host == domain or host.endswith('.' + domain)
        for domain in ('bing.com', 'microsoft.com', 'msn.com')
    )


def parse_dashboard(scripts: list[str]) -> dict:
    decoder = json.JSONDecoder()
    for script in scripts:
        for match in re.finditer(r'(?:var\s+dashboard|window\.dashboard|dashboard)\s*=\s*', script):
            try:
                value, _ = decoder.raw_decode(script[match.end():].lstrip())
                if isinstance(value, dict) and ('dailySetPromotions' in value or 'morePromotions' in value):
                    return value
            except ValueError:
                continue
    return {}


def all_promotions(dashboard: dict, today: date | None = None) -> list[dict]:
    today = today or date.today()
    daily = dashboard.get('dailySetPromotions', {})
    candidates = []
    if isinstance(daily, dict):
        for day, items in daily.items():
            parsed = None
            for fmt in ('%m/%d/%Y', '%Y-%m-%d', '%m/%d/%Y %H:%M:%S'):
                try:
                    parsed = datetime.strptime(day, fmt).date()
                    break
                except ValueError:
                    pass
            if parsed == today and isinstance(items, list):
                candidates.extend(items)
    elif isinstance(daily, list):
        candidates.extend(daily)
    candidates.extend(dashboard.get('morePromotions') or [])
    return [item.get('promotion', item) for item in candidates if isinstance(item, dict)]


def completed(dashboard: dict, task_id: str) -> bool:
    for p in all_promotions(dashboard):
        key = p.get('offerId') or p.get('name') or p.get('destinationUrl')
        if key == task_id:
            maximum = int(p.get('pointProgressMax') or 0)
            return p.get('complete') is True or (maximum > 0 and int(p.get('pointProgress') or 0) >= maximum)
    return False


def promotions(dashboard: dict, today: date | None = None) -> list[dict]:
    result, seen = [], set()
    for p in all_promotions(dashboard, today):
        key = p.get('offerId') or p.get('name') or p.get('destinationUrl')
        if not key or key in seen:
            continue
        seen.add(key)
        maximum = int(p.get('pointProgressMax') or 0)
        progress = int(p.get('pointProgress') or 0)
        if p.get('complete') is True or (maximum > 0 and progress >= maximum):
            continue
        if maximum <= 0 or not microsoft_url(p.get('destinationUrl') or ''):
            continue
        result.append({
            'id': key, 'title': p.get('title') or p.get('name') or key,
            'url': p['destinationUrl'], 'max': maximum, 'progress': progress,
            'kind': str(p.get('promotionType', '')),
        })
    return result
