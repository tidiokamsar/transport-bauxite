import type { ReactNode } from 'react';
import { ecrireRoute, naviguer, useRoute } from '../ui/routeur';

// Ecrans fusionnes (D-139) : un seul point d'entree du menu, plusieurs
// onglets. L'onglet ouvert est dans l'adresse (?onglet=), ce qui garde les
// anciennes adresses redirigees (#/mon-poste, #/operations...) et le bouton
// retour du navigateur. Un onglet sans droit n'est pas passe au composant.

export interface OngletVue { id: string; libelle: string; contenu: () => ReactNode }

export const OngletsVue = ({ onglets }: { onglets: OngletVue[] }) => {
  const route = useRoute();
  const actif = onglets.find((o) => o.id === route.requete.onglet) ?? onglets[0];
  if (!actif) return null;
  if (onglets.length === 1) return <>{actif.contenu()}</>;
  const choisir = (id: string) => naviguer(ecrireRoute({
    vue: route.vue, mode: 'liste', requete: { ...route.requete, onglet: id === onglets[0].id ? '' : id },
  }), { remplacer: true });
  return (
    <div className="space-y-4">
      <div role="tablist" aria-label="Vues de l'écran" className="flex flex-wrap gap-2">
        {onglets.map((o) => (
          <button key={o.id} type="button" role="tab" aria-selected={o.id === actif.id} onClick={() => choisir(o.id)}
            className={`cible-telephone rounded-xl px-4 py-2 text-sm font-semibold shadow-sm transition ${o.id === actif.id ? 'bg-action text-action-texte' : 'border border-bordure bg-surface text-texte hover:border-action/50'}`}>
            {o.libelle}
          </button>
        ))}
      </div>
      <div key={actif.id}>{actif.contenu()}</div>
    </div>
  );
};
