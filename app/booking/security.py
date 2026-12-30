"""Secret keys and codes. Only their hashes are stored."""

import hashlib
import hmac
import secrets


def new_secret() -> str:
    # 256 random bits. Nobody can guess that, so a plain fast hash is enough.
    return secrets.token_urlsafe(32)


def hash_secret(secret: str) -> bytes:
    return hashlib.sha256(secret.encode()).digest()


def matches(secret: str, stored_hash: bytes) -> bool:
    return hmac.compare_digest(hash_secret(secret), stored_hash)
