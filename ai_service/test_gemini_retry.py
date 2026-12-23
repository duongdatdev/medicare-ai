"""Verify retry behavior using the real SDK and an in-memory HTTP transport."""

import json
import unittest
from unittest.mock import patch

try:
    import httpx2 as httpx  # google-genai 3.x transport
except ImportError:
    import httpx  # google-genai 2.x transport
from fastapi import HTTPException
from google import genai

from ai_service import app as service


class GeminiRetryTests(unittest.TestCase):
    def chat(self, statuses):
        calls = []
        original_client = genai.Client
        expected = [{"disease": "Eczema", "confidence": 0.7, "reason": "test"}]

        def respond(request):
            self.assertTrue(request.url.path.endswith(":generateContent"))
            calls.append(request)
            status = statuses[len(calls) - 1]
            if status != 200:
                return httpx.Response(status, json={"error": {
                    "code": status,
                    "message": "private upstream detail",
                    "status": "UNAVAILABLE" if status == 503 else "RESOURCE_EXHAUSTED",
                }})
            return httpx.Response(200, json={"candidates": [{
                "content": {"parts": [{"text": json.dumps(expected)}], "role": "model"},
                "finishReason": "STOP",
            }]})

        with httpx.Client(transport=httpx.MockTransport(respond)) as transport:
            def fake_client(*, api_key, http_options):
                self.assertEqual(http_options.retry_options.attempts, 1)
                http_options.httpx_client = transport
                return original_client(api_key=api_key, http_options=http_options)

            with patch.dict("os.environ", {"GEMINI_API_KEY": "fake-key"}),                  patch("google.genai.Client", side_effect=fake_client),                  patch("ai_service.symptom_analyzer.time.sleep") as sleep:
                try:
                    body = service.chat(service.ChatRequest(symptoms="synthetic test"))
                    status = 200
                except HTTPException as error:
                    status, body = error.status_code, {"detail": error.detail}
                return status, body, len(calls), sleep.call_count, expected

    def test_recovers_after_two_503s(self):
        status, body, calls, sleeps, expected = self.chat([503, 503, 200])
        self.assertEqual(status, 200)
        self.assertEqual(body, {"source": "gemini", "results": expected})
        self.assertEqual((calls, sleeps), (3, 2))

    def test_overload_exhaustion_is_sanitized_503(self):
        status, body, calls, sleeps, _ = self.chat([503, 503, 503])
        self.assertEqual(status, 503)
        self.assertNotIn("private upstream detail", json.dumps(body))
        self.assertEqual((calls, sleeps), (3, 2))

    def test_quota_is_not_retried(self):
        status, body, calls, sleeps, _ = self.chat([429])
        self.assertEqual(status, 429)
        self.assertEqual((calls, sleeps), (1, 0))
        self.assertNotIn("private upstream detail", json.dumps(body))

    def test_other_api_error_is_not_retried(self):
        status, body, calls, sleeps, _ = self.chat([403])
        self.assertEqual(status, 502)
        self.assertEqual((calls, sleeps), (1, 0))
        self.assertNotIn("private upstream detail", json.dumps(body))


if __name__ == "__main__":
    unittest.main()
