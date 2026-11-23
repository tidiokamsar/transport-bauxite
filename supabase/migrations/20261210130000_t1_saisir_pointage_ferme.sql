/*
  # T1-10 (revue independante de la PR #185) : fermeture de saisir_pointage (D-193)

  `saisir_pointage(uuid, uuid, numeric, numeric, text, text, jsonb)`
  (derniere definition 20261121215000 l. 1649, accordee a authenticated
  l. 2126) ecrit dans `pointages_engins` sans heures productives et sans
  `pointage_engin_verifier` : elle contournait l'exigence T1-10. Elle n'a plus
  aucun appelant (constat : aucun appel dans `src/`, `e2e/`, ni dans la liste
  blanche de la synchronisation mobile `sync_operations_autorisees`, qui ne
  porte que `saisir_pointage_fiche`). La porte unique de saisie d'un pointage
  est `saisir_pointage_fiche` ou la FP au moteur generique, toutes deux
  gardees par `pointage_engin_verifier`.

  Le droit d'execution est retire aux comptes ; la fonction reste (aucune
  suppression), utilisable par les roles de service.
  Retour arriere : GRANT EXECUTE ... TO authenticated.
*/

REVOKE EXECUTE ON FUNCTION public.saisir_pointage(uuid, uuid, numeric, numeric, text, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.saisir_pointage(uuid, uuid, numeric, numeric, text, text, jsonb) TO service_role;
