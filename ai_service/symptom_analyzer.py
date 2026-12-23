"""Gemini-backed symptom analysis constrained to the supported disease labels."""

from __future__ import annotations

import json
import logging
import os
import random
import time
from pathlib import Path
from typing import Any

logger = logging.getLogger(__name__)
MAX_GEMINI_ATTEMPTS = 3


class GeminiRequestError(Exception):
    """A sanitized upstream failure suitable for the public chat API."""

    def __init__(self, status_code: int, message: str):
        super().__init__(message)
        self.status_code = status_code



def _load_classes(service_dir: Path) -> list[str]:
    class_file = service_dir / "classes.txt"
    if not class_file.exists():
        return []
    return [line.strip() for line in class_file.read_text(encoding="utf-8").splitlines() if line.strip()]


def _extract_results(data: Any) -> Any:
    if isinstance(data, dict):
        for key in ("results", "diseases", "top3", "data"):
            if isinstance(data.get(key), list):
                return data[key]
    return data


def analyze_symptoms(symptoms: str, service_dir: Path) -> Any:
    api_key = os.getenv("GEMINI_API_KEY")
    if not api_key:
        raise RuntimeError("GEMINI_API_KEY chưa được cấu hình.")

    from google import genai
    from google.genai import errors, types

    classes = _load_classes(service_dir)
    class_list = ", ".join(classes) if classes else "danh sách bệnh da liễu phổ biến"
    prompt = (
        f'Bệnh nhân mô tả triệu chứng: "{symptoms}". '
        f"Chỉ chọn trong danh sách {len(classes)} bệnh: [{class_list}]. "
        'Trả về JSON là một mảng tối đa ba object có "disease", '
        '"confidence" (số từ 0 đến 1), và "reason" (tiếng Việt ngắn gọn).'
    )
    # Own the retry budget: disable implicit SDK retries so only confirmed HTTP
    # 503 responses are retried. Do not retry quota exhaustion or timeouts.
    options = types.HttpOptions(
        retry_options=types.HttpRetryOptions(attempts=1),
    )
    with genai.Client(api_key=api_key, http_options=options) as client:
        for attempt in range(MAX_GEMINI_ATTEMPTS):
            try:
                response = client.models.generate_content(
                    model=os.getenv("GEMINI_MODEL", "gemini-2.5-flash"),
                    contents=prompt,
                    config=types.GenerateContentConfig(response_mime_type="application/json"),
                )
                break
            except errors.APIError as error:
                logger.warning("Gemini HTTP %s (attempt %s/%s)", error.code, attempt + 1, MAX_GEMINI_ATTEMPTS)
                if error.code == 503:
                    if attempt + 1 < MAX_GEMINI_ATTEMPTS:
                        time.sleep(0.5 * (2 ** attempt) + random.uniform(0, 0.2))
                        continue
                    raise GeminiRequestError(
                        503, "Gemini đang bận. Vui lòng thử lại sau ít phút."
                    ) from None
                if error.code == 429:
                    raise GeminiRequestError(
                        429, "Gemini đã đạt giới hạn yêu cầu. Vui lòng thử lại sau."
                    ) from None
                raise GeminiRequestError(
                    502, "Không nhận được phản hồi hợp lệ từ Gemini. Vui lòng thử lại sau."
                ) from None

    try:
        return _extract_results(json.loads(response.text))
    except (json.JSONDecodeError, TypeError):
        return {"raw": response.text}
