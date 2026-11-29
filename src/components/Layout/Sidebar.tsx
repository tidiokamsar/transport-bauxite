import { useEffect, useState } from 'react';
import { ChevronDown, LayoutGrid, Layers, MapPin, PanelLeftClose, PanelLeftOpen, Search, Settings2, X } from 'lucide-react';
import { iconeDeVue, resoudreVue } from './menu';
import { libelleDeVue, routeDeVue } from '../../routes/catalogue';
import { LIBELLES_NIVEAU, VUE_TOUS_LES_MODULES, menuParNiveaux, type GroupeNiveau } from '../../routes/niveaux';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { Embleme, NOM_PRODUIT, SOUS_TITRE_PRODUIT } from '../Brand/Marque';
import { versionAffichee } from '../../lib/versionAffichee';

// Menu lateral (refonte visuelle, D-222 proposee). Lot S1 (D-260 proposee) :
// trois niveaux classes par role dans src/routes/niveaux.ts. Niveau 1 « Mon
// travail » et les ecrans quotidiens du role, en tete et toujours visibles ;
// niveau 2 « Suivi et contrôle » regroupe par processus, replie ; niveau 3
// « Administration et avancé », replie, en bas ; le lien « Tous les modules »
// ouvre la liste complete des ecrans autorises. Un niveau s'ouvre de lui-meme
// quand l'ecran courant y est. Entree active marquee par une barre orange,
// aria-current et le texte en gras (jamais la couleur seule). Sur ordinateur
// (>= 1024 px), le menu se replie en rail d'icones ; sous 1024 px, c'est un
// tiroir ouvert par l'en-tete, ferme apres navigation, par le fond ou Echap.
// Aucun droit n'est decide ici : une entree s'affiche si le compte lit
// l'ecran (voitEcran : canAccessModule, ecrans editeur aux comptes editeur).

interface SidebarProps {
  currentView: string;
  onViewChange: (view: string) => void;
  ouvert?: boolean;
  onFermer?: () => void;
  /** Rail d'icones (ordinateur seulement). */
  replie?: boolean;
  onBasculerReplie?: () => void;
  /** Ouvre la recherche globale (Ctrl K). */
  onRecherche?: () => void;
}

type NiveauRepliable = 2 | 3;

export const Sidebar = ({
  currentView: vueCourante, onViewChange, ouvert: tiroirOuvert = false, onFermer, replie = false, onBasculerReplie, onRecherche,
}: SidebarProps) => {
  const { profile, voitEcran } = useAuth();
  const { sites, siteId, choisirSite } = useSite();
  const menu = menuParNiveaux(profile?.role, (id) => id === 'dashboard' || voitEcran(resoudreVue(id)));
  const auMenu = (vue: string) => menu.niveau1.includes(vue) || [...menu.niveau2, ...menu.niveau3].some((g) => g.vues.includes(vue));
  // Sous-page (Administration, Dispatch, Mon poste) : l'entree parente reste
  // en evidence, sauf si la sous-page est elle-meme au menu de ce role.
  const parent = routeDeVue(vueCourante)?.parent;
  const currentView = parent && !auMenu(vueCourante) ? parent : vueCourante;
  const niveauDeLEcran: NiveauRepliable | null = menu.niveau2.some((g) => g.vues.includes(currentView)) ? 2
    : menu.niveau3.some((g) => g.vues.includes(currentView)) ? 3 : null;
  // Niveaux 2 et 3 replies a l'arrivee ; celui de l'ecran courant s'ouvre.
  const [ouverts, setOuverts] = useState<Set<NiveauRepliable>>(() => new Set(niveauDeLEcran ? [niveauDeLEcran] : []));
  // Le rail ne s'applique qu'au menu fixe ; le tiroir est toujours deplie.
  const rail = replie && !tiroirOuvert;
  const version = versionAffichee();
  const nombre: Record<NiveauRepliable, number> = {
    2: menu.niveau2.reduce((n, g) => n + g.vues.length, 0),
    3: menu.niveau3.reduce((n, g) => n + g.vues.length, 0),
  };

  useEffect(() => {
    if (niveauDeLEcran) setOuverts((o) => (o.has(niveauDeLEcran) ? o : new Set(o).add(niveauDeLEcran)));
  }, [niveauDeLEcran]);

  useEffect(() => {
    if (!tiroirOuvert) return undefined;
    const echap = (e: KeyboardEvent) => { if (e.key === 'Escape') onFermer?.(); };
    window.addEventListener('keydown', echap);
    return () => window.removeEventListener('keydown', echap);
  }, [tiroirOuvert, onFermer]);

  const aller = (vue: string) => {
    onViewChange(vue);
    onFermer?.();
  };

  const basculer = (n: NiveauRepliable) =>
    setOuverts((o) => {
      const suite = new Set(o);
      if (suite.has(n)) suite.delete(n);
      else suite.add(n);
      return suite;
    });

  // Rail d'icones : un niveau replie s'ouvre en depliant le menu.
  const ouvrirDepuisRail = (n: NiveauRepliable) => {
    setOuverts((o) => new Set(o).add(n));
    onBasculerReplie?.();
  };

  const entree = (vue: string) => {
    const Icone = iconeDeVue(vue);
    const libelle = libelleDeVue(vue) ?? vue;
    const actif = currentView === vue;
    return (
      <li key={vue}>
        <button
          type="button"
          onClick={() => aller(vue)}
          aria-current={actif ? 'page' : undefined}
          aria-label={rail ? libelle : undefined}
          title={rail ? libelle : undefined}
          data-vue={vue}
          className={`group relative flex cible-tactile w-full items-center gap-3 rounded-md text-left text-sm transition-colors ${
            rail ? 'justify-center px-0 py-2.5' : 'px-3 py-2'
          } ${
            actif
              ? 'bg-menu-survol font-semibold text-white before:absolute before:inset-y-1.5 before:left-0 before:w-1 before:rounded-r before:bg-menu-accent'
              : 'text-menu-texte hover:bg-menu-survol/70 hover:text-white'
          }`}
        >
          <Icone className={`h-[18px] w-[18px] shrink-0 ${actif ? 'text-menu-accent' : 'text-menu-texte-2 group-hover:text-menu-texte'}`} strokeWidth={1.8} aria-hidden="true" />
          {!rail && <span className="min-w-0 flex-1 truncate">{libelle}</span>}
        </button>
      </li>
    );
  };

  const groupe = (g: GroupeNiveau) => (
    <div key={g.id} role="group" aria-labelledby={`groupe-menu-${g.id}`}>
      <p id={`groupe-menu-${g.id}`} className="px-3 pb-1 pt-2 text-xs font-medium text-menu-texte-2">{g.libelle}</p>
      <ul className="space-y-0.5">{g.vues.map(entree)}</ul>
    </div>
  );

  const niveauRepliable = (n: NiveauRepliable, groupes: GroupeNiveau[]) => {
    if (groupes.length === 0) return null;
    const ouvert = ouverts.has(n);
    const contientActif = niveauDeLEcran === n;
    const Icone = n === 2 ? Layers : Settings2;
    if (rail) {
      return (
        <div className="border-t border-white/5 pt-2">
          <button type="button" onClick={() => ouvrirDepuisRail(n)} aria-label={`${LIBELLES_NIVEAU[n]} (${nombre[n]} écrans) : déplier le menu`}
            title={`${LIBELLES_NIVEAU[n]} (${nombre[n]} écrans)`}
            className="relative flex cible-tactile w-full items-center justify-center rounded-md py-2.5 text-menu-texte-2 hover:bg-menu-survol/70 hover:text-white">
            <Icone className="h-[18px] w-[18px]" strokeWidth={1.8} aria-hidden="true" />
            {contientActif && <span className="absolute right-2 top-2 h-1.5 w-1.5 rounded-full bg-menu-accent" aria-hidden="true" />}
          </button>
        </div>
      );
    }
    return (
      <div data-niveau={n} className="border-t border-white/5 pt-2">
        <button
          type="button"
          onClick={() => basculer(n)}
          aria-expanded={ouvert}
          aria-controls={`niveau-menu-${n}`}
          className="flex cible-tactile w-full items-center gap-2 rounded-md px-3 py-2 text-left text-sm font-semibold text-menu-texte-2 transition-colors hover:text-menu-texte"
        >
          <Icone className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span className="min-w-0 flex-1 leading-tight">{LIBELLES_NIVEAU[n]}</span>
          <span className="text-xs font-normal" aria-label={`${nombre[n]} écrans`}>{nombre[n]}</span>
          {!ouvert && contientActif && <span className="h-1.5 w-1.5 rounded-full bg-menu-accent" aria-hidden="true" />}
          <ChevronDown className={`h-3.5 w-3.5 shrink-0 transition-transform ${ouvert ? '' : '-rotate-90'}`} aria-hidden="true" />
        </button>
        {/* Contenu rendu mais masque (hidden) tant que le niveau est replie : absent de l'arbre accessible et de la tabulation. */}
        <div id={`niveau-menu-${n}`} hidden={!ouvert} className="space-y-1">{groupes.map(groupe)}</div>
      </div>
    );
  };

  const catalogueActif = currentView === VUE_TOUS_LES_MODULES;
  const lienCatalogue = (
    <button
      type="button"
      onClick={() => aller(VUE_TOUS_LES_MODULES)}
      aria-current={catalogueActif ? 'page' : undefined}
      aria-label={rail ? 'Tous les modules' : undefined}
      title={rail ? 'Tous les modules' : 'Liste complète des écrans autorisés, avec un filtre'}
      className={`flex cible-tactile w-full items-center gap-3 rounded-md text-left text-sm transition-colors ${rail ? 'justify-center px-0 py-2.5' : 'px-3 py-2'} ${
        catalogueActif ? 'bg-menu-survol font-semibold text-white' : 'text-menu-texte-2 hover:bg-menu-survol/70 hover:text-white'
      }`}
    >
      <LayoutGrid className="h-[18px] w-[18px] shrink-0" strokeWidth={1.8} aria-hidden="true" />
      {!rail && <span className="min-w-0 flex-1 truncate">Tous les modules</span>}
    </button>
  );

  return (
    <>
      {tiroirOuvert && <div className="fixed inset-0 z-40 bg-black/50 lg:hidden" aria-hidden="true" onClick={onFermer} />}
      <aside
        aria-label="Menu principal"
        className={`fixed inset-y-0 left-0 z-50 flex h-full w-72 max-w-[85vw] shrink-0 flex-col border-r border-black/20 bg-menu-haut text-menu-texte shadow-2xl transition-[transform,width] duration-200 lg:static lg:z-auto lg:h-screen lg:max-w-none lg:translate-x-0 lg:shadow-none ${
          rail ? 'lg:w-[4.5rem]' : 'lg:w-64'
        } ${tiroirOuvert ? 'translate-x-0' : '-translate-x-full'}`}
      >
        <div className={`flex h-14 shrink-0 items-center gap-3 border-b border-white/5 sm:h-16 ${rail ? 'justify-center px-2' : 'px-4'}`}>
          <Embleme className="h-9 w-9 shrink-0 rounded-lg" />
          {!rail && (
            <div className="min-w-0 flex-1">
              <p className="text-lg font-bold leading-tight tracking-tight text-white">{NOM_PRODUIT}</p>
              <p className="truncate text-xs text-menu-texte-2">{SOUS_TITRE_PRODUIT}</p>
            </div>
          )}
          <button
            type="button"
            onClick={onFermer}
            className="cible-telephone ml-auto flex h-10 w-10 shrink-0 items-center justify-center rounded-md text-menu-texte hover:bg-menu-survol lg:hidden"
            aria-label="Fermer le menu"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="space-y-2 px-3 pt-3 md:hidden">
          <button
            type="button"
            onClick={() => { onFermer?.(); onRecherche?.(); }}
            className="flex cible-tactile w-full items-center gap-3 rounded-md bg-white/5 px-3 py-2 text-sm text-menu-texte transition hover:bg-menu-survol"
          >
            <Search className="h-4 w-4 text-menu-accent" aria-hidden="true" />
            <span className="flex-1 text-left">Rechercher...</span>
          </button>
          <label className="flex cible-tactile items-center gap-2 rounded-md bg-white/5 px-3 sm:hidden">
            <MapPin className="h-4 w-4 shrink-0 text-menu-accent" aria-hidden="true" />
            <span className="sr-only">Site</span>
            <select
              value={siteId ?? ''}
              onChange={(e) => choisirSite(e.target.value || null)}
              className="w-full cursor-pointer appearance-none bg-transparent py-2 text-sm font-medium text-white focus:outline-none"
            >
              <option value="" className="text-texte">Site : tous les sites</option>
              {sites.map((s) => (
                <option key={s.id} value={s.id} className="text-texte">Site : {s.name}</option>
              ))}
            </select>
            <ChevronDown className="h-4 w-4 shrink-0 text-menu-texte-2" aria-hidden="true" />
          </label>
        </div>

        <nav aria-label="Sections" className={`scrollbar-thin flex-1 space-y-2 overflow-y-auto py-3 ${rail ? 'px-2' : 'px-3'}`}>
          <div data-niveau="1" role="group" aria-label={LIBELLES_NIVEAU[1]}>
            <ul className="space-y-0.5">{menu.niveau1.map(entree)}</ul>
            <div className="mt-1">{lienCatalogue}</div>
          </div>
          {niveauRepliable(2, menu.niveau2)}
          {niveauRepliable(3, menu.niveau3)}
        </nav>

        <div className={`flex shrink-0 items-center gap-2 border-t border-white/5 py-2 ${rail ? 'flex-col px-2' : 'px-3'}`}>
          {!rail && <p className="min-w-0 flex-1 truncate font-mono text-xs text-menu-texte-2" title={version.detail}>v{version.court}</p>}
          {onBasculerReplie && (
            <button
              type="button"
              onClick={onBasculerReplie}
              aria-label={replie ? 'Déplier le menu' : 'Réduire le menu'}
              title={replie ? 'Déplier le menu' : 'Réduire le menu'}
              className="hidden h-10 w-10 shrink-0 items-center justify-center rounded-md text-menu-texte-2 hover:bg-menu-survol hover:text-white lg:flex"
            >
              {replie ? <PanelLeftOpen className="h-5 w-5" /> : <PanelLeftClose className="h-5 w-5" />}
            </button>
          )}
        </div>
      </aside>
    </>
  );
};
