import base64
import hashlib
import hmac
import json
import secrets
import time
import uuid

_SHORT_CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"


def generate_secret_token(nbytes: int = 32) -> str:
    """Generate a high-entropy URL-safe random token using the OS CSPRNG."""
    return secrets.token_urlsafe(nbytes)


def generate_short_code(length: int = 6) -> str:
    """Generate a human-readable short code avoiding visually ambiguous characters."""
    return "".join(secrets.choice(_SHORT_CODE_ALPHABET) for _ in range(length))


def generate_numeric_otp(digits: int = 6) -> str:
    """Generate a zero-padded numeric OTP using the OS CSPRNG."""
    upper = 10**digits
    return f"{secrets.randbelow(upper):0{digits}d}"


def normalize_short_code(raw_code: str) -> str:
    """Normalize user-entered short codes (strip dashes/spaces, uppercase)."""
    return raw_code.replace("-", "").replace(" ", "").strip().upper()


def hash_token(raw_token: str, pepper: str) -> str:
    """Compute a keyed HMAC-SHA256 digest of a bearer/transfer token."""
    return hmac.new(
        pepper.encode("utf-8"),
        raw_token.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()


def verify_token(raw_token: str, expected_hash: str, pepper: str) -> bool:
    """Verify a raw token against a stored hash in constant time."""
    if not raw_token or not expected_hash:
        return False
    candidate = hash_token(raw_token, pepper)
    return hmac.compare_digest(candidate, expected_hash)


def hash_password(password: str) -> str:
    """Hash an optional transfer password using standard memory-hard scrypt."""
    salt = secrets.token_bytes(16)
    n, r, p = 16384, 8, 1
    derived = hashlib.scrypt(
        password.encode("utf-8"),
        salt=salt,
        n=n,
        r=r,
        p=p,
        dklen=32,
    )
    return f"scrypt${n}${r}${p}${salt.hex()}${derived.hex()}"


def verify_password(password: str, stored_hash: str) -> bool:
    """Verify a password against a stored scrypt digest in constant time."""
    try:
        scheme, n_str, r_str, p_str, salt_hex, hash_hex = stored_hash.split("$")
        if scheme != "scrypt":
            return False
        derived = hashlib.scrypt(
            password.encode("utf-8"),
            salt=bytes.fromhex(salt_hex),
            n=int(n_str),
            r=int(r_str),
            p=int(p_str),
            dklen=32,
        )
        return hmac.compare_digest(derived.hex(), hash_hex)
    except Exception:
        return False


def create_scoped_recipient_claim(
    *,
    transfer_id: uuid.UUID,
    token_version: int,
    expires_at_epoch: int,
    secret_key: str,
) -> str:
    """Mint a short-lived, revocable HMAC-SHA256 recipient claim from short-code lookup."""
    payload = {
        "tid": str(transfer_id),
        "tv": token_version,
        "exp": expires_at_epoch,
        "nonce": secrets.token_hex(8),
    }
    payload_bytes = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
    payload_b64 = base64.urlsafe_b64encode(payload_bytes).decode("ascii").rstrip("=")
    sig = hmac.new(secret_key.encode("utf-8"), payload_b64.encode("ascii"), hashlib.sha256).digest()
    sig_b64 = base64.urlsafe_b64encode(sig).decode("ascii").rstrip("=")
    return f"claim1.{payload_b64}.{sig_b64}"


def verify_scoped_recipient_claim(
    *,
    raw_token: str,
    transfer_id: uuid.UUID,
    token_version: int,
    secret_key: str,
) -> bool:
    """Verify a claim1.<payload>.<sig> token bound to transfer_id, version, and expiry."""
    if not raw_token.startswith("claim1."):
        return False
    parts = raw_token.split(".")
    if len(parts) != 3:
        return False
    _, payload_b64, sig_b64 = parts
    expected_sig = hmac.new(
        secret_key.encode("utf-8"), payload_b64.encode("ascii"), hashlib.sha256
    ).digest()
    expected_sig_b64 = base64.urlsafe_b64encode(expected_sig).decode("ascii").rstrip("=")
    if not hmac.compare_digest(sig_b64, expected_sig_b64):
        return False

    try:
        padded = payload_b64 + "=" * (-len(payload_b64) % 4)
        payload = json.loads(base64.urlsafe_b64decode(padded.encode("ascii")).decode("utf-8"))
        if payload.get("tid") != str(transfer_id):
            return False
        if int(payload.get("tv", -1)) != token_version:
            return False
        if int(payload.get("exp", 0)) < int(time.time()):
            return False
        return True
    except Exception:
        return False


def create_user_session_token(
    *,
    user_id: uuid.UUID,
    email: str,
    expires_at_epoch: int,
    secret_key: str,
    device_id: uuid.UUID | None = None,
) -> str:
    """Mint an HMAC-SHA256 signed user session token (sess1.<payload>.<sig>)."""
    payload: dict[str, object] = {
        "uid": str(user_id),
        "email": email,
        "exp": expires_at_epoch,
        "jti": secrets.token_hex(8),
    }
    if device_id is not None:
        payload["did"] = str(device_id)
    payload_bytes = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
    payload_b64 = base64.urlsafe_b64encode(payload_bytes).decode("ascii").rstrip("=")
    sig = hmac.new(secret_key.encode("utf-8"), payload_b64.encode("ascii"), hashlib.sha256).digest()
    sig_b64 = base64.urlsafe_b64encode(sig).decode("ascii").rstrip("=")
    return f"sess1.{payload_b64}.{sig_b64}"


def verify_user_session_token(
    *,
    raw_token: str,
    secret_key: str,
) -> dict[str, object] | None:
    """Verify a sess1.<payload>.<sig> user token and return claims or None."""
    if not raw_token.startswith("sess1."):
        return None
    parts = raw_token.split(".")
    if len(parts) != 3:
        return None
    _, payload_b64, sig_b64 = parts
    expected_sig = hmac.new(
        secret_key.encode("utf-8"), payload_b64.encode("ascii"), hashlib.sha256
    ).digest()
    expected_sig_b64 = base64.urlsafe_b64encode(expected_sig).decode("ascii").rstrip("=")
    if not hmac.compare_digest(sig_b64, expected_sig_b64):
        return None
    try:
        padded = payload_b64 + "=" * (-len(payload_b64) % 4)
        payload = json.loads(base64.urlsafe_b64decode(padded.encode("ascii")).decode("utf-8"))
        if int(payload.get("exp", 0)) < int(time.time()):
            return None
        if not payload.get("uid") or not payload.get("email"):
            return None
        return payload
    except Exception:
        return None
