"""Vérifie la configuration SMTP. --probe active TLS, AUTH et NOOP sans envoi."""
import argparse
import os
import sys

from facture_smtp import smtp_config, smtp_connection


def check(env, probe=False):
    try:
        host, port, user, password, _ = smtp_config(env)
    except ValueError as exc:
        return 2, str(exc)  # Les erreurs de configuration ne contiennent que des noms.
    if not probe:
        return 0, "Configuration SMTP présente et valide syntaxiquement. Connexion non testée."
    try:
        client = smtp_connection(host, port, user, password)
        try:
            code, _ = client.noop()
        finally:
            client.close()
        if code != 250:
            return 1, "Relais SMTP indisponible."
    except Exception:
        return 1, "Échec du contrôle de disponibilité TLS, AUTH ou NOOP."
    return 0, "TLS, AUTH et NOOP acceptés. Aucun message envoyé."


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--probe", action="store_true")
    code, message = check(os.environ, parser.parse_args().probe)
    print(message)
    sys.exit(code)

