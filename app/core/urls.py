"""Root URL configuration for core project."""

from django.urls import include, path

urlpatterns = [
    path("", include("api.urls")),
]
