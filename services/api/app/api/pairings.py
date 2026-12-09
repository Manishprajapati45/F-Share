import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.api.dependencies import get_authenticated_device
from app.core.config import Settings, get_settings
from app.db.session import get_db
from app.models.entities import Device
from app.schemas.devices import (
    PairedDeviceSummary,
    PairingConfirmRequest,
    PairingListResponse,
    PairingRequestResponse,
)
from app.services.device_service import (
    confirm_pairing_code,
    create_pairing_request,
    is_device_online,
    list_paired_devices,
    revoke_pairing,
)

router = APIRouter(prefix="/pairings", tags=["pairings"])


@router.post(
    "/request",
    response_model=PairingRequestResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Generate a short-lived pairing code for trusting another device",
)
def post_pairing_request(
    device: Annotated[Device, Depends(get_authenticated_device)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> PairingRequestResponse:
    pairing, code = create_pairing_request(db, settings, device)
    return PairingRequestResponse(
        pairing_id=pairing.id,
        pairing_code=code,
        expires_at=pairing.expires_at,
        status=pairing.status,
    )


@router.post(
    "/confirm",
    response_model=PairedDeviceSummary,
    summary="Confirm a pairing code and link this device with the peer",
)
def post_pairing_confirm(
    payload: PairingConfirmRequest,
    device: Annotated[Device, Depends(get_authenticated_device)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> PairedDeviceSummary:
    pairing, peer = confirm_pairing_code(db, settings, device, payload.pairing_code)
    return PairedDeviceSummary(
        pairing_id=pairing.id,
        peer_device_id=peer.id,
        device_name=peer.device_name,
        platform=peer.platform,
        tls_fingerprint=peer.tls_fingerprint,
        is_online=is_device_online(peer.id),
        paired_at=pairing.paired_at,
        last_seen_at=peer.last_seen_at,
    )


@router.get(
    "",
    response_model=PairingListResponse,
    summary="List trusted paired devices",
)
def get_pairings(
    device: Annotated[Device, Depends(get_authenticated_device)],
    db: Annotated[Session, Depends(get_db)],
) -> PairingListResponse:
    rows = list_paired_devices(db, device)
    return PairingListResponse(
        pairings=[
            PairedDeviceSummary(
                pairing_id=pairing.id,
                peer_device_id=peer.id,
                device_name=peer.device_name,
                platform=peer.platform,
                tls_fingerprint=peer.tls_fingerprint,
                is_online=is_device_online(peer.id),
                paired_at=pairing.paired_at,
                last_seen_at=peer.last_seen_at,
            )
            for pairing, peer in rows
        ]
    )


@router.delete(
    "/{pairing_id}",
    summary="Revoke a trusted device pairing",
)
def delete_pairing(
    pairing_id: uuid.UUID,
    device: Annotated[Device, Depends(get_authenticated_device)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, str]:
    pairing = revoke_pairing(db, device, pairing_id)
    return {"pairing_id": str(pairing.id), "status": pairing.status}
