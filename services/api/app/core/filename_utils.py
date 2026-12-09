import re

_CONTROL_CHARS_RE = re.compile(r"[\x00-\x1F\x7F]")
_SAFE_HEADER_CHARS_RE = re.compile(r"[^A-Za-z0-9._ -]")
_SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
_MIME_RE = re.compile(r"^[A-Za-z0-9!#$&^_.+-]{1,64}/[A-Za-z0-9!#$&^_.+-]{1,128}$")

RISKY_EXTENSIONS = frozenset(
    {
        "exe",
        "bat",
        "cmd",
        "sh",
        "bash",
        "zsh",
        "ps1",
        "msi",
        "dmg",
        "pkg",
        "app",
        "apk",
        "vbs",
        "jar",
        "scr",
        "com",
    }
)


def sanitize_filename(raw_name: str) -> str:
    """Strip path traversal components and control characters from untrusted filenames."""
    normalized = raw_name.replace("\\", "/")
    base = normalized.split("/")[-1]
    cleaned = _CONTROL_CHARS_RE.sub("", base).strip()
    if not cleaned or cleaned in {".", ".."}:
        return "unnamed_file"
    return cleaned[:255]


def sanitize_relative_path(raw_path: str | None) -> str | None:
    """Validate and normalize a safe relative POSIX folder path, or raise ValueError."""
    if raw_path is None:
        return None
    if "\x00" in raw_path:
        raise ValueError("Relative path must not contain null bytes.")
    normalized = _CONTROL_CHARS_RE.sub("", raw_path.replace("\\", "/")).strip()
    if not normalized:
        return None
    if normalized.startswith("/") or re.match(r"^[A-Za-z]:", normalized):
        raise ValueError("Relative path must not be absolute or include a drive prefix.")
    parts = [part.strip() for part in normalized.split("/") if part.strip()]
    if not parts:
        return None
    if any(part in {".", ".."} for part in parts):
        raise ValueError("Relative path must not contain directory traversal segments.")
    joined = "/".join(parts)
    if len(joined) > 512:
        raise ValueError("Relative path exceeds 512 characters.")
    return joined


def safe_content_disposition_filename(filename: str) -> str:
    """Produce a header-safe ASCII filename for Content-Disposition attachment headers."""
    cleaned = sanitize_filename(filename)
    ascii_safe = _SAFE_HEADER_CHARS_RE.sub("_", cleaned).strip(" .")
    return ascii_safe or "download"


def is_risky_filename(filename: str) -> bool:
    """Flag executable or installer extensions for client warning badges."""
    if "." not in filename:
        return False
    ext = filename.rsplit(".", 1)[-1].lower().strip()
    return ext in RISKY_EXTENSIONS


def is_valid_sha256_hex(digest: str | None) -> bool:
    """Return True when digest is a valid lowercase 64-char SHA-256 hex string."""
    if digest is None:
        return False
    return bool(_SHA256_RE.match(digest.lower().strip()))


def is_valid_mime_type(mime_type: str) -> bool:
    """Validate strict type/subtype MIME token structure without trusting it for execution."""
    return bool(_MIME_RE.match(mime_type.strip()))
