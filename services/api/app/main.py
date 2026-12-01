from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.health import router as health_router
from app.api.router import api_v1_router
from app.core.config import Settings, get_settings
from app.core.errors import register_exception_handlers
from app.core.logging import SecurityAndRequestContextMiddleware, configure_logging


def create_app(custom_settings: Settings | None = None) -> FastAPI:
    """Application factory for the FileShare control-plane FastAPI server."""
    settings = custom_settings or get_settings()
    configure_logging(settings.app_env)

    application = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        docs_url="/docs" if settings.app_env != "production" else None,
        redoc_url="/redoc" if settings.app_env != "production" else None,
    )

    if custom_settings is not None:
        application.dependency_overrides[get_settings] = lambda: custom_settings

    application.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "DELETE", "OPTIONS"],
        allow_headers=[
            "Authorization",
            "Content-Type",
            "X-Device-ID",
            "X-Request-ID",
            "X-Transfer-Password",
            "X-Transfer-Token",
        ],
    )
    application.add_middleware(SecurityAndRequestContextMiddleware)

    register_exception_handlers(application)

    # Root liveness + versioned API routes
    application.include_router(health_router)
    application.include_router(api_v1_router, prefix=settings.api_v1_prefix)

    return application


app = create_app()
