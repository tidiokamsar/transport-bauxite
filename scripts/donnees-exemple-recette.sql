/*
  Jeu d'EXEMPLE realiste J1/J2 (ordre du proprietaire du 2026-11-24).
  Cible : instance de recette (sigtb-recette-db) ; production seulement par
  scripts/charger-exemple.sh avec CIBLE=production et CONFIRMER_PRODUCTION=oui.

  Contexte fictif : KOGON MINING SARL transporte la bauxite de la mine de
  Sangaredi (plateaux DEMO-P1 et DEMO-P2) au stock CBG DEMO-N'Dangara, pour
  le client CBG ; 12 camions semi-remorques (tracteur + remorque), 2
  chargeuses CAT 980 et 1 pelle loues a Neemba ; 14 chauffeurs.
  Deux semaines : semaine A (J-14 a J-8) reconciliee, facturee, signee,
  emise, avoir, encaissement partiel, facture Neemba controlee avec ecart ;
  semaine B (J-7 a J-1) en cours (reconciliation ouverte).

  Etiquetage et purge (D-074, D-084) : meme mecanique que
  deploy/vps/demo/charger.sql. Toute ligne creee est re-identifiee
  `dec0de00-` a la fin, tout numero genere recoit le prefixe `DEMO-S-` (S : jeu Sangaredi, distinct des numeros `DEMO-` de charger.sql), les
  sequences de numerotation sont remises a leur valeur d'avant, les acteurs
  sont des comptes sans mot de passe et bannis. Le chargement s'annule si une
  ligne preexistante est modifiee. Purge : deploy/vps/demo/demo.sh apercu
  puis purger (production) ; purger.sql dans sigtb-recette-db (recette).

  Idempotent : si le jeu est deja present (site DEMO-P1), rien n'est fait.
  Anomalies volontaires : J-12, camion 4, ticket CBG inferieur de 1,4 t au
  net de depart (facturable sur decision motivee, avoir emis) ; J-11, camion
  8, ticket CBG non remis (voyage arrete au dechargement, ligne exclue) ;
  J-9, camion 2, releves km oublies (distance de reference retenue avec
  motif) ; chargeuse DEMO-RC-CHG1 facturee 3 h de plus que pointe.
*/
\set ON_ERROR_STOP on
SET LOCAL client_min_messages = warning;
\o /dev/null

CREATE FUNCTION pg_temp.demo_id(famille int, numero int) RETURNS uuid
LANGUAGE sql IMMUTABLE AS $$
  SELECT ('dec0de00-' || lpad(to_hex(famille), 4, '0') || '-4000-8000-' || lpad(to_hex(numero), 12, '0'))::uuid;
$$;
-- Familles propres a ce jeu (0x101 a 0x10c) : aucun recouvrement avec charger.sql (1 a 14).
CREATE FUNCTION pg_temp.a(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.demo_id(257, n) $$;  -- acteurs
CREATE FUNCTION pg_temp.s(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.demo_id(258, n) $$;  -- sites
CREATE FUNCTION pg_temp.e(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.demo_id(259, n) $$;  -- engins
CREATE FUNCTION pg_temp.c(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.demo_id(260, n) $$;  -- chauffeurs
CREATE FUNCTION pg_temp.sh(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT pg_temp.demo_id(261, n) $$; -- shifts

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = current_user AND rolsuper) THEN
    RAISE EXCEPTION 'Chargement reserve a supabase_admin (scripts/charger-exemple.sh)';
  END IF;
END $$;
SELECT EXISTS (SELECT 1 FROM public.sites WHERE id = pg_temp.s(1)) AS deja_charge \gset
\if :deja_charge
  \o
  \echo 'Jeu d''exemple Sangaredi deja present : rien a faire (purger d''abord pour recharger).'
  \q
\endif

CREATE FUNCTION pg_temp.agir(p_id uuid) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
CREATE FUNCTION pg_temp.j(n int, h text) RETURNS timestamptz
LANGUAGE sql STABLE AS $$ SELECT ((current_date - n)::text || ' ' || h || '+00')::timestamptz; $$;
CREATE TEMP TABLE demo_val (cle text PRIMARY KEY, id uuid);
CREATE FUNCTION pg_temp.v(p text) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM demo_val WHERE cle = p; $$;
CREATE FUNCTION pg_temp.garder(p text, p_id uuid) RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO demo_val VALUES (p, p_id) ON CONFLICT (cle) DO UPDATE SET id = EXCLUDED.id RETURNING id;
$$;

-- 0. Photographie de l'existant (controle final et renommage), comme charger.sql.
CREATE TEMP TABLE demo_avant (t regclass, id text, h text);
CREATE TEMP TABLE demo_sequences (s regclass, valeur bigint, appelee boolean);
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT c.oid::regclass AS t,
                  EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'id' AND NOT a.attisdropped) AS a_id
             FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') LOOP
    EXECUTE format('INSERT INTO demo_avant SELECT %L::regclass, %s, md5(x::text) FROM %s x',
                   r.t, CASE WHEN r.a_id THEN 'x.id::text' ELSE 'NULL' END, r.t);
  END LOOP;
  FOR r IN SELECT c.oid::regclass AS s FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'S' LOOP
    EXECUTE format('INSERT INTO demo_sequences SELECT %L::regclass, last_value, is_called FROM %s', r.s, r.s);
  END LOOP;
END $$;
CREATE INDEX ON demo_avant (t, id);
CREATE INDEX ON demo_avant (t, h);

-- 1. Acteurs d'exemple : sans mot de passe, adresse .invalid, bannis.
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
SELECT '00000000-0000-0000-0000-000000000000', pg_temp.a(n), 'authenticated', 'authenticated',
       'exemple-sgd-' || n || '@sigtb-demo.invalid', NULL,
       '{"provider":"email","providers":["email"],"demonstration":true}', '{}', now(), now()
  FROM generate_series(1, 6) n;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'auth.users'::regclass AND attname = 'banned_until' AND NOT attisdropped) THEN
    UPDATE auth.users SET banned_until = '2999-12-31 00:00+00' WHERE id::text LIKE 'dec0de00-0101-%';
  END IF;
END $$;

-- 2. Referentiels.
INSERT INTO public.organisations (id, raison_sociale, statut, note) VALUES
  (pg_temp.demo_id(265, 1), 'KOGON MINING SARL - exploitation de Sangaredi (exemple)', 'active', 'Organisation du jeu d''exemple (purgeable)');
INSERT INTO public.sites (id, name, type, is_active, city, country, organisation_id, capacity, notes, latitude, longitude) VALUES
  (pg_temp.s(1), 'Sangaredi - plateau DEMO-P1 (exemple)', 'mine', true, 'Sangaredi', 'Guinee', pg_temp.demo_id(265, 1), NULL,
   'Zone de chargement fictive, front de taille nord ; pont-bascule de depart DEMO-PB-P1', 11.095, -13.815),
  (pg_temp.s(2), 'Sangaredi - plateau DEMO-P2 (exemple)', 'mine', true, 'Sangaredi', 'Guinee', pg_temp.demo_id(265, 1), NULL,
   'Zone de chargement fictive, front de taille sud', 11.062, -13.790),
  (pg_temp.s(3), 'Stock CBG DEMO-N''Dangara (exemple)', 'depot', true, 'Sangaredi', 'Guinee', pg_temp.demo_id(265, 1), 500000,
   'Point de livraison CBG fictif : pont-bascule CBG DEMO-PB-ND, ticket de pesee a l''arrivee', 11.080, -13.700);

INSERT INTO public.profiles (id, role, full_name, status, site_id, email, department) VALUES
  (pg_temp.a(1), 'admin', 'Aissatou Camara (exemple, administratrice)', 'active', NULL, 'exemple-sgd-1@sigtb-demo.invalid', 'Direction'),
  (pg_temp.a(2), 'director', 'Mamadou Diallo (exemple, directeur general)', 'active', NULL, 'exemple-sgd-2@sigtb-demo.invalid', 'Direction'),
  (pg_temp.a(3), 'contract_manager', 'Fatoumata Bah (exemple, contrats et facturation)', 'active', NULL, 'exemple-sgd-3@sigtb-demo.invalid', 'Finance'),
  (pg_temp.a(4), 'operations_manager', 'Ibrahima Barry (exemple, chef d''exploitation)', 'active', NULL, 'exemple-sgd-4@sigtb-demo.invalid', 'Exploitation'),
  (pg_temp.a(5), 'fleet_manager', 'Ousmane Soumah (exemple, chef de parc)', 'active', NULL, 'exemple-sgd-5@sigtb-demo.invalid', 'Flotte'),
  (pg_temp.a(6), 'logistician', 'Kadiatou Keita (exemple, magasin et carburant)', 'active', NULL, 'exemple-sgd-6@sigtb-demo.invalid', 'Logistique');

INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order, color, is_active) VALUES
  (pg_temp.sh(1), 'exemple_sgd_jour', 'Jour 06h-18h (exemple)', '06:00', '18:00', 9911, '#f59e0b', true),
  (pg_temp.sh(2), 'exemple_sgd_nuit', 'Nuit 18h-06h (exemple)', '18:00', '06:00', 9912, '#6366f1', true);

-- Contrats : CBG client (USD, a la tonne recue, 30 j) ; Neemba loueur (GNF,
-- tarif par engin, D-033 : camions au km en charge, chargeuses et pelle a l'heure).
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, date_fin, statut,
                             delai_paiement_jours, description, preavis_jours, renouvellement) VALUES
  (pg_temp.demo_id(262, 1), 'DEMO-CBG-2026-01', 'Transport de bauxite Sangaredi - stock N''Dangara (exemple)', 'client', 'CBG (exemple)', 'USD',
   date_trunc('year', current_date)::date, (date_trunc('year', current_date) + interval '1 year - 1 day')::date, 'actif',
   30, 'Contrat fictif : 4,80 USD HT par tonne nette recue au stock (ticket CBG)', 90, 'expres'),
  (pg_temp.demo_id(262, 2), 'DEMO-NEEMBA-2026-01', 'Location de 12 camions, 2 chargeuses et 1 pelle (exemple)', 'location', 'Neemba (exemple)', 'GNF',
   date_trunc('year', current_date)::date, (date_trunc('year', current_date) + interval '1 year - 1 day')::date, 'actif',
   45, 'Contrat fictif : camions au km parcouru en charge, chargeuses et pelle a l''heure pointee', 60, 'tacite');
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet, date_signature, resume) VALUES
  (pg_temp.demo_id(263, 1), pg_temp.demo_id(262, 1), 0, 'Contrat initial (exemple)', date_trunc('year', current_date)::date,
   date_trunc('year', current_date)::date, 'Tarif unique a la tonne recue'),
  (pg_temp.demo_id(263, 2), pg_temp.demo_id(262, 2), 0, 'Contrat initial (exemple)', date_trunc('year', current_date)::date,
   date_trunc('year', current_date)::date, 'Tarifs par engin');

-- Flotte louee : camions 1-12 (tracteurs DEMO-RC-01xx), remorques 21-32
-- (DEMO-RM-01xx), chargeuses 41-42, pelle 43.
INSERT INTO public.vehicles (id, registration, brand_model, year, capacity_tonnes, vehicle_type, current_km, status, site_id,
                             propriete, proprietaire, exploitant, contrat_id, insurance_expiry, technical_inspection_expiry)
SELECT pg_temp.e(t), 'DEMO-RC-' || to_char(100 + t, 'FM0000'),
       CASE WHEN t <= 6 THEN 'Mercedes Actros 3341 tracteur (exemple)' ELSE 'Renault Kerax 440 tracteur (exemple)' END,
       CASE WHEN t <= 6 THEN 2022 ELSE 2021 END, 40, 'tipper', 60000 + t * 7311, 'active'::public.vehicle_status, pg_temp.s(1),
       'loue', 'Neemba (exemple)', 'KOGON MINING SARL (exemple)', pg_temp.demo_id(262, 2), current_date + 150 + t * 10, current_date + 60 + t * 9
  FROM generate_series(1, 12) t
UNION ALL
SELECT pg_temp.e(20 + t), 'DEMO-RM-' || to_char(100 + t, 'FM0000'), 'Remorque benne 3 essieux 40 t (exemple)', 2021, 40, 'flatbed', NULL, 'active',
       pg_temp.s(1), 'loue', 'Neemba (exemple)', 'KOGON MINING SARL (exemple)', pg_temp.demo_id(262, 2), current_date + 200, current_date + 120
  FROM generate_series(1, 12) t
UNION ALL
SELECT pg_temp.e(40 + x.n), x.imm, x.modele, 2020, x.cap, x.typ, NULL, 'active', pg_temp.s(x.site), 'loue', 'Neemba (exemple)',
       'KOGON MINING SARL (exemple)', pg_temp.demo_id(262, 2), current_date + 180, current_date + 180
  FROM (VALUES (1, 'DEMO-RC-CHG1', 'Caterpillar 980 chargeuse (exemple)', 9, 'loader', 1),
               (2, 'DEMO-RC-CHG2', 'Caterpillar 980 chargeuse (exemple)', 9, 'loader', 2),
               (3, 'DEMO-RC-PEL1', 'Caterpillar 336 pelle hydraulique (exemple)', 3, 'excavator', 1)) x(n, imm, modele, cap, typ, site);

INSERT INTO public.contrat_tarifs (id, version_id, libelle, unite, prix, categorie_materiel, ordre, engin, km_retour_vide_facturable, conditions)
SELECT pg_temp.demo_id(264, 1), pg_temp.demo_id(263, 1), 'Transport de bauxite plateau - stock N''Dangara (exemple)', 'tonne', 4.80, NULL, 1, NULL, NULL,
       'Tonnage net du ticket de pesee CBG'
UNION ALL
SELECT pg_temp.demo_id(264, 10 + t), pg_temp.demo_id(263, 2), 'Camion DEMO-RC-' || to_char(100 + t, 'FM0000') || ' au km en charge (exemple)',
       'km', 9500, NULL, t, pg_temp.e(t), false, NULL
  FROM generate_series(1, 12) t
UNION ALL
SELECT pg_temp.demo_id(264, 40 + x.n), pg_temp.demo_id(263, 2), x.lib, 'heure', x.prix, x.cat, 20 + x.n, pg_temp.e(40 + x.n), NULL, NULL
  FROM (VALUES (1, 'Chargeuse DEMO-RC-CHG1 a l''heure (exemple)', 1350000, 'Chargeuse'),
               (2, 'Chargeuse DEMO-RC-CHG2 a l''heure (exemple)', 1350000, 'Chargeuse'),
               (3, 'Pelle DEMO-RC-PEL1 a l''heure (exemple)', 1650000, 'Pelle')) x(n, lib, prix, cat);

INSERT INTO public.drivers (id, name, phone, license_number, license_category, license_expiry, hire_date, contract_type, status, site_id, employee_id, notes)
SELECT pg_temp.c(n), x.nom || ' (exemple)', '+224 620 00 01 ' || lpad(n::text, 2, '0'), 'DEMO-PC-' || to_char(100 + n, 'FM0000'), 'C+E',
       current_date + CASE n WHEN 7 THEN 45 WHEN 12 THEN 80 ELSE 300 + n * 40 END, current_date - 400 - n * 30,
       CASE WHEN n <= 10 THEN 'CDI' ELSE 'CDD' END, 'active', pg_temp.s(1), 'DEMO-M' || to_char(100 + n, 'FM000'),
       'Chauffeur fictif (exemple)' || CASE n WHEN 7 THEN ', permis a renouveler sous 45 jours' WHEN 12 THEN ', permis a renouveler sous 80 jours' ELSE '' END
  FROM (VALUES (1, 'Abdoulaye Diallo'), (2, 'Thierno Bah'), (3, 'Sekou Camara'), (4, 'Lansana Sylla'), (5, 'Mohamed Soumah'),
               (6, 'Ibrahima Sow'), (7, 'Amadou Barry'), (8, 'Ousmane Keita'), (9, 'Boubacar Balde'), (10, 'Alhassane Conte'),
               (11, 'Mamady Kaba'), (12, 'Fode Cisse'), (13, 'Aboubacar Fofana'), (14, 'Souleymane Bangoura')) x(n, nom);
INSERT INTO public.habilitations_chauffeur (id, driver_id, type, libelle, numero, delivre_le, expire_le, document_ref)
SELECT pg_temp.demo_id(266, row_number() OVER ()::int), d.id, t.type,
       CASE t.type WHEN 'visite_medicale' THEN 'Visite medicale d''aptitude' WHEN 'formation_securite' THEN 'Formation securite mine'
                   WHEN 'habilitation_engin' THEN 'Habilitation conduite semi-remorque' WHEN 'acces_site' THEN 'Badge d''acces Sangaredi' ELSE 'Habilitation' END,
       'DEMO-HAB-S' || row_number() OVER (), current_date - 120, current_date + 245, NULL
  FROM public.drivers d
 CROSS JOIN (SELECT type FROM public.habilitations_requises
             UNION SELECT 'visite_medicale' WHERE NOT EXISTS (SELECT 1 FROM public.habilitations_requises)) t
 WHERE d.id::text LIKE 'dec0de00-0104-%';

-- 2.1 Distances de reference (chargee de contrats) ; chaque distance de
--     voyage est ensuite validee par elle, autre personne que l'auteur des releves.
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.definir_distance_reference(jsonb_build_object('site_depart_id', pg_temp.s(1), 'site_arrivee_id', pg_temp.s(3),
  'distance_km', 22, 'source', 'Releve de piste au compteur, aller-retour mesure (exemple)'));
SELECT public.definir_distance_reference(jsonb_build_object('site_depart_id', pg_temp.s(2), 'site_arrivee_id', pg_temp.s(3),
  'distance_km', 26, 'source', 'Releve de piste au compteur, aller-retour mesure (exemple)'));

-- 2.2 Tares de reference : tracteur + remorque, proposees par le chef de parc,
--     validees par l'administratrice (separation des taches, D-191). Pesees a
--     vide fictives a J-20 : horodatages ramenes a J-20 pour que les voyages
--     de la periode figent la tare (tare_applicable compare la date de validation).
SELECT pg_temp.agir(pg_temp.a(5));
SELECT pg_temp.garder('tare' || t, public.proposer_tare(pg_temp.e(t), 16.8 + (t % 5) * 0.2, NULL, pg_temp.e(20 + t),
  format('Pesee a vide DEMO-PB-P1 (exemple) : tracteur %s t + remorque DEMO-RM-%s %s t',
         8.4 + (t % 3) * 0.1, to_char(100 + t, 'FM0000'), 16.8 + (t % 5) * 0.2 - (8.4 + (t % 3) * 0.1))))
  FROM generate_series(1, 12) t;
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.valider_tare(pg_temp.v('tare' || t), 'Ticket de pesee a vide controle (exemple)') FROM generate_series(1, 12) t;
SELECT pg_temp.agir(NULL);
UPDATE public.tare_references SET propose_le = pg_temp.j(20, '08:00'), valide_le = pg_temp.j(20, '10:00')
 WHERE id IN (SELECT id FROM demo_val WHERE cle LIKE 'tare%');
UPDATE public.journal_tare SET le = CASE action WHEN 'proposition' THEN pg_temp.j(20, '08:00') ELSE pg_temp.j(20, '10:00') END
 WHERE reference_id IN (SELECT id FROM demo_val WHERE cle LIKE 'tare%');

-- 2.3 Tolerance de pesee du stock (administratrice).
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.definir_tolerance_pesee(pg_temp.s(3), 0.2, 0.5, 'Precision du pont-bascule CBG DEMO-PB-ND (exemple)');

/* 3. Plan de l'activite : jour i = 1..14 (date J-15+i).
   Jour : camions 1-10, chauffeurs 1-10, 1 rotation chacun, et une deuxieme
   pour les camions 1..(3 + i%4). Camions 1-6 au plateau P1 (chargeuse CHG1),
   7-10 au plateau P2 (CHG2). Nuit : camions 9-12, chauffeurs 11-14, plateau
   P1, pelle PEL1 ; deuxieme rotation des camions 11-12 les jours pairs.
   Camion 5 immobilise J-10 a J-8 (i 5-7), camion 11 depuis J-3 (i 12-14). */
CREATE TEMP TABLE plan (
  i int, jour date, shift int, t int, rang int, site int, driver int, loader int, dist int, depart timestamptz,
  tare numeric, net_dep numeric, net_tk numeric, ticket text, complet boolean, releves boolean, odo0 numeric, trip uuid);
INSERT INTO plan (i, jour, shift, t, rang, site, driver, loader, dist, depart, complet, releves)
SELECT x.i, current_date - (15 - x.i), x.shift, x.t, x.rang, x.site, x.driver, x.loader, CASE x.site WHEN 1 THEN 22 ELSE 26 END,
       ((current_date - (15 - x.i))::text || ' 00:00+00')::timestamptz + x.h,
       NOT (x.i = 4 AND x.t = 8 AND x.rang = 1), NOT (x.i = 6 AND x.t = 2 AND x.rang = 1)
  FROM (
    SELECT i, 1 AS shift, t, 1 AS rang, CASE WHEN t <= 6 THEN 1 ELSE 2 END AS site, t AS driver, CASE WHEN t <= 6 THEN 41 ELSE 42 END AS loader,
           interval '6 hours 30 minutes' + (t - 1) * interval '7 minutes' AS h
      FROM generate_series(1, 14) i, generate_series(1, 10) t
    UNION ALL
    SELECT i, 1, t, 2, CASE WHEN t <= 6 THEN 1 ELSE 2 END, t, CASE WHEN t <= 6 THEN 41 ELSE 42 END,
           interval '10 hours 15 minutes' + (t - 1) * interval '7 minutes'
      FROM generate_series(1, 14) i, generate_series(1, 6) t WHERE t <= 3 + i % 4
    UNION ALL
    SELECT i, 2, t, 1, 1, t + 2, 43, interval '18 hours 40 minutes' + (t - 9) * interval '8 minutes'
      FROM generate_series(1, 14) i, generate_series(9, 12) t
    UNION ALL
    SELECT i, 2, t, 2, 1, t + 2, 43, interval '22 hours 30 minutes' + (t - 11) * interval '8 minutes'
      FROM generate_series(1, 14) i, generate_series(11, 12) t WHERE i % 2 = 0
  ) x
 WHERE NOT (x.t = 5 AND x.i BETWEEN 5 AND 7) AND NOT (x.t = 11 AND x.i BETWEEN 12 AND 14);
UPDATE plan p SET tare = 16.8 + (p.t % 5) * 0.2,
                  net_dep = 36.0 + (abs(hashtext(p.i || '-' || p.t || '-' || p.rang || '-' || p.shift)) % 40) / 10.0;
UPDATE plan p SET net_tk = CASE WHEN p.i = 3 AND p.t = 4 AND p.rang = 1 THEN p.net_dep - 1.4
                                ELSE p.net_dep - (abs(hashtext('tk' || p.i || '-' || p.t || '-' || p.rang || '-' || p.shift)) % 4) / 10.0 END;
UPDATE plan p SET ticket = 'DEMO-TK-' || to_char(p.jour, 'MMDD') || '-' || lpad(x.n::text, 3, '0')
  FROM (SELECT i, t, rang, shift, row_number() OVER (PARTITION BY i ORDER BY depart) n FROM plan) x
 WHERE x.i = p.i AND x.t = p.t AND x.rang = p.rang AND x.shift = p.shift;
UPDATE plan p SET odo0 = 60000 + p.t * 7311 + coalesce(x.avant, 0)
  FROM (SELECT i, t, rang, shift, sum(2 * dist) OVER (PARTITION BY t ORDER BY depart ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) avant FROM plan) x
 WHERE x.i = p.i AND x.t = p.t AND x.rang = p.rang AND x.shift = p.shift;

CREATE FUNCTION pg_temp.etapes(p_depart timestamptz, p_dist int, p_brut_depart numeric, p_brut_arrivee numeric, p_tare numeric, p_ticket text, p_complet boolean)
RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_agg(e ORDER BY o) FROM jsonb_array_elements(jsonb_build_array(
    jsonb_build_object('etat', 'AT_LOADING', 'quand', p_depart),
    jsonb_build_object('etat', 'LOADING', 'quand', p_depart + interval '8 minutes'),
    jsonb_build_object('etat', 'LOADED', 'quand', p_depart + interval '24 minutes'),
    jsonb_build_object('etat', 'WEIGHED_OUT', 'quand', p_depart + interval '32 minutes',
                       'donnees', jsonb_build_object('brut', p_brut_depart, 'tare', p_tare)),
    jsonb_build_object('etat', 'IN_TRANSIT', 'quand', p_depart + interval '36 minutes'),
    jsonb_build_object('etat', 'AT_DESTINATION', 'quand', p_depart + interval '36 minutes' + p_dist * interval '2 minutes'),
    jsonb_build_object('etat', 'UNLOADING', 'quand', p_depart + interval '44 minutes' + p_dist * interval '2 minutes'),
    jsonb_build_object('etat', 'WEIGHED_IN', 'quand', p_depart + interval '56 minutes' + p_dist * interval '2 minutes',
                       'donnees', jsonb_build_object('ticket', p_ticket, 'brut', p_brut_arrivee, 'tare', p_tare)),
    jsonb_build_object('etat', 'DELIVERED', 'quand', p_depart + interval '60 minutes' + p_dist * interval '2 minutes')))
    WITH ORDINALITY x(e, o)
   WHERE p_complet OR o <= 7;
$$;

/* 4. Exploitation jour par jour : objectif, plan et ouverture de poste,
   equipe, voyages, fiches de rotations, releves km, cloture et validation. */
CREATE TEMP TABLE postes_demo (i int, shift int, site int, poste uuid);
CREATE TEMP TABLE fiches_demo (i int, shift int, t int, fiche uuid);
DO $$
DECLARE d int; p record; r record; v_poste uuid; v_m uuid; v_fiche uuid; v_n int; v_tonnes numeric;
BEGIN
  FOR d IN 1..14 LOOP
    FOR p IN SELECT DISTINCT shift, site, loader FROM plan WHERE i = d ORDER BY shift, site LOOP
      PERFORM pg_temp.agir(pg_temp.a(4));
      SELECT count(*), round(sum(net_dep)) INTO v_n, v_tonnes FROM plan WHERE i = d AND shift = p.shift AND site = p.site;
      PERFORM public.definir_objectif(current_date - (15 - d), pg_temp.s(p.site), pg_temp.sh(p.shift), round(v_n * 38.0), v_n,
        (SELECT count(DISTINCT t)::int FROM plan WHERE i = d AND shift = p.shift AND site = p.site), 1, NULL,
        'Objectif du poste (exemple) : ' || v_n || ' rotations de 38 t');
      v_poste := public.ouvrir_poste(current_date - (15 - d), pg_temp.sh(p.shift), pg_temp.s(p.site), pg_temp.a(4),
        'Consignes (exemple) : vitesse 40 km/h en charge, arrosage de la piste a 10 h et 15 h');
      INSERT INTO postes_demo VALUES (d, p.shift, p.site, v_poste);
      FOR r IN SELECT DISTINCT t, driver FROM plan WHERE i = d AND shift = p.shift AND site = p.site ORDER BY t LOOP
        v_m := public.affecter_au_poste(v_poste, pg_temp.c(r.driver), pg_temp.e(r.t));
        PERFORM public.pointer_presence(v_m, true, NULL, NULL);
        v_fiche := public.preparer_fiche('rotations', current_date - (15 - d), pg_temp.s(p.site), pg_temp.sh(p.shift),
          pg_temp.e(r.t), pg_temp.c(r.driver), 'Pointeur du plateau (exemple)', '{"pesee":"arrivee"}'::jsonb, '[]'::jsonb);
        PERFORM public.suivre_fiche(v_fiche, 'remise', NULL,
          (SELECT min(depart) FROM plan WHERE i = d AND shift = p.shift AND t = r.t) - interval '20 minutes');
        INSERT INTO fiches_demo VALUES (d, p.shift, r.t, v_fiche);
      END LOOP;
      v_m := public.affecter_au_poste(v_poste, NULL, pg_temp.e(p.loader));
      PERFORM public.pointer_presence(v_m, true, NULL, NULL);
      -- Voyages du poste, dans l'ordre chronologique.
      FOR r IN SELECT * FROM plan WHERE i = d AND shift = p.shift AND site = p.site ORDER BY depart LOOP
        UPDATE plan SET trip = public.creer_voyage(r.jour, pg_temp.s(r.site), pg_temp.s(3), pg_temp.e(r.t), pg_temp.c(r.driver),
            pg_temp.e(r.loader), NULL, pg_temp.sh(r.shift), CASE WHEN r.rang = 2 THEN 'Deuxieme rotation (exemple)' END)
         WHERE i = r.i AND t = r.t AND rang = r.rang AND shift = r.shift RETURNING trip INTO r.trip;
        SELECT fiche INTO v_fiche FROM fiches_demo WHERE i = d AND shift = r.shift AND t = r.t;
        PERFORM public.saisir_rotation(v_fiche, r.trip,
          pg_temp.etapes(r.depart, r.dist, r.tare + r.net_dep, r.tare + r.net_tk, r.tare, r.ticket, r.complet));
        IF r.releves THEN
          PERFORM public.saisir_releve_compteur(pg_temp.e(r.t), r.trip, 'depart_charge', r.odo0, r.depart + interval '33 minutes', 'fiche', 'Fiche de rotations (exemple)');
          PERFORM public.saisir_releve_compteur(pg_temp.e(r.t), r.trip, 'arrivee_depot', r.odo0 + r.dist,
            r.depart + interval '36 minutes' + r.dist * interval '2 minutes', 'fiche', 'Fiche de rotations (exemple)');
          IF r.complet THEN
            PERFORM public.saisir_releve_compteur(pg_temp.e(r.t), r.trip, 'fin_rotation', r.odo0 + 2 * r.dist,
              r.depart + interval '64 minutes' + r.dist * interval '4 minutes', 'fiche', 'Fiche de rotations (exemple)');
          END IF;
        END IF;
      END LOOP;
      FOR r IN SELECT f.fiche, max(pl.depart) dernier FROM fiches_demo f JOIN plan pl ON pl.i = f.i AND pl.shift = f.shift AND pl.t = f.t
                WHERE f.i = d AND f.shift = p.shift AND pl.site = p.site GROUP BY f.fiche LOOP
        PERFORM public.suivre_fiche(r.fiche, 'retournee', NULL, r.dernier + interval '3 hours');
        PERFORM public.terminer_saisie_fiche(r.fiche, 'Fiche saisie, tickets CBG reportes (exemple)');
      END LOOP;
      PERFORM public.cloturer_shift(v_poste, 'RAS (exemple) : piste praticable',
        v_n || ' rotations, ' || (SELECT sum(net_tk) FROM plan WHERE i = d AND shift = p.shift AND site = p.site AND complet) || ' t recues au stock (exemple)',
        CASE WHEN EXISTS (SELECT 1 FROM plan WHERE i = d AND shift = p.shift AND site = p.site AND NOT complet)
             THEN 'Rotation arretee au dechargement : ticket CBG non remis par le stock (exemple)' END, NULL);
      PERFORM pg_temp.agir(pg_temp.a(2));
      PERFORM public.valider_cloture_poste(v_poste);
    END LOOP;
  END LOOP;
END $$;

-- 4.0 Plans de poste du jour et du lendemain (planification : date du jour
--     ou future seulement), objectifs associes.
SELECT pg_temp.agir(pg_temp.a(4));
SELECT public.planifier_poste(current_date + x.n, pg_temp.sh(x.sh), pg_temp.s(x.site), pg_temp.a(4),
         'Plan de poste (exemple) : ' || x.cam || ' camions, vitesse 40 km/h en charge')
  FROM (VALUES (0, 1, 1, 6), (0, 1, 2, 4), (0, 2, 1, 3), (1, 1, 1, 6), (1, 1, 2, 4), (1, 2, 1, 4)) x(n, sh, site, cam);
SELECT public.definir_objectif(current_date + x.n, pg_temp.s(x.site), pg_temp.sh(x.sh), x.cam * 2 * 38, x.cam * 2, x.cam, 1, NULL,
         'Objectif planifie (exemple)')
  FROM (VALUES (0, 1, 1, 6), (0, 1, 2, 4), (0, 2, 1, 3), (1, 1, 1, 6), (1, 1, 2, 4), (1, 2, 1, 4)) x(n, sh, site, cam);

-- 4.1 Distances des voyages livres validees par la chargee de contrats
--     (l'auteur des releves est le chef d'exploitation).
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.valider_distance_voyage(trip, dist, dist, NULL,
         CASE WHEN NOT releves THEN 'Releves kilometriques oublies : distance de reference retenue (exemple)' END)
  FROM plan WHERE complet ORDER BY depart;

/* 5. Pointages des engins de chargement (fiches validees : seules elles
   comptent au controle Neemba, D-148). */
DO $$
DECLARE d int; x record; v_fiche uuid; v_h numeric; v_index numeric;
BEGIN
  FOR x IN SELECT * FROM (VALUES (41, 1, 1, 8240.0), (42, 2, 1, 7615.0), (43, 1, 2, 5480.0)) y(engin, site, shift, index0) LOOP
    v_index := x.index0;
    FOR d IN 1..14 LOOP
      v_h := CASE x.engin WHEN 41 THEN 10.5 + (d % 3) * 0.5 WHEN 42 THEN 9.5 + (d % 4) * 0.5 ELSE 4.0 + (d % 2) END;
      PERFORM pg_temp.agir(pg_temp.a(4));
      v_fiche := public.preparer_fiche('pointage_engins', current_date - (15 - d), pg_temp.s(x.site), pg_temp.sh(x.shift),
        NULL, NULL, 'Pointeur du plateau (exemple)', '{}'::jsonb, '[]'::jsonb);
      PERFORM public.suivre_fiche(v_fiche, 'remise', NULL, pg_temp.j(15 - d, CASE x.shift WHEN 1 THEN '05:50' ELSE '17:50' END));
      PERFORM public.suivre_fiche(v_fiche, 'retournee', NULL, pg_temp.j(15 - d, CASE x.shift WHEN 1 THEN '18:10' ELSE '23:50' END));
      -- Heures productives = heures d'horametre (aucun arret), periode = le poste.
      PERFORM public.saisir_pointage_fiche(v_fiche, pg_temp.e(x.engin), v_index, v_index + v_h, v_h,
        pg_temp.j(15 - d, CASE x.shift WHEN 1 THEN '06:00' ELSE '18:00' END),
        pg_temp.j(15 - d, CASE x.shift WHEN 1 THEN '06:00' ELSE '18:00' END) + interval '12 hours', '[]'::jsonb,
        'Conducteur d''engin (exemple)', 'Pointeur du plateau (exemple)', 'Chargement des rotations du poste (exemple)', NULL);
      PERFORM public.terminer_saisie_fiche(v_fiche, 'Pointage signe par le conducteur (exemple)');
      PERFORM public.soumettre_fiche_controle(v_fiche, NULL);
      PERFORM pg_temp.agir(pg_temp.a(2));
      PERFORM public.controler_fiche(v_fiche);
      PERFORM public.valider_fiche(v_fiche, 'Pointage controle contre l''horametre (exemple)');
      v_index := v_index + v_h;
    END LOOP;
  END LOOP;
END $$;

/* 6. Carburant : cuve de la mine, inventaire d'ouverture, deux livraisons
   CBG receptionnees, distribution journaliere (camions : 0,62 L/km ;
   engins : 26 L/h), mouvements valides, inventaire final avec ecart. */
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, seuil_alerte_litres, actif) VALUES
  (pg_temp.demo_id(268, 1), 'DEMO-CUVE-SGD', 'Cuve gasoil du plateau P1 (exemple)', 'cuve_fixe', pg_temp.s(1), 30000, 5000, true);
SELECT pg_temp.agir(pg_temp.a(6));
SELECT pg_temp.garder('inv0', public.saisir_inventaire_carburant(pg_temp.demo_id(268, 1), pg_temp.j(16, '16:00'), 0, 'jauge',
  'Inventaire d''ouverture (exemple) : cuve vide'));
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.decider_inventaire_carburant(pg_temp.v('inv0'), true, NULL);
SELECT pg_temp.agir(pg_temp.a(6));
SELECT pg_temp.garder('liv1', public.enregistrer_livraison_cbg('DEMO-BL-GO-S001', current_date - 15, pg_temp.s(1), 16000, 11500,
  'Bon de livraison CBG DEMO-BL-GO-S001 (exemple)', 'Livraison gasoil (exemple)', p_devise => 'GNF'));
SELECT public.receptionner_livraison_cbg(pg_temp.v('liv1'), pg_temp.demo_id(268, 1), pg_temp.j(15, '10:30'), 16000, 16000, 'jauge', NULL);
SELECT pg_temp.garder('liv2', public.enregistrer_livraison_cbg('DEMO-BL-GO-S002', current_date - 8, pg_temp.s(1), 12000, 11500,
  'Bon de livraison CBG DEMO-BL-GO-S002 (exemple)', 'Livraison gasoil (exemple)', p_devise => 'GNF'));
SELECT public.receptionner_livraison_cbg(pg_temp.v('liv2'), pg_temp.demo_id(268, 1), pg_temp.j(8, '05:30'), 12000, 11950, 'jauge',
  'Ecart de 50 L constate a la jauge (exemple)');
CREATE TEMP TABLE carburant_demo (i int, engin int, litres numeric, compteur numeric);
INSERT INTO carburant_demo
SELECT i, t, round(0.62 * sum(2 * dist)), min(odo0) FROM plan GROUP BY i, t
UNION ALL
SELECT d, x.engin, round(26 * CASE x.engin WHEN 41 THEN 10.5 + (d % 3) * 0.5 WHEN 42 THEN 9.5 + (d % 4) * 0.5 ELSE 4.0 + (d % 2) END), NULL
  FROM generate_series(1, 14) d, (VALUES (41), (42), (43)) x(engin);
DO $$
DECLARE d int; v_fiche uuid;
BEGIN
  FOR d IN 1..14 LOOP
    PERFORM pg_temp.agir(pg_temp.a(6));
    v_fiche := public.preparer_fiche('carburant', current_date - (15 - d), pg_temp.s(1), pg_temp.sh(1), NULL, NULL,
      'Pompiste (exemple)', '{}'::jsonb, '[]'::jsonb);
    PERFORM public.suivre_fiche(v_fiche, 'remise', NULL, pg_temp.j(15 - d, '05:40'));
    PERFORM public.saisir_carburant(v_fiche, 11500, 'CBG (exemple)', (
      SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object('vehicle_id', pg_temp.e(c.engin), 'litres', c.litres, 'compteur', c.compteur,
               'stockage_id', pg_temp.demo_id(268, 1),
               'driver_id', (SELECT pg_temp.c(min(driver)) FROM plan WHERE i = d AND t = c.engin))) ORDER BY c.engin)
        FROM carburant_demo c WHERE c.i = d));
    PERFORM public.suivre_fiche(v_fiche, 'retournee', NULL, pg_temp.j(15 - d, '18:05'));
    PERFORM public.terminer_saisie_fiche(v_fiche, 'Distribution du jour (exemple)');
  END LOOP;
END $$;
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.decider_mouvement_carburant(m.id, true, NULL)
  FROM public.mouvements_carburant m WHERE m.stockage_id = pg_temp.demo_id(268, 1) AND m.statut = 'a_valider' ORDER BY m.date_mouvement;
SELECT pg_temp.agir(pg_temp.a(6));
SELECT pg_temp.garder('inv1', public.saisir_inventaire_carburant(pg_temp.demo_id(268, 1), pg_temp.j(1, '19:00'),
  round((27950 - (SELECT sum(litres) FROM carburant_demo)) * 0.997), 'jauge', 'Jaugeage de fin de periode (exemple)'));
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.decider_inventaire_carburant(pg_temp.v('inv1'), true, 'Ecart de 0,3 % : evaporation et precision de la jauge (exemple)');

/* 7. Immobilisations (chef de parc) : DEMO-RC-0105 du J-10 au J-8 (close),
   DEMO-RC-0111 depuis J-3 (en cours). */
SELECT pg_temp.agir(pg_temp.a(5));
SELECT pg_temp.garder('immo1', public.declarer_immobilisation(pg_temp.e(5), pg_temp.j(10, '06:10'), 'panne', 'loueur',
  'Fuite hydraulique sur le verin de benne (exemple)', 'DEMO-NB-INT-S001'));
SELECT public.cloturer_immobilisation(pg_temp.v('immo1'), pg_temp.j(8, '16:00'), 'Verin remplace par Neemba (exemple)');
SELECT pg_temp.garder('immo2', public.declarer_immobilisation(pg_temp.e(11), pg_temp.j(3, '07:30'), 'panne', 'loueur',
  'Bruit anormal au freinage, camion arrete (exemple)', 'DEMO-NB-INT-S002'));

/* 8. Chaine CBG semaine A (J-14 a J-8) : releve CBG importe et rapproche,
   reconciliation, facture signee et emise, avoir, encaissement partiel. */
SELECT pg_temp.agir(pg_temp.a(3));
SELECT pg_temp.garder('releve_cbg', (public.importer_releve_cbg_v2('DEMO-RCBG-S001', current_date - 14, current_date - 8, pg_temp.s(3),
  'releve-cbg-ndangara-exemple.csv', encode(sha256(convert_to('DEMO-RCBG-S001 ' || current_date::text, 'UTF8')), 'hex'),
  (SELECT jsonb_agg(jsonb_build_object('ticket', tk.ticket, 'date', tk.mesure_le::date::text, 'immatriculation', ve.registration,
                                       'brut', tk.brut::text, 'tare', tk.tare::text) ORDER BY tk.ticket)
     FROM public.tickets_pesee_cbg tk JOIN plan p ON p.trip = tk.trip_id JOIN public.vehicles ve ON ve.id = pg_temp.e(p.t)
    WHERE p.i <= 7),
  '[]'::jsonb) ->> 'releve_id')::uuid);
SELECT public.rapprocher_pesees(pg_temp.v('releve_cbg'));
SELECT pg_temp.garder('rec_a', public.ouvrir_reconciliation(pg_temp.demo_id(262, 1), current_date - 14, current_date - 8, 'recu', 2, NULL, pg_temp.s(3)));
SELECT public.decider_ligne_reconciliation(l.id, 'facturable',
  'Ecart de 1,4 t verifie : perte de chargement sur piste degradee, poids CBG retenu (exemple)')
  FROM public.reconciliation_lignes l JOIN plan p ON p.trip = l.trip_id
 WHERE l.reconciliation_id = pg_temp.v('rec_a') AND p.i = 3 AND p.t = 4 AND p.rang = 1;
SELECT public.decider_ligne_reconciliation(l.id, 'exclue', 'Ticket CBG non remis par le stock : rotation non facturable (exemple)')
  FROM public.reconciliation_lignes l JOIN plan p ON p.trip = l.trip_id
 WHERE l.reconciliation_id = pg_temp.v('rec_a') AND NOT p.complet;
SELECT public.cloturer_reconciliation(pg_temp.v('rec_a'));
SELECT pg_temp.garder('facture', public.generer_facture(pg_temp.v('rec_a'), 18, 'Transport de bauxite semaine du ' || (current_date - 14) || ' (exemple)'));
SELECT public.avancer_facture(pg_temp.v('facture'), 'soumettre', NULL, NULL);
SELECT pg_temp.agir(pg_temp.a(2));
SELECT public.avancer_facture(pg_temp.v('facture'), 'signer', NULL, NULL);
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.avancer_facture(pg_temp.v('facture'), 'emettre', NULL, current_date - 6);
SELECT pg_temp.garder('avoir', public.creer_avoir(pg_temp.v('facture'), round(1.4 * 4.80, 2),
  'Reclamation CBG : 1,4 t contestee sur le ticket de J-12 (exemple)'));
SELECT public.avancer_facture(pg_temp.v('avoir'), 'soumettre', NULL, NULL);
SELECT pg_temp.agir(pg_temp.a(2));
SELECT public.avancer_facture(pg_temp.v('avoir'), 'signer', NULL, NULL);
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.avancer_facture(pg_temp.v('avoir'), 'emettre', NULL, current_date - 3);
SELECT public.enregistrer_encaissement(pg_temp.v('facture'), current_date - 2,
  round((SELECT montant_ttc FROM public.factures WHERE id = pg_temp.v('facture')) * 0.5, 2),
  'virement', 'DEMO-VIR-CBG-S001', 'Acompte CBG de 50 % (exemple)');
-- Semaine B : reconciliation ouverte (travail en cours).
SELECT pg_temp.garder('rec_b', public.ouvrir_reconciliation(pg_temp.demo_id(262, 1), current_date - 7, current_date - 1, 'recu', 2, NULL, pg_temp.s(3)));

/* 9. Facture Neemba semaine A : camions au km en charge valide, engins aux
   heures ; DEMO-RC-CHG1 facturee 3 h de plus que pointe (ecart reclame). */
CREATE TEMP TABLE neemba_lignes AS
SELECT p.t AS engin, 'DEMO-RC-' || to_char(100 + p.t, 'FM0000') || ' : km en charge (exemple)' AS libelle,
       sum(p.dist)::numeric AS quantite, 'km'::text AS unite, 9500::numeric AS taux
  FROM plan p WHERE p.i <= 7 AND p.complet GROUP BY p.t
UNION ALL
SELECT x.engin, x.lib, sum(CASE x.engin WHEN 41 THEN 10.5 + (d % 3) * 0.5 WHEN 42 THEN 9.5 + (d % 4) * 0.5 ELSE 4.0 + (d % 2) END)
                       + CASE x.engin WHEN 41 THEN 3 ELSE 0 END, 'heure', x.taux
  FROM generate_series(1, 7) d,
       (VALUES (41, 'DEMO-RC-CHG1 : heures (exemple)', 1350000), (42, 'DEMO-RC-CHG2 : heures (exemple)', 1350000),
               (43, 'DEMO-RC-PEL1 : heures (exemple)', 1650000)) x(engin, lib, taux)
 GROUP BY x.engin, x.lib, x.taux;
SELECT pg_temp.garder('facture_neemba', public.saisir_facture_fournisseur(pg_temp.demo_id(262, 2), 'DEMO-NB-2026-S001', current_date - 5,
  current_date - 14, current_date - 8, (SELECT sum(quantite * taux) FROM neemba_lignes),
  (SELECT jsonb_agg(jsonb_build_object('vehicle_id', pg_temp.e(engin), 'libelle', libelle, 'quantite_facturee', quantite,
                                       'unite_facturee', unite, 'taux_facture', taux, 'montant_facture', quantite * taux) ORDER BY engin)
     FROM neemba_lignes),
  round((SELECT sum(quantite * taux) FROM neemba_lignes) * 1.18), 'Facture Neemba (exemple), TVA 18 %'));
SELECT public.controler_facture_fournisseur(pg_temp.v('facture_neemba'));
SELECT public.notifier_ecart_fournisseur(pg_temp.v('facture_neemba'), current_date - 4,
  'DEMO-COURRIER-S001 : 3 h de chargeuse DEMO-RC-CHG1 non pointees (exemple)');

/* 10. Finalisation : mecanique de charger.sql (7.x), sans plafond de lignes. */
SET CONSTRAINTS ALL IMMEDIATE;
SELECT pg_temp.agir(NULL);
DELETE FROM public.notifications n
 WHERE n.user_id::text NOT LIKE 'dec0de00-%'
   AND NOT EXISTS (SELECT 1 FROM demo_avant a WHERE a.t = 'public.notifications'::regclass AND a.id = n.id::text);
-- Shifts d'exemple desactives : plus proposes aux saisies reelles.
UPDATE public.work_shifts SET is_active = false WHERE id IN (pg_temp.sh(1), pg_temp.sh(2));

CREATE TEMP TABLE demo_creees (t regclass, ancien uuid, nouveau uuid);
DO $$
DECLARE r record; n bigint; v_id_uuid boolean; v_a_id boolean; v_erreurs text := '';
BEGIN
  FOR r IN SELECT c.oid::regclass AS t, c.oid FROM pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') ORDER BY 1 LOOP
    SELECT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = r.oid AND a.attname = 'id' AND NOT a.attisdropped),
           EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = r.oid AND a.attname = 'id' AND a.atttypid = 'uuid'::regtype AND NOT a.attisdropped)
      INTO v_a_id, v_id_uuid;
    IF v_a_id THEN
      EXECUTE format('SELECT count(*) FROM demo_avant a WHERE a.t = %L::regclass AND NOT EXISTS
                        (SELECT 1 FROM %s x WHERE x.id::text = a.id AND md5(x::text) = a.h)', r.t, r.t) INTO n;
    ELSE
      EXECUTE format('SELECT count(*) FROM demo_avant a WHERE a.t = %L::regclass AND NOT EXISTS
                        (SELECT 1 FROM %s x WHERE md5(x::text) = a.h)', r.t, r.t) INTO n;
    END IF;
    IF n > 0 AND r.t <> 'public.sigtb_demonstration'::regclass THEN
      v_erreurs := v_erreurs || format('%s : %s ligne(s) preexistante(s) modifiee(s) ou supprimee(s) ; ', r.t, n);
    END IF;
    IF v_id_uuid THEN
      EXECUTE format('INSERT INTO demo_creees SELECT %L::regclass, x.id, CASE WHEN x.id::text LIKE ''dec0de00-%%'' THEN x.id
                        ELSE (''dec0de00'' || substr(x.id::text, 9))::uuid END
                        FROM %s x WHERE NOT EXISTS (SELECT 1 FROM demo_avant a WHERE a.t = %L::regclass AND a.id = x.id::text)',
                     r.t, r.t, r.t);
    ELSE
      EXECUTE format('SELECT count(*) FROM %s x WHERE NOT EXISTS (SELECT 1 FROM demo_avant a WHERE a.t = %L::regclass AND a.h = md5(x::text))',
                     r.t, r.t) INTO n;
      IF n > 0 AND r.t <> 'public.sigtb_demonstration'::regclass THEN
        v_erreurs := v_erreurs || format('%s : %s ligne(s) creee(s) sans identifiant uuid (purge impossible) ; ', r.t, n);
      END IF;
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM demo_creees c WHERE c.nouveau <> c.ancien
              AND EXISTS (SELECT 1 FROM demo_creees d WHERE d.ancien = c.nouveau)) THEN
    v_erreurs := v_erreurs || 'collision d''identifiants au renommage ; ';
  END IF;
  IF v_erreurs <> '' THEN
    RAISE EXCEPTION 'Chargement annule : %', v_erreurs;
  END IF;
END $$;

CREATE TEMP TABLE demo_numeros (ancien text PRIMARY KEY, nouveau text);
CREATE INDEX ON demo_creees (ancien);
DO $$
DECLARE r record; c record; v_regex text := '^[A-Z]{2,5}-[0-9]{2,8}(-[0-9]{1,6})?$';
BEGIN
  FOR r IN SELECT DISTINCT d.t FROM demo_creees d LOOP
    FOR c IN SELECT a.attname FROM pg_attribute a WHERE a.attrelid = r.t AND a.attnum > 0 AND NOT a.attisdropped
                AND a.atttypid = 'text'::regtype LOOP
      EXECUTE format('INSERT INTO demo_numeros SELECT DISTINCT x.%I, ''DEMO-S-'' || x.%I FROM %s x
                        WHERE x.id IN (SELECT ancien FROM demo_creees WHERE t = %L::regclass) AND x.%I ~ %L
                        ON CONFLICT DO NOTHING', c.attname, c.attname, r.t, r.t, c.attname, v_regex);
    END LOOP;
  END LOOP;
END $$;
-- Renommage dans un texte : identifiants et numeros extraits du texte puis
-- cherches dans les tables de correspondance (volume de ce jeu : plusieurs
-- milliers de lignes, un balayage complet par valeur serait trop lent).
CREATE FUNCTION pg_temp.renommer_texte(p text) RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE r record; v text := p;
BEGIN
  IF v IS NULL THEN RETURN NULL; END IF;
  IF v ~ '[0-9a-f]{8}-[0-9a-f]{4}-' THEN
    FOR r IN SELECT DISTINCT d.ancien::text AS a, d.nouveau::text AS n
               FROM regexp_matches(p, '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', 'g') m(x)
               JOIN demo_creees d ON d.ancien = m.x[1]::uuid WHERE d.ancien <> d.nouveau LOOP
      v := replace(v, r.a, r.n);
    END LOOP;
  END IF;
  IF v ~ '[A-Z]{2,5}-[0-9]{2,8}' THEN
    FOR r IN SELECT q.a, q.n FROM (SELECT DISTINCT x.ancien AS a, x.nouveau AS n
               FROM regexp_matches(p, '[A-Z]{2,5}-[0-9]{2,8}(?:-[0-9]{1,6})?', 'g') m(x)
               JOIN demo_numeros x ON x.ancien = m.x[1]) q ORDER BY length(q.a) DESC LOOP
      v := regexp_replace(v, '(?<![A-Za-z0-9-])' || r.a || '(?![0-9])', r.n, 'g');
    END LOOP;
  END IF;
  RETURN v;
END $$;
SET LOCAL session_replication_role = replica;
DO $$
DECLARE r record; c record; v_set text;
BEGIN
  FOR r IN SELECT cl.oid::regclass AS t, cl.oid,
                  EXISTS (SELECT 1 FROM demo_creees d WHERE d.t = cl.oid::regclass) AS a_creees
             FROM pg_class cl WHERE cl.relnamespace = 'public'::regnamespace AND cl.relkind IN ('r', 'p') LOOP
    FOR c IN SELECT a.attname, a.atttypid FROM pg_attribute a WHERE a.attrelid = r.oid AND a.attnum > 0 AND NOT a.attisdropped
                AND a.atttypid IN ('uuid'::regtype, 'uuid[]'::regtype) AND a.attgenerated = '' LOOP
      IF c.atttypid = 'uuid'::regtype THEN
        EXECUTE format('UPDATE %s x SET %I = d.nouveau FROM demo_creees d WHERE x.%I = d.ancien AND d.nouveau <> d.ancien',
                       r.t, c.attname, c.attname);
      ELSE
        EXECUTE format('UPDATE %s x SET %I = (SELECT array_agg(coalesce(d.nouveau, u) ORDER BY o) FROM unnest(x.%I) WITH ORDINALITY q(u, o)
                          LEFT JOIN demo_creees d ON d.ancien = q.u) WHERE x.%I && (SELECT array_agg(ancien) FROM demo_creees WHERE nouveau <> ancien)',
                       r.t, c.attname, c.attname, c.attname);
      END IF;
    END LOOP;
    IF r.a_creees THEN
      SELECT string_agg(format('%I = %s', a.attname,
               CASE WHEN a.atttypid = 'text'::regtype THEN format('pg_temp.renommer_texte(%I)', a.attname)
                    ELSE format('pg_temp.renommer_texte(%I::text)::jsonb', a.attname) END), ', ')
        INTO v_set
        FROM pg_attribute a WHERE a.attrelid = r.oid AND a.attnum > 0 AND NOT a.attisdropped
         AND a.atttypid IN ('text'::regtype, 'jsonb'::regtype) AND a.attgenerated = '';
      IF v_set IS NOT NULL THEN
        EXECUTE format('UPDATE %s x SET %s WHERE x.id IN (SELECT nouveau FROM demo_creees WHERE t = %L::regclass)', r.t, v_set, r.t);
      END IF;
    END IF;
  END LOOP;
END $$;
SET LOCAL session_replication_role = origin;

-- Sequences des numeros textuels remises a leur position d'avant (aucun trou
-- dans la numerotation reelle tenue par sequence) ; voir le guide.
SELECT setval(s.s, s.valeur, s.appelee) FROM demo_sequences s
 WHERE NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_class'::regclass AND d.objid = s.s::oid AND d.deptype IN ('a', 'i'))
   AND NOT EXISTS (SELECT 1 FROM pg_attrdef ad WHERE pg_get_expr(ad.adbin, ad.adrelid) LIKE '%' || (SELECT relname FROM pg_class WHERE oid = s.s::oid) || '%');

INSERT INTO public.sigtb_demonstration (id, active, chargee_le, description)
VALUES (1, true, now(), 'Donnees d''exemple : jeu Sangaredi J1/J2 (identifiants dec0de00-, numeros DEMO-)')
ON CONFLICT (id) DO UPDATE SET active = true, chargee_le = now(), description = EXCLUDED.description;

\o
SELECT d.t::text AS table_nom, count(*) AS lignes FROM demo_creees d GROUP BY d.t ORDER BY 1;
SELECT count(*) AS total_lignes, count(DISTINCT t) AS tables FROM demo_creees;
