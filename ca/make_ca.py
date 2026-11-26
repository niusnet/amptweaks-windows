"""Creates the local CA (constrained to ampcode.com) without openssl, for Windows, where openssl usually isn't installed.

Same certificate as ca/ca.cnf describes. It runs inside mitmdump, whose Python always has `cryptography`, so it works
with both the winget (frozen) and pip installs of mitmproxy:

    mitmdump --set server=false --set termlog_verbosity=warn -s ca/make_ca.py   (with AMP_TWEAKS_CA_DIR set)

Writes key.pem, cert.pem, mitmproxy-ca.pem (key + cert, what mitmproxy signs with) and mitmproxy-ca-cert.pem into
AMP_TWEAKS_CA_DIR, then stops mitmdump. Never overwrites an existing CA.
"""

import datetime
import logging
import os
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID
from mitmproxy import ctx

log = logging.getLogger("amp-tweaks")


def make(ca_dir: Path) -> None:
    if (ca_dir / "mitmproxy-ca.pem").is_file():
        return
    ca_dir.mkdir(parents=True, exist_ok=True)
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    name = x509.Name([
        x509.NameAttribute(NameOID.COMMON_NAME, "Amp Tweaks Local CA (ampcode.com only)"),
        x509.NameAttribute(NameOID.ORGANIZATION_NAME, "amp-tweaks"),
    ])
    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(minutes=5))
        .not_valid_after(now + datetime.timedelta(days=825))
        .add_extension(x509.BasicConstraints(ca=True, path_length=0), critical=True)
        .add_extension(x509.KeyUsage(
            digital_signature=False, content_commitment=False, key_encipherment=False, data_encipherment=False,
            key_agreement=False, key_cert_sign=True, crl_sign=True, encipher_only=False, decipher_only=False,
        ), critical=True)
        .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
        # The constraint that makes this CA unable to sign for any other site.
        .add_extension(x509.NameConstraints(
            permitted_subtrees=[x509.DNSName("ampcode.com"), x509.DNSName(".ampcode.com")], excluded_subtrees=None,
        ), critical=True)
        .sign(key, hashes.SHA256())
    )
    key_pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption())
    cert_pem = cert.public_bytes(serialization.Encoding.PEM)
    (ca_dir / "key.pem").write_bytes(key_pem)
    (ca_dir / "cert.pem").write_bytes(cert_pem)
    (ca_dir / "mitmproxy-ca.pem").write_bytes(key_pem + cert_pem)
    (ca_dir / "mitmproxy-ca-cert.pem").write_bytes(cert_pem)
    log.warning("amp-tweaks: created CA in %s", ca_dir)


def running() -> None:
    try:
        make(Path(os.environ["AMP_TWEAKS_CA_DIR"]))
    finally:
        ctx.master.shutdown()
