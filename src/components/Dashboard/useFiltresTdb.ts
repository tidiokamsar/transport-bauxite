import { useMemo } from 'react';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { naviguer, useRoute } from '../ui/routeur';
import { ecrireFiltres, jourIsoLocal, lireFiltres, roleParDefaut, type FiltresTdb } from './tableauRole';

// Filtres du tableau de bord dans l'adresse (D-223 proposee) : periode,
// site, engin, role et page ; le site du contexte sert de valeur par defaut
// quand l'adresse n'en porte pas. Les autres parametres de l'adresse sont
// conserves.

const CLES = ['vue', 'du', 'au', 'site', 'engin', 'p'];

export const useFiltresTdb = () => {
  const route = useRoute();
  const { profile } = useAuth();
  const { siteId } = useSite();
  const aujourdhui = jourIsoLocal(new Date());
  const f = lireFiltres(route.requete, { role: roleParDefaut(profile?.role), site: siteId ?? '', aujourdhui });
  const autres = useMemo(() => Object.fromEntries(Object.entries(route.requete).filter(([k]) => !CLES.includes(k))), [route.requete]);
  /** Change des filtres (retour a la page 1 sauf si `page` est donne) sans empiler l'historique. */
  const changer = (m: Partial<FiltresTdb>) =>
    naviguer({ vue: route.vue, mode: 'liste', requete: ecrireFiltres({ ...f, page: 1, ...m }, autres) }, { remplacer: true });
  return { f, changer, aujourdhui };
};
