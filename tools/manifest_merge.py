"""Манифест автообновления: разбор, слияние и запись — в одном месте.

Зачем отдельный модуль: манифест правится из двух мест — вручную
(`tools/publish_update.py`) и автоматически после сборки на GitHub Actions
(`tools/drive_publish.py`). Если логика слияния живёт в двух копиях, то рано
или поздно в одной появится дубликат записи или манифест потеряет историю.
Здесь чистые функции без сети: их проверяет `tools/test_manifest_merge.py`.

Формат (как в update_manifest.json на Диске):

    {"updated": "<ISO>", "builds": [{version, code, name, bytes, sha256, url, fileId}, ...]}

Приложение читает и эту форму, и просто список записей.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

# Сколько сборок держим в манифесте. Телефон всё равно обновляется на самую
# новую, но старые записи нужны, чтобы «прыжок» через несколько версий и
# возврат к прежней сборке оставались возможными. Больше 15 — файл растёт,
# а пользы нет: Диск отдаёт его на каждый телефон каждые 10 минут.
MANIFEST_LIMIT = 15


def parse(text: str) -> list[dict]:
    """Список сборок из текста манифеста.

    Принимает обе формы (`{"builds": [...]}` и `[...]`). Бросает ValueError,
    если это не манифест: Диск умеет вместо JSON отдать HTML-страницу входа,
    и записать такую «сборку» в манифест нельзя.
    """
    try:
        decoded = json.loads(text)
    except json.JSONDecodeError as error:
        raise ValueError(f"манифест не JSON: {error}") from error
    if isinstance(decoded, dict):
        builds = decoded.get("builds")
        if not isinstance(builds, list):
            raise ValueError("в манифесте нет списка builds")
    elif isinstance(decoded, list):
        builds = decoded
    else:
        raise ValueError("манифест не того вида: ожидался объект или список")
    result = []
    for item in builds:
        if isinstance(item, dict):
            result.append({str(k): str(v) for k, v in item.items()})
    return result


def merge_builds(existing: list[dict], entry: dict,
                 limit: int = MANIFEST_LIMIT) -> list[dict]:
    """Поставить сборку `entry` в манифест: без дублей, по убыванию номера.

    Запись с тем же `code` заменяется, а не дублируется: иначе телефон
    увидит «две 1.10.10+99» и не поймёт, какая из них настоящая.
    """
    if not entry.get("code"):
        raise ValueError("у записи сборки нет поля code")
    code = str(entry["code"])
    builds = [b for b in existing if str(b.get("code")) != code]
    builds.append({str(k): str(v) for k, v in entry.items()})
    builds.sort(key=lambda b: _code(b), reverse=True)
    return builds[:limit]


def _code(build: dict) -> int:
    try:
        return int(str(build.get("code", "0")).strip() or 0)
    except ValueError:
        return 0


def to_json(builds: list[dict], updated: str | None = None) -> str:
    """Текст манифеста для записи на Диск (с отпечатком времени)."""
    payload: dict = {}
    if updated:
        payload["updated"] = updated
    payload["builds"] = builds
    return json.dumps(payload, ensure_ascii=False, indent=1) + "\n"


def digest(path: Path) -> tuple[int, str]:
    """Размер и SHA-256 файла — то, что приложение сверяет перед установкой."""
    data = Path(path).read_bytes()
    return len(data), hashlib.sha256(data).hexdigest()


def entry_for(apk: Path, version: str, code: str, url: str,
              file_id: str | None = None) -> dict:
    """Запись манифеста для собранного APK."""
    size, sha = digest(apk)
    entry = {
        "version": version,
        "code": str(code),
        "name": Path(apk).name,
        "bytes": str(size),
        "sha256": sha,
        "url": url,
    }
    if file_id:
        entry["fileId"] = file_id
    return entry


def check_entry(entry: dict) -> None:
    """Проверки, без которых обновление на телефоне не сработает.

    Это не формальность: запись без sha256 или с ссылкой-страницей вместо
    файла уже один раз приводила к «скачалось, но установить нельзя».
    """
    if not str(entry.get("url", "")).startswith("https://"):
        raise ValueError("ссылка на APK должна быть https")
    if "confirm=t" not in str(entry.get("url", "")):
        # Без confirm=t Диск для больших файлов отдаёт страницу «проверка
        # на вирусы» — приложение справедливо откажется её устанавливать.
        raise ValueError("в ссылке на APK нет confirm=t: Диск отдаст страницу, а не файл")
    if len(str(entry.get("sha256", ""))) != 64:
        raise ValueError("sha256 должен быть полным (64 hex-символа)")
    if int(entry.get("bytes", "0")) <= 0:
        raise ValueError("размер APK должен быть больше нуля")
    if not str(entry.get("name", "")).endswith(".apk"):
        raise ValueError("имя файла должно оканчиваться на .apk")


def download_url(file_id: str) -> str:
    """Прямая ссылка на файл Диска — та же форма, что в AppConfig.downloadUrl."""
    return ("https://drive.usercontent.google.com/download"
            f"?id={file_id}&export=download&confirm=t")
