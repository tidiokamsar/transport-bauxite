import { useEffect, useState } from 'react';
import { ChevronDown, MapPin, PanelLeftClose, PanelLeftOpen, Search, X } from 'lucide-react';
import { MENU, resoudreVue, type MenuItem } from './menu';
import { routeDeVue } from '../../routes/catalogue';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { Embleme, NOM_PRODUIT, SOUS_TITRE_PRODUIT } from '../Brand/Marque';
import { versionAffichee } from '../../lib/versionAffichee';

// Menu lateral (refonte visuelle, D-222 proposee ; sections du lot T4,
// KD-10). Graphite, une section par pilier repliable par son titre, entree
// active marquee par une barre orange, aria-current et le texte en gras
// (jamais la couleur seule). Sur ordinateur (>= 1024 px), le menu se
// replie en rail d'icones (choix garde sur le poste) ; sous 1024 px
// (tablette, telephone), c'est un tiroir ouvert par l'en-tete, ferme apres
// navigation, par le fond ou par Echap. Planification suit le droit
// `planning` (D-023), Dispatch celui des voyages (D-024).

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

const groupeDe = (vue: string) => MENU.find((m) => m.children?.some((c) => c.id === vue))?.id;

export const Sidebar = ({
  currentView: vueCourante, onViewChange, ouvert: tiroirOuvert = false, onFermer, replie = false, onBasculerReplie, onRecherche,
}: SidebarProps) => {
  const { canAccessModule } = useAuth();
  const { sites, siteId, choisirSite } = useSite();
  // Sous-page (Administration, Dispatch) : l'entree parente reste en evidence.
  const currentView = routeDeVue(vueCourante)?.parent ?? vueCourante;
  const [ouverts, setOuverts] = useState<Set<string>>(() => new Set(MENU.map((m) => m.id)));
  // Le rail ne s'applique qu'au menu fixe ; le tiroir est toujours deplie.
  const rail = replie && !tiroirOuvert;
  const version = versionAffichee();

  useEffect(() => {
    const groupe = groupeDe(currentView);
    if (groupe) setOuverts((o) => (o.has(groupe) ? o : new Set(o).add(groupe)));
  }, [currentView]);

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

  const basculer = (id: string) =>
    setOuverts((o) => {
      const n = new Set(o);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });

  const accessible = (id: string) => id === 'dashboard' || canAccessModule(resoudreVue(id));

  const entree = (item: MenuItem) => {
    const Icone = item.icon;
    const actif = currentView === item.id;
    return (
      <li key={item.id}>
        <button
          type="button"
          onClick={() => aller(item.id)}
          aria-current={actif ? 'page' : undefined}
          aria-label={rail ? item.label : undefined}
          title={rail ? item.label : undefined}
          className={`group relative flex min-h-10 w-full items-center gap-3 rounded-md text-left text-sm transition-colors ${
            rail ? 'justify-center px-0 py-2.5' : 'px-3 py-2'
          } ${
            actif
              ? 'bg-menu-survol font-semibold text-white before:absolute before:inset-y-1.5 before:left-0 before:w-1 before:rounded-r before:bg-menu-accent'
              : 'text-menu-texte hover:bg-menu-survol/70 hover:text-white'
          }`}
        >
          <Icone className={`h-[18px] w-[18px] shrink-0 ${actif ? 'text-menu-accent' : 'text-menu-texte-2 group-hover:text-menu-texte'}`} strokeWidth={1.8} aria-hidden="true" />
          {!rail && <span className="min-w-0 flex-1 truncate">{item.label}</span>}
        </button>
      </li>
    );
  };

  const section = (groupe: MenuItem) => {
    const enfants = groupe.children?.filter((c) => accessible(c.id)) ?? [];
    if (enfants.length === 0) return null;
    const ouvert = rail || ouverts.has(groupe.id);
    const contientActif = enfants.some((c) => c.id === currentView);
    return (
      <div key={groupe.id} className={rail ? 'border-t border-white/5 pt-2 first:border-0 first:pt-0' : ''}>
        {!rail && (
          <button
            type="button"
            onClick={() => basculer(groupe.id)}
            aria-expanded={ouvert}
            className="flex min-h-9 w-full items-center gap-2 rounded-md px-3 pb-1 pt-3 text-left text-xs font-semibold uppercase tracking-[0.08em] text-menu-texte-2 transition-colors hover:text-menu-texte"
          >
            <span className="flex-1 truncate">{groupe.label}</span>
            {!ouvert && contientActif && <span className="h-1.5 w-1.5 rounded-full bg-menu-accent" aria-hidden="true" />}
            <ChevronDown className={`h-3.5 w-3.5 shrink-0 transition-transform ${ouvert ? '' : '-rotate-90'}`} aria-hidden="true" />
          </button>
        )}
        {ouvert && <ul className="space-y-0.5">{enfants.map(entree)}</ul>}
      </div>
    );
  };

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
            className="ml-auto flex h-10 w-10 shrink-0 items-center justify-center rounded-md text-menu-texte hover:bg-menu-survol lg:hidden"
            aria-label="Fermer le menu"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="space-y-2 px-3 pt-3 md:hidden">
          <button
            type="button"
            onClick={() => { onFermer?.(); onRecherche?.(); }}
            className="flex min-h-10 w-full items-center gap-3 rounded-md bg-white/5 px-3 py-2 text-sm text-menu-texte transition hover:bg-menu-survol"
          >
            <Search className="h-4 w-4 text-menu-accent" aria-hidden="true" />
            <span className="flex-1 text-left">Rechercher...</span>
          </button>
          <label className="flex min-h-10 items-center gap-2 rounded-md bg-white/5 px-3 sm:hidden">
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

        <nav aria-label="Sections" className={`scrollbar-thin flex-1 space-y-1 overflow-y-auto py-3 ${rail ? 'px-2' : 'px-3'}`}>
          {MENU.map(section)}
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
