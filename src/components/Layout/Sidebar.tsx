import { useEffect, useState } from 'react';
import { ChevronDown, LogOut, Truck, X } from 'lucide-react';
import { iconeDeVue, resoudreVue } from './menu';
import { libelleDeVue } from '../../routes/catalogue';
import { entreeDeVue, libelleRole, menuMaquette, type EntreeMenuVisible, type SectionMenuVisible } from '../../routes/niveaux';
import { useAuth } from '../../contexts/AuthContext';
import { NOM_PRODUIT, SOUS_TITRE_PRODUIT } from '../Brand/Marque';
import { versionAffichee } from '../../lib/versionAffichee';
import { useCompteursEntete } from './compteursEntete';
import { DeconnexionDialog } from './DeconnexionDialog';

// Menu lateral, a l'identique des maquettes du proprietaire (D-286, habillage
// des images Carburant/Voyages retenu le 2026-12-14) : bleu nuit, logo et
// version en tete, groupes en capitales repliables, entree active pleine en
// orange (aria-current, texte en gras), pastilles rouges des validations et
// des notifications, carte de l'utilisateur en bas avec la deconnexion. Les
// ecrans rattaches a l'entree courante s'affichent sous elle. Aucun droit
// n'est decide ici : une entree s'affiche si le compte lit l'un de ses ecrans.

interface SidebarProps {
  currentView: string;
  onViewChange: (view: string) => void;
  ouvert?: boolean;
  onFermer?: () => void;
}

// Groupes en accordeon, comme la maquette tient sur un ecran : Accueil reste
// ouvert, puis un seul autre groupe (celui de l'ecran courant, ou celui que
// l'utilisateur ouvre).
const TOUJOURS_OUVERT = 'accueil';

const initiales = (nom: string | null | undefined) => {
  const mots = (nom ?? '').trim().split(/\s+/).filter(Boolean);
  if (!mots.length) return '?';
  return (mots[0][0] + (mots.length > 1 ? mots[mots.length - 1][0] : '')).toUpperCase();
};
const nomCourt = (nom: string | null | undefined) => {
  const mots = (nom ?? '').trim().split(/\s+/).filter(Boolean);
  if (mots.length < 2) return mots[0] ?? '';
  return `${mots[0][0].toUpperCase()}. ${mots.slice(1).join(' ')}`;
};

export const Sidebar = ({ currentView, onViewChange, ouvert: tiroirOuvert = false, onFermer }: SidebarProps) => {
  const { profile, voitEcran, canAccessModule } = useAuth();
  const sections = menuMaquette((id) => id === 'dashboard' || voitEcran(resoudreVue(id)));
  const entreeCourante = entreeDeVue(currentView);
  const sectionCourante = sections.find((s) => s.entrees.some((e) => e.id === entreeCourante?.id))?.id ?? null;
  const [ouvert, setOuvert] = useState<string | null>(sectionCourante);
  const [deconnexion, setDeconnexion] = useState(false);
  const compteurs = useCompteursEntete(Boolean(profile), canAccessModule('alerts'), canAccessModule('mes-validations'));
  const version = versionAffichee();

  // Le groupe de l'ecran courant s'ouvre de lui-meme.
  useEffect(() => { if (sectionCourante) setOuvert(sectionCourante); }, [sectionCourante]);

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

  const basculer = (id: string) => setOuvert((o) => (o === id ? null : id));

  const pastille = (e: EntreeMenuVisible) => {
    const n = e.badge === 'validations' ? compteurs.validations : e.badge === 'alertes' ? compteurs.alertes : null;
    if (!n) return null;
    return (
      <span className="ml-auto flex h-[22px] min-w-[22px] items-center justify-center rounded-full bg-[#e5322d] px-1.5 text-xs font-bold tabular-nums text-white"
        aria-label={`${n} en attente`}>{n > 99 ? '99+' : n}</span>
    );
  };

  const entree = (e: EntreeMenuVisible) => {
    const Icone = iconeDeVue(e.cible);
    const courante = entreeCourante?.id === e.id;
    // Ecrans listes sous l'entree courante : sa liste (maquette), plus l'ecran ouvert s'il n'y est pas.
    const listes = e.liste ? e.visibles.filter((v) => e.liste?.includes(v) || v === currentView) : e.visibles;
    const sousEcrans = courante && listes.length > 1 ? listes : [];
    // Avec ses ecrans deplies dessous, l'entree n'est pas remplie : seul l'ecran ouvert l'est.
    const actif = courante && sousEcrans.length === 0;
    return (
      <li key={e.id}>
        <button
          type="button"
          onClick={() => aller(e.cible)}
          aria-current={actif ? 'page' : undefined}
          data-vue={e.cible}
          title={e.badge === 'validations' && compteurs.detailValidations ? compteurs.detailValidations : undefined}
          className={`group flex cible-tactile w-full items-center gap-3 rounded-[10px] px-3 py-[6px] text-left text-[15.5px] leading-tight transition-colors ${
            actif ? 'bg-action font-semibold text-white shadow-[0_4px_12px_rgba(234,97,2,0.35)]'
              : courante ? 'font-semibold text-white'
                : 'text-menu-texte hover:bg-menu-survol hover:text-white'
          }`}
        >
          <Icone className={`h-5 w-5 shrink-0 ${actif ? 'text-white' : 'text-menu-texte group-hover:text-white'}`} strokeWidth={1.7} aria-hidden="true" />
          <span className="min-w-0 flex-1 truncate">{e.libelle}</span>
          {pastille(e)}
        </button>
        {sousEcrans.length > 0 && (
          <ul className="mb-1 mt-0.5 space-y-0.5 pl-1.5">
            {sousEcrans.map((v) => {
              const ici = currentView === v;
              const SousIcone = iconeDeVue(v);
              return (
                <li key={v}>
                  <button type="button" onClick={() => aller(v)} aria-current={ici ? 'page' : undefined} data-vue={v}
                    className={`flex cible-tactile w-full items-center gap-2.5 rounded-[10px] px-2.5 py-[5px] text-left text-[13.5px] leading-tight tracking-[-0.015em] transition-colors ${
                      ici ? 'bg-action font-semibold text-white shadow-[0_4px_12px_rgba(234,97,2,0.35)]' : 'text-menu-texte hover:bg-menu-survol hover:text-white'
                    }`}>
                    <SousIcone className="h-[18px] w-[18px] shrink-0" strokeWidth={1.7} aria-hidden="true" />
                    <span className="min-w-0 flex-1">{libelleDeVue(v) ?? v}</span>
                  </button>
                </li>
              );
            })}
          </ul>
        )}
      </li>
    );
  };

  const section = (s: SectionMenuVisible) => {
    const ouverte = s.id === TOUJOURS_OUVERT || ouvert === s.id;
    return (
      <div key={s.id} data-section={s.id} data-niveau={s.id} role="group" aria-labelledby={`section-menu-${s.id}`} className="border-t border-white/[0.07] pb-1.5 pt-1.5 first:border-0 first:pt-0">
        <button
          type="button"
          id={`section-menu-${s.id}`}
          onClick={() => basculer(s.id)}
          aria-expanded={ouverte}
          aria-controls={`section-liste-${s.id}`}
          className="flex w-full items-center gap-2 px-3 pb-1 pt-1 text-left text-[15.5px] uppercase tracking-wide text-menu-texte hover:text-white"
        >
          <span className="min-w-0 flex-1">{s.libelle}</span>
          {!ouverte && sectionCourante === s.id && <span className="h-1.5 w-1.5 rounded-full bg-menu-accent" aria-hidden="true" />}
          {s.id !== TOUJOURS_OUVERT && <ChevronDown className={`h-4 w-4 shrink-0 transition-transform ${ouverte ? 'rotate-180' : ''}`} aria-hidden="true" />}
        </button>
        <ul id={`section-liste-${s.id}`} hidden={!ouverte} className="space-y-0.5">{s.entrees.map(entree)}</ul>
      </div>
    );
  };

  return (
    <>
      {tiroirOuvert && <div className="fixed inset-0 z-40 bg-black/50 lg:hidden" aria-hidden="true" onClick={onFermer} />}
      <aside
        aria-label="Menu principal"
        className={`fixed inset-y-0 left-0 z-50 flex h-full w-[232px] max-w-[85vw] shrink-0 flex-col bg-menu-haut text-menu-texte shadow-2xl transition-transform duration-200 lg:static lg:z-auto lg:h-screen lg:max-w-none lg:translate-x-0 lg:shadow-none ${
          tiroirOuvert ? 'translate-x-0' : '-translate-x-full'
        }`}
      >
        <div className="flex shrink-0 items-start gap-3 px-4 pb-4 pt-3">
          <span className="flex h-[50px] w-[50px] shrink-0 items-center justify-center rounded-[12px] bg-action shadow-[0_4px_14px_rgba(234,97,2,0.45)]" aria-hidden="true">
            <Truck className="h-7 w-7 text-white" strokeWidth={2.2} />
          </span>
          <div className="min-w-0 flex-1 pt-0.5">
            <p className="text-[22px] font-extrabold leading-none tracking-tight text-white">{NOM_PRODUIT}</p>
            <p className="mt-1 truncate text-[13px] leading-tight text-menu-texte-2">{SOUS_TITRE_PRODUIT}</p>
            <p className="text-[13px] leading-tight text-menu-texte-2" title={version.detail}>v{version.numero}</p>
          </div>
          <button type="button" onClick={onFermer} aria-label="Fermer le menu"
            className="cible-telephone ml-auto flex h-10 w-10 shrink-0 items-center justify-center rounded-md text-menu-texte hover:bg-menu-survol lg:hidden">
            <X className="h-5 w-5" />
          </button>
        </div>

        <nav aria-label="Sections" className="scrollbar-thin flex-1 overflow-y-auto px-2.5 pb-2">
          {sections.map(section)}
        </nav>

        {profile && (
          <div className="flex shrink-0 items-center gap-3 border-t border-white/[0.07] px-4 py-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-action text-sm font-bold text-white" aria-hidden="true">{initiales(profile.full_name)}</span>
            <div className="min-w-0 flex-1">
              <p className="truncate text-[15px] font-semibold leading-tight text-white">{nomCourt(profile.full_name)}</p>
              <p className="truncate text-[13px] leading-tight text-menu-texte-2">{libelleRole(profile.role)}</p>
            </div>
            <button type="button" onClick={() => setDeconnexion(true)} aria-label="Se déconnecter" title="Se déconnecter"
              className="flex h-9 w-9 shrink-0 items-center justify-center rounded-md text-menu-texte hover:bg-menu-survol hover:text-white">
              <LogOut className="h-5 w-5" />
            </button>
          </div>
        )}
      </aside>
      <DeconnexionDialog ouvert={deconnexion} onFermer={() => setDeconnexion(false)} />
    </>
  );
};
