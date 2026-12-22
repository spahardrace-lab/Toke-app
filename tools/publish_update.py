#!/usr/bin/env python3
"""Готовит данные для автообновления TOKE.

Что делает:
1. Считает размер и SHA-256 собранного APK.
2. Печатает готовую строку для `knownBuilds` в lib/config.dart.
3. Пишет файл манифеста `update_manifest.json` — его нужно положить по
   ссылке из AppConfig.manifestUrl (любой прямой хостинг).
4. При `--write-config` сам вставляет строку в config.dart (сверху списка).

Запуск:
  python3 tools/publish_update.py dist/TOKE-1.10.9-47-release.apk \\
      --version 1.10.9+47 --code 47 \\
      --url https://example.ru/toke/TOKE-1.10.9-47-release.apk \\
      [--write-config]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "lib" / "config.dart"


def digest(path: Path) -> tuple[int, str]:
    data = path.read_bytes()
    return len(data), hashlib.sha256(data).hexdigest()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("apk", help="путь к собранному APK")
    ap.add_argument("--version", required=True, help="например 1.10.9+47")
    ap.add_argument("--code", required=True, help="versionCode, например 47")
    ap.add_argument("--url", required=True, help="прямая ссылка на APK")
    ap.add_argument("--write-config", action="store_true",
                    help="вставить строку в lib/config.dart")
    args = ap.parse_args()

    apk = Path(args.apk)
    if not apk.is_file():
        raise SystemExit(f"нет файла: {apk}")
    size, sha = digest(apk)
    name = apk.name

    entry = {
        "version": args.version,
        "code": args.code,
        "name": name,
        "bytes": str(size),
        "sha256": sha,
        "url": args.url,
    }

    print("Готовая строка для knownBuilds в lib/config.dart:\n")
    print("    {")
    print(f"      'version': '{args.version}',")
    print(f"      'code': '{args.code}',")
    print(f"      'name': '{name}',")
    print(f"      'bytes': '{size}',")
    print(f"      'sha256':")
    print(f"          '{sha}',")
    print(f"      'url': '{args.url}',")
    print("    },")

    manifest = ROOT / "update_manifest.json"
    existing: list[dict] = []
    if manifest.is_file():
        try:
            loaded = json.loads(manifest.read_text(encoding="utf-8"))
            if isinstance(loaded, dict) and isinstance(loaded.get("builds"), list):
                existing = loaded["builds"]
            elif isinstance(loaded, list):
                existing = loaded
        except json.JSONDecodeError:
            existing = []
    builds = [b for b in existing if str(b.get("code")) != str(args.code)]
    builds.append(entry)
    builds.sort(key=lambda b: int(b.get("code", 0)), reverse=True)
    manifest.write_text(
        json.dumps({"builds": builds}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"\nманифест: {manifest} (сборок: {len(builds)})")

    if args.write_config:
        text = CONFIG.read_text(encoding="utf-8")
        block = (
            "    {\n"
            f"      'version': '{args.version}',\n"
            f"      'code': '{args.code}',\n"
            f"      'name': '{name}',\n"
            f"      'bytes': '{size}',\n"
            f"      'sha256':\n          '{sha}',\n"
            f"      'url': '{args.url}',\n"
            "    },\n"
        )
        marker = "  static const List<Map<String, String>> knownBuilds = [\n"
        if marker not in text:
            raise SystemExit("не нашёл knownBuilds в config.dart")
        text = text.replace(marker, marker + block, 1)
        CONFIG.write_text(text, encoding="utf-8")
        print("строка вставлена в lib/config.dart (сверху списка)")


if __name__ == "__main__":
    main()
