#!/usr/bin/env bash
# Expediteur des courriels du centre de controle (D-161). Cron sur le
# serveur (/etc/cron.d/sigtb-courriels), toutes les 2 minutes :
#   */2 * * * * root /opt/sigtb/outils/envoyer-courriels.sh >> /var/log/sigtb-courriels.log 2>&1
#
# Reserve les courriels en attente par public.courriels_a_envoyer (FOR UPDATE
# SKIP LOCKED, verrou de 10 min), les envoie par le SMTP configure pour
# GoTrue (SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS, SMTP_ADMIN_EMAIL,
# SMTP_SENDER_NAME du .env de la pile, lus sans jamais etre affiches ni
# journalises), puis rend compte ligne par ligne par public.marquer_courriel
# (envoye ; echec avec reprise differee ; abandon apres N essais). Le
# journal ne contient ni adresse, ni secret : identifiant de la ligne et
# code d'erreur seulement.
#
# Usage : envoyer-courriels.sh [--essai]
#   --essai  affiche les courriels en attente (sans reserver, sans envoyer,
#            sans rien ecrire en base).
# Variables : SIGTB_ENV (defaut /opt/sigtb/pile/.env), SIGTB_DB (defaut
# sigtb-db), SIGTB_COURRIELS_LOT (defaut 20).
set -euo pipefail

ESSAI=0
for arg in "$@"; do
  case "$arg" in
    --essai) ESSAI=1 ;;
    *) echo "Option inconnue : $arg" >&2; exit 2 ;;
  esac
done

export SIGTB_ENV="${SIGTB_ENV:-/opt/sigtb/pile/.env}"
export SIGTB_DB="${SIGTB_DB:-sigtb-db}"
export SIGTB_COURRIELS_LOT="${SIGTB_COURRIELS_LOT:-20}"
export SIGTB_ESSAI="$ESSAI"

# Une seule execution a la fois (cron toutes les 2 minutes).
if [ "$ESSAI" -eq 0 ]; then
  exec 9>/var/lock/sigtb-courriels.lock
  flock -n 9 || exit 0
fi

python3 -I - <<'PY'
import json, os, smtplib, ssl, subprocess, sys, time
from email.message import EmailMessage
from email.utils import formataddr, make_msgid

DB = os.environ['SIGTB_DB']
ESSAI = os.environ['SIGTB_ESSAI'] == '1'
LOT = max(1, min(int(os.environ['SIGTB_COURRIELS_LOT']), 100))
horodatage = lambda: time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())

def journal(texte):
    print(f'{horodatage()} {texte}', flush=True)

def psql(sql, variables=None):
    """Requete par l'entree standard (variables psql citees par :'nom'), jamais dans la ligne de commande."""
    cmd = ['docker', 'exec', '-i', DB, 'psql', '-U', 'supabase_admin', '-d', 'postgres', '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1']
    for k, v in (variables or {}).items():
        cmd += ['-v', f'{k}={v}']
    r = subprocess.run(cmd, input=sql, capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError('psql : ' + (r.stderr.strip().splitlines() or ['erreur'])[-1][:200])
    return r.stdout.strip()

def lire_env(chemin):
    """Seules les variables SMTP_* utiles ; le fichier n'est ni execute ni affiche."""
    utiles = {'SMTP_HOST', 'SMTP_PORT', 'SMTP_USER', 'SMTP_PASS', 'SMTP_ADMIN_EMAIL', 'SMTP_SENDER_NAME'}
    conf = {}
    with open(chemin, encoding='utf-8') as f:
        for ligne in f:
            ligne = ligne.strip()
            if not ligne or ligne.startswith('#') or '=' not in ligne:
                continue
            cle, valeur = ligne.split('=', 1)
            cle = cle.strip()
            if cle.startswith('export '):
                cle = cle[7:].strip()
            if cle in utiles:
                valeur = valeur.strip()
                if len(valeur) >= 2 and valeur[0] == valeur[-1] and valeur[0] in '"\'':
                    valeur = valeur[1:-1]
                conf[cle] = valeur
    return conf

if ESSAI:
    lignes = psql("""
      SELECT coalesce(json_agg(x ORDER BY x.cree_le), '[]') FROM (
        SELECT s.id, s.cree_le, s.statut, s.tentatives, s.sujet, s.corps, u.email AS destinataire
          FROM public.notifications_sortie s LEFT JOIN auth.users u ON u.id = s.user_id
         WHERE s.canal = 'courriel' AND s.statut IN ('en_attente', 'echec') AND s.verrouille_jusqua IS NULL
         ORDER BY s.cree_le LIMIT """ + str(LOT) + """) x;""")
    actif = psql("SELECT actif FROM public.canaux_notification WHERE canal = 'courriel';")
    conf = lire_env(os.environ['SIGTB_ENV']) if os.path.exists(os.environ['SIGTB_ENV']) else {}
    manquantes = [k for k in ('SMTP_HOST', 'SMTP_PORT', 'SMTP_ADMIN_EMAIL') if not conf.get(k)]
    print(f'Mode essai : rien n\'est reserve, envoye ni ecrit. Canal courriel actif : {actif}.')
    print('Configuration SMTP : ' + ('complete (valeurs non affichees)' if not manquantes else 'manquante : ' + ', '.join(manquantes)))
    for c in json.loads(lignes or '[]'):
        print('-' * 60)
        print(f"Ligne {c['id']} ({c['statut']}, {c['tentatives']} essai(s)) pour {c['destinataire'] or 'AUCUNE ADRESSE'}")
        print(f"Objet : {c['sujet']}")
        print(c['corps'])
    print('-' * 60)
    print(f"{len(json.loads(lignes or '[]'))} courriel(s) en attente affiche(s).")
    sys.exit(0)

conf = lire_env(os.environ['SIGTB_ENV'])
for k in ('SMTP_HOST', 'SMTP_PORT', 'SMTP_ADMIN_EMAIL'):
    if not conf.get(k):
        journal(f'configuration SMTP incomplete ({k} absent du .env) : aucun envoi')
        sys.exit(1)

pris = json.loads(psql(
    "SELECT coalesce(json_agg(c), '[]') FROM public.courriels_a_envoyer(:'lot'::integer) c;", {'lot': LOT}) or '[]')
if not pris:
    sys.exit(0)

def marquer(sortie, envoye, erreur=None):
    return psql("SELECT public.marquer_courriel(:'id'::uuid, :'ok'::boolean, nullif(:'err', ''));",
                {'id': sortie, 'ok': 'true' if envoye else 'false', 'err': (erreur or '')[:300]})

def erreur_sans_secret(e):
    # Classe et code SMTP seulement : le texte du serveur peut reprendre
    # l'identifiant ou l'adresse, il n'est jamais journalise.
    if isinstance(e, smtplib.SMTPResponseException):
        return f'{type(e).__name__} {e.smtp_code}'
    if isinstance(e, smtplib.SMTPRecipientsRefused):
        codes = sorted({str(v[0]) for v in e.recipients.values()})
        return f'SMTPRecipientsRefused {" ".join(codes)}'
    return type(e).__name__

port = int(conf['SMTP_PORT'])
expediteur = formataddr((conf.get('SMTP_SENDER_NAME') or 'SIGTB', conf['SMTP_ADMIN_EMAIL']))
envoyes = echecs = 0
serveur = None
try:
    contexte = ssl.create_default_context()
    if port == 465:
        serveur = smtplib.SMTP_SSL(conf['SMTP_HOST'], port, timeout=30, context=contexte)
    else:
        serveur = smtplib.SMTP(conf['SMTP_HOST'], port, timeout=30)
        serveur.ehlo()
        if serveur.has_extn('starttls'):
            serveur.starttls(context=contexte)
            serveur.ehlo()
    if conf.get('SMTP_USER'):
        serveur.login(conf['SMTP_USER'], conf.get('SMTP_PASS', ''))
except Exception as e:
    err = 'connexion SMTP : ' + erreur_sans_secret(e)
    journal(err)
    for c in pris:
        marquer(c['sortie_id'], False, err)
    sys.exit(1)

for c in pris:
    m = EmailMessage()
    m['From'] = expediteur
    m['To'] = c['destinataire']
    m['Subject'] = c['objet']
    m['Message-ID'] = make_msgid(domain=conf['SMTP_ADMIN_EMAIL'].split('@')[-1])
    m.set_content(c['texte'], charset='utf-8')
    try:
        serveur.send_message(m)
        statut = marquer(c['sortie_id'], True)
        envoyes += 1
        journal(f"{statut} {c['sortie_id']} (essai {c['tentative']})")
    except Exception as e:
        err = erreur_sans_secret(e)
        statut = marquer(c['sortie_id'], False, err)
        echecs += 1
        journal(f"{statut} {c['sortie_id']} (essai {c['tentative']}) : {err}")
try:
    serveur.quit()
except Exception:
    pass
journal(f'lot termine : {envoyes} envoye(s), {echecs} en echec')
PY
