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
   date_trunc('year', current_date)::date, (date_trunc('year', current_date) + interval '1 year - 1 day')::date, 'brouillon',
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

-- Engagements et clause du contrat CBG, saisis avant sa mise en vigueur
-- (la version en vigueur d'un contrat actif ne se modifie pas sur place, D-033).
SELECT pg_temp.agir(pg_temp.a(3));
SELECT pg_temp.garder('eng1', public.definir_engagement_contrat(NULL, pg_temp.demo_id(263, 1), jsonb_build_object(
  'indicateur', 'rotations', 'libelle', 'Rotations livrees par jour (exemple)', 'seuil', 18, 'unite', 'rotations', 'sens', 'minimum',
  'periodicite', 'jour', 'consequence', 'Penalite par jour non tenu (exemple)', 'ordre', 1), 'Engagement de l''annexe 2 (exemple)'));
SELECT public.definir_engagement_contrat(NULL, pg_temp.demo_id(263, 1), jsonb_build_object(
  'indicateur', 'disponibilite', 'libelle', 'Disponibilite de la flotte (exemple)', 'seuil', 90, 'unite', '%', 'sens', 'minimum',
  'periodicite', 'semaine', 'consequence', 'Revue en comite (exemple)', 'ordre', 2), 'Engagement de l''annexe 2 (exemple)');
SELECT public.definir_clause(pg_temp.demo_id(263, 1), 'penalite', 'Penalite si moins de 18 rotations (exemple)', pg_temp.v('eng1'),
  'non_tenu', 'montant', 500, 5000, 'Article 12 (exemple)', 1);
SELECT public.changer_statut_contrat(pg_temp.demo_id(262, 1), 'actif', 'Contrat signe par les deux parties (exemple)');
SELECT pg_temp.agir(NULL);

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
--     vide fictives a J-60 : horodatages ramenes a J-60 pour que les voyages
--     de la periode figent la tare (tare_applicable compare la date de validation).
SELECT pg_temp.agir(pg_temp.a(5));
SELECT pg_temp.garder('tare' || t, public.proposer_tare(pg_temp.e(t), 16.8 + (t % 5) * 0.2, NULL, pg_temp.e(20 + t),
  format('Pesee a vide DEMO-PB-P1 (exemple) : tracteur %s t + remorque DEMO-RM-%s %s t',
         8.4 + (t % 3) * 0.1, to_char(100 + t, 'FM0000'), 16.8 + (t % 5) * 0.2 - (8.4 + (t % 3) * 0.1))))
  FROM generate_series(1, 12) t;
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.valider_tare(pg_temp.v('tare' || t), 'Ticket de pesee a vide controle (exemple)') FROM generate_series(1, 12) t;
SELECT pg_temp.agir(NULL);
UPDATE public.tare_references SET propose_le = pg_temp.j(60, '08:00'), valide_le = pg_temp.j(60, '10:00')
 WHERE id IN (SELECT id FROM demo_val WHERE cle LIKE 'tare%');
UPDATE public.journal_tare SET le = CASE action WHEN 'proposition' THEN pg_temp.j(60, '08:00') ELSE pg_temp.j(60, '10:00') END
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
  FROM generate_series(0, 7) j, LATERAL (VALUES (j, 1, 1, 6), (j, 1, 2, 4), (j, 2, 1, 4), (j, 2, 2, 2)) x(n, sh, site, cam);
SELECT public.definir_objectif(current_date + x.n, pg_temp.s(x.site), pg_temp.sh(x.sh), x.cam * 2 * 38, x.cam * 2, x.cam, 1, NULL,
         'Objectif planifie (exemple)')
  FROM generate_series(0, 7) j, LATERAL (VALUES (j, 1, 1, 6), (j, 1, 2, 4), (j, 2, 1, 4), (j, 2, 2, 2)) x(n, sh, site, cam);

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
-- Livraisons CBG regulieres (tous les 3 jours, prix du bon 11 500 GNF/L),
-- receptionnees en cuve ; chaque reception est aussi tracee comme plein de
-- cuve (fuel_transactions tank_fill, ecran Pleins : aucune fonction serveur
-- ne l'ecrit, insertion directe etiquetee).
CREATE TEMP TABLE livraisons_demo (n int, jours int, litres numeric, accepte numeric, liv uuid);
INSERT INTO livraisons_demo VALUES (1, 15, 8000, 8000), (2, 12, 6000, 6000), (3, 9, 6000, 5950), (4, 6, 4000, 4000), (5, 3, 4000, 4000);
DO $$
DECLARE l record; v uuid;
BEGIN
  FOR l IN SELECT * FROM livraisons_demo ORDER BY n LOOP
    PERFORM pg_temp.agir(pg_temp.a(6));
    -- D-237 : devise renseignee si la base porte deja le parametre p_devise.
    IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'enregistrer_livraison_cbg' AND 'p_devise' = ANY (proargnames)) THEN
      EXECUTE 'SELECT public.enregistrer_livraison_cbg($1, $2, $3, $4, 11500, $5, $6, p_devise => ''GNF'')'
        INTO v USING 'DEMO-BL-GO-S00' || l.n, current_date - l.jours, pg_temp.s(1), l.litres,
                     'Bon de livraison CBG DEMO-BL-GO-S00' || l.n || ' (exemple)', 'Livraison gasoil (exemple)';
    ELSE
      v := public.enregistrer_livraison_cbg('DEMO-BL-GO-S00' || l.n, current_date - l.jours, pg_temp.s(1), l.litres, 11500,
        'Bon de livraison CBG DEMO-BL-GO-S00' || l.n || ' (exemple)', 'Livraison gasoil (exemple)');
    END IF;
    UPDATE livraisons_demo SET liv = v WHERE n = l.n;
    PERFORM public.receptionner_livraison_cbg(v, pg_temp.demo_id(268, 1), pg_temp.j(l.jours, '05:30'), l.litres, l.accepte, 'jauge',
      CASE WHEN l.accepte <> l.litres THEN 'Ecart de ' || (l.litres - l.accepte) || ' L constate a la jauge (exemple)' END);
    INSERT INTO public.fuel_transactions (id, transaction_type, transaction_date, site_id, quantity, volume_liters, unit_price, total_amount,
                                          supplier, reference, invoice_number, notes, created_by)
    VALUES (pg_temp.demo_id(269, l.n), 'tank_fill', current_date - l.jours, pg_temp.s(1), l.accepte, l.accepte, 11500, l.accepte * 11500,
            'CBG (exemple)', 'DEMO-BL-GO-S00' || l.n, 'DEMO-BL-GO-S00' || l.n, 'Reception en cuve DEMO-CUVE-SGD (exemple)', pg_temp.a(6));
  END LOOP;
END $$;
CREATE TEMP TABLE carburant_demo (i int, engin int, litres numeric, compteur numeric);
INSERT INTO carburant_demo
SELECT i, t, round(0.62 * sum(2 * dist)), min(odo0) FROM plan GROUP BY i, t
UNION ALL
SELECT d, x.engin, round(26 * CASE x.engin WHEN 41 THEN 10.5 + (d % 3) * 0.5 WHEN 42 THEN 9.5 + (d % 4) * 0.5 ELSE 4.0 + (d % 2) END), NULL
  FROM generate_series(1, 14) d, (VALUES (41), (42), (43)) x(engin);
-- Anomalie volontaire : plein de DEMO-RC-0106 a J-5 gonfle de 80 % (ecran Anomalies carburant).
UPDATE carburant_demo SET litres = round(litres * 1.8) WHERE i = 10 AND engin = 6;
-- Plein de DEMO-RC-0111 a J-2 alors qu'il est immobilise (plein sans activite).
INSERT INTO carburant_demo VALUES (13, 11, 120, NULL);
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
    -- Fiche FC validee par une autre personne : les pleins passent au niveau « valide ».
    PERFORM public.soumettre_fiche_controle(v_fiche, NULL);
    PERFORM pg_temp.agir(pg_temp.a(2));
    PERFORM public.controler_fiche(v_fiche);
    PERFORM public.valider_fiche(v_fiche, 'Distribution controlee contre le compteur de la pompe (exemple)');
  END LOOP;
END $$;
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.decider_mouvement_carburant(m.id, true, NULL)
  FROM public.mouvements_carburant m WHERE m.stockage_id = pg_temp.demo_id(268, 1) AND m.statut = 'a_valider' ORDER BY m.date_mouvement;
SELECT pg_temp.agir(pg_temp.a(6));
SELECT pg_temp.garder('inv1', public.saisir_inventaire_carburant(pg_temp.demo_id(268, 1), pg_temp.j(1, '19:00'),
  round(((SELECT sum(accepte) FROM livraisons_demo) - (SELECT sum(litres) FROM carburant_demo)) * 0.997), 'jauge', 'Jaugeage de fin de periode (exemple)'));
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.decider_inventaire_carburant(pg_temp.v('inv1'), true, 'Ecart de 0,3 % : evaporation et precision de la jauge (exemple)');

/* 7. Immobilisations (chef de parc) : DEMO-RC-0105 du J-10 au J-8 (close),
   DEMO-RC-0111 depuis J-3 (en cours). */
SELECT pg_temp.agir(pg_temp.a(5));
SELECT pg_temp.garder('immo1', public.declarer_immobilisation(pg_temp.e(5), pg_temp.j(10, '06:10'), 'panne', 'loueur',
  'Fuite hydraulique sur le verin de benne (exemple)', 'DEMO-NB-INT-S001'));
-- Intervention Neemba : demande, prise en charge, fin, puis remise en service
-- validee par une autre personne (cloture l'immobilisation a l'heure de fin).
SELECT pg_temp.garder('interv1', public.demander_intervention_loueur(pg_temp.v('immo1'), pg_temp.j(10, '06:30'), 'telephone',
  'Remplacement du verin de benne (exemple)', 'DEMO-NB-INT-S001', 24));
SELECT public.prendre_en_charge_intervention(pg_temp.v('interv1'), pg_temp.j(9, '08:00'), 'Technicien Neemba (exemple)');
SELECT public.terminer_intervention(pg_temp.v('interv1'), pg_temp.j(8, '16:00'), 'Verin de benne remplace, essais de levage conformes (exemple)',
  '[{"designation": "Verin de benne (exemple)", "quantite": 1, "fournie_par": "loueur"}]'::jsonb);
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.valider_remise_en_service(pg_temp.v('interv1'), true, 'Essai de levage observe (exemple)');
SELECT pg_temp.agir(pg_temp.a(5));
SELECT pg_temp.garder('immo2', public.declarer_immobilisation(pg_temp.e(11), pg_temp.j(3, '07:30'), 'panne', 'loueur',
  'Bruit anormal au freinage, camion arrete (exemple)', 'DEMO-NB-INT-S002'));
SELECT pg_temp.garder('interv2', public.demander_intervention_loueur(pg_temp.v('immo2'), pg_temp.j(3, '08:00'), 'telephone',
  'Controle du freinage arriere (exemple)', 'DEMO-NB-INT-S002', 48));
SELECT public.prendre_en_charge_intervention(pg_temp.v('interv2'), pg_temp.j(2, '09:00'), 'Technicien Neemba (exemple)');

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
-- Releve CBG de la semaine B : une pesee CBG superieure de 0,6 t au ticket
-- KOGON (J-6, premier voyage du camion 0101) -> anomalie de pesee a traiter.
SELECT pg_temp.garder('releve_cbg_b', (public.importer_releve_cbg_v2('DEMO-RCBG-S002', current_date - 7, current_date - 1, pg_temp.s(3),
  'releve-cbg-ndangara-semaine-b-exemple.csv', encode(sha256(convert_to('DEMO-RCBG-S002 ' || current_date::text, 'UTF8')), 'hex'),
  (SELECT jsonb_agg(jsonb_build_object('ticket', tk.ticket, 'date', tk.mesure_le::date::text, 'immatriculation', ve.registration,
                                       'brut', (tk.brut + CASE WHEN p.i = 9 AND p.t = 1 AND p.rang = 1 THEN 0.6 ELSE 0 END)::text,
                                       'tare', tk.tare::text) ORDER BY tk.ticket)
     FROM public.tickets_pesee_cbg tk JOIN plan p ON p.trip = tk.trip_id JOIN public.vehicles ve ON ve.id = pg_temp.e(p.t)
    WHERE p.i >= 8),
  '[]'::jsonb) ->> 'releve_id')::uuid);
SELECT public.rapprocher_pesees(pg_temp.v('releve_cbg_b'));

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

/* 11. Autres modules, coherents avec l'exploitation ci-dessus. */

-- 11.1 Achats et stock : magasin, articles, fournisseurs, deux bons de
--      commande approuves et receptionnes (pieces d'entretien ; 124 pneus).
INSERT INTO public.warehouses (id, name, code, warehouse_type, location, manager_name, active, site_id) VALUES
  (pg_temp.demo_id(270, 1), 'Magasin de Sangaredi (exemple)', 'DEMO-MAG-SGD', 'main', 'Base vie du plateau P1', 'Kadiatou Keita (exemple)', true, pg_temp.s(1));
SELECT pg_temp.agir(pg_temp.a(6));
CREATE TEMP TABLE articles_demo (n int, code text, nom text, unite text, prix bigint, seuil int, qte int, id uuid);
INSERT INTO articles_demo VALUES
  (1, 'DEMO-ART-S001', 'Filtre a huile moteur (exemple)', 'piece', 185000, 6, 24),
  (2, 'DEMO-ART-S002', 'Filtre a gasoil (exemple)', 'piece', 145000, 6, 24),
  (3, 'DEMO-ART-S003', 'Huile moteur 15W40 (exemple)', 'litre', 42000, 100, 400),
  (4, 'DEMO-ART-S004', 'Jeu de garnitures de frein (exemple)', 'jeu', 650000, 2, 8),
  (5, 'DEMO-ART-S005', 'Graisse multi-usage (exemple)', 'kg', 38000, 20, 60);
UPDATE articles_demo a SET id = public.definir_article_stock(NULL, jsonb_build_object('item_code', a.code, 'name', a.nom,
  'unit_of_measure', a.unite, 'unit_price', a.prix, 'minimum_threshold', a.seuil), NULL);
SELECT pg_temp.garder('frs_pieces', public.enregistrer_fournisseur('Pieces et Lubrifiants de Boke SARL (exemple)', 'parts', NULL, '+224 620 00 02 01',
  'contact@pieces-boke.invalid', 'Zone industrielle', 'Boke', 'Guinee', NULL, NULL, '30 jours fin de mois', 'Fournisseur fictif (exemple)'));
SELECT pg_temp.garder('frs_pneus', public.enregistrer_fournisseur('Pneumatiques de Guinee SARL (exemple)', 'parts', NULL, '+224 620 00 02 02',
  'contact@pneus-guinee.invalid', 'Route du Niger', 'Conakry', 'Guinee', NULL, NULL, '45 jours', 'Fournisseur fictif (exemple)'));
SELECT pg_temp.garder('bc_pieces', public.enregistrer_bon_commande(pg_temp.v('frs_pieces'), pg_temp.demo_id(270, 1),
  (SELECT jsonb_agg(jsonb_build_object('article', id, 'designation', nom, 'quantite', qte, 'prix_unitaire', prix) ORDER BY n) FROM articles_demo),
  NULL, current_date - 25, 0, 'Approvisionnement entretien du mois (exemple)'));
SELECT pg_temp.garder('bc_pneus', public.enregistrer_bon_commande(pg_temp.v('frs_pneus'), pg_temp.demo_id(270, 1), jsonb_build_array(
  jsonb_build_object('designation', 'Pneu 315/80 R22.5 tout terrain (exemple)', 'quantite', 124, 'prix_unitaire', 4200000,
                     'pneu', jsonb_build_object('marque', 'Michelin', 'modele', 'X Works HD', 'dimension', '315/80 R22.5'))),
  NULL, current_date - 25, 0, 'Monte complete des 12 tracteurs et 4 pneus de reserve (exemple)'));
SELECT public.soumettre_bon_commande(pg_temp.v('bc_pieces'));
SELECT public.soumettre_bon_commande(pg_temp.v('bc_pneus'));
SELECT pg_temp.agir(pg_temp.a(2));
SELECT public.decider_bon_commande(pg_temp.v('bc_pieces'), true, NULL);
SELECT public.decider_bon_commande(pg_temp.v('bc_pneus'), true, NULL);
SELECT pg_temp.agir(pg_temp.a(6));
SELECT public.receptionner_bon_commande(pg_temp.v('bc_pieces'),
  (SELECT jsonb_agg(jsonb_build_object('ligne', i.id, 'recue', i.quantity)) FROM public.purchase_order_items i WHERE i.purchase_order_id = pg_temp.v('bc_pieces')),
  'DEMO-BL-PP-S001', pg_temp.j(25, '10:00'), 'Livraison complete (exemple)');
SELECT public.receptionner_bon_commande(pg_temp.v('bc_pneus'),
  (SELECT jsonb_agg(jsonb_build_object('ligne', i.id, 'recue', 124, 'pneus',
            (SELECT jsonb_agg(jsonb_build_object('numero', 'DEMO-PN-S' || lpad(k::text, 3, '0'), 'profondeur_mm', 16)) FROM generate_series(1, 124) k)))
     FROM public.purchase_order_items i WHERE i.purchase_order_id = pg_temp.v('bc_pneus')),
  'DEMO-BL-PN-S001', pg_temp.j(25, '11:00'), 'Livraison complete (exemple)');

-- 11.2 Pneus : un pneu par position (10 par tracteur), monte a J-24,
--      inspecte a J-2 (profondeur, pression) ; un pneu coupe a J-6, demonte,
--      remplace par un pneu de reserve, repare (cout).
SELECT pg_temp.agir(pg_temp.a(5));
CREATE TEMP TABLE positions_demo (k int, pos text);
INSERT INTO positions_demo VALUES (1, 'AVG'), (2, 'AVD'), (3, 'AR1GE'), (4, 'AR1GI'), (5, 'AR1DI'), (6, 'AR1DE'),
  (7, 'AR2GE'), (8, 'AR2GI'), (9, 'AR2DI'), (10, 'AR2DE');
CREATE FUNCTION pg_temp.pneu(k int) RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT id FROM public.tires WHERE tire_number = 'DEMO-PN-S' || lpad(k::text, 3, '0') $$;
SELECT public.monter_pneu(pg_temp.pneu((t - 1) * 10 + p.k), pg_temp.e(t), p.pos, pg_temp.j(24, '08:00') + (t * 10 + p.k) * interval '1 minute',
         60000 + t * 7311, 16, 8.5, 'Monte initiale (exemple)')
  FROM generate_series(1, 12) t, positions_demo p ORDER BY t, p.k;
SELECT public.demonter_pneu(pg_temp.pneu(21), 'Coupure du flanc sur pierre (exemple)', 'damaged', pg_temp.s(1), pg_temp.j(6, '14:00'), NULL, 12.5,
  'Constat du chauffeur au retour de rotation (exemple)');
SELECT public.monter_pneu(pg_temp.pneu(121), pg_temp.e(3), 'AVG', pg_temp.j(6, '14:30'), NULL, 16, 8.5, 'Pneu de reserve (exemple)');
SELECT public.reparer_pneu(pg_temp.pneu(21), pg_temp.s(1), pg_temp.j(5, '10:00'), 350000, 'Atelier pneus de Boke (exemple)', 12.0,
  'DEMO-REP-S001', 'Reparation du flanc par emplatre (exemple)');
SELECT public.inspecter_pneu(pg_temp.pneu(CASE WHEN t = 3 AND p.k = 1 THEN 121 ELSE (t - 1) * 10 + p.k END),
         pg_temp.j(2, '07:00') + (t * 10 + p.k) * interval '1 minute',
         CASE WHEN t = 3 AND p.k = 1 THEN 15.8 ELSE 14.5 - (abs(hashtext('pn' || t || p.k)) % 15) / 10.0 END,
         CASE WHEN t = 7 AND p.k = 4 THEN 6.9 ELSE 8.2 + (abs(hashtext('pr' || t || p.k)) % 5) / 10.0 END, NULL,
         CASE WHEN t = 7 AND p.k = 4 THEN 'Sous-gonfle : regonfle a 8,5 bar (exemple)' ELSE 'Controle hebdomadaire (exemple)' END)
  FROM generate_series(1, 12) t, positions_demo p ORDER BY t, p.k;

-- 11.3 Maintenance : vidanges preventives (sorties de stock vers l'ordre de
--      travail), ordre correctif ouvert sur DEMO-RC-0111 immobilise.
DO $$
DECLARE t int; v uuid;
BEGIN
  FOR t IN 1..4 LOOP
    PERFORM pg_temp.agir(pg_temp.a(5));
    v := public.definir_ordre_travail(NULL, jsonb_build_object('vehicle_id', pg_temp.e(t),
      'title', 'Vidange moteur DEMO-RC-' || to_char(100 + t, 'FM0000') || ' (exemple)',
      'description', 'Vidange et filtres a 10 000 km (exemple)', 'maintenance_type', 'preventive', 'priority', 'medium', 'workshop', 'internal',
      'site_id', pg_temp.s(1), 'scheduled_date', current_date - 5, 'labor_hours', 3, 'notes', 'Entretien preventif (exemple)'), NULL);
    PERFORM public.demarrer_ordre_travail(v);
    PERFORM pg_temp.agir(pg_temp.a(6));
    PERFORM public.mouvement_stock(a.id, 'exit', a.q, pg_temp.demo_id(270, 1), NULL, pg_temp.j(5, '09:00') + t * interval '1 hour', NULL,
              NULL, pg_temp.e(t), v, 'Sortie pour vidange (exemple)')
       FROM (SELECT id, CASE n WHEN 3 THEN 32 ELSE 1 END q FROM articles_demo WHERE n IN (1, 2, 3)) a;
    PERFORM pg_temp.agir(pg_temp.a(5));
    PERFORM public.cloturer_ordre_travail(v);
  END LOOP;
END $$;
SELECT pg_temp.agir(pg_temp.a(5));
SELECT public.definir_ordre_travail(NULL, jsonb_build_object('vehicle_id', pg_temp.e(11), 'title', 'Freinage arriere DEMO-RC-0111 (exemple)',
  'description', 'Controle des garnitures et tambours arriere, intervention Neemba DEMO-NB-INT-S002 (exemple)', 'maintenance_type', 'corrective',
  'priority', 'high', 'workshop', 'external', 'site_id', pg_temp.s(1), 'scheduled_date', current_date, 'notes', 'A la charge de Neemba (exemple)'), NULL);

-- 11.4 RH : employes (chauffeurs, pointeurs, pompiste, magasinier, chefs de
--      poste) et presences par poste, coherentes avec les rotations.
SELECT pg_temp.agir(pg_temp.a(1));
CREATE TEMP TABLE employes_demo (n int, prenom text, nom text, poste text, quart int, id uuid);
INSERT INTO employes_demo (n, prenom, nom, poste) VALUES
  (1, 'Abdoulaye', 'Diallo (exemple)', 'Chauffeur semi-remorque'), (2, 'Thierno', 'Bah (exemple)', 'Chauffeur semi-remorque'),
  (3, 'Sekou', 'Camara (exemple)', 'Chauffeur semi-remorque'), (4, 'Lansana', 'Sylla (exemple)', 'Chauffeur semi-remorque'),
  (5, 'Mohamed', 'Soumah (exemple)', 'Chauffeur semi-remorque'), (6, 'Ibrahima', 'Sow (exemple)', 'Chauffeur semi-remorque'),
  (7, 'Amadou', 'Barry (exemple)', 'Chauffeur semi-remorque'), (8, 'Ousmane', 'Keita (exemple)', 'Chauffeur semi-remorque'),
  (9, 'Boubacar', 'Balde (exemple)', 'Chauffeur semi-remorque'), (10, 'Alhassane', 'Conte (exemple)', 'Chauffeur semi-remorque'),
  (11, 'Mamady', 'Kaba (exemple)', 'Chauffeur semi-remorque'), (12, 'Fode', 'Cisse (exemple)', 'Chauffeur semi-remorque'),
  (13, 'Aboubacar', 'Fofana (exemple)', 'Chauffeur semi-remorque'), (14, 'Souleymane', 'Bangoura (exemple)', 'Chauffeur semi-remorque');
INSERT INTO employes_demo (n, prenom, nom, poste, quart) VALUES
  (21, 'Mariama', 'Conde (exemple)', 'Pointeur', 1), (22, 'Saidou', 'Diallo (exemple)', 'Pointeur', 2),
  (23, 'Nfaly', 'Camara (exemple)', 'Pompiste', 1), (24, 'Hawa', 'Toure (exemple)', 'Magasinier', 1),
  (25, 'Karamo', 'Kourouma (exemple)', 'Chef de poste', 1), (26, 'Djenabou', 'Bah (exemple)', 'Chef de poste', 2);
UPDATE employes_demo e SET id = public.enregistrer_employe(NULL, jsonb_build_object('employee_number', 'DEMO-EMP-S' || lpad(e.n::text, 3, '0'),
  'first_name', e.prenom, 'last_name', e.nom, 'position', e.poste, 'department', CASE WHEN e.n <= 14 THEN 'Transport' ELSE 'Exploitation' END,
  'hire_date', (current_date - 400 - e.n * 20)::text, 'phone', '+224 620 00 03 ' || lpad(e.n::text, 2, '0'), 'site_id', pg_temp.s(1),
  'notes', 'Employe fictif (exemple)'));
-- Chauffeurs : presents les jours ou ils roulent ; personnel de poste : tous
-- les jours (une absence pour maladie).
SELECT public.enregistrer_presence(e.id, x.jour, 'present', CASE x.shift WHEN 1 THEN '05:45'::time ELSE '17:45'::time END,
         CASE x.shift WHEN 1 THEN '18:15'::time END, 12, NULL, NULL,
         'Present au poste ' || CASE x.shift WHEN 1 THEN 'de jour' ELSE 'de nuit' END || ' (exemple)')
  FROM (SELECT DISTINCT jour, shift, driver FROM plan) x JOIN employes_demo e ON e.n = x.driver ORDER BY x.jour, e.n;
SELECT public.enregistrer_presence(e.id, current_date - (15 - d), CASE WHEN e.n = 23 AND d = 9 THEN 'absent' ELSE 'present' END,
         CASE WHEN e.n = 23 AND d = 9 THEN NULL WHEN e.quart = 1 THEN '05:45'::time ELSE '17:45'::time END,
         CASE WHEN e.n = 23 AND d = 9 THEN NULL WHEN e.quart = 1 THEN '18:15'::time END,
         CASE WHEN e.n = 23 AND d = 9 THEN NULL ELSE 12 END, NULL,
         CASE WHEN e.n = 23 AND d = 9 THEN 'Malade, certificat remis (exemple)' END, 'Presence au poste (exemple)')
  FROM employes_demo e, generate_series(1, 14) d WHERE e.n > 20 ORDER BY d, e.n;

-- 11.5 HSE : trois incidents (deux analyses, un clos), inspection realisee,
--      inspection planifiee.
SELECT pg_temp.agir(pg_temp.a(4));
SELECT pg_temp.garder('inc1', public.declarer_incident('presque_accident', 'minor',
  'Croisement serre avec un engin CBG dans la descente du plateau P1 (exemple)', pg_temp.j(9, '14:20'), pg_temp.e(6), pg_temp.c(6), NULL,
  pg_temp.s(1), 'Descente du plateau P1', NULL, NULL));
SELECT pg_temp.garder('inc2', public.declarer_incident('materiel', 'moderate',
  'Pneu avant gauche de DEMO-RC-0103 coupe sur une pierre (exemple)', pg_temp.j(6, '13:50'), pg_temp.e(3), pg_temp.c(3), NULL,
  pg_temp.s(1), 'Piste P1 - N''Dangara, km 14', 350000, NULL));
SELECT pg_temp.garder('inc3', public.declarer_incident('environnement', 'minor',
  'Fuite d''huile hydraulique du verin de benne de DEMO-RC-0105, sol souille sur 2 m2 (exemple)', pg_temp.j(10, '06:00'), pg_temp.e(5), pg_temp.c(5), NULL,
  pg_temp.s(1), 'Aire de stationnement P1', 150000, NULL));
SELECT public.analyser_incident(pg_temp.v('inc1'), 'Piste trop etroite au virage du km 3, absence de zone d''evitement (exemple)', NULL);
SELECT public.analyser_incident(pg_temp.v('inc2'), 'Pierres tombees des bennes sur la piste, pas de passage de niveleuse depuis 5 jours (exemple)', NULL);
SELECT public.cloturer_incident(pg_temp.v('inc2'), 'Pneu repare (DEMO-REP-S001), passage de niveleuse chaque semaine (exemple)');
SELECT pg_temp.garder('insp1', public.planifier_inspection(pg_temp.s(1), 'Inspection des pistes et merlons (exemple)', 'Ibrahima Barry (exemple)',
  current_date, 'Piste P1 - N''Dangara'));
SELECT public.realiser_inspection(pg_temp.v('insp1'), now(), 'Piste praticable, deux points a corriger (exemple)', jsonb_build_array(
  jsonb_build_object('description', 'Virage du km 3 trop etroit pour le croisement (exemple)', 'gravite', 'majeur', 'localisation', 'Km 3'),
  jsonb_build_object('description', 'Pierres sur la chaussee au km 14 (exemple)', 'gravite', 'mineur', 'localisation', 'Km 14')));
SELECT public.planifier_inspection(pg_temp.s(2), 'Inspection du front de taille P2 (exemple)', 'Ibrahima Barry (exemple)', current_date + 3, 'Front sud');

-- 11.6 Activite du jour : postes de jour ouverts (plans du 4.0), equipes,
--      rotations en cours et voyages a affecter (Dispatch, site DEMO-P1 ou P2).
-- Equipes du jour : jour P1 (camions 1-6), jour P2 (7-9), nuit P1 (4 et 10,
-- chauffeurs 11 et 13, pelle), nuit P2 (9, chauffeur 14 ; 4 et 9 ont fini leur rotation de jour). Etat vise : termine
-- (camions 4 et 9, rotation saisie sur fiche), en cours, ou affecte.
CREATE TEMP TABLE equipe_jour (shift int, site int, loader int, t int, driver int, etat text);
INSERT INTO equipe_jour VALUES
  (1, 1, 41, 1, 1, 'charge'), (1, 1, 41, 2, 2, 'charge'), (1, 1, 41, 3, 3, 'chargement'), (1, 1, 41, 4, 4, 'termine'),
  (1, 1, 41, 5, 5, 'affecte'), (1, 1, 41, 6, 6, 'affecte'),
  (1, 2, 42, 7, 7, 'charge'), (1, 2, 42, 8, 8, 'chargement'), (1, 2, 42, 9, 9, 'termine'),
  (2, 1, 43, 4, 11, 'chargement'), (2, 1, 43, 10, 13, 'affecte'),
  (2, 2, 42, 9, 14, 'affecte');
DO $$
DECLARE x record; r record; v_poste uuid; v_m uuid; v uuid; v_fiche uuid; v_tare numeric;
BEGIN
  PERFORM pg_temp.agir(pg_temp.a(4));
  FOR x IN SELECT DISTINCT shift, site, loader FROM equipe_jour ORDER BY shift, site LOOP
    v_poste := public.ouvrir_poste(current_date, pg_temp.sh(x.shift), pg_temp.s(x.site), pg_temp.a(4),
      'Consignes (exemple) : vitesse 40 km/h en charge, arrosage de la piste a 10 h et 15 h');
    FOR r IN SELECT * FROM equipe_jour WHERE shift = x.shift AND site = x.site ORDER BY t LOOP
      v_m := public.affecter_au_poste(v_poste, pg_temp.c(r.driver), pg_temp.e(r.t));
      PERFORM public.pointer_presence(v_m, true, NULL, NULL);
      v := public.creer_voyage(current_date, pg_temp.s(x.site), pg_temp.s(3), pg_temp.e(r.t), pg_temp.c(r.driver), pg_temp.e(x.loader), NULL,
        pg_temp.sh(x.shift), 'Rotation du jour (exemple)');
      IF r.etat = 'termine' THEN
        v_fiche := public.preparer_fiche('rotations', current_date, pg_temp.s(x.site), pg_temp.sh(x.shift), pg_temp.e(r.t), pg_temp.c(r.driver),
          'Pointeur du plateau (exemple)', '{"pesee":"arrivee"}'::jsonb, '[]'::jsonb);
        PERFORM public.suivre_fiche(v_fiche, 'remise', NULL, now() - interval '4 hours');
        v_tare := 16.8 + (r.t % 5) * 0.2;
        PERFORM public.saisir_rotation(v_fiche, v, pg_temp.etapes(now() - interval '3 hours 30 minutes', CASE x.site WHEN 1 THEN 22 ELSE 26 END,
          v_tare + 38.4, v_tare + 38.2, v_tare, 'DEMO-TK-J0-' || r.t, true));
      ELSIF r.etat IN ('chargement', 'charge') THEN
        PERFORM public.avancer_voyage(v, 'AT_LOADING', clock_timestamp(), NULL, '{}'::jsonb);
        PERFORM public.avancer_voyage(v, 'LOADING', clock_timestamp(), NULL, '{}'::jsonb);
        IF r.etat = 'charge' THEN
          PERFORM public.avancer_voyage(v, 'LOADED', clock_timestamp(), NULL, '{}'::jsonb);
        END IF;
      END IF;
    END LOOP;
    v_m := public.affecter_au_poste(v_poste, NULL, pg_temp.e(x.loader));
    PERFORM public.pointer_presence(v_m, true, NULL, NULL);
    -- Deux voyages planifies sans ressources : a affecter dans Dispatch.
    PERFORM public.creer_voyage(current_date, pg_temp.s(x.site), pg_temp.s(3), NULL, NULL, NULL, NULL, pg_temp.sh(x.shift),
      'Rotation a affecter (exemple)') FROM generate_series(1, 2);
  END LOOP;
END $$;
-- Plans de shift confirmes pour les 7 jours a venir (jour et nuit, P1 et P2) :
-- chaque plan cree ses voyages planifies, a affecter le jour venu.
SELECT public.confirmer_plan_shift(current_date + j, pg_temp.s(x.site), pg_temp.sh(x.sh), pg_temp.s(3), NULL, x.nb,
         'Plan de shift (exemple)', 0)
  FROM generate_series(1, 7) j, (VALUES (1, 1, 6), (1, 2, 4), (2, 1, 3), (2, 2, 2)) x(sh, site, nb) ORDER BY j, x.sh, x.site;

/* 12. Ecrans restants du menu (demonstration au DG, 2026-11-24) : contrats,
   comites, recouvrement, paiements, couts, budgets, rapports, alertes,
   flotte, preventif, demandes d'achat, moyens generaux, HSE, dispatch. */

-- 12.1 Contrat CBG : engagements, clause, rapport de performance ; comite.
SELECT pg_temp.agir(pg_temp.a(3));
SELECT pg_temp.garder('rapport_perf', public.generer_rapport_performance(pg_temp.demo_id(262, 1), current_date - 14, current_date - 8));
SELECT pg_temp.garder('comite', public.definir_comite(NULL, jsonb_build_object('contrat_id', pg_temp.demo_id(262, 1), 'date_comite', current_date - 7,
  'objet', 'Comite hebdomadaire CBG - KOGON (exemple)', 'ordre_du_jour', 'Rotations, disponibilite, ecarts de pesee, facturation (exemple)',
  'participants', 'Mamadou Diallo, Fatoumata Bah, representant CBG (exemple)',
  'statut', 'prevu'), NULL));
SELECT public.definir_comite(pg_temp.v('comite'), jsonb_build_object('contrat_id', pg_temp.demo_id(262, 1), 'date_comite', current_date - 7,
  'objet', 'Comite hebdomadaire CBG - KOGON (exemple)', 'ordre_du_jour', 'Rotations, disponibilite, ecarts de pesee, facturation (exemple)',
  'participants', 'Mamadou Diallo, Fatoumata Bah, representant CBG (exemple)',
  'proces_verbal', 'Semaine A conforme ; ecart de 1,4 t a regulariser par avoir (exemple)', 'statut', 'tenu'), 'Comite tenu, proces-verbal signe (exemple)');
SELECT public.definir_action_comite(pg_temp.v('comite'), jsonb_build_object('libelle', 'Emettre l''avoir sur le ticket de J-12 (exemple)',
  'responsable', 'Fatoumata Bah (exemple)', 'echeance', current_date - 3, 'note', 'Fait (exemple)'), 'Action decidee en comite (exemple)');
SELECT public.definir_action_comite(pg_temp.v('comite'), jsonb_build_object('libelle', 'Elargir le virage du km 3 (exemple)',
  'responsable', 'Ibrahima Barry (exemple)', 'echeance', current_date + 7, 'note', NULL), 'Action decidee en comite (exemple)');

-- 12.2 Recouvrement, paiement Neemba au montant controle, regularisation.
SELECT pg_temp.garder('paiement', public.proposer_paiement(round(283030000 * 1.18),
  'Facture Neemba DEMO-NB-2026-S001 au montant controle (exemple)', pg_temp.v('facture_neemba'), NULL));
SELECT pg_temp.agir(pg_temp.a(2));
SELECT public.decider_paiement(pg_temp.v('paiement'), true, 'Montant controle : ecart de 4 050 000 GNF HT reclame (exemple)');
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.enregistrer_execution_paiement(pg_temp.v('paiement'), current_date, 'virement', round(283030000 * 1.18), 'DEMO-VIR-NB-S001');
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.controler_paiement(pg_temp.v('paiement'), true, NULL);
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.enregistrer_regularisation(pg_temp.v('facture_neemba'), current_date, 4050000, 'avoir', 'DEMO-AV-NB-S001',
  'Avoir Neemba sur 3 h de chargeuse non pointees (exemple)');

-- 12.3 Couts et budgets du mois (GNF).
SELECT public.enregistrer_cout(current_date - x.j, x.lib, x.montant, 'GNF', NULL, pg_temp.s(1), NULL, x.ref, x.mode, 'Cout fictif (exemple)')
  FROM (VALUES (12, 'Gardiennage du parc camions, semaine A (exemple)', 3150000, 'DEMO-RECU-S001', 'especes'),
               (5, 'Gardiennage du parc camions, semaine B (exemple)', 3150000, 'DEMO-RECU-S002', 'especes'),
               (10, 'Restauration des equipes de nuit (exemple)', 2800000, 'DEMO-RECU-S003', 'especes'),
               (4, 'Location d''un groupe electrogene pour la base vie (exemple)', 6500000, 'DEMO-FAC-GE-S001', 'virement'),
               (2, 'Frais bancaires des virements CBG (exemple)', 450000, 'DEMO-BQ-S001', 'virement')) x(j, lib, montant, ref, mode);
SELECT pg_temp.agir(pg_temp.a(1));
SELECT pg_temp.garder('nature_carb', public.definir_nature_depense('DEMO-CARB', 'Carburant des engins (exemple)', true, NULL));
SELECT pg_temp.garder('nature_loc', public.definir_nature_depense('DEMO-LOC', 'Location des engins Neemba (exemple)', true, NULL));
SELECT public.definir_budget(date_trunc('month', current_date)::date, (date_trunc('month', current_date) + interval '1 month - 1 day')::date,
  pg_temp.v('nature_carb'), 'GNF', 350000000, pg_temp.s(1), 'Budget carburant du mois (exemple)', NULL, NULL);
SELECT public.definir_budget(date_trunc('month', current_date)::date, (date_trunc('month', current_date) + interval '1 month - 1 day')::date,
  pg_temp.v('nature_loc'), 'GNF', 1200000000, pg_temp.s(1), 'Budget location Neemba du mois (exemple)', NULL, NULL);

-- 12.4 (Facture carburant CBG non chargee : sa table de liens n'a pas d'identifiant,
--      la purge D-074 ne saurait pas la retirer.)

-- 12.5 Rapports figes (pieces datees et immuables).
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.figer_rapport('journalier', current_date - x.j, current_date - x.j, pg_temp.s(x.site), NULL, 'Rapport journalier (exemple)')
  FROM (VALUES (2, 1), (2, 2), (1, 1), (1, 2)) x(j, site);
SELECT public.figer_rapport('client', current_date - 14, current_date - 8, NULL, NULL, 'Rapport client CBG, semaine A (exemple)');
SELECT public.figer_rapport('loueur', current_date - 14, current_date - 8, NULL, NULL, 'Rapport loueur Neemba, semaine A (exemple)');

-- 12.6 Flotte : documents des tracteurs, plans preventifs, demandes d'achat.
SELECT pg_temp.agir(pg_temp.a(5));
SELECT public.definir_document_vehicule(NULL, jsonb_build_object('vehicle_id', pg_temp.e(t), 'document_type', x.typ,
  'document_name', x.nom || ' DEMO-RC-' || to_char(100 + t, 'FM0000') || ' (exemple)',
  'reference_number', 'DEMO-' || x.pre || '-' || to_char(100 + t, 'FM0000'), 'issue_date', (current_date - 200)::text,
  'expiry_date', (current_date + CASE WHEN t = 4 AND x.typ = 'technical_inspection' THEN 20 ELSE x.duree END)::text,
  'provider', x.prov, 'cost', x.cout, 'notes', 'Document fictif (exemple)'), NULL)
  FROM generate_series(1, 12) t,
       (VALUES ('insurance', 'Assurance', 'ASS', 165, 'Assureur (exemple)', 9500000), ('technical_inspection', 'Visite technique', 'VT', 75, 'Centre de controle (exemple)', 850000)) x(typ, nom, pre, duree, prov, cout);
-- Charge cible par camion (ecran Charge par rotation) : 38 t, depuis J-20.
SELECT public.definir_charge_cible(pg_temp.e(t), 38, 'Charge cible contractuelle de la benne de 40 t (exemple)', current_date - 20)
  FROM generate_series(1, 12) t;
SELECT public.definir_plan_preventif(NULL, jsonb_build_object('vehicle_id', pg_temp.e(t), 'title', 'Vidange et filtres (exemple)', 'maintenance_type', 'preventive',
  'description', 'Vidange moteur, filtres huile et gasoil tous les 10 000 km (exemple)', 'interval_km', 10000, 'interval_days', 90,
  'last_maintenance_km', 60000 + t * 7311, 'last_maintenance_date', (current_date - 30)::text, 'estimated_cost', 1500000), NULL)
  FROM generate_series(1, 12) t;
SELECT pg_temp.agir(pg_temp.a(6));
SELECT public.enregistrer_demande_approvisionnement(pg_temp.s(1), 'Filtres a air tracteur (exemple)', 12, 'Entretien preventif des 12 tracteurs (exemple)',
  NULL, 'piece', NULL, 'Atelier', 'Ousmane Soumah (exemple)', 'Sous 7 jours');
SELECT public.enregistrer_demande_approvisionnement(pg_temp.s(1), 'Garnitures de frein arriere (exemple)', 2, 'Reparation de DEMO-RC-0111 (exemple)',
  (SELECT id FROM articles_demo WHERE n = 4), 'jeu', pg_temp.e(11), 'Atelier', 'Ousmane Soumah (exemple)', 'Urgent');

-- 12.7 Moyens generaux : biens de la base vie.
SELECT pg_temp.agir(pg_temp.a(6));
SELECT pg_temp.garder('bien' || x.n, public.enregistrer_bien('DEMO-BIEN-S00' || x.n, x.cat, x.des, pg_temp.s(1), x.marque, NULL, NULL, NULL,
  current_date - 300, x.valeur, 36, NULL, 'bon', NULL, 'Bien fictif (exemple)'))
  FROM (VALUES (1, 'informatique', 'Ordinateur portable du chef d''exploitation (exemple)', 'Dell', 9500000),
               (2, 'equipement', 'Groupe electrogene 60 kVA de la base vie (exemple)', 'Caterpillar', 145000000),
               (3, 'mobilier', 'Bureau et armoire du poste de pesee (exemple)', NULL, 6500000),
               (4, 'equipement', 'Tablette de saisie terrain (exemple)', 'Samsung', 3500000)) x(n, cat, des, marque, valeur);
SELECT public.affecter_bien(pg_temp.v('bien1'), 'personne', 'Ibrahima Barry (exemple)', clock_timestamp(), 'DEMO-AFF-S001', NULL);
SELECT public.affecter_bien(pg_temp.v('bien4'), 'service', 'Poste de pesee DEMO-PB-P1 (exemple)', clock_timestamp(), 'DEMO-AFF-S002', NULL);

-- 12.8 HSE : EPI, risques, plan de prevention, programme d'inspection,
--      actions correctives, infraction et sanction.
SELECT pg_temp.agir(pg_temp.a(4));
SELECT public.remettre_epi(pg_temp.s(1), e.prenom || ' ' || e.nom, x.typ, 1, current_date - 40, current_date + x.duree, x.des, x.taille,
         CASE WHEN e.n <= 14 THEN pg_temp.c(e.n) END, e.id)
  FROM employes_demo e, (VALUES ('chaussures', 'Chaussures de securite S3 (exemple)', '43', 325), ('gilet', 'Gilet haute visibilite (exemple)', 'L', 140)) x(typ, des, taille, duree)
 ORDER BY e.n;
SELECT public.enregistrer_risque(NULL, pg_temp.s(1), 'Renversement de camion en descente (exemple)', 'Descente du plateau P1', 4, 3,
  'Vitesse limitee a 30 km/h par pluie, merlons de securite (exemple)', 'Ibrahima Barry (exemple)', current_date - 20, current_date + 70, 'actif', NULL);
SELECT public.enregistrer_risque(NULL, pg_temp.s(3), 'Collision au deversement sur le stock (exemple)', 'Stock N''Dangara', 3, 2,
  'Guide au sol au deversement, sens unique (exemple)', 'Karamo Kourouma (exemple)', current_date - 20, current_date + 70, 'actif', NULL);
SELECT pg_temp.garder('plan_prev', public.enregistrer_plan_prevention(NULL, pg_temp.s(1), 'Neemba, atelier mobile (exemple)',
  'Controle du freinage de DEMO-RC-0111 sur l''aire de maintenance (exemple)', 'Ecrasement sous le camion, brulure (exemple)',
  'Calage, consignation, zone balisee, EPI complets (exemple)', current_date - 2, current_date + 5, 'Chef d''equipe Neemba (exemple)', NULL, NULL));
SELECT pg_temp.agir(pg_temp.a(2));
SELECT public.signer_plan_prevention(pg_temp.v('plan_prev'));
SELECT pg_temp.agir(pg_temp.a(4));
SELECT public.definir_programme_inspection(pg_temp.s(1), 'Inspection mensuelle des pistes et merlons (exemple)', 30, 'Ibrahima Barry (exemple)',
  current_date + 26, 'Piste P1 - N''Dangara');
SELECT public.ajouter_action_inspection(pg_temp.v('insp1'), 'Elargir le virage du km 3 (exemple)', 'Ibrahima Barry (exemple)', current_date + 7, NULL);
SELECT public.ajouter_action_inspection(pg_temp.v('insp1'), 'Passage hebdomadaire de la niveleuse (exemple)', 'Karamo Kourouma (exemple)', current_date - 1, NULL);
SELECT pg_temp.garder('infraction', public.enregistrer_infraction(pg_temp.c(6), 'exces_vitesse', pg_temp.j(9, '14:15'),
  '48 km/h releves dans la descente limitee a 30 km/h (exemple)', 'constat_interne', 'Descente du plateau P1', NULL, pg_temp.e(6), NULL));
SELECT pg_temp.agir(pg_temp.a(2));
SELECT public.decider_sanction(pg_temp.v('infraction'), 'avertissement', 'Premier exces constate, rappel des consignes (exemple)', NULL);

-- 12.9 Postes du jour : evenements ; fermeture planifiee du stock.
SELECT pg_temp.agir(pg_temp.a(4));
SELECT public.consigner_evenement_poste(p.id, x.cat, x.txt, now(), NULL)
  FROM public.postes p, (VALUES ('information', 'Arrosage de la piste effectue (exemple)'), ('retard', 'File d''attente de 20 min au pont-bascule CBG (exemple)')) x(cat, txt)
 WHERE p.date_poste = current_date AND p.site_id IN (pg_temp.s(1), pg_temp.s(2)) AND p.shift_id = pg_temp.sh(1) AND p.id IN
       (SELECT id FROM public.postes WHERE date_poste = current_date AND shift_id = pg_temp.sh(1)) AND p.site_id = pg_temp.s(1);
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.declarer_fermeture_site(jsonb_build_object('site_id', pg_temp.s(3), 'debut', (current_date + 2)::text || ' 10:00+00',
  'fin', (current_date + 2)::text || ' 12:00+00', 'motif', 'Etalonnage du pont-bascule CBG DEMO-PB-ND (exemple)'));
SELECT pg_temp.agir(pg_temp.a(4));

-- 12.10 Dispatch : decision humaine sur un voyage du jour a affecter.
SELECT public.decider_affectation(t.id, 'modifiee', pg_temp.e(12), pg_temp.c(12), pg_temp.e(41),
  jsonb_build_object('camion', pg_temp.e(6), 'motif_recommandation', 'camion le plus proche du front de taille (exemple)'),
  'DEMO-RC-0106 deja en rotation : DEMO-RC-0112, libre de jour, retenu (exemple)')
  FROM (SELECT id FROM public.trips WHERE planned_date = current_date AND departure_site_id = pg_temp.s(1) AND vehicle_id IS NULL
         ORDER BY reference LIMIT 1) t;

-- 12.10 bis Documents officiels : non generes. Leur numerotation (documents_numerotation)
--       et leurs etapes n'ont pas d'identifiant uuid : la purge ne les retirerait pas et
--       la serie officielle garderait un trou. A generer en direct sur la recette.

-- 12.11 Alertes : candidates du moteur de regles limitees aux elements
--       d'exemple, et alertes saisies sur les memes faits.
SELECT pg_temp.agir(NULL);
INSERT INTO public.alerts (alert_type, regle, severity, title, message, reference_type, reference_id, vehicle_id, driver_id,
                           site_id, module, ecran, survenu_le, status)
SELECT c.regle, c.regle, c.severity, c.title, coalesce(c.message, ''), c.reference_type, c.reference_id, c.vehicle_id, c.driver_id,
       c.site_id, c.module, c.ecran, c.survenu_le, 'active'
  FROM public.v_alertes_candidates c
 WHERE c.site_id IN (pg_temp.s(1), pg_temp.s(2), pg_temp.s(3)) OR c.vehicle_id::text LIKE 'dec0de00-0103-%' OR c.driver_id::text LIKE 'dec0de00-0104-%'
 ORDER BY c.severity DESC, c.regle LIMIT 30;
INSERT INTO public.alerts (alert_type, severity, title, message, reference_type, reference_id, vehicle_id, driver_id, site_id,
                           module, ecran, survenu_le, status)
VALUES
  ('vehicle_maintenance', 'warning', 'DEMO-RC-0111 immobilise (freins) (exemple)', 'Immobilisation ouverte depuis J-3, imputee a Neemba',
   'immobilisation', pg_temp.v('immo2'), pg_temp.e(11), NULL, pg_temp.s(1), 'maintenance', 'immobilisations', pg_temp.j(3, '07:30'), 'active'),
  ('driver_license_expiry', 'info', 'Permis de Amadou Barry a renouveler (exemple)', 'Le permis expire dans 45 jours',
   'driver', pg_temp.c(7), NULL, pg_temp.c(7), pg_temp.s(1), 'drivers', 'chauffeurs', now(), 'active'),
  ('document_expiry', 'warning', 'Visite technique de DEMO-RC-0104 a renouveler (exemple)', 'Expire dans 20 jours',
   'vehicle', pg_temp.e(4), pg_temp.e(4), NULL, pg_temp.s(1), 'vehicles', 'documents', now(), 'active');

/* 13. Modules restants (demande du proprietaire, 2026-11-24). */

-- 13.1 Relances : periode anterieure J-52 a J-50 (4 camions, 12 rotations),
--      reconciliee, facturee, emise a J-45, impayee donc echue a J-15 ; deux relances.
DO $$
DECLARE d int; t int; v_fiche uuid; v_trip uuid; v_net numeric; v_tare numeric;
BEGIN
  FOR d IN 50..52 LOOP
    FOR t IN 1..4 LOOP
      PERFORM pg_temp.agir(pg_temp.a(4));
      v_trip := public.creer_voyage(current_date - d, pg_temp.s(1), pg_temp.s(3), pg_temp.e(t), pg_temp.c(t), pg_temp.e(41), NULL,
        pg_temp.sh(1), 'Rotation du mois precedent (exemple)');
      v_fiche := public.preparer_fiche('rotations', current_date - d, pg_temp.s(1), pg_temp.sh(1), pg_temp.e(t), pg_temp.c(t),
        'Pointeur du plateau (exemple)', '{"pesee":"arrivee"}'::jsonb, '[]'::jsonb);
      PERFORM public.suivre_fiche(v_fiche, 'remise', NULL, pg_temp.j(d, '06:00'));
      v_tare := 16.8 + (t % 5) * 0.2;
      v_net := 36.5 + (abs(hashtext('m' || d || '-' || t)) % 30) / 10.0;
      PERFORM public.saisir_rotation(v_fiche, v_trip, pg_temp.etapes(pg_temp.j(d, '06:30') + t * interval '7 minutes', 22,
        v_tare + v_net, v_tare + v_net - 0.1, v_tare, 'DEMO-TK-M' || d || '-' || t, true));
      PERFORM public.suivre_fiche(v_fiche, 'retournee', NULL, pg_temp.j(d, '18:00'));
      PERFORM public.terminer_saisie_fiche(v_fiche, 'Fiche saisie (exemple)');
      PERFORM pg_temp.agir(pg_temp.a(3));
      PERFORM public.valider_distance_voyage(v_trip, 22, 22, NULL, 'Releves non repris de la periode precedente : distance de reference (exemple)');
    END LOOP;
  END LOOP;
END $$;
SELECT pg_temp.agir(pg_temp.a(3));
SELECT pg_temp.garder('releve_cbg_m', (public.importer_releve_cbg_v2('DEMO-RCBG-S000', current_date - 52, current_date - 50, pg_temp.s(3),
  'releve-cbg-ndangara-mois-precedent-exemple.csv', encode(sha256(convert_to('DEMO-RCBG-S000 ' || current_date::text, 'UTF8')), 'hex'),
  (SELECT jsonb_agg(jsonb_build_object('ticket', tk.ticket, 'date', tk.mesure_le::date::text, 'immatriculation', ve.registration,
                                       'brut', tk.brut::text, 'tare', tk.tare::text) ORDER BY tk.ticket)
     FROM public.tickets_pesee_cbg tk JOIN public.trips t ON t.id = tk.trip_id JOIN public.vehicles ve ON ve.id = t.vehicle_id
    WHERE tk.ticket LIKE 'DEMO-TK-M%'),
  '[]'::jsonb) ->> 'releve_id')::uuid);
SELECT public.rapprocher_pesees(pg_temp.v('releve_cbg_m'));
SELECT pg_temp.garder('rec_m', public.ouvrir_reconciliation(pg_temp.demo_id(262, 1), current_date - 52, current_date - 50, 'recu', 2, NULL, pg_temp.s(3)));
SELECT public.cloturer_reconciliation(pg_temp.v('rec_m'));
SELECT pg_temp.garder('facture_m', public.generer_facture(pg_temp.v('rec_m'), 18, 'Transport de bauxite du ' || (current_date - 52) || ' au ' || (current_date - 50) || ' (exemple)'));
SELECT public.avancer_facture(pg_temp.v('facture_m'), 'soumettre', NULL, NULL);
SELECT pg_temp.agir(pg_temp.a(2));
SELECT public.avancer_facture(pg_temp.v('facture_m'), 'signer', NULL, NULL);
SELECT pg_temp.agir(pg_temp.a(3));
SELECT public.avancer_facture(pg_temp.v('facture_m'), 'emettre', NULL, current_date - 45);
SELECT public.relancer(pg_temp.v('facture_m'), 'email', 'Premiere relance : facture echue depuis le ' || (current_date - 15) || ' (exemple)');
SELECT public.relancer(pg_temp.v('facture_m'), 'courrier', 'Seconde relance par courrier DEMO-COURRIER-S020 (exemple)');

-- 13.2 Georeperage : zones des sites d'exemple (polygones fictifs autour des
--      coordonnees d'exemple) ; aucune position GPS.
CREATE FUNCTION pg_temp.carre(lat numeric, lon numeric, r numeric) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_build_object('type', 'Polygon', 'coordinates', jsonb_build_array(jsonb_build_array(
    jsonb_build_array(lon - r, lat - r), jsonb_build_array(lon + r, lat - r), jsonb_build_array(lon + r, lat + r),
    jsonb_build_array(lon - r, lat + r), jsonb_build_array(lon - r, lat - r)))) $$;
SELECT pg_temp.agir(pg_temp.a(1));
SELECT public.enregistrer_zone_site(NULL, pg_temp.s(x.site), x.typ, x.code, x.lib, pg_temp.carre(x.lat, x.lon, x.r), '{}'::jsonb, NULL)
  FROM (VALUES (1, 'point_chargement', 'DEMO-ZC-P1', 'Zone de chargement plateau DEMO-P1 (exemple)', 11.095, -13.815, 0.002),
               (2, 'point_chargement', 'DEMO-ZC-P2', 'Zone de chargement plateau DEMO-P2 (exemple)', 11.062, -13.790, 0.002),
               (3, 'depot_reception', 'DEMO-ZD-ND', 'Stock CBG DEMO-N''Dangara (exemple)', 11.080, -13.700, 0.003),
               (3, 'pont_bascule', 'DEMO-PB-ND', 'Pont-bascule CBG DEMO-PB-ND (exemple)', 11.0815, -13.7015, 0.0003),
               (1, 'pont_bascule', 'DEMO-PB-P1', 'Pont-bascule de depart DEMO-PB-P1 (exemple)', 11.0935, -13.8135, 0.0003)) x(site, typ, code, lib, lat, lon, r);

-- 13.3 Evenements terrain et messages courts des chauffeurs : saisis comme
--      s'ils venaient de la tablette, sans appareil ni jeton (insertion directe
--      etiquetee : les fonctions appareil_* exigent un jeton d'appareil).
INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, site_id, description, donnees,
                                             capture_le, emetteur, statut)
SELECT x.typ, 'chauffeur', x.grav, x.module, pg_temp.e(p.t), pg_temp.c(p.driver), p.trip, pg_temp.s(p.site), x.descr, x.donnees,
       p.depart + x.decalage, 'exemple:saisie-sans-appareil', x.statut
  FROM plan p
  JOIN (VALUES
    (13, 3, 1, 'pause_debut', 'information', 'trips', 'Pause repas (exemple)', '{}'::jsonb, interval '3 hours', 'non_requise'),
    (13, 3, 1, 'pause_fin', 'information', 'trips', 'Fin de pause (exemple)', '{}'::jsonb, interval '3 hours 30 minutes', 'non_requise'),
    (12, 7, 1, 'arrivee_declaree', 'information', 'trips', 'Arrivee au stock declaree par le chauffeur (exemple)', '{}'::jsonb, interval '1 hour 30 minutes', 'non_requise'),
    (11, 8, 1, 'demande_assistance', 'elevee', 'trips', 'Pneu arriere degonfle sur la piste, km 9 (exemple)', '{}'::jsonb, interval '50 minutes', 'a_qualifier'),
    (10, 2, 1, 'message_chauffeur', 'information', 'trips', NULL, '{"code": "file_pesee", "libelle": "File d''attente a la pesee (exemple)"}'::jsonb, interval '1 hour 35 minutes', 'non_requise'),
    (10, 9, 1, 'message_chauffeur', 'information', 'trips', NULL, '{"code": "attente_chargement", "libelle": "Attente au chargement (exemple)"}'::jsonb, interval '5 minutes', 'non_requise'),
    (12, 1, 1, 'message_chauffeur', 'information', 'trips', NULL, '{"code": "retard_route", "libelle": "Retard sur la route (exemple)"}'::jsonb, interval '1 hour', 'non_requise'),
    (13, 6, 1, 'message_chauffeur', 'information', 'trips', NULL, '{"code": "charge_en_route", "libelle": "Charge, en route (exemple)"}'::jsonb, interval '40 minutes', 'non_requise')
  ) x(i, t, rang, typ, grav, module, descr, donnees, decalage, statut) ON p.i = x.i AND p.t = x.t AND p.rang = x.rang AND p.shift = 1;

-- 13.4 Appareils : une tablette d'exemple en attente, sans jeton, sans engin.
INSERT INTO public.iot_devices (id, device_id, type_appareil, manufacturer, model, numero_serie, site_id, statut, motif_statut, jeton_hash, vehicle_id)
VALUES (pg_temp.demo_id(271, 1), 'DEMO-TAB-S001', 'tablette', 'Samsung', 'Galaxy Tab Active (exemple)', 'DEMO-SN-S001', pg_temp.s(1),
        'en_attente', 'Tablette d''exemple : aucune association, aucun jeton', NULL, NULL);

-- 13.5 GPS SIMULE : trois boitiers d'exemple (actifs, sans jeton : aucune
--      connexion possible), associes aux camions 0101, 0102 et 0107, avec un
--      service par jour. Les positions passent par gps_recevoir avec
--      « simulee » : la qualification les marque aberrantes, motif
--      position_simulee (jamais presentees comme reelles, CDC 26).
INSERT INTO public.iot_devices (id, device_id, type_appareil, device_type, manufacturer, model, numero_serie, site_id, statut, motif_statut, jeton_hash, vehicle_id)
SELECT pg_temp.demo_id(271, 1 + k), 'DEMO-GPS-S00' || k, 'boitier_gps', 'gps_tracker', 'Boitier d''exemple', 'Traceur simule (exemple)',
       'DEMO-SN-G00' || k, pg_temp.s(1), 'actif', 'Boitier d''exemple : positions simulees, aucun jeton', NULL, pg_temp.e(x.t)
  FROM (VALUES (1, 1), (2, 2), (3, 7)) x(k, t);
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif)
SELECT pg_temp.demo_id(271, 1 + k), pg_temp.e(x.t), 'boitier_gps', pg_temp.j(60, '00:00'), 'Association d''exemple (positions simulees)'
  FROM (VALUES (1, 1), (2, 2), (3, 7)) x(k, t);
CREATE TEMP TABLE gps_demo (k int, t int, jours int, depart timestamptz, site int, dist int);
INSERT INTO gps_demo
SELECT x.k, x.t, 15 - p.i, p.depart, p.site, p.dist FROM plan p JOIN (VALUES (1, 1), (2, 2), (3, 7)) x(k, t) ON x.t = p.t
 WHERE p.i >= 12 AND p.shift = 1 AND p.complet;
INSERT INTO public.services_appareil (appareil_id, vehicle_id, driver_id, ouvert_le, fin_prevue_le, ferme_le, motif_fermeture)
SELECT pg_temp.demo_id(271, 1 + g.k), pg_temp.e(g.t), pg_temp.c(g.t), pg_temp.j(g.jours, '06:00'), pg_temp.j(g.jours, '18:00'),
       pg_temp.j(g.jours, '18:00'), 'Fin de service (exemple)'
  FROM (SELECT DISTINCT k, t, jours FROM gps_demo) g;
-- Trajet : attente au chargement, transit vers le stock, dechargement, retour ;
-- un point toutes les 3 minutes, coordonnees d'exemple des sites.
CREATE FUNCTION pg_temp.point(site int) RETURNS numeric[] LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE site WHEN 1 THEN ARRAY[11.095, -13.815] WHEN 2 THEN ARRAY[11.062, -13.790] ELSE ARRAY[11.080, -13.700] END $$;
DO $$
DECLARE g record; v_pos jsonb; v_seq bigint := 0;
BEGIN
  FOR g IN SELECT DISTINCT k FROM gps_demo ORDER BY k LOOP
    SELECT jsonb_agg(jsonb_build_object('client_id', gen_random_uuid(), 'sequence', q.seq,
             'latitude', q.lat, 'longitude', q.lon, 'capture_le', q.quand, 'precision_m', 8, 'vitesse_kmh', q.vit, 'simulee', true) ORDER BY q.quand)
      INTO v_pos
      FROM (SELECT row_number() OVER (ORDER BY d.depart, m) AS seq, d.depart + m * interval '1 minute' AS quand,
                   CASE WHEN m < 36 THEN a[1] WHEN m < 36 + 2 * d.dist THEN a[1] + (b[1] - a[1]) * (m - 36) / (2.0 * d.dist)
                        WHEN m < 60 + 2 * d.dist THEN b[1] ELSE b[1] + (a[1] - b[1]) * least(1, (m - 60 - 2 * d.dist) / (2.0 * d.dist)) END AS lat,
                   CASE WHEN m < 36 THEN a[2] WHEN m < 36 + 2 * d.dist THEN a[2] + (b[2] - a[2]) * (m - 36) / (2.0 * d.dist)
                        WHEN m < 60 + 2 * d.dist THEN b[2] ELSE b[2] + (a[2] - b[2]) * least(1, (m - 60 - 2 * d.dist) / (2.0 * d.dist)) END AS lon,
                   CASE WHEN m < 36 OR (m >= 36 + 2 * d.dist AND m < 60 + 2 * d.dist) THEN 0 ELSE 30 END AS vit
              FROM gps_demo d, pg_temp.point(d.site) a, pg_temp.point(3) b, generate_series(0, 60 + 4 * d.dist, 3) m
             WHERE d.k = g.k) q;
    PERFORM public.gps_recevoir(pg_temp.demo_id(271, 1 + g.k), v_pos, NULL, now());
  END LOOP;
END $$;

/* 10. Finalisation : mecanique de charger.sql (7.x), sans plafond de lignes. */
SET CONSTRAINTS ALL IMMEDIATE;
SELECT pg_temp.agir(NULL);
-- File de sortie des notifications (canaux externes) : retiree avec elles.
DO $$
BEGIN
  IF to_regclass('public.notifications_sortie') IS NOT NULL THEN
    DELETE FROM public.notifications_sortie s
     USING public.notifications n
     WHERE s.notification_id = n.id AND n.user_id::text NOT LIKE 'dec0de00-%'
       AND NOT EXISTS (SELECT 1 FROM demo_avant a WHERE a.t = 'public.notifications'::regclass AND a.id = n.id::text);
  END IF;
END $$;
DELETE FROM public.notifications n
 WHERE n.user_id::text NOT LIKE 'dec0de00-%'
   AND NOT EXISTS (SELECT 1 FROM demo_avant a WHERE a.t = 'public.notifications'::regclass AND a.id = n.id::text);
-- Shifts d'exemple laisses actifs : l'activite du jour et des 7 jours a venir les utilise (Dispatch, Postes).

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
    -- alertes_actualisation : ligne unique d'horodatage du dernier calcul des
    -- alertes, mise a jour par le systeme ; ni donnee metier ni donnee reelle.
    IF n > 0 AND r.t <> 'public.sigtb_demonstration'::regclass AND r.t <> 'public.alertes_actualisation'::regclass THEN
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
      IF n > 0 AND NOT (r.t::text = ANY (ARRAY['sigtb_demonstration', 'public.sigtb_demonstration', 'incidents_journal', 'public.incidents_journal', 'interventions_journal', 'public.interventions_journal', 'alertes_actualisation', 'public.alertes_actualisation', 'positions_gps', 'public.positions_gps', 'infrastructures_site_versions', 'public.infrastructures_site_versions', 'journal_tenancy', 'public.journal_tenancy'])) THEN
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
