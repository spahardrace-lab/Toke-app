#!/usr/bin/env python3
"""Публикация сборки TOKE на Google Диск — то, что делает автообновление живым.

Что делает по шагам:
1. Кладёт APK в папку сборок на Диске.
2. Открывает файл «всем, у кого есть ссылка» — иначе телефон получит
   страницу входа вместо APK.
3. Читает текущий `update_manifest.json` (тот же файл, что читает приложение).
4. Вставляет новую сборку сверху (без дублей, с обрезкой истории).
5. Записывает манифест обратно в тот же файл — ссылка не меняется, поэтому
   приложения на телефонах видят обновление на следующей проверке (10 минут).

Почему не сервисный аккаунт по умолчанию: у сервисных аккаунтов нет своей
квоты Диска, и загрузка в папку обычного аккаунта Gmail падает с
«Service Accounts do not have storage quota». Поэтому основной путь —
OAuth-токен владельца папки (refresh token), а сервисный аккаунт оставлен
для рабочих аккаунтов Google Workspace и общих дисков.

Запуск (переменные окружения, чтобы токены не попадали в историю команд):

    export GDRIVE_CLIENT_ID=...        # OAuth-клиент (Desktop app)
    export GDRIVE_CLIENT_SECRET=...
    export GDRIVE_REFRESH_TOKEN=...    # выдаётся один раз при настройке

    python3 tools/drive_publish.py --apk TOKE-1.10.11-99-release.apk \\
        --version 1.10.11+99 --code 99

Необязательные: --folder-id, --manifest-id, --dry-run (только посчитать
размер и SHA-256 и показать, что было бы записано в манифест).
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import manifest_merge as mm  # noqa: E402

DRIVE_API = "https://www.googleapis.com/drive/v3"
UPLOAD_API = "https://www.googleapis.com/upload/drive/v3"
SCOPE = "https://www.googleapis.com/auth/drive"

# Папка сборок и манифест на Диске. Значения по умолчанию — боевые:
# те же id, что в lib/config.dart (manifestUrl) и в папке релизов.
DEFAULT_FOLDER_ID = "1NX6vsIgMjfAC_jXnlkvq-85qbRXekKUx"
DEFAULT_MANIFEST_ID = "1IouavGO70nGZS9h16sxpXkMKONVC0RzZ"


def _fail(message: str) -> None:
    print(f"ОШИБКА: {message}", file=sys.stderr)
    raise SystemExit(1)


def _access_token() -> str:
    """OAuth: меняем refresh token на access token. Без зависимостей, только stdlib."""
    import urllib.parse
    import urllib.request

    client_id = os.environ.get("GDRIVE_CLIENT_ID", "").strip()
    client_secret = os.environ.get("GDRIVE_CLIENT_SECRET", "").strip()
    refresh = os.environ.get("GDRIVE_REFRESH_TOKEN", "").strip()
    if not (client_id and client_secret and refresh):
        _fail("нет GDRIVE_CLIENT_ID / GDRIVE_CLIENT_SECRET / GDRIVE_REFRESH_TOKEN. "
              "Как получить — см. README, раздел «Выпуск и публикация на Диск»")
    body = urllib.parse.urlencode({
        "client_id": client_id,
        "client_secret": client_secret,
        "refresh_token": refresh,
        "grant_type": "refresh_token",
    }).encode()
    request = urllib.request.Request(
        "https://oauth2.googleapis.com/token", data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)["access_token"]
    except Exception as error:  # noqa: BLE001 - нужен понятный текст, а не трейс
        _fail(f"не удалось получить access token: {error}")


def _call(method: str, url: str, token: str,
          data: bytes | None = None, headers: dict | None = None):
    """Один запрос к Drive. Возвращает распарсенный JSON (или None)."""
    import urllib.error
    import urllib.request

    request = urllib.request.Request(url, data=data, method=method)
    request.add_header("Authorization", f"Bearer {token}")
    for key, value in (headers or {}).items():
        request.add_header(key, value)
    try:
        with urllib.request.urlopen(request, timeout=300) as response:
            raw = response.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", "replace")[:600]
        _fail(f"{method} {url} → {error.code}: {detail}")


def publish(apk: Path, version: str, code: str, folder_id: str,
            manifest_id: str, dry_run: bool) -> dict:
    size, sha = mm.digest(apk)
    print(f"APK: {apk.name}, {size} Б, sha256 {sha}")

    if dry_run:
        entry = {"version": version, "code": str(code), "name": apk.name,
                 "bytes": str(size), "sha256": sha,
                 "url": mm.download_url("DRY-RUN")}
        print("\n--dry-run: на Диск ничего не отправлено.")
        print("было бы записано в манифест:")
        print(json.dumps(entry, ensure_ascii=False, indent=2))
        return entry

    token = _access_token()

    # 1. Загрузка APK (multipart: метаданные + содержимое одним запросом).
    boundary = "toke-boundary-7f3a"
    metadata = json.dumps({"name": apk.name, "parents": [folder_id]}).encode()
    body = b"".join([
        f"--{boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".encode(),
        metadata,
        f"\r\n--{boundary}\r\nContent-Type: application/vnd.android.package-archive\r\n\r\n".encode(),
        apk.read_bytes(),
        f"\r\n--{boundary}--\r\n".encode(),
    ])
    uploaded = _call(
        "POST",
        f"{UPLOAD_API}/files?uploadType=multipart&supportsAllDrives=true&fields=id,name,size",
        token, body,
        {"Content-Type": f"multipart/related; boundary={boundary}"})
    if not uploaded or not uploaded.get("id"):
        _fail("Диск не вернул id загруженного файла")
    file_id = uploaded["id"]
    print(f"APK на Диске: id {file_id}")

    # 2. Доступ по ссылке: без этого телефон получит страницу входа.
    _call("POST",
          f"{DRIVE_API}/files/{file_id}/permissions?supportsAllDrives=true",
          token, json.dumps({"type": "anyone", "role": "reader",
                             "allowFileDiscovery": False}).encode(),
          {"Content-Type": "application/json"})
    print("доступ по ссылке открыт (reader)")

    # 3. Манифест: читаем текущий, добавляем сборку, пишем обратно.
    import urllib.request
    request = urllib.request.Request(
        f"{DRIVE_API}/files/{manifest_id}?alt=media&supportsAllDrives=true")
    request.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            current = response.read().decode("utf-8")
    except Exception as error:  # noqa: BLE001
        _fail(f"не удалось прочитать манифест {manifest_id}: {error}")

    try:
        existing = mm.parse(current)
    except ValueError as error:
        # Чужой файл на месте манифеста: писать нельзя, иначе потеряем историю.
        _fail(f"файл манифеста не разобрался: {error}")
        return {}

    entry = mm.entry_for(apk, version, code, mm.download_url(file_id), file_id)
    mm.check_entry(entry)
    builds = mm.merge_builds(existing, entry)
    text = mm.to_json(builds, updated=datetime.now(timezone.utc)
                      .replace(microsecond=0).isoformat())
    _call("PATCH", f"{UPLOAD_API}/files/{manifest_id}?uploadType=media"
                   "&supportsAllDrives=true&fields=id,size",
          token, text.encode("utf-8"), {"Content-Type": "application/json"})
    print(f"манифест обновлён: сборок {len(builds)}, верхняя {builds[0]['version']}")
    return entry


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                    formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--apk", required=True, help="собранный APK")
    parser.add_argument("--version", required=True, help="например 1.10.11+99")
    parser.add_argument("--code", required=True, help="versionCode, например 99")
    parser.add_argument("--folder-id", default=os.environ.get("GDRIVE_FOLDER_ID", DEFAULT_FOLDER_ID))
    parser.add_argument("--manifest-id", default=os.environ.get("GDRIVE_MANIFEST_ID", DEFAULT_MANIFEST_ID))
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    apk = Path(args.apk)
    if not apk.is_file():
        _fail(f"нет файла: {apk}")
    entry = publish(apk, args.version, args.code, args.folder_id,
                    args.manifest_id, args.dry_run)
    print("\nссылка для телефонов:")
    print(entry.get("url", ""))


if __name__ == "__main__":
    main()
