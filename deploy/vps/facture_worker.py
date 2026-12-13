"""Traitement ponctuel des factures en attente. Aucun renvoi automatique."""
from functools import partial
from http.client import HTTPSConnection
import json
import os
import re
import sys
from urllib.parse import urlsplit
from uuid import UUID

from facture_smtp import send, smtp_connection


class Backend:
    def __init__(self, url, key):
        origin = urlsplit(url)
        if (origin.scheme != "https" or not origin.hostname or origin.username is not None
                or origin.path not in ("", "/") or origin.query or origin.fragment or not key):
            raise ValueError("Configuration serveur invalide")
        self.origin = origin
        self.key = key

    def request(self, path, payload=None, limit=65536):
        # HTTPSConnection ne suit aucune redirection avec la clé privilégiée.
        conn = HTTPSConnection(self.origin.hostname, self.origin.port, timeout=30)
        try:
            headers = {"apikey": self.key, "Authorization": "Bearer " + self.key}
            if payload is None:
                conn.request("GET", path, headers=headers)
            else:
                headers["Content-Type"] = "application/json"
                conn.request("POST", path, json.dumps(payload), headers)
            response = conn.getresponse()
            if response.status not in (200, 204):
                raise RuntimeError("Réponse serveur refusée")
            data = response.read(limit + 1)
            if len(data) > limit:
                raise ValueError("Taille excessive")
            return data
        finally:
            conn.close()


def approved_recipients(pairs):
    approved = {}
    for key, address in pairs:
        if (str(UUID(key)) != key or key in approved
                or not isinstance(address, str) or not address):
            raise ValueError("Liste des destinataires invalide")
        approved[key] = address
    return approved


def process(api, row, sender, connect, approved):
    tid = str(UUID(row["id"]))
    rpc = "/rest/v1/rpc/"
    claim = json.loads(api.request(rpc + "reserver_transmission_facture", {"p_id": tid}))
    if claim is None:
        return False
    token = str(UUID(claim))
    result = dict(p_id=tid, p_tentative=token, p_statut="failed",
                  p_preuve="Archive inaccessible ou invalide", p_reprise_autorisee=False)
    recipient = approved.get(row["facture_id"])
    if not recipient or recipient != row["destinataire"]:
        result.update(p_preuve="Destinataire non approuvé", p_reprise_autorisee=True)
        api.request(rpc + "constater_transmission_facture", result)
        return False
    try:
        path = row["chemin"]
        doc = UUID(row["document_id"])
        match = re.fullmatch(rf"document/{doc}/original-([0-9a-f-]{{36}})[.]pdf", path)
        if not match or str(UUID(match[1])) != match[1]:
            raise ValueError("Chemin invalide")
        pdf = api.request("/storage/v1/object/authenticated/pieces/" + path,
                          limit=10 * 1024 * 1024)
    except Exception:
        pass  # Le constat conserve une preuve générique sans données privées.
    else:
        try:
            receipt = send(connect, sender=sender, recipient=recipient,
                           transmission_id=tid, pdf=pdf, expected_sha256=row["sha256"])
        except ValueError:
            result["p_preuve"] = "Validation refusée ou résultat indéterminé"
        else:
            result.update(p_statut="sent" if receipt.state == "envoyee" else "failed",
                          p_preuve=f"SMTP {receipt.code} Message-ID {receipt.message_id}",
                          p_reprise_autorisee=receipt.retry_safe)
    api.request(rpc + "constater_transmission_facture", result)
    return result["p_statut"] == "sent"


def main(env):
    if env.get("FACTURE_SMTP_ENABLED") != "1":
        return 0
    approved = json.loads(env["FACTURE_SMTP_RECIPIENTS"], object_pairs_hook=approved_recipients)
    if not isinstance(approved, dict) or not approved:
        raise ValueError("Liste des destinataires nécessaire")
    api = Backend(env["SUPABASE_URL"], env["SUPABASE_SERVICE_ROLE_KEY"])
    host, port = env["SMTP_HOST"], int(env["SMTP_PORT"])
    user, password, sender = env["SMTP_USER"], env["SMTP_PASS"], env["SMTP_ADMIN_EMAIL"]
    if not all((host, user, password, sender)) or not 1 <= port <= 65535:
        raise ValueError("Configuration SMTP incomplète")
    connect = partial(smtp_connection, host, port, user, password)
    rows = json.loads(api.request("/rest/v1/transmissions_facture?canal=eq.email&statut=eq.queued"
                                  "&tentative=is.null&select=id,facture_id,document_id,chemin,sha256,destinataire"
                                  "&order=cree_le.asc,id.asc&limit=10"))
    errors = 0
    for row in rows:
        try:
            if process(api, row, sender, connect, approved):
                continue
        except Exception:
            pass  # Une tentative sans constat reste réservée pour rapprochement manuel.
        errors += 1
        print(f"Vérifier la transmission {UUID(row['id'])}", file=sys.stderr)
    return int(errors > 0)


if __name__ == "__main__":
    try:
        sys.exit(main(os.environ))
    except Exception:
        sys.exit("Traitement interrompu. Vérifier la configuration et les réservations.")

