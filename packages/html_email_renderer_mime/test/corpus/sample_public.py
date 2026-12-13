"""Build the pinned offline sample under build/reader-corpus/input once.

Uses the Python 3.13 standard library. The messages still contain original
links, embedded metadata and tracking tokens. Keep the output local.
"""

import bz2
import hashlib
import re
import tarfile
from email.parser import BytesParser
from email.utils import parseaddr
from pathlib import Path, PurePosixPath


BUILD = Path(__file__).resolve().parents[4] / "build"
SOURCE = BUILD / "corpus-public"
OUTPUT = BUILD / "reader-corpus" / "input"
ARCHIVE_SHA = "8f30d6f2390df3728b88dd4d166780172e83bd4b9bd5501d4c58a2e2db6e794e"
CAMPAIGNS_SHA = "3916b3089e391709cc972e22f73b0da2c4dd16da99b34fbf3e3213907636a9c2"
TRAVEL_SHA = "0dd07fe44bd8eaf71ff20d115bdf59ebde03643e5391acb4a3d8d2b80251fa6c"


def mime_only(raw: bytes) -> bytes:
    """Drop envelope and other top-level headers without re-encoding the body."""
    headers, body = re.split(rb"\r?\n\r?\n", raw, maxsplit=1)
    keep = (
        b"mime-version",
        b"content-type",
        b"content-transfer-encoding",
        b"content-id",
        b"content-location",
        b"content-base",
        b"content-disposition",
    )
    fields = [
        h for h in re.split(rb"\r?\n(?=[^ \t])", headers)
        if h.partition(b":")[0].lower() in keep
    ]
    return b"\r\n".join(fields) + b"\r\n\r\n" + body


def subscriptions() -> list[bytes]:
    archive = SOURCE / "mailbox.tar.bz2"
    with archive.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != ARCHIVE_SHA:
            raise SystemExit("Unexpected subscription archive checksum")

    # Open bzip2 separately for concatenated streams. Never extract member paths.
    largest = {}
    with bz2.open(archive) as stream, tarfile.open(
        fileobj=stream, mode="r|", bufsize=1024 * 1024
    ) as tar:
        for member in tar:
            if not member.isfile() or member.size > 256 * 1024:
                continue
            if not PurePosixPath(member.name).match("emails/mail/*/*.eml"):
                continue
            raw = tar.extractfile(member).read()
            message = BytesParser().parsebytes(raw)
            _, address = parseaddr(str(message["From"]), strict=False)
            domain = address.rpartition("@")[2].lower()
            if not domain or len(raw) <= len(largest.get(domain, b"")):
                continue
            if any(
                p.get_content_type() == "text/html"
                and p.get_content_disposition() != "attachment"
                for p in message.walk()
            ):
                largest[domain] = raw

    # Sample by sender domain with no random seed. Archive order breaks size ties.
    if len(largest) < 900:
        raise SystemExit("Fewer than 900 eligible sender domains")
    domains = sorted(largest, key=lambda d: hashlib.sha256(d.encode()).digest())
    return [mime_only(largest[d]) for d in domains[:900]]


def checked(messages: list[bytes], expected: str) -> list[bytes]:
    digest = hashlib.sha256()
    for message in messages:
        digest.update(hashlib.sha256(message).digest())
    if digest.hexdigest() != expected:
        raise SystemExit("Unexpected fixture checksum. Check revisions and line endings.")
    return messages


def main() -> None:
    if OUTPUT.exists():
        raise SystemExit("Output directory already exists. Keep existing input separate.")
    # Normalize Git checkout line endings for HTML, preserve EML bytes exactly.
    campaigns = []
    for folder in sorted((SOURCE / "five" / "emails").iterdir(), key=lambda p: p.name):
        if folder.is_dir():
            pages = sorted(folder.glob("*.html"), key=lambda p: p.name)
            bodies = (p.read_bytes().replace(b"\r\n", b"\n") for p in pages)
            campaigns.append(max(bodies, key=len))
    travel = sorted((SOURCE / "partiu").glob("*_anonymized.eml"), key=lambda p: p.name)
    fixtures = checked([p.read_bytes() for p in travel], TRAVEL_SHA)
    sample = {
        "campaigns": checked(campaigns, CAMPAIGNS_SHA),
        "travel": [mime_only(b) for b in fixtures],
        "subscriptions": subscriptions(),
    }
    OUTPUT.mkdir(parents=True)
    for category, messages in sample.items():
        folder = OUTPUT / category
        folder.mkdir()
        suffix = "html" if category == "campaigns" else "eml"
        for index, message in enumerate(messages, 1):
            (folder / f"{index:04}.{suffix}").write_bytes(message)
        print(category, len(messages))


if __name__ == "__main__":
    main()
