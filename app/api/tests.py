"""Tests for the API health check endpoint and security headers."""

from django.test import Client


def test_health_check_returns_ok_and_security_headers() -> None:
    """GET /health/ must return 200, expected JSON payload, and security headers."""
    client = Client()
    response = client.get("/health/")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "service": "lacrei-saude-api"}
    assert response.headers.get("X-Content-Type-Options") == "nosniff"
    assert response.headers.get("X-Frame-Options") == "DENY"
    assert response.headers.get("Referrer-Policy") == "strict-origin-when-cross-origin"
