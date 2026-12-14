"""Transport des PDF de factures. L'appelant persiste la tentative avant send()."""
from contextlib import suppress
from dataclasses import dataclass
from email.message import EmailMessage
from email.policy import SMTP
from hashlib import sha256
from uuid import UUID
import re
import smtplib
import ssl


@dataclass(frozen=True)
class Receipt:
    state: str
    message_id: str
    code: int
    retry_safe: bool


def validate_addresses(*addresses):
    atom = r"[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+"
    label = r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"
    for address in addresses:
        if (len(address) > 254 or len(address.partition("@")[0]) > 64
                or not re.fullmatch(rf"{atom}(?:[.]{atom})*@{label}(?:[.]{label})+", address)):
            raise ValueError("Adresse SMTP invalide")


def smtp_config(env):
    fields = ("SMTP_HOST", "SMTP_PORT", "SMTP_USER", "SMTP_PASS", "SMTP_ADMIN_EMAIL")
    missing = [key for key in fields if not env.get(key, "").strip()]
    if missing:
        raise ValueError("Variables manquantes " + ", ".join(missing))
    host, raw_port, user, password, sender = (env[key] for key in fields)
    if (not raw_port.isascii() or not raw_port.isdigit() or len(raw_port) > 5
            or not 1 <= int(raw_port) <= 65535
            or not re.fullmatch(r"[A-Za-z0-9.-]+", host)
            or any(ord(c) < 32 or ord(c) == 127 for c in user + password)):
        raise ValueError("Configuration SMTP invalide")
    validate_addresses(sender)
    return host, int(raw_port), user, password, sender


def send(connect, *, sender, recipient, transmission_id, pdf, expected_sha256):
    """Soumet une enveloppe unique. Aucun renvoi automatique après DATA ambigu."""
    validate_addresses(sender, recipient)
    if (not isinstance(pdf, bytes) or not pdf.startswith(b"%PDF-")
            or sha256(pdf).hexdigest() != expected_sha256):
        raise ValueError("PDF différent du document archivé")
    message_id = f"<{UUID(str(transmission_id))}@{sender.rsplit('@', 1)[1]}>"
    message = EmailMessage(policy=SMTP)
    message["From"], message["To"] = sender, recipient
    message["Subject"], message["Message-ID"] = "Votre facture", message_id
    message.set_content("Veuillez trouver votre facture en pièce jointe.", cte="quoted-printable")
    message.add_attachment(pdf, maintype="application", subtype="pdf", filename="facture.pdf")
    content = message.as_bytes()
    submitting = False
    client = None
    try:
        client = connect()
        for command, arg in ((client.mail, sender), (client.rcpt, recipient)):
            code, _ = command(arg)
            if not 200 <= code < 300:
                return Receipt("echec", message_id, code, 400 <= code < 500)
        submitting = True
        code, _ = client.data(content)
        if code == 250:
            return Receipt("envoyee", message_id, code, False)
        return Receipt("echec", message_id, code, 400 <= code < 500)
    except smtplib.SMTPResponseException as exc:
        return Receipt("echec", message_id, exc.smtp_code, 400 <= exc.smtp_code < 500)
    except (OSError, smtplib.SMTPException):
        return Receipt("echec", message_id, 0, not submitting)
    finally:
        if client is not None:
            with suppress(OSError):
                client.close()


def smtp_connection(host, port, username, password):
    """Ouvre une session chiffrée et authentifiée via la configuration du déploiement."""
    if not host or not username or not password or not isinstance(port, int) or not 1 <= port <= 65535:
        raise ValueError("Configuration SMTP incomplete")
    context = ssl.create_default_context()
    client = (smtplib.SMTP_SSL(host, port, timeout=30, context=context)
              if port == 465 else smtplib.SMTP(host, port, timeout=30))
    try:
        if port != 465:
            client.starttls(context=context)
        client.login(username, password)
        return client
    except Exception:
        client.close()
        raise
