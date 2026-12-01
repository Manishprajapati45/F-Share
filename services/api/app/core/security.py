import hashlib
import hmac
import secrets


def generate_secret_token(nbytes: int = 32) -> str:
    """Generate a high-entropy URL-safe random token using the OS CSPRNG."""
    return secrets.token_urlsafe(nbytes)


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
