#!/usr/bin/env bash
# Mots de passe des comptes de recette (pile sigtb-recette uniquement).
set -euo pipefail
ENV=/opt/sigtb-recette/pile/.env
API=http://127.0.0.1:8300
CLE=$(grep '^SERVICE_ROLE_KEY=' "$ENV" | cut -d= -f2-)
ANON=$(grep '^ANON_KEY=' "$ENV" | cut -d= -f2-)
SORTIE=/opt/sigtb-recette/comptes-recette.txt
umask 077
docker exec -i sigtb-recette-db psql -U supabase_admin -d postgres -X -q -v ON_ERROR_STOP=1 -c "
UPDATE auth.users SET aud='authenticated', role='authenticated',
  instance_id='00000000-0000-0000-0000-000000000000', email_confirmed_at=coalesce(email_confirmed_at, now()),
  raw_app_meta_data=coalesce(raw_app_meta_data,'{\"provider\":\"email\",\"providers\":[\"email\"]}'::jsonb),
  raw_user_meta_data=coalesce(raw_user_meta_data,'{}'::jsonb)
 WHERE email LIKE '%.j1test@exemple.invalid';"
echo "Comptes de la RECETTE SIGTB (https://${SIGTB_RECETTE_DOMAINE:-<domaine-recette>}) - jamais valables en production" > $SORTIE
docker exec sigtb-recette-db psql -U supabase_admin -d postgres -X -tA -F' ' -c "
 SELECT u.id, u.email, p.role FROM auth.users u JOIN public.profiles p ON p.id=u.id WHERE u.email LIKE '%.j1test@exemple.invalid' ORDER BY u.email" |
while read -r id email role; do
  mdp="Recette-$(openssl rand -hex 5)"
  rep=$(MDP="$mdp" python3 -c 'import json,os;print(json.dumps({"password":os.environ["MDP"],"email_confirm":True}))' |
    curl -sS -X PUT "$API/auth/v1/admin/users/$id" -H "apikey: $CLE" -H "Authorization: Bearer $CLE" -H "Content-Type: application/json" --data-binary @-)
  ok=$(MDP="$mdp" EMAIL="$email" python3 -c 'import json,os;print(json.dumps({"email":os.environ["EMAIL"],"password":os.environ["MDP"]}))' |
    curl -s -o /dev/null -w '%{http_code}' -X POST "$API/auth/v1/token?grant_type=password" -H "apikey: $ANON" -H "Content-Type: application/json" --data-binary @-)
  printf '%-18s %-36s %s   (connexion: %s)\n' "$role" "$email" "$mdp" "$ok" >> $SORTIE
  echo "$role $email connexion=$ok"
done
