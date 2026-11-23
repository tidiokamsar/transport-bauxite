/*
  # T2-15 : retrait des politiques d'ecriture directe des tables migrees
  (lot T2 ; decision proposee D-200)

  Perimetre : les onze tables basculees par T2 suite (migrations
  20261215090000 a 20261215120000), dont toutes les ecritures du navigateur
  passent desormais par des fonctions SECURITY DEFINER (droit de module,
  perimetre de site, liste blanche, motif, journal). Les tables des
  referentiels J1 (livraison PR #188 : contrats, comites, distances, engins,
  chauffeurs, habilitations, sites, fermetures, organisations) gardent leurs
  politiques pour l'instant : dix fichiers pgTAP anterieurs ecrivent
  directement ces tables comme jeu d'essai et doivent etre repris d'abord
  (liste dans livraisons/T2_ECRITURES_SUITE.md). Verification avant retrait
  (2026-11-23) :
    - `node scripts/compter-ecritures-directes.mjs --liste` : 0 ecriture
      directe dans src/ (seule admise : user_preferences, non concernee) ;
    - grep de `.insert(`, `.update(`, `.upsert(`, `.delete(` dans src/ hors
      tests : aucun constructeur de requete stocke en variable ;
    - synchronisation mobile : `synchroniser_saisies_mobile` (SECURITY
      DEFINER, liste blanche de fonctions) ; `fileHorsLigne.ts` ne rejoue que
      des appels RPC ;
    - aucune fonction SECURITY INVOKER n'ecrit ces tables (requete sur
      pg_proc.prosrc), hormis `update_document_status()`, heritage Bolt sans
      appelant (ni ecran, ni declencheur) ;
    - fonction d'Edge admin-utilisateurs : cle de service, hors RLS ;
      chargement de demonstration : superutilisateur, hors RLS.

  Pour chaque politique FOR ALL retiree, une politique FOR SELECT de meme
  condition est creee : la lecture reste strictement identique (une
  politique FOR ALL accordait aussi la lecture). Les politiques de lecture
  existantes ne changent pas. Aucune donnee modifiee ; aucune table supprimee.
  Idempotente (DROP POLICY IF EXISTS avant chaque CREATE POLICY).

  Retour arriere : migration inverse recreant les politiques retirees a
  l'identique (texte dans livraisons/T2_ECRITURES_SUITE.md, section 7).
*/

-- Documents d'engin (T2-07)
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.vehicle_documents;
CREATE POLICY "lecture_ecriture_module" ON public.vehicle_documents FOR SELECT TO authenticated
  USING (((public.has_module_write('vehicles') OR public.is_admin()) AND public.vehicule_permis(vehicle_id)));
DROP POLICY IF EXISTS "ecriture_module" ON public.vehicle_documents;  -- ALL

-- Cuves de carburant (T2-09)
DROP POLICY IF EXISTS "creation_module" ON public.stockages_carburant;  -- INSERT
DROP POLICY IF EXISTS "modification_module" ON public.stockages_carburant;  -- UPDATE

-- Ordres de travail et plans preventifs (T2-10)
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.maintenance_orders;
CREATE POLICY "lecture_ecriture_module" ON public.maintenance_orders FOR SELECT TO authenticated
  USING (((public.has_module_write('maintenance') OR public.is_admin()) AND public.ordre_travail_permis(site_id, vehicle_id)));
DROP POLICY IF EXISTS "ecriture_module" ON public.maintenance_orders;  -- ALL
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.maintenance_schedules;
CREATE POLICY "lecture_ecriture_module" ON public.maintenance_schedules FOR SELECT TO authenticated
  USING (((public.has_module_write('maintenance') OR public.is_admin()) AND public.vehicule_permis(vehicle_id)));
DROP POLICY IF EXISTS "ecriture_module" ON public.maintenance_schedules;  -- ALL

-- Articles et depots (T2-11)
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.stock_items;
CREATE POLICY "lecture_ecriture_module" ON public.stock_items FOR SELECT TO authenticated
  USING ((public.has_module_write('stock') OR public.is_admin()));
DROP POLICY IF EXISTS "ecriture_module" ON public.stock_items;  -- ALL
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.warehouses;
CREATE POLICY "lecture_ecriture_module" ON public.warehouses FOR SELECT TO authenticated
  USING (((public.has_module_write('stock') OR public.is_admin()) AND public.site_permis(site_id)));
DROP POLICY IF EXISTS "ecriture_module" ON public.warehouses;  -- ALL

-- Controles avant depart et reglages serveur (T2-12)
DROP POLICY IF EXISTS "administration" ON public.points_controle_depart;  -- ALL
DROP POLICY IF EXISTS "lecture_administration" ON public.settings;
CREATE POLICY "lecture_administration" ON public.settings FOR SELECT TO authenticated
  USING (public.is_admin());
DROP POLICY IF EXISTS "administration" ON public.settings;  -- ALL

-- Fiche societe, comptes, journal technique (T2-13, T2-14)
DROP POLICY IF EXISTS "ecriture_module" ON public.societe;  -- UPDATE
DROP POLICY IF EXISTS "lecture_admins_full_access" ON public.profiles;
CREATE POLICY "lecture_admins_full_access" ON public.profiles FOR SELECT TO authenticated
  USING (public.is_admin());
DROP POLICY IF EXISTS "Admins full access" ON public.profiles;  -- ALL
DROP POLICY IF EXISTS "ecriture_personnelle" ON public.quick_actions_log;  -- INSERT
