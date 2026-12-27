#!/usr/bin/env python3
"""Готовит данные для автообновления TOKE (локальная часть).

Что делает:
1. Считает размер и SHA-256 собранного APK.
2. Печатает готовую строку для `knownBuilds` в lib/config.dart.
3. Обновляет файл манифеста `update_manifest.json` в корне репозитория:
   сборка встаёт сверху, дубли по номеру заменяются, история обрезается.
   Этот файл — снимок того, что лежит на Диске; правки в нём идут в git,
   поэтому видно, какая сборка когда стала доступна для обновления.
4. При `--write-config` вставляет строку в config.dart (сверху списка).

Сам Диск этим скриптом не трогаем: загрузка APK и обновление файла манифеста
на Диске — `tools/drive_publish.py` (нужны права на папку сборок).

Запуск:
  python3 tools/publish_update.py dist/TOKE-1.10.9-47-release.apk \\
      --version 1.10.9+47 --code 47 \\
      --url https://example.ru/toke/TOKE-1.10.9-47-release.apk \\
      [--write-config]
"""
from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import manifest_merge as mm  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "lib" / "config.dart"
MANIFEST = ROOT / "update_manifest.json"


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
    size, sha = mm.digest(apk)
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

    existing: list[dict] = []
    if MANIFEST.is_file():
        try:
            existing = mm.parse(MANIFEST.read_text(encoding="utf-8"))
        except ValueError:
            existing = []
    builds = mm.merge_builds(existing, entry)
    MANIFEST.write_text(
        mm.to_json(builds, updated=datetime.now(timezone.utc)
                   .replace(microsecond=0).isoformat()),
        encoding="utf-8",
    )
    print(f"\nманифест: {MANIFEST} (сборок: {len(builds)}, "
          f"верхняя {builds[0]['version']})")
    print("этот файл — снимок; для телефонов его нужно залить на Диск: "
          "tools/drive_publish.py")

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
