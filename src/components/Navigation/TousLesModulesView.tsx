import { useMemo, useState } from 'react';
import { Search } from 'lucide-react';
import { useAuth } from '../../contexts/AuthContext';
import { PILIERS } from '../../routes/catalogue';
import { LIBELLES_NIVEAU, ecransDuCatalogue, niveauDeVue } from '../../routes/niveaux';
import { iconeDePilier, iconeDeVue } from '../Layout/menu';
import { routeListe } from '../ui/routeur';
import { SansDonnees } from '../ui/Panneau';
import { filtrerEcrans } from './catalogueEcrans';

// « Tous les modules » (lot S1, D-260 proposee) : la liste complete des
// ecrans que le compte peut ouvrir, menu compris et ecrans ouverts depuis Mon
// travail ou un module. Rien n'est retire du produit en allegeant le menu :
// tout ecran autorise se retrouve ici, range par section et filtrable par son
// nom. Lecture de la table des routes seulement, aucune requete au serveur.

const TEINTES_NIVEAU = {
  1: 'bg-action-doux text-action-doux-texte',
  2: 'bg-surface-2 text-texte-2',
  3: 'bg-surface-2 text-texte-3',
} as const;

export const TousLesModulesView = () => {
  const { profile, voitEcran } = useAuth();
  const [filtre, setFiltre] = useState('');
  const ecrans = useMemo(() => ecransDuCatalogue(voitEcran), [voitEcran]);
  const retenus = useMemo(() => filtrerEcrans(ecrans, filtre), [ecrans, filtre]);
  const sections = PILIERS.map((p) => ({ pilier: p, ecrans: retenus.filter((r) => r.pilier === p.id) })).filter((s) => s.ecrans.length > 0);

  return (
    <div className="space-y-5">
      <div>
        <h1 className="text-2xl font-black text-texte">Tous les modules</h1>
        <p className="mt-1 text-sm text-texte-3">
          Les {ecrans.length} écrans que votre profil peut ouvrir, y compris ceux qui ne sont pas dans le menu.
        </p>
      </div>

      <label className="flex min-h-12 max-w-xl items-center gap-2 rounded-xl border border-bordure bg-surface px-3 focus-within:ring-2 focus-within:ring-action">
        <Search className="h-5 w-5 shrink-0 text-texte-3" aria-hidden="true" />
        <span className="sr-only">Filtrer les écrans</span>
        <input type="search" value={filtre} onChange={(e) => setFiltre(e.target.value)} placeholder="Filtrer par nom : facture, carburant, pneus…"
          className="min-w-0 flex-1 bg-transparent py-3 text-base text-texte outline-none placeholder:text-texte-3" />
      </label>
      <p role="status" className="text-sm text-texte-3">
        {filtre.trim() ? `${retenus.length} écran(s) pour « ${filtre.trim()} »` : `${ecrans.length} écran(s)`}
      </p>

      {sections.length === 0 ? (
        <SansDonnees message={filtre.trim() ? `Aucun écran ne correspond à « ${filtre.trim()} »` : 'Aucun écran autorisé'}
          detail={filtre.trim() ? 'Essayez un autre mot, ou effacez le filtre.' : 'Votre profil n\'ouvre aucun écran : voyez l\'administrateur.'} />
      ) : (
        <div className="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-3">
          {sections.map(({ pilier, ecrans: liste }) => {
            const IconeSection = iconeDePilier(pilier.id);
            return (
              <section key={pilier.id} aria-labelledby={`section-${pilier.id}`} className="rounded-xl border border-bordure bg-surface p-4 shadow-carte">
                <h2 id={`section-${pilier.id}`} className="mb-2 flex items-center gap-2 text-base font-bold text-texte">
                  <IconeSection className="h-5 w-5 text-texte-3" aria-hidden="true" /> {pilier.libelle}
                </h2>
                <ul className="divide-y divide-bordure">
                  {liste.map((r) => {
                    const Icone = iconeDeVue(r.vue);
                    const niveau = niveauDeVue(r.vue, profile?.role);
                    return (
                      <li key={r.vue}>
                        <a href={routeListe(r.vue)} className="flex min-h-12 items-center gap-3 rounded-md px-1 py-2 text-sm text-texte hover:bg-surface-2">
                          <Icone className="h-4 w-4 shrink-0 text-texte-3" aria-hidden="true" />
                          <span className="min-w-0 flex-1">{r.libelle}</span>
                          <span className={`shrink-0 rounded-full px-2 py-0.5 text-xs ${niveau ? TEINTES_NIVEAU[niveau] : 'bg-surface-2 text-texte-3'}`}>
                            {niveau ? LIBELLES_NIVEAU[niveau] : 'Hors menu'}
                          </span>
                        </a>
                      </li>
                    );
                  })}
                </ul>
              </section>
            );
          })}
        </div>
      )}
    </div>
  );
};
