import { useCallback, useEffect, useMemo, useState } from 'react';
import { BarChart3, Briefcase, ChevronRight, CircleDot, Fuel, Package, Pickaxe, Route, ShieldCheck, Star, Truck, Wallet, Wrench, type LucideIcon } from 'lucide-react';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { espaceDuRole } from '../../routes/niveaux';
import { Provenance } from '../ui/Panneau';
import { ecrireRoute, naviguer, useRoute } from '../ui/routeur';
import { BoutonScanner } from '../Scan/Scanner';
import { TEINTES_CARTE, styleCarte } from '../ui/CarteIndicateur';
import {
  choisirEspace, espacesDisponibles, lireEspaceDefaut, memoriserEspaceDefaut, routeTableauMetier, tuilesVisibles,
  type DefCompteur, type DefPremier, type Droits, type Espace, type Tuile,
} from './espaces';
import { compter, lirePremier, type Compte } from './compteurs';

// Espaces par metier (lot M5, D-230) : une colonne sur telephone, gros
// boutons (>= 48 px), un compteur reel par tuile. L'espace propose se deduit
// des droits du compte ; le choix courant est dans l'adresse (?espace=), le
// defaut est memorise sur ce poste, sinon celui du role (lot S1, D-260
// proposee). Chaque tuile ouvre l'ecran existant ; « Affecter un camion »
// ouvre le Dispatch sur le premier voyage du jour a affecter.

const CARTE = 'flex min-h-[72px] w-full items-center gap-3 rounded-2xl border border-bordure p-4 text-left shadow-carte transition hover:border-bordure-forte hover:shadow-flottant focus:outline-none focus-visible:ring-2 focus-visible:ring-action';

const ICONES_ESPACE: Record<string, LucideIcon> = {
  Production: Pickaxe, Dispatch: Route, Parc: Truck, Carburant: Fuel, Magasin: Package, Pneus: CircleDot,
  Maintenance: Wrench, Finance: Wallet, Direction: Briefcase, HSE: ShieldCheck,
};

// Maquette « Mon travail » (D-286) : tuile teintee, icone ronde a gauche, deduites du libelle.
const pastille = (libelle: string) => {
  const st = styleCarte(libelle);
  const t = TEINTES_CARTE[st.teinte];
  return { fond: t.fond, icone: <span className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full ${t.pastille} ${t.icone}`} aria-hidden="true"><st.Icone className="h-5 w-5" /></span> };
};

const Compteur = ({ t, compte, validations }: { t: Tuile; compte?: Compte; validations: number | null }) => {
  if (t.compteur === 'validations') {
    return <span className="min-w-[3rem] text-right text-2xl font-black text-texte" aria-label={`${validations ?? 'indisponible'} élément(s) en attente`}>{validations ?? '-'}</span>;
  }
  if (!t.compteur) {
    return <span className="min-w-[3rem] text-right text-2xl font-black text-texte-3" title={t.sansCompteur} aria-label={`Sans compteur. ${t.sansCompteur ?? ''}`}>-</span>;
  }
  const libelle = t.compteur.libelle;
  if (!compte) return <span className="min-w-[3rem] text-right text-sm text-texte-3" role="status">…</span>;
  if (compte.n === null) {
    return <span className="min-w-[3rem] text-right text-2xl font-black text-texte-3" title={`Compteur indisponible : ${compte.erreur ?? ''}`} aria-label={`Compteur indisponible : ${compte.erreur ?? ''}`}>-</span>;
  }
  return <span className="min-w-[3rem] text-right text-2xl font-black text-texte" title={libelle} aria-label={`${compte.n} ${libelle}`}>{compte.n}</span>;
};

const CarteTuile = ({ t, compte, validations, vers }: { t: Tuile; compte?: Compte; validations: number | null; vers?: string }) => {
  const p = pastille(t.libelle);
  const corps = (<>
    {p.icone}
    <span className="min-w-0 flex-1">
      <span className="block text-base font-bold text-texte">{t.libelle}</span>
      <span className="block text-xs text-texte-3">{t.compteur && t.compteur !== 'validations' ? t.compteur.libelle : t.aide}</span>
    </span>
  </>);
  if (t.scanner) {
    return (
      <li className={`${CARTE} ${p.fond}`} data-tuile={t.id}>
        {corps}
        <BoutonScanner contexte={t.scanner} />
        <Compteur t={t} compte={compte} validations={validations} />
      </li>
    );
  }
  return (
    <li data-tuile={t.id}>
      <a href={vers ?? t.vers} className={`${CARTE} ${p.fond}`}>
        {corps}
        <Compteur t={t} compte={compte} validations={validations} />
        <ChevronRight className="h-5 w-5 shrink-0 text-texte-3" aria-hidden="true" />
      </a>
    </li>
  );
};

export const EspacesMetier = ({ validations }: { validations: number | null }) => {
  const { user, profile, hasPermission, voitEcran } = useAuth();
  const { siteId } = useSite();
  const route = useRoute();
  const role = profile?.role ?? null;
  const droits = useMemo<Droits>(() => ({ peutLire: voitEcran, a: (m, a) => hasPermission(m, a), role }), [voitEcran, hasPermission, role]);
  const dispo = useMemo(() => espacesDisponibles(droits), [droits]);
  const [defaut, setDefaut] = useState<string | null>(() => lireEspaceDefaut(user?.id));
  useEffect(() => { setDefaut(lireEspaceDefaut(user?.id)); }, [user?.id]);
  const espace = choisirEspace(dispo, route.requete.espace, defaut, espaceDuRole(role));
  const tuiles = useMemo(() => (espace ? tuilesVisibles(espace, droits) : []), [espace, droits]);
  const [comptes, setComptes] = useState<Record<string, Compte>>({});
  const [liens, setLiens] = useState<Record<string, string>>({});
  const [heure, setHeure] = useState<Date | null>(null);
  const [note, setNote] = useState('');

  const cleTuiles = tuiles.map((t) => t.id).join(',');
  const lire = useCallback(async () => {
    setComptes({});
    const [paires, premiers] = await Promise.all([
      Promise.all(tuiles.filter((t) => t.compteur && t.compteur !== 'validations')
        .map(async (t) => [t.id, await compter(t.compteur as DefCompteur, siteId)] as const)),
      Promise.all(tuiles.filter((t) => t.premier).map(async (t) => [t.id, await lirePremier(t.premier as DefPremier, siteId)] as const)),
    ]);
    setComptes(Object.fromEntries(paires));
    setLiens(Object.fromEntries(premiers.filter((x): x is readonly [string, string] => !!x[1])));
    setHeure(new Date());
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [espace?.id, cleTuiles, siteId]);
  useEffect(() => { void lire(); }, [lire]);

  if (!espace) return null;

  const changer = (e: Espace) => naviguer(ecrireRoute({ vue: 'mon-travail', mode: 'liste', requete: { espace: e.id } }), { remplacer: true });
  const definirDefaut = () => {
    const ok = memoriserEspaceDefaut(user?.id, espace.id);
    if (ok) setDefaut(espace.id);
    setNote(ok ? `${espace.libelle} est votre espace par défaut sur cet appareil.` : 'Préférence non enregistrée : stockage local indisponible sur cet appareil.');
  };
  const responsable = hasPermission(espace.module, 'approve') && voitEcran('dashboard');

  return (
    <section aria-labelledby="titre-espace" className="space-y-3">
      {dispo.length > 1 && (
        <nav aria-label="Choisir un espace" className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
          {dispo.map((e) => (
            <button key={e.id} type="button" onClick={() => changer(e)} aria-pressed={e.id === espace.id}
              className={`inline-flex min-h-[48px] shrink-0 items-center gap-2 rounded-xl border px-5 text-sm font-semibold shadow-sm ${e.id === espace.id ? 'border-action bg-action text-action-texte' : 'border-bordure bg-surface text-texte-2 hover:bg-surface-2'}`}>
              {(() => { const I = ICONES_ESPACE[e.libelle] ?? styleCarte(e.libelle).Icone; return <I className="h-5 w-5" aria-hidden="true" />; })()}
              {e.libelle}{e.id === defaut ? ' ★' : ''}
            </button>
          ))}
        </nav>
      )}
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0">
          <h2 id="titre-espace" className="text-xl font-extrabold text-texte">Espace {espace.libelle}</h2>
          <p className="text-sm text-texte-3">{espace.description}</p>
        </div>
        {dispo.length > 1 && espace.id !== defaut && (
          <button type="button" onClick={definirDefaut} className="inline-flex min-h-[48px] items-center gap-2 rounded-xl border border-bordure bg-surface px-3 text-sm font-medium text-texte-2 hover:bg-surface-2">
            <Star className="h-4 w-4" aria-hidden="true" /> Espace par défaut
          </button>
        )}
      </div>
      {note && <p role="status" className="text-sm text-texte-2">{note}</p>}
      <ul aria-label={`Tâches de l'espace ${espace.libelle}`} className="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-3">
        {tuiles.map((t) => <CarteTuile key={t.id} t={t} compte={comptes[t.id]} validations={validations} vers={liens[t.id]} />)}
      </ul>
      {responsable && (
        <a href={routeTableauMetier(espace.tableauDeBord)} className="inline-flex min-h-[48px] items-center gap-2 rounded-xl border border-bordure bg-surface px-4 text-sm font-semibold text-texte-2 hover:bg-surface-2">
          <BarChart3 className="h-4 w-4" aria-hidden="true" /> Tableau de bord {espace.libelle}
        </a>
      )}
      <Provenance source="comptes exacts des tables et vues existantes (droits et périmètre de site appliqués par le serveur) ; « - » : compteur indisponible ou sans objet" heure={heure} />
    </section>
  );
};
