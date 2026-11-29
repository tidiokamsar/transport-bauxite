-- D-245 : validation par le proprietaire (2026-11-29) des seuils, fenetres,
-- poids et bornes de fiabilite des previsions (D-244), valeurs inchangees.
-- Chaque parametre encore « a confirmer » recoit une ligne de journal
-- (avant = apres, motif date) puis passe a confirme. Rejouable : un parametre
-- deja confirme (ou modifie depuis) n'est pas touche.

INSERT INTO public.previsions_parametres_journal (code, avant, apres, motif, auteur)
SELECT p.code, p.valeur, p.valeur,
       'Validation du proprietaire le 2026-11-29 (D-245), valeur proposee conservee', NULL
  FROM public.previsions_parametres p
 WHERE p.a_confirmer;

UPDATE public.previsions_parametres
   SET a_confirmer = false, modifie_le = now()
 WHERE a_confirmer;
