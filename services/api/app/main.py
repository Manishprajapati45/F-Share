import asyncio
import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager, suppress

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.health import router as health_router
from app.api.router import api_v1_router
from app.core.config import Settings, get_settings
from app.core.errors import register_exception_handlers
from app.core.logging import SecurityAndRequestContextMiddleware, configure_logging
from app.core.redis_store import ephemeral_store
from app.db.session import get_session_factory
from app.services.cleanup_service import cleanup_expired_transfers
from app.services.storage_service import get_storage_service

logger = logging.getLogger("fileshare.lifespan")


async def _cleanup_loop(settings: Settings) -> None:
    factory = get_session_factory(settings)
    storage = get_storage_service(settings)
    while True:
        await asyncio.sleep(settings.cleanup_interval_seconds)
        try:
            with factory() as db:
                cleanup_expired_transfers(db, storage)
        except Exception:
            logger.exception("Scheduled cleanup iteration failed")


def create_app(custom_settings: Settings | None = None) -> FastAPI:
    """Application factory for the FileShare control-plane FastAPI server."""
    settings = custom_settings or get_settings()
    configure_logging(settings.app_env)
    ephemeral_store.configure(settings.redis_url)

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        task: asyncio.Task[None] | None = None
        if settings.app_env != "test":
            task = asyncio.create_task(_cleanup_loop(settings))
        try:
            yield
        finally:
            if task is not None:
                task.cancel()
                with suppress(asyncio.CancelledError):
                    await task

    application = FastAPI(
        title=settings.app_name,
        version=settings.app_version,
        docs_url="/docs" if settings.app_env != "production" else None,
        redoc_url="/redoc" if settings.app_env != "production" else None,
        lifespan=lifespan,
    )

    if custom_settings is not None:
        application.dependency_overrides[get_settings] = lambda: custom_settings

    application.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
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
