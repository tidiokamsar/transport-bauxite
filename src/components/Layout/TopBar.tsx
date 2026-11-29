import { useEffect, useRef, useState } from 'react';
import { Bell, ChevronDown, HelpCircle, Inbox, Languages, LogOut, MapPin, Menu, Monitor, Moon, Search, ShieldCheck, Sun } from 'lucide-react';
import { LIBELLES_THEME, appliquerTheme, ecrireChoixTheme, lireChoixTheme, themeSuivant, type ChoixTheme } from '../../lib/theme';
import { useAuth } from '../../contexts/AuthContext';
import { useLanguage } from '../../contexts/LanguageContext';
import { supabase } from '../../lib/supabase';
import { DeconnexionDialog } from './DeconnexionDialog';
import { libelleShiftCourant, type EtatPoste } from '../Dispatch/controle';
import { adresseAide, aGuide, LIENS_AIDE } from '../Aide/aide';
import { useRoute } from '../ui/routeur';
import { useSite } from '../../contexts/SiteContext';
import { versionAffichee } from '../../lib/versionAffichee';
import { onMiseAJour } from '../../lib/miseAJour';
import OfflineIndicator from '../Offline/OfflineIndicator';
import { libelleRole } from '../../routes/niveaux';

// Barre superieure (refonte visuelle, D-222 proposee : salutation, recherche,
// site courant, etat du reseau, shift, version, validations, alertes, aide,
// compte), d'apres la maquette du proprietaire (2026-11-09). Date, shift et
// nombre d'alertes actives (table alerts) sont lus en base ; sans donnee, la
// puce l'indique au lieu d'inventer. D-087 : un shift n'est « en cours » que
// si une instance (postes) est ouverte ou en cours ; sinon la puce dit la
// plage horaire configuree, « non ouvert », ou « hors plage horaire ». Une
// lecture impossible n'est plus confondue avec « aucun shift defini ».
// Lot S1 (D-260 proposee) : la cloche, la boite des validations et la puce du
// shift ne menent qu'a un ecran que le compte peut ouvrir (canAccessModule) ;
// sans droit, la cloche n'est pas affichee et les alertes ne sont pas lues.

interface Shift {
  id: string;
  name: string;
  display_name: string | null;
  start_time: string;
  end_time: string;
}

const minutes = (hhmmss: string) => {
  const [h, m] = hhmmss.split(':').map(Number);
  return h * 60 + m;
};

const jourLocal = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

export const TopBar = ({
  sousTitre,
  onAllerA,
  onOuvrirMenu,
  onRecherche,
}: {
  sousTitre: string;
  onAllerA: (vue: string) => void;
  /** Ouvre le menu lateral en tiroir (sous 1024 px). */
  onOuvrirMenu?: () => void;
  /** Ouvre la recherche globale (Ctrl K). */
  onRecherche?: () => void;
}) => {
  const { profile, user, canAccessModule } = useAuth();
  const voitAlertes = canAccessModule('alerts');
  const voitValidations = canAccessModule('mes-validations');
  const { sites, siteId, choisirSite } = useSite();
  const version = versionAffichee();
  const [nouvelleVersion, setNouvelleVersion] = useState(false);
  useEffect(() => onMiseAJour(setNouvelleVersion), []);
  const route = useRoute();
  const { language, setLanguage } = useLanguage();
  const [maintenant, setMaintenant] = useState(() => new Date());
  const [shifts, setShifts] = useState<Shift[] | null>([]);
  const [instance, setInstance] = useState<{ etat: EtatPoste; shift_id: string } | null>(null);
  const [alertes, setAlertes] = useState<number | null>(null);
  const [aTraiter, setATraiter] = useState<number | null>(null);
  // Detail par categorie de la file (lot T3 : fiches, documents, pesee, kilometrage...).
  const [parCategorie, setParCategorie] = useState('');
  const [menu, setMenu] = useState<'aide' | 'profil' | null>(null);
  const [deconnexion, setDeconnexion] = useState(false);
  const zoneMenu = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const minuterie = window.setInterval(() => setMaintenant(new Date()), 60_000);
    return () => window.clearInterval(minuterie);
  }, []);

  useEffect(() => {
    if (!user) return;
    let actif = true;
    supabase
      .from('work_shifts')
      .select('id, name, display_name, start_time, end_time')
      .eq('is_active', true)
      .then(({ data, error }) => {
        if (actif) setShifts(error ? null : (data ?? []) as Shift[]);
      });
    // Instance ouverte ou en cours du jour (perimetre du profil, RLS).
    supabase
      .from('postes')
      .select('statut, shift_id')
      .eq('date_poste', jourLocal(new Date()))
      .in('statut', ['en_cours', 'ouvert'])
      .limit(1)
      .then(({ data, error }) => {
        const p = !error && Array.isArray(data) ? (data[0] as { statut: EtatPoste; shift_id: string } | undefined) : undefined;
        if (actif) setInstance(p ? { etat: p.statut, shift_id: p.shift_id } : null);
      });
    // Les alertes sont calculees par le serveur a la lecture (D-068) :
    // actualisation (sans effet si recente), puis comptage des actives.
    const lireAlertes = () =>
      supabase.rpc('actualiser_alertes').then(() => supabase
        .from('alerts')
        .select('id', { count: 'exact', head: true })
        .in('status', ['active', 'acknowledged'])
        .then(({ count, error }) => {
          if (actif) setAlertes(error ? null : count ?? 0);
        }));
    // Elements en attente de decision (D-056), calcules par le serveur.
    const lireValidations = () =>
      supabase.rpc('mes_validations').then(({ data, error }) => {
        if (!actif) return;
        const lignes = error || !Array.isArray(data) ? null : (data as { categorie: string }[]);
        setATraiter(lignes ? lignes.length : null);
        const comptes = new Map<string, number>();
        for (const l of lignes ?? []) comptes.set(l.categorie, (comptes.get(l.categorie) ?? 0) + 1);
        setParCategorie([...comptes.entries()].map(([c, n]) => `${c} ${n}`).join(', '));
      });
    const lire = () => {
      if (voitAlertes) lireAlertes();
      if (voitValidations) lireValidations();
    };
    lire();
    const minuterie = window.setInterval(lire, 60_000);
    return () => {
      actif = false;
      window.clearInterval(minuterie);
    };
  }, [user, voitAlertes, voitValidations]);

  useEffect(() => {
    const fermer = (e: MouseEvent) => {
      if (zoneMenu.current && !zoneMenu.current.contains(e.target as Node)) setMenu(null);
    };
    document.addEventListener('mousedown', fermer);
    return () => document.removeEventListener('mousedown', fermer);
  }, []);

  const [theme, setTheme] = useState<ChoixTheme>(() => lireChoixTheme());
  const changerTheme = () => {
    const t = themeSuivant(theme);
    setTheme(t);
    ecrireChoixTheme(t);
    appliquerTheme(t);
  };
  const IconeTheme = theme === 'sombre' ? Moon : theme === 'clair' ? Sun : Monitor;
  const libelleTheme = `Thème : ${LIBELLES_THEME[theme]} (choisir ${LIBELLES_THEME[themeSuivant(theme)].toLowerCase()})`;

  const prenom = profile?.full_name?.trim().split(/\s+/)[0] || 'à vous';
  const shiftInstance = instance && shifts ? shifts.find((s) => s.id === instance.shift_id) : undefined;
  const puce = libelleShiftCourant(
    shifts ? shifts.map((s) => ({ ...s, display_name: s.display_name || s.name })) : null,
    instance && shiftInstance ? { etat: instance.etat, libelle: shiftInstance.display_name || shiftInstance.name } : null,
    maintenant,
  );
  const reference = shiftInstance ?? null;
  const jour = reference ? minutes(reference.start_time) < minutes(reference.end_time) : maintenant.getHours() >= 6 && maintenant.getHours() < 18;
  const IconeShift = jour ? Sun : Moon;
  const date = maintenant.toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  const icone = 'cible-telephone relative flex h-10 w-10 shrink-0 items-center justify-center rounded-md text-texte-2 transition hover:bg-surface-2 hover:text-texte';
  const pastille = 'absolute -right-0.5 -top-0.5 flex h-5 min-w-5 items-center justify-center rounded-full px-1 text-xs font-bold tabular-nums text-white ring-2 ring-surface';

  return (
    <header className="relative z-30 flex h-14 shrink-0 items-center gap-1.5 border-b border-bordure bg-surface px-2 sm:h-16 sm:gap-2 sm:px-4 lg:px-6">
      {onOuvrirMenu && (
        <button type="button" onClick={onOuvrirMenu} className={`${icone} lg:hidden`} aria-label="Ouvrir le menu">
          <Menu className="h-6 w-6" />
        </button>
      )}
      <div className="min-w-[7rem] flex-1 px-1">
        <h1 className="truncate text-base font-bold tracking-tight text-texte sm:text-lg">Bonjour, {prenom}</h1>
        <p className="hidden truncate text-xs text-texte-3 sm:block">
          {sousTitre}<span className="hidden lg:inline"> · <span className="capitalize">{date}</span></span>
        </p>
      </div>

      <div ref={zoneMenu} className="relative flex items-center gap-1 sm:gap-1.5">
        {onRecherche && (
          <button type="button" onClick={onRecherche}
            className="hidden min-h-10 items-center gap-2 rounded-md border border-bordure bg-surface-2 px-3 text-sm text-texte-3 transition hover:border-bordure-forte hover:text-texte md:flex 2xl:w-64">
            <Search className="h-4 w-4 shrink-0" aria-hidden="true" />
            <span className="sr-only 2xl:not-sr-only 2xl:flex-1 2xl:text-left">Rechercher...</span>
            <kbd className="hidden rounded border border-bordure bg-surface px-1.5 py-0.5 font-sans text-xs text-texte-3 2xl:inline">Ctrl K</kbd>
          </button>
        )}

        <label className="hidden min-h-10 items-center gap-1.5 rounded-md border border-bordure px-2 text-sm hover:border-bordure-forte sm:flex" title="Site courant : filtre les écrans et les indicateurs">
          <MapPin className="h-4 w-4 shrink-0 text-lien" aria-hidden="true" />
          <select
            aria-label="Site courant"
            value={siteId ?? ''}
            onChange={(e) => choisirSite(e.target.value || null)}
            className="max-w-[7rem] cursor-pointer appearance-none truncate bg-transparent py-2 pr-1 font-semibold text-texte focus:outline-none lg:max-w-[12rem]"
          >
            <option value="">Tous les sites</option>
            {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
          <ChevronDown className="h-3.5 w-3.5 shrink-0 text-texte-3" aria-hidden="true" />
        </label>

        <OfflineIndicator variante="entete" />

        <span className="hidden min-h-10 items-center gap-2 rounded-md border border-bordure px-2.5 lg:flex">
          <IconeShift className={`h-5 w-5 ${puce.actif ? 'text-attention-point' : 'text-texte-3'}`} aria-hidden="true" />
          {shifts && shifts.length > 0 ? (
            canAccessModule('dispatch') ? (
              <button type="button" onClick={() => onAllerA('dispatch')} className="text-left text-sm leading-tight" title="Le shift n'est en cours que s'il est ouvert (Dispatch, onglet Shift)">
                <span className="block font-semibold text-texte">{puce.titre}</span>
                <span className="hidden text-xs text-texte-3 xl:block">{puce.detail}</span>
              </button>
            ) : (
              <span className="text-left text-sm leading-tight">
                <span className="block font-semibold text-texte">{puce.titre}</span>
                <span className="hidden text-xs text-texte-3 xl:block">{puce.detail}</span>
              </span>
            )
          ) : canAccessModule('shifts') ? (
            <button type="button" onClick={() => onAllerA('shifts')} className="text-sm text-texte-2 underline underline-offset-2 hover:text-texte">{puce.titre}</button>
          ) : (
            <span className="text-sm text-texte-2">{puce.titre}</span>
          )}
        </span>

        <span
          data-testid="version-entete"
          title={nouvelleVersion ? `${version.detail}. Une nouvelle version est prête : voir le bandeau.` : version.detail}
          className="relative hidden min-h-10 items-center whitespace-nowrap rounded-md px-2 font-mono text-xs text-texte-3 md:inline-flex"
        >
          v{version.numero}<span className="hidden xl:inline">{version.commit ? ` · ${version.commit}` : ''}</span>
          {nouvelleVersion && <span className="absolute right-0.5 top-1.5 h-2 w-2 rounded-full bg-action" aria-hidden="true" />}
          {nouvelleVersion && <span className="sr-only"> (nouvelle version disponible)</span>}
        </span>

        <span className="mx-0.5 hidden h-6 w-px bg-bordure sm:block" aria-hidden="true" />

        {voitValidations && (
          <button
            onClick={() => onAllerA('mes-validations')}
            className={icone}
            aria-label={aTraiter ? `${aTraiter} validations en attente` : 'Validations en attente'}
            title={aTraiter === null ? 'Validations indisponibles' : `${aTraiter} élément(s) à traiter${parCategorie ? ` : ${parCategorie}` : ''}`}
          >
            <Inbox className="h-5 w-5" />
            {!!aTraiter && <span className={`${pastille} bg-action`}>{aTraiter > 99 ? '99+' : aTraiter}</span>}
          </button>
        )}

        {voitAlertes && (
          <button
            onClick={() => onAllerA('alerts')}
            className={icone}
            aria-label={alertes ? `${alertes} alertes actives` : 'Alertes'}
            title={alertes === null ? 'Alertes indisponibles' : `${alertes} alerte(s) active(s)`}
          >
            <Bell className="h-5 w-5" />
            {!!alertes && <span className={`${pastille} bg-danger`}>{alertes > 99 ? '99+' : alertes}</span>}
          </button>
        )}

        <button
          type="button"
          onClick={changerTheme}
          className={`${icone} hidden lg:flex`}
          aria-label={libelleTheme}
          title={libelleTheme}
          data-testid="bascule-theme"
        >
          <IconeTheme className="h-5 w-5" />
        </button>

        <button
          onClick={() => setMenu(menu === 'aide' ? null : 'aide')}
          className={`${icone} hidden sm:flex`}
          aria-label="Aide"
          aria-expanded={menu === 'aide'}
        >
          <HelpCircle className="h-5 w-5" />
        </button>

        <button
          onClick={() => setMenu(menu === 'profil' ? null : 'profil')}
          className="ml-0.5 flex cible-tactile items-center gap-1.5 rounded-md p-0.5 pr-1 transition hover:bg-surface-2"
          aria-label="Menu utilisateur"
          aria-expanded={menu === 'profil'}
        >
          <span className="flex h-9 w-9 items-center justify-center rounded-md bg-menu-haut text-sm font-bold text-white">
            {(profile?.full_name?.trim().charAt(0) || '?').toUpperCase()}
          </span>
          <ChevronDown className="hidden h-4 w-4 text-texte-3 sm:block" />
        </button>

        {menu === 'aide' && (
          <div className="absolute right-12 top-12 z-50 w-80 max-w-[calc(100vw-1rem)] rounded-lg border border-bordure bg-surface p-4 text-sm text-texte-2 shadow-flottant">
            <p className="font-semibold text-texte">Aide</p>
            <a href={adresseAide(route.vue || 'dashboard')} target="_blank" rel="noopener" className="mt-2 block font-semibold text-lien underline underline-offset-2">
              {aGuide(route.vue || 'dashboard') ? `Guide : ${sousTitre}` : 'Centre d\'aide'}
            </a>
            <ul className="mt-2 space-y-1">
              {LIENS_AIDE.map((l) => (
                <li key={l.page}><a href={l.page} target="_blank" rel="noopener" className="text-texte-2 underline underline-offset-2 hover:text-texte">{l.libelle}</a></li>
              ))}
            </ul>
            <p className="mt-2">Recherche rapide : Ctrl K.</p>
            <p className="mt-1">Chaque indicateur affiche sa source et son heure de mise à jour. « Sans données » signifie qu'aucune saisie n'existe encore.</p>
            <p className="mt-1">Pour un accès ou un mot de passe, contactez l'administrateur de la plateforme.</p>
          </div>
        )}

        {menu === 'profil' && (
          <div className="absolute right-0 top-12 z-50 w-72 max-w-[calc(100vw-1rem)] overflow-hidden rounded-lg border border-bordure bg-surface shadow-flottant">
            <div className="border-b border-bordure px-4 py-3">
              <p className="truncate font-semibold text-texte">{profile?.full_name}</p>
              <p className="truncate text-sm text-texte-3">{user?.email}</p>
              <p className="mt-1 text-xs font-semibold uppercase tracking-wide text-lien">
                {libelleRole(profile?.role)}
              </p>
            </div>
            <p className="border-b border-bordure px-4 py-2 font-mono text-xs text-texte-3" data-testid="version-compte">{version.detail}</p>
            <button
              onClick={() => setMenu('aide')}
              className="flex w-full items-center gap-3 px-4 py-3 text-left text-texte-2 hover:bg-surface-2 sm:hidden"
            >
              <HelpCircle className="h-5 w-5" /> Aide
            </button>
            <button
              onClick={() => { setMenu(null); onAllerA('securite-compte'); }}
              className="flex w-full items-center gap-3 px-4 py-3 text-left text-texte-2 hover:bg-surface-2"
            >
              <ShieldCheck className="h-5 w-5" /> Sécurité du compte
            </button>
            <button
              type="button"
              onClick={changerTheme}
              className="flex w-full items-center gap-3 px-4 py-3 text-left text-texte-2 hover:bg-surface-2 lg:hidden"
            >
              <IconeTheme className="h-5 w-5" /> Thème : {LIBELLES_THEME[theme]}
            </button>
            <button
              onClick={() => setLanguage(language === 'fr' ? 'en' : 'fr')}
              className="flex w-full items-center gap-3 px-4 py-3 text-left text-texte-2 hover:bg-surface-2"
            >
              <Languages className="h-5 w-5" /> {language === 'fr' ? 'Langue : français' : 'Language: English'}
            </button>
            <button
              onClick={() => {
                setMenu(null);
                setDeconnexion(true);
              }}
              className="flex w-full items-center gap-3 border-t border-bordure px-4 py-3 text-left font-semibold text-danger-texte hover:bg-danger-doux"
            >
              <LogOut className="h-5 w-5" /> Se déconnecter
            </button>
          </div>
        )}
      </div>

      <DeconnexionDialog ouvert={deconnexion} onFermer={() => setDeconnexion(false)} />
    </header>
  );
};
