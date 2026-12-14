"""API views for Lacrei Saude service."""

from django.http import HttpRequest, JsonResponse
from django.views.decorators.http import require_GET


@require_GET
def health_check(request: HttpRequest) -> JsonResponse:
    """Return service health status."""
    return JsonResponse({"status": "ok", "service": "lacrei-saude-api"}, status=200)
