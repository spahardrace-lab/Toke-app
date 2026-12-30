#!/usr/bin/env python3
"""Одноразовое получение GDRIVE_REFRESH_TOKEN для публикации сборок на Диск.

Зачем: у сервисных аккаунтов нет своей квоты Диска на аккаунте Gmail, поэтому
загрузка идёт от имени владельца папки сборок. Такой доступ выдаётся один раз
и живёт в GitHub как секрет — в коде и в переписке токену места нет.

Что нужно подготовить (5 минут, один раз):
1. console.cloud.google.com → создать проект (или взять существующий).
2. APIs & Services → Library → включить **Google Drive API**.
3. APIs & Services → OAuth consent screen → тип External, добавить себя
   в Test users.
4. Credentials → Create credentials → OAuth client ID → тип
   **TVs and Limited Input devices** (он же device flow: работает без браузера
   на этой машине). Скопировать client_id и client_secret.

Запуск:

    export GDRIVE_CLIENT_ID=...      # из шага 4
    export GDRIVE_CLIENT_SECRET=...  # из шага 4
    python3 tools/get_drive_token.py

Скрипт попросит открыть ссылку и ввести код, затем напечатает refresh token.
Дальше — GitHub → Settings → Secrets and variables → Actions:
    GDRIVE_CLIENT_ID, GDRIVE_CLIENT_SECRET, GDRIVE_REFRESH_TOKEN

Проверка без публикации (ничего не пишет на Диск):

    python3 tools/drive_publish.py --apk <любой apk> --version 1.0.0+0 --code 0 --dry-run
"""
from __future__ import annotations

import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

DEVICE_CODE_URL = "https://oauth2.googleapis.com/device/code"
TOKEN_URL = "https://oauth2.googleapis.com/token"
SCOPE = "https://www.googleapis.com/auth/drive"


def _post(url: str, fields: dict) -> dict:
    body = urllib.parse.urlencode(fields).encode()
    request = urllib.request.Request(
        url, data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:  # type: ignore[attr-defined]
        detail = error.read().decode("utf-8", "replace")[:400]
        raise SystemExit(f"Google ответил {error.code}: {detail}")


def main() -> None:
    client_id = os.environ.get("GDRIVE_CLIENT_ID", "").strip()
    client_secret = os.environ.get("GDRIVE_CLIENT_SECRET", "").strip()
    if not client_id or not client_secret:
        raise SystemExit(
            "Нужны GDRIVE_CLIENT_ID и GDRIVE_CLIENT_SECRET (OAuth-клиент типа "
            "«TVs and Limited Input devices»). Подробности — в шапке этого файла.")

    auth = _post(DEVICE_CODE_URL, {"client_id": client_id, "scope": SCOPE})
    print("\n1. Откройте: ", auth.get("verification_url"))
    print("2. Введите код:", auth.get("user_code"))
    print("\nЖду подтверждения… (это окно должно оставаться открытым)")

    interval = int(auth.get("interval", 5))
    deadline = time.time() + int(auth.get("expires_in", 600))
    device_code = auth["device_code"]

    while time.time() < deadline:
        time.sleep(interval)
        body = urllib.parse.urlencode({
            "client_id": client_id,
            "client_secret": client_secret,
            "device_code": device_code,
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
        }).encode()
        request = urllib.request.Request(
            TOKEN_URL, data=body,
            headers={"Content-Type": "application/x-www-form-urlencoded"})
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                payload = json.load(response)
        except urllib.error.HTTPError as error:  # type: ignore[attr-defined]
            payload = json.loads(error.read().decode("utf-8", "replace") or "{}")
        if payload.get("refresh_token"):
            print("\nГотово. Добавьте это в GitHub Secrets:")
            print("\n  GDRIVE_REFRESH_TOKEN =", payload["refresh_token"])
            print("\n(и там же GDRIVE_CLIENT_ID / GDRIVE_CLIENT_SECRET — те же, "
                  "что вы задали в окружении)")
            return
        error = payload.get("error", "")
        if error == "authorization_pending":
            continue
        if error == "slow_down":
            interval += 5
            continue
        raise SystemExit(f"Google отказал: {error} {payload.get('error_description', '')}")

    raise SystemExit("Код истёк. Запустите скрипт ещё раз.")


if __name__ == "__main__":
    main()
