import { useMemo } from 'react';
import { supabase } from '../../lib/supabase';
import { ecrireRoute } from '../ui/routeur';
import { PageEtiquettes, type Etiquette } from '../Scan/EtiquettesQr';
import { cheminFicheArticle, contenuQr } from '../Scan/codesScan';
import { useLecture } from '../Pneus/socle';
import { VUE_STOCK } from './stock';

// Etiquettes QR des articles de stock (D-219) : etiquette unitaire depuis la
// fiche (?article=<id>) ou planche A4 des articles actifs. Le QR porte
// l'adresse de la fiche ; l'item_code est imprime en clair.

interface LigneArticle { id: string; item_code: string; name: string; unit_of_measure: string | null; active: boolean | null }

const COLONNES = 'id, item_code, name, unit_of_measure, active';

export const EtiquettesStock = ({ article }: { article?: string }) => {
  const l = useLecture<LigneArticle>(
    () => (article ? supabase.from('stock_items').select(COLONNES).eq('id', article) : supabase.from('stock_items').select(COLONNES).order('item_code')),
    'articles', [article],
  );
  const origine = window.location.origin;
  const candidats = useMemo<Etiquette[] | null>(() => {
    if (!l.lignes) return null;
    const lignes = article ? l.lignes.filter((a) => a.id === article) : l.lignes.filter((a) => a.active !== false);
    return lignes.filter((a) => a.item_code).map((a) => ({
      id: a.id, contenu: contenuQr(origine, 'article', a.id), code: a.item_code,
      lignes: [a.name, a.unit_of_measure ? `Unité : ${a.unit_of_measure}` : ''].filter(Boolean),
    }));
  }, [l.lignes, article, origine]);

  return (
    <PageEtiquettes
      titre={article ? 'Étiquette QR de l’article' : 'Étiquettes QR des articles'}
      description="Le QR ouvre la fiche de l’article dans SIGTB ; le code article imprimé en clair se saisit à la main si la caméra manque."
      retour={article
        ? { vers: cheminFicheArticle(article), libelle: 'Retour à la fiche' }
        : { vers: ecrireRoute({ vue: VUE_STOCK, mode: 'liste', requete: { onglet: 'articles' } }), libelle: 'Retour aux articles' }}
      candidats={candidats} erreur={l.erreur || undefined} unitaire={Boolean(article)}
      vide={article ? 'Article introuvable dans vos sites autorisés.' : 'Aucun article actif dans vos sites autorisés.'}
    />
  );
};
