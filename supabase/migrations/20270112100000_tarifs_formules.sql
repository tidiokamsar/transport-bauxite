/*
  # SIGTB ENTERPRISE — Grille tarifaire validée par le propriétaire (2026-11-29)

  Colonnes tarifaires du catalogue (additives) :
  - formules_editeur.prix_mensuel_usd : prix mensuel de base de la formule ;
  - formules_editeur.setup_usd : frais d'installation et de formation initiale ;
  - formules_editeur.limite_utilisateurs / limite_vehicules / limite_sites :
    limites incluses dans le formule (au-dela : options facturées a l'unite).
  Prix valident la grille du 2026-11-29 (proposition divisée par 2) :
  DEMO gratuit 30 jours, ESSENTIAL 225, PROFESSIONAL 450, ENTERPRISE 900,
  DEDICATED 1 750 (+ 2 500 de setup). Un changement de grille futur ne
  réécrit jamais ces valeurs pour un contrat signe : la licence portée par
  le client (payload signé) fait foi ; ces colonnes sont les prix de vente
  courants de l'editeur.
  Un reglage `iot_prix_capteur_usd` porte le prix de l'option IoT (4 USD).
*/

ALTER TABLE public.formules_editeur
  ADD COLUMN IF NOT EXISTS prix_mensuel_usd numeric(10, 2),
  ADD COLUMN IF NOT EXISTS setup_usd numeric(10, 2),
  ADD COLUMN IF NOT EXISTS limite_utilisateurs integer,
  ADD COLUMN IF NOT EXISTS limite_vehicules integer,
  ADD COLUMN IF NOT EXISTS limite_sites integer;

UPDATE public.formules_editeur SET
  prix_mensuel_usd = 0, setup_usd = 0,
  limite_utilisateurs = 3, limite_vehicules = 5, limite_sites = 1,
  note = 'Demonstration : 30 jours, non renouvelable, donnees d''exemple, sans support'
 WHERE code = 'DEMO';

UPDATE public.formules_editeur SET
  prix_mensuel_usd = 225, setup_usd = 250,
  limite_utilisateurs = 10, limite_vehicules = 10, limite_sites = 1
 WHERE code = 'ESSENTIAL';

UPDATE public.formules_editeur SET
  prix_mensuel_usd = 450, setup_usd = 250,
  limite_utilisateurs = 25, limite_vehicules = 40, limite_sites = 3
 WHERE code = 'PROFESSIONAL';

UPDATE public.formules_editeur SET
  prix_mensuel_usd = 900, setup_usd = 250,
  limite_utilisateurs = 60, limite_vehicules = 120, limite_sites = 10
 WHERE code = 'ENTERPRISE';

UPDATE public.formules_editeur SET
  prix_mensuel_usd = 1750, setup_usd = 2500,
  limite_utilisateurs = NULL, limite_vehicules = NULL, limite_sites = NULL,
  note = 'Enterprise sur infrastructure dediee, sauvegardes hors site incluses'
 WHERE code = 'DEDICATED';

INSERT INTO public.settings (key, value, category, description)
VALUES ('iot_prix_capteur_usd', '{"value": "4"}'::jsonb, 'commercial',
        'Prix mensuel par capteur IoT reel (formules ENTERPRISE et DEDICATED)')
ON CONFLICT (key) DO NOTHING;
