from fastapi import APIRouter

from app.api.devices import router as devices_router
from app.api.health import router as health_router
from app.api.transfers import router as transfers_router

api_v1_router = APIRouter()
api_v1_router.include_router(health_router)
api_v1_router.include_router(devices_router)
api_v1_router.include_router(transfers_router)
