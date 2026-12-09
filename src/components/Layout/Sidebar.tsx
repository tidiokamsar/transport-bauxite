import { useEffect, useState } from 'react';
import { ChevronDown, LayoutGrid, MapPin, PanelLeftClose, PanelLeftOpen, Search, X } from 'lucide-react';
import { iconeDeVue, resoudreVue } from './menu';
import { libelleDeVue, routeDeVue } from '../../routes/catalogue';
import { SECTIONS_REPLIEES_PAR_DEFAUT, VUE_TOUS_LES_MODULES, menuParSections, type GroupeNiveau } from '../../routes/niveaux';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { Embleme, NOM_PRODUIT, SOUS_TITRE_PRODUIT } from '../Brand/Marque';
import { versionAffichee } from '../../lib/versionAffichee';

// Menu lateral (refonte D-286 sur les maquettes du proprietaire) : sections
// metier repliables (src/routes/niveaux.ts, SECTIONS_MENU), etat replie garde
// dans le navigateur, entree active pleine en orange avec aria-current et
// texte en gras (jamais la couleur seule). Sur ordinateur (>= 1024 px), le
// menu se replie en rail d'icones ; sous 1024 px, c'est un tiroir ouvert par
// l'en-tete, ferme apres navigation, par le fond ou Echap. Aucun droit n'est
// decide ici : une entree s'affiche si le compte lit l'ecran (voitEcran).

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

const CLE_SECTIONS = 'sigtb.menu.sections-repliees';

const lireRepliees = (): Set<string> => {
  try {
    const brut = window.localStorage.getItem(CLE_SECTIONS);
    if (brut) return new Set(JSON.parse(brut) as string[]);
  } catch { /* stockage indisponible : valeur par defaut */ }
  return new Set(SECTIONS_REPLIEES_PAR_DEFAUT);
};

export const Sidebar = ({
  currentView: vueCourante, onViewChange, ouvert: tiroirOuvert = false, onFermer, replie = false, onBasculerReplie, onRecherche,
}: SidebarProps) => {
  const { profile, voitEcran } = useAuth();
  const { sites, siteId, choisirSite } = useSite();
  const sections = menuParSections(profile?.role, (id) => id === 'dashboard' || voitEcran(resoudreVue(id)));
  const auMenu = (vue: string) => sections.some((g) => g.vues.includes(vue));
  // Sous-page : l'entree parente reste en evidence, sauf si la sous-page est elle-meme au menu.
  const parent = routeDeVue(vueCourante)?.parent;
  const currentView = parent && !auMenu(vueCourante) ? parent : vueCourante;
  const sectionCourante = sections.find((g) => g.vues.includes(currentView))?.id ?? null;
  const [repliees, setRepliees] = useState<Set<string>>(lireRepliees);
  const rail = replie && !tiroirOuvert;
  const version = versionAffichee();

  // La section de l'ecran courant s'ouvre d'elle-meme.
  useEffect(() => {
    if (sectionCourante) setRepliees((r) => { if (!r.has(sectionCourante)) return r; const s2 = new Set(r); s2.delete(sectionCourante); return s2; });
  }, [sectionCourante]);

  useEffect(() => {
    try { window.localStorage.setItem(CLE_SECTIONS, JSON.stringify([...repliees])); } catch { /* sans effet */ }
  }, [repliees]);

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

  const basculer = (id: string) => setRepliees((r) => {
    const s2 = new Set(r);
    if (s2.has(id)) s2.delete(id); else s2.add(id);
    return s2;
  });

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
          className={`group relative flex cible-tactile w-full items-center gap-3 rounded-lg text-left text-sm transition-colors ${
            rail ? 'justify-center px-0 py-2.5' : 'px-3 py-2'
          } ${
            actif
              ? 'bg-action font-semibold text-white shadow-sm'
              : 'text-menu-texte hover:bg-menu-survol/70 hover:text-white'
          }`}
        >
          <Icone className={`h-[18px] w-[18px] shrink-0 ${actif ? 'text-white' : 'text-menu-texte-2 group-hover:text-menu-texte'}`} strokeWidth={1.8} aria-hidden="true" />
          {!rail && <span className="min-w-0 flex-1 truncate">{libelle}</span>}
        </button>
      </li>
    );
  };

  const section = (g: GroupeNiveau) => {
    const ouverte = rail || !repliees.has(g.id);
    return (
      <div key={g.id} data-section={g.id} role="group" aria-labelledby={`section-menu-${g.id}`} className={rail ? 'border-t border-white/5 pt-2 first:border-0 first:pt-0' : ''}>
        {!rail && (
          <button
            type="button"
            id={`section-menu-${g.id}`}
            onClick={() => basculer(g.id)}
            aria-expanded={ouverte}
            aria-controls={`section-liste-${g.id}`}
            className="flex w-full items-center gap-2 rounded-md px-3 pb-1.5 pt-3 text-left text-[11px] font-bold uppercase tracking-wider text-menu-texte-2 hover:text-menu-texte"
          >
            <span className="min-w-0 flex-1">{g.libelle}</span>
            {!ouverte && sectionCourante === g.id && <span className="h-1.5 w-1.5 rounded-full bg-menu-accent" aria-hidden="true" />}
            <ChevronDown className={`h-3.5 w-3.5 shrink-0 transition-transform ${ouverte ? '' : '-rotate-90'}`} aria-hidden="true" />
          </button>
        )}
        {rail && <span id={`section-menu-${g.id}`} className="sr-only">{g.libelle}</span>}
        <ul id={`section-liste-${g.id}`} hidden={!ouverte} className="space-y-0.5">{g.vues.map(entree)}</ul>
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
      className={`flex cible-tactile w-full items-center gap-3 rounded-lg text-left text-sm transition-colors ${rail ? 'justify-center px-0 py-2.5' : 'px-3 py-2'} ${
        catalogueActif ? 'bg-action font-semibold text-white' : 'text-menu-texte-2 hover:bg-menu-survol/70 hover:text-white'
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

        <nav aria-label="Sections" className={`scrollbar-thin flex-1 space-y-1 overflow-y-auto py-2 ${rail ? 'px-2' : 'px-3'}`}>
          {sections.map(section)}
          <div className="border-t border-white/5 pt-2">{lienCatalogue}</div>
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
