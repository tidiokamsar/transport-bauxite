import { useCallback, useState, type ReactNode } from 'react';
import { ContexteOnglets } from './ongletsContexte';
import { ecrireRoute, naviguer, useRoute } from '../ui/routeur';

// Ecrans fusionnes (D-139) : un seul point d'entree du menu, plusieurs
// onglets. L'onglet ouvert est dans l'adresse (?onglet=), ce qui garde les
// anciennes adresses redirigees (#/mon-poste, #/operations...) et le bouton
// retour du navigateur. Un onglet sans droit n'est pas passe au composant.
// Maquettes D-286 : la barre d'onglets se place sous le titre de l'ecran.
// Le premier TitreModule de l'onglet la reclame ; sans titre, elle reste en tete.

export interface OngletVue { id: string; libelle: string; contenu: () => ReactNode }

export const OngletsVue = ({ onglets }: { onglets: OngletVue[] }) => {
  const route = useRoute();
  const [titulaire, setTitulaire] = useState<string | null>(null);
  const reclamer = useCallback((id: string) => setTitulaire((t) => t ?? id), []);
  const liberer = useCallback((id: string) => setTitulaire((t) => (t === id ? null : t)), []);
  const actif = onglets.find((o) => o.id === route.requete.onglet) ?? onglets[0];
  if (!actif) return null;
  if (onglets.length === 1) return <>{actif.contenu()}</>;
  const choisir = (id: string) => naviguer(ecrireRoute({
    vue: route.vue, mode: 'liste', requete: { ...route.requete, onglet: id === onglets[0].id ? '' : id },
  }), { remplacer: true });
  const barre = (
    <div role="tablist" aria-label="Vues de l'écran" className="flex flex-wrap gap-2">
      {onglets.map((o) => (
        <button key={o.id} type="button" role="tab" aria-selected={o.id === actif.id} onClick={() => choisir(o.id)}
          className={`cible-telephone rounded-xl px-4 py-2 text-sm font-semibold shadow-sm transition ${o.id === actif.id ? 'bg-action text-action-texte' : 'border border-bordure bg-surface text-texte hover:border-action/50'}`}>
          {o.libelle}
        </button>
      ))}
    </div>
  );
  return (
    <ContexteOnglets.Provider value={{ barre, titulaire, reclamer, liberer }}>
      <div className="space-y-4">
        {titulaire === null && barre}
        <div key={actif.id}>{actif.contenu()}</div>
      </div>
    </ContexteOnglets.Provider>
  );
};
