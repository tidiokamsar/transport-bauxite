import { useEffect, useRef, useState } from 'react';
import { Bell, ChevronDown, HelpCircle, Languages, LogOut, MapPin, Maximize, Menu, Minimize, Monitor, Moon, Search, Settings, ShieldCheck, Sun, Users } from 'lucide-react';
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
import { useCompteursEntete } from './compteursEntete';
import { aideEcran } from '../../lib/aideEcrans';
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
// Refonte D-286 (habillage des images Carburant/Voyages, 2026-12-14) : barre
// bleu nuit a l'identique de la maquette : Site, Equipe (shift), En ligne,
// date et heure, recherche, plein ecran, alertes, aide, parametres, compte.
// Les validations sont au menu (pastille), la version sous le logo.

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
  const route = useRoute();
  const aideCourante = aideEcran(route.vue || 'dashboard');
  const { language, setLanguage } = useLanguage();
  const [maintenant, setMaintenant] = useState(() => new Date());
  const [shifts, setShifts] = useState<Shift[] | null>([]);
  const [instance, setInstance] = useState<{ etat: EtatPoste; shift_id: string } | null>(null);
  const { alertes } = useCompteursEntete(Boolean(user), voitAlertes, voitValidations);
  const [pleinEcran, setPleinEcran] = useState(() => Boolean(document.fullscreenElement));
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
    return () => {
      actif = false;
    };
  }, [user]);

  useEffect(() => {
    const suivre = () => setPleinEcran(Boolean(document.fullscreenElement));
    document.addEventListener('fullscreenchange', suivre);
    return () => document.removeEventListener('fullscreenchange', suivre);
  }, []);
  const basculerPleinEcran = () => {
    if (document.fullscreenElement) void document.exitFullscreen?.();
    else void document.documentElement.requestFullscreen?.().catch(() => undefined);
  };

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

  const shiftInstance = instance && shifts ? shifts.find((s) => s.id === instance.shift_id) : undefined;
  const puce = libelleShiftCourant(
    shifts ? shifts.map((s) => ({ ...s, display_name: s.display_name || s.name })) : null,
    instance && shiftInstance ? { etat: instance.etat, libelle: shiftInstance.display_name || shiftInstance.name } : null,
    maintenant,
  );
  // Plage horaire du shift affiche : celui de l'instance ouverte, sinon celui de l'heure.
  const minutesJour = maintenant.getHours() * 60 + maintenant.getMinutes();
  const reference = shiftInstance ?? (shifts ?? []).find((s) => {
    const d = minutes(s.start_time); const f = minutes(s.end_time);
    return d < f ? minutesJour >= d && minutesJour < f : minutesJour >= d || minutesJour < f;
  });
  const heureCourte = (hhmmss: string) => `${hhmmss.slice(0, 2)}h${hhmmss.slice(3, 5) === '00' ? '' : hhmmss.slice(3, 5)}`;
  const plage = reference ? ` (${heureCourte(reference.start_time)} – ${heureCourte(reference.end_time)})` : '';
  const texteEquipe = puce.titre.startsWith('Shift ') ? `${puce.titre}${plage}` : puce.titre;
  const dateCourte = maintenant.toLocaleDateString('fr-FR', { weekday: 'short', day: '2-digit', month: 'short', year: 'numeric' });
  const date = dateCourte.charAt(0).toUpperCase() + dateCourte.slice(1);
  const heure = maintenant.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
  const initiales = (() => {
    const mots = (profile?.full_name ?? '').trim().split(/\s+/).filter(Boolean);
    return mots.length ? (mots[0][0] + (mots.length > 1 ? mots[mots.length - 1][0] : '')).toUpperCase() : '?';
  })();
  const icone = 'cible-telephone relative flex h-10 w-10 shrink-0 items-center justify-center rounded-lg text-white/90 transition hover:bg-white/10 hover:text-white';
  const pilule = 'flex h-10 items-center gap-2 rounded-[10px] border border-white/10 bg-[#070b14] px-3 text-[15px] text-white';
  const allerEquipe = canAccessModule('dispatch') ? 'dispatch' : canAccessModule('shifts') ? 'shifts' : null;

  return (
    <header className="relative z-30 flex h-14 shrink-0 items-center gap-2 bg-entete px-2 text-white sm:gap-3 sm:px-4">
      {onOuvrirMenu && (
        <button type="button" onClick={onOuvrirMenu} className={`${icone} lg:hidden`} aria-label="Ouvrir le menu">
          <Menu className="h-6 w-6" />
        </button>
      )}
      <h1 className="sr-only">{sousTitre}</h1>

      <label className={`${pilule} hidden min-w-0 sm:flex`} title="Site courant : filtre les écrans et les indicateurs">
        <MapPin className="h-5 w-5 shrink-0 text-action" aria-hidden="true" />
        <span className="whitespace-nowrap">Site :</span>
        <select
          aria-label="Site courant"
          value={siteId ?? ''}
          onChange={(e) => choisirSite(e.target.value || null)}
          className="min-w-0 max-w-[9rem] cursor-pointer appearance-none truncate bg-transparent pr-1 font-semibold text-white focus:outline-none xl:max-w-[12rem]"
        >
          <option value="" className="text-texte">Tous les sites</option>
          {sites.map((s) => <option key={s.id} value={s.id} className="text-texte">{s.name}</option>)}
        </select>
        <ChevronDown className="ml-auto h-4 w-4 shrink-0 text-white/80" aria-hidden="true" />
      </label>

      <button type="button" disabled={!allerEquipe} onClick={() => allerEquipe && onAllerA(allerEquipe)}
        className={`${pilule} hidden lg:flex`} title={`${puce.titre} : ${puce.detail}. Le shift n'est en cours que s'il est ouvert (Dispatch, onglet Shift).`}>
        <Users className={`h-5 w-5 shrink-0 ${puce.actif ? 'text-action' : 'text-white/50'}`} aria-hidden="true" />
        <span className="whitespace-nowrap">Équipe : <b className="font-semibold">{texteEquipe}</b></span>
        <span className="sr-only">, {puce.detail}</span>
        <ChevronDown className="h-4 w-4 shrink-0 text-white/80" aria-hidden="true" />
      </button>

      <OfflineIndicator variante="entete" />

      <div className="min-w-0 flex-1" />

      <p className="hidden whitespace-nowrap text-[17px] text-white xl:block" aria-label={`${date}, ${heure}`}>
        {date}<span className="mx-2.5 text-white/40">|</span>{heure}
      </p>

      <div ref={zoneMenu} className="relative flex items-center gap-0.5 sm:gap-1.5 xl:ml-6">
        {onRecherche && (
          <button type="button" onClick={onRecherche} className={icone} aria-label="Rechercher (Ctrl K)" title="Rechercher (Ctrl K)">
            <Search className="h-[22px] w-[22px]" />
          </button>
        )}
        <button type="button" onClick={basculerPleinEcran} className={`${icone} hidden md:flex`} aria-label={pleinEcran ? 'Quitter le plein écran' : 'Plein écran'} title={pleinEcran ? 'Quitter le plein écran' : 'Plein écran'}>
          {pleinEcran ? <Minimize className="h-[22px] w-[22px]" /> : <Maximize className="h-[22px] w-[22px]" />}
        </button>

        {voitAlertes && (
          <button
            onClick={() => onAllerA('alerts')}
            className={icone}
            aria-label={alertes ? `${alertes} alertes actives` : 'Alertes'}
            title={alertes === null ? 'Alertes indisponibles' : `${alertes} alerte(s) active(s)`}
          >
            <Bell className="h-[22px] w-[22px]" />
            {!!alertes && <span className="absolute right-0.5 top-0 flex h-5 min-w-5 items-center justify-center rounded-full bg-[#e5322d] px-1 text-xs font-bold tabular-nums text-white">{alertes > 99 ? '99+' : alertes}</span>}
          </button>
        )}

        <button
          onClick={() => setMenu(menu === 'aide' ? null : 'aide')}
          className={`${icone} hidden sm:flex`}
          aria-label="Aide"
          aria-expanded={menu === 'aide'}
        >
          <HelpCircle className="h-[22px] w-[22px]" />
        </button>

        <button
          type="button"
          onClick={() => (canAccessModule('settings') ? onAllerA('settings') : onAllerA('securite-compte'))}
          className={`${icone} hidden sm:flex`}
          aria-label={canAccessModule('settings') ? 'Paramètres' : 'Sécurité du compte'}
          title={canAccessModule('settings') ? 'Paramètres' : 'Sécurité du compte'}
        >
          <Settings className="h-[22px] w-[22px]" />
        </button>

        <button
          onClick={() => setMenu(menu === 'profil' ? null : 'profil')}
          className="ml-1 flex h-10 w-10 items-center justify-center rounded-full bg-action text-sm font-bold text-white transition hover:bg-action-survol"
          aria-label="Menu utilisateur"
          aria-expanded={menu === 'profil'}
        >
          {initiales}
        </button>

        {menu === 'aide' && (
          <div className="absolute right-12 top-12 z-50 w-80 max-w-[calc(100vw-1rem)] rounded-lg border border-bordure bg-surface p-4 text-sm text-texte-2 shadow-flottant">
            <p className="font-semibold text-texte">Aide</p>
            {/* Aide de l'ecran courant (D-261, D-287) : toujours joignable ici, y compris sur les pages
                reproduites a l'identique des maquettes, qui n'ont pas de lien sous le titre (D-288). */}
            {aideCourante && (
              <div className="mt-2 space-y-1 rounded-md bg-surface-2 p-2.5" data-aide-entete={route.vue}>
                <p><span className="font-semibold text-texte">À quoi sert cet écran :</span> {aideCourante.aQuoiSert}</p>
                {aideCourante.prochaineEtape && <p><span className="font-semibold text-texte">Prochaine étape :</span> {aideCourante.prochaineEtape}</p>}
              </div>
            )}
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
              className="flex w-full items-center gap-3 px-4 py-3 text-left text-texte-2 hover:bg-surface-2"
              data-testid="bascule-theme"
              title={libelleTheme}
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
