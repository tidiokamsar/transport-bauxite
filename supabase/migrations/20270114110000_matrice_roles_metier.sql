/*
  # SIGTB ENTERPRISE — matrice de rôles par métier (décision architecte, 2026-12-03)

  Mandat du propriétaire : « analyse approfondie de chaque rôle et profil,
  décider qui a accès à quoi ». Cette migration resserre la matrice
  role_permissions (droits par défaut de chaque rôle) selon le métier :

  1. Les quatre modules hors périmètre commercial (client_portal, ai_analytics,
     iot, esg) sortent de la matrice de tous les rôles : ils étaient refusés par
     la porte licence de toute façon (écrans hors menu ou inexistants).
  2. Les paramètres (settings) sont réservés à l'administration : le directeur,
     le manager générique et le chargé de contrats n'y accèdent plus.
  3. Chaque rôle métier garde strictement son domaine :
     - contract_manager (chargé de contrats et facturation) : dashboard,
       contracts, invoices, costs, reports, trips (consultation pesée et
       kilométrage qui alimentent la facturation et le contrôle Neemba) ;
     - accountant (comptable) : dashboard, invoices, costs, reports, trips ;
     - operations_manager (chef d'exploitation) : dashboard, planning, trips,
       vehicles, drivers, fuel, maintenance, stock, reports, gps_tracking,
       geofencing ;
     - fleet_manager (chef de parc) : dashboard, vehicles, drivers, maintenance,
       fuel, stock, planning, reports, gps_tracking, geofencing ;
     - maintenance_chief : dashboard, maintenance, stock, vehicles, reports ;
     - logistician (magasin et carburant) : dashboard, fuel, stock, purchases,
       trips, vehicles, drivers, maintenance, reports ;
     - dispatcher : dashboard, planning, trips, vehicles, drivers, reports,
       gps_tracking ;
     - driver : dashboard seulement (son outil terrain est l'application
       Android) ;
     - director et manager : lecture transverse complète hors settings ;
     - admin : inchangé (tout).
  4. Les colonnes d'écriture des modules conservés ne sont pas modifiées : la
     écriture fine reste gérée par les droits par utilisateur (D-036) et les
     fonctions serveur. Les comptes avec droits individuels (ex. BAH) ne
     changent pas : leur attribution spécifique prime sur cette matrice.
  Idempotent : rejouer ne change rien.
*/

-- 1. Modules hors périmètre commercial : sortent de tous les roles.
DELETE FROM public.role_permissions
 WHERE module IN ('client_portal', 'ai_analytics', 'iot', 'esg');

-- 2. Les parametres sont reserves a l'administration.
DELETE FROM public.role_permissions
 WHERE module = 'settings' AND role::text IN ('director', 'manager', 'contract_manager');

-- 3. Chargé de contrats et facturation : son metier, plus la consultation des
--    operations qui alimentent la facturation.
DELETE FROM public.role_permissions
 WHERE role::text = 'contract_manager'
   AND module IN ('fuel', 'hr', 'maintenance', 'planning', 'stock', 'purchases',
                  'vehicles', 'drivers', 'gps_tracking', 'geofencing');

-- 4. Comptable : la facturation et ses justificatifs.
DELETE FROM public.role_permissions
 WHERE role::text = 'accountant'
   AND module NOT IN ('dashboard', 'invoices', 'costs', 'reports', 'trips');

-- 5. Chef d'exploitation : la production, pas la finance ni le personnel.
DELETE FROM public.role_permissions
 WHERE role::text = 'operations_manager'
   AND module IN ('contracts', 'invoices', 'costs', 'hr', 'purchases', 'settings');

-- 6. Chef de parc : la flotte, pas la finance ni les achats.
DELETE FROM public.role_permissions
 WHERE role::text = 'fleet_manager'
   AND module IN ('contracts', 'invoices', 'costs', 'hr', 'purchases', 'settings');

-- 7. Chef maintenance : son atelier et les rapports.
DELETE FROM public.role_permissions
 WHERE role::text = 'maintenance_chief' AND module IN ('iot', 'ai_analytics');
INSERT INTO public.role_permissions (role, module, can_view)
SELECT 'maintenance_chief', 'reports', true
 WHERE NOT EXISTS (SELECT 1 FROM public.role_permissions
                    WHERE role::text = 'maintenance_chief' AND module = 'reports');

-- 8. Magasin et carburant : sa chaine, pas la facturation client ni le personnel.
DELETE FROM public.role_permissions
 WHERE role::text = 'logistician'
   AND module IN ('invoices', 'costs', 'hr', 'contracts', 'settings');

-- 9. Dispatcher : le dispatch et sa lecture.
DELETE FROM public.role_permissions
 WHERE role::text = 'dispatcher'
   AND module IN ('fuel', 'maintenance', 'stock', 'esg', 'ai_analytics', 'iot');

-- 10. Chauffeur : l'application web ne lui sert que d'accueil ; son outil est
--     l'application Android (un seul module pour le tableau de bord).
DELETE FROM public.role_permissions
 WHERE role::text = 'driver' AND module <> 'dashboard';
