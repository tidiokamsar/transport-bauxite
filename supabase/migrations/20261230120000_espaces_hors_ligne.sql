/*
  # Espaces par metier sur telephone : saisies terrain hors ligne (lot M5, D-230)

  Etend la liste blanche unique `sync_operations_autorisees` (20261202100000)
  aux saisies terrain des espaces « Mon travail » qui ne passaient pas encore
  par la file hors ligne de la PWA (emetteur `compte` seul). Aucune fonction
  n'est modifiee ; aucune table n'est creee.

  Idempotence : la porte `synchroniser_saisies_mobile` / `sync_traiter_lot`
  (20261219000000) enregistre chaque operation par (emetteur, client_id) et
  repond `deja_recu` a un renvoi, sans rappeler la fonction. Chaque fonction
  retenue est de plus sure au rejeu metier :
  - saisir_fiche_rotation, saisir_fiche_generique, saisir_fiche_pesee_agent :
    verrou de version de la fiche (`fiche_verrou`, p_version) ; une fiche deja
    saisie (saisie_terminee, a_controler) ou protegee est refusee en 22023,
    code d'arbitrage : jamais de double saisie ni d'ecrasement silencieux ;
  - saisir_releve_compteur : un releve deja saisi pour le meme voyage et le
    meme moment est refuse (22023) ; verrou de l'engin et controle de
    coherence du compteur ;
  - inspecter_pneu_detail : idempotente par sa propre cle `p_cle_client`
    (pneu_requete_rejouee / pneu_requete_memoriser).
  Une seule signature par fonction (exigence de sync_executer_operation),
  verifiee par le test pgTAP 196.

  Additive et idempotente (ON CONFLICT DO UPDATE). Retour arriere :
  UPDATE public.sync_operations_autorisees SET actif = false WHERE fonction IN (...).
*/

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('saisir_fiche_rotation', 'cycle_fiches', 'arbitrage', ARRAY['22023', '23505', '23503', '23P01', '40001'],
   'Saisie complete d''une fiche de rotation (FR) depuis l''espace Production : refusee si la fiche est deja saisie ou a change de version', 'D-230', ARRAY['compte']),
  ('saisir_fiche_generique', 'cycle_fiches', 'arbitrage', ARRAY['22023', '23505', '23503', '23P01', '40001'],
   'Saisie complete d''une fiche du moteur generique (D-170) : refusee si la fiche est deja saisie ou a change de version', 'D-230', ARRAY['compte']),
  ('saisir_fiche_pesee_agent', 'cycle_fiches', 'arbitrage', ARRAY['22023', '23505', '23503', '23P01', '40001'],
   'Saisie du releve de pesee de l''agent KOGON (FCBG, D-145) : refusee si la fiche est deja saisie ou a change de version', 'D-230', ARRAY['compte']),
  ('saisir_releve_compteur', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Releve kilometrique d''un voyage : refuse si le meme moment est deja releve pour ce voyage', 'D-230', ARRAY['compte']),
  ('inspecter_pneu_detail', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Inspection detaillee d''un pneu (mesures, constats) : idempotente par sa cle client p_cle_client', 'D-230', ARRAY['compte'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision,
  emetteurs = EXCLUDED.emetteurs, actif = true;
