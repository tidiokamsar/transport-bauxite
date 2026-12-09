import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { AlertTriangle, ArrowRight, Inbox, Plus } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { libelleRole, quotidienDuRole } from '../../routes/niveaux';
import { compter, type Compte } from './compteurs';
import { SECTIONS, indicateursVisibles, type Indicateur, type SectionId } from './sections';
import { Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { PanneauRepliable } from '../ui/PanneauRepliable';
import { BoutonsSaisieRapide } from '../OperationsRapides/BoutonsSaisieRapide';
import { routeListe, routeNouveau } from '../ui/routeur';
import { libelleAge, lienAction, teinteAge, type ElementValidation } from '../Notifications/validations';
import { routeDeVue } from '../../routes/catalogue';
import { MonPosteView } from '../Contrats/MonPosteView';
import { EspacesMetier } from './EspacesMetier';
import { TitreModule } from '../ui/TitreModule';
import { TableauMonTravail } from './TableauMonTravail';

// Espace « Mon travail » (lot T4, T4-08, doc 16) : page d'arrivee de chaque
// profil. Le travail vient a la personne : la file serveur mes_validations
// (droits, perimetre de site et separation des taches appliques par le
// serveur, etendue par D-196), les alertes et echeances actives, les actions
// rapides permises par les droits, et pour le droit contracts le poste du
// charge de contrats (ancien onglet « Mon poste », D-139). Lecture seule.
// D-230 (lot M5) : en tete, l'espace du metier (telephone d'abord), deduit des
// droits du compte (EspacesMetier). Lot S1 (D-260 proposee) : Mon travail est
// l'accueil par role ; espace d'arrivee deduit du role, puis quatre sections
// « À faire maintenant » (file mes_validations, lien direct sur l'objet),
// « En cours », « Terminé aujourd'hui » et « À surveiller » (compteurs exacts
// avec le lien de leur ecran, sections.ts). Aucun compteur invente : un
// compteur illisible affiche « - » et son motif.
// Lot S3 (D-262 proposee) : saisies rapides en tete pour les roles de
// terrain (ceux qui ont « Saisies rapides » au niveau 1 du menu) ; sur
// telephone, seule « À faire maintenant » est depliee a l'arrivee.

/** Actions rapides : creation en pleine page, affichee seulement avec le droit d'ecriture du module. */
const ACTIONS_RAPIDES: { vue: string; module: string; libelle: string }[] = [
  { vue: 'postes', module: 'trips', libelle: 'Ouvrir un poste' },
  { vue: 'maintenance', module: 'maintenance', libelle: 'Créer un ordre de travail' },
  { vue: 'livraisons-cbg', module: 'fuel', libelle: 'Enregistrer une livraison de carburant' },
  { vue: 'reconciliation', module: 'invoices', libelle: 'Préparer une réconciliation' },
  { vue: 'factures-neemba', module: 'contracts', libelle: 'Saisir une facture Neemba' },
  { vue: 'purchases', module: 'purchases', libelle: 'Créer un bon de commande' },
  { vue: 'vehicles', module: 'vehicles', libelle: 'Ajouter un engin' },
  { vue: 'drivers', module: 'drivers', libelle: 'Ajouter un chauffeur' },
];

interface Alerte { id: string; title: string; message: string | null; severity: string | null; created_at: string }

const PLAFOND = 8;

const quand = (iso: string | null) => (iso ? new Date(iso).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : 'date inconnue');

const Lien = ({ vers, children, libelle }: { vers: string; children: ReactNode; libelle?: string }) => (
  <a href={vers} aria-label={libelle} className="inline-flex min-h-11 items-center gap-1 rounded border border-bordure-forte px-3 py-1 text-xs font-medium md:min-h-0 md:px-2 text-texte-2 hover:bg-surface-2">{children}</a>
);

/** Une ligne de compteur : nombre exact (ou « - » avec le motif) et lien vers l'ecran. */
const LigneIndicateur = ({ i, compte }: { i: Indicateur; compte?: Compte }) => {
  const valeur = !compte ? <span role="status" className="text-sm text-texte-3">…</span>
    : compte.n === null ? <span className="text-xl font-black text-texte-3" title={`Compteur indisponible : ${compte.erreur ?? ''}`}>-</span>
      : <span className={`text-xl font-black ${compte.n === 0 ? 'text-texte-3' : 'text-texte'}`}>{compte.n}</span>;
  const etiquette = !compte ? `${i.compteur.libelle} : lecture en cours`
    : compte.n === null ? `${i.compteur.libelle} : compteur indisponible (${compte.erreur ?? 'motif inconnu'})` : `${compte.n} ${i.compteur.libelle}`;
  return (
    <li data-indicateur={i.id}>
      <a href={i.vers} aria-label={etiquette} className="flex min-h-12 items-center gap-3 rounded-lg px-2 py-1.5 hover:bg-surface-2">
        <span className="w-12 shrink-0 text-right tabular-nums">{valeur}</span>
        <span className="min-w-0 flex-1 text-sm text-texte-2">{i.compteur.libelle}</span>
        <ArrowRight className="h-4 w-4 shrink-0 text-texte-3" aria-hidden="true" />
      </a>
    </li>
  );
};

type Comptes = Record<string, Compte>;

const ListeIndicateurs = ({ section, indicateurs, comptes }: { section: SectionId; indicateurs: Indicateur[]; comptes: Comptes }) => {
  const lignes = indicateurs.filter((i) => i.section === section);
  const def = SECTIONS.find((x) => x.id === section);
  if (lignes.length === 0) return <SansDonnees message="Sans données pour votre profil" detail="Aucun écran de cette section n'est ouvert à votre profil." />;
  const rien = lignes.every((i) => comptes[i.id]?.n === 0);
  return (
    <>
      {rien && <p className="mb-2 text-sm text-texte-3">{def?.vide}.</p>}
      <ul aria-label={def?.titre} className="space-y-0.5">{lignes.map((i) => <LigneIndicateur key={i.id} i={i} compte={comptes[i.id]} />)}</ul>
    </>
  );
};

const SOURCE_INDICATEURS = 'comptes exacts lus selon vos droits et votre site ; « - » : compteur indisponible';

export const MonTravailView = ({ onAllerA }: { onAllerA: (vue: string) => void }) => {
  const { profile, hasPermission, canAccessModule, voitEcran } = useAuth();
  const { siteId } = useSite();
  const indicateurs = useMemo(() => indicateursVisibles(voitEcran), [voitEcran]);
  const [comptes, setComptes] = useState<Record<string, Compte>>({});
  const [heureIndicateurs, setHeureIndicateurs] = useState<Date | null>(null);
  const [validations, setValidations] = useState<ElementValidation[] | null>(null);
  const [erreurValidations, setErreurValidations] = useState('');
  const [alertes, setAlertes] = useState<Alerte[] | null>(null);
  const [erreurAlertes, setErreurAlertes] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const voitAlertes = canAccessModule('alerts');

  const cleIndicateurs = indicateurs.map((i) => i.id).join(',');
  const lireIndicateurs = useCallback(async () => {
    setComptes({});
    const paires = await Promise.all(indicateurs.map(async (i) => [i.id, await compter(i.compteur, siteId)] as const));
    setComptes(Object.fromEntries(paires));
    setHeureIndicateurs(new Date());
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [cleIndicateurs, siteId]);
  useEffect(() => { void lireIndicateurs(); }, [lireIndicateurs]);

  const lire = useCallback(async () => {
    const { data, error } = await supabase.rpc('mes_validations');
    if (error) { setErreurValidations(`File de validations illisible : ${error.message}`); setValidations([]); }
    else { setErreurValidations(''); setValidations(Array.isArray(data) ? (data as ElementValidation[]) : []); }
    if (voitAlertes) {
      // Alertes calculees par le serveur a la lecture (D-068) ; memes statuts
      // que le compteur de la barre superieure. Les echeances (documents,
      // habilitations expires) sont des alertes du serveur.
      await supabase.rpc('actualiser_alertes');
      const r = await supabase.from('alerts').select('id, title, message, severity, created_at')
        .in('status', ['active', 'acknowledged']).order('created_at', { ascending: false }).limit(PLAFOND);
      if (r.error) { setErreurAlertes(`Alertes illisibles : ${r.error.message}`); setAlertes([]); }
      else { setErreurAlertes(''); setAlertes((r.data ?? []) as Alerte[]); }
    }
    setHeure(new Date());
  }, [voitAlertes]);

  useEffect(() => { void lire(); }, [lire]);

  const plusAnciens = [...(validations ?? [])].sort((a, b) => (b.age_heures ?? -1) - (a.age_heures ?? -1)).slice(0, PLAFOND);
  const actions = ACTIONS_RAPIDES.filter((a) => routeDeVue(a.vue) && hasPermission(a.module, 'create'));

  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre="Mon travail" sousTitre={<>
          Votre espace opérationnel : tâches, validations, suivi des opérations et alertes. Profil : {libelleRole(profile?.role)}.
        </>} />
      </div>

      <TableauMonTravail validations={validations} erreurValidations={erreurValidations} voitAlertes={voitAlertes} />

      {quotidienDuRole(profile?.role).includes('saisies-rapides') && <BoutonsSaisieRapide />}

      <EspacesMetier validations={validations === null || erreurValidations ? null : validations.length} />

      <div className="grid grid-cols-1 gap-5 xl:grid-cols-2">
        <PanneauRepliable ouvert titre={`À faire maintenant (${validations?.length ?? 0})`} action={canAccessModule('mes-validations') && <Lien vers={routeListe('mes-validations')}>Tout voir <ArrowRight className="h-3 w-3" /></Lien>}>
          {erreurValidations && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreurValidations}</p>}
          {validations === null ? <p role="status">Chargement…</p> : plusAnciens.length === 0 ? <SansDonnees message="Rien n'attend votre décision" /> : (
            <ul className="divide-y divide-bordure text-sm">
              {plusAnciens.map((e, i) => {
                const lien = lienAction(e);
                const libelle = `Traiter ${e.objet} ${e.reference ?? ''}`.trim();
                return (
                  <li key={`${e.objet}-${e.objet_id ?? e.reference}-${i}`} className="flex flex-wrap items-center justify-between gap-2 py-2">
                    <span className="min-w-0">
                      <Inbox className="mr-1 inline h-4 w-4" aria-hidden="true" /><b>{e.objet}</b>{e.reference && ` · ${e.reference}`}
                      <span className="block text-xs text-texte-3">{e.categorie} · depuis le {quand(e.depuis)} <Puce teinte={teinteAge(e.age_heures)}>{libelleAge(e.age_heures)}</Puce></span>
                    </span>
                    {lien ? <Lien vers={lien} libelle={libelle}>Ouvrir</Lien>
                      : <button type="button" onClick={() => onAllerA(e.ecran)} aria-label={libelle} className="min-h-11 rounded border border-bordure-forte px-3 py-1 text-xs md:min-h-0 md:px-2">Ouvrir l'écran</button>}
                  </li>
                );
              })}
            </ul>
          )}
          <Provenance source="mes_validations (droits, périmètre de site et séparation des tâches appliqués par le serveur), lecture seule" heure={heure} />
        </PanneauRepliable>

        {SECTIONS.filter((x) => x.id !== 'surveiller').map((x) => (
          <PanneauRepliable key={x.id} titre={x.titre}>
            <ListeIndicateurs section={x.id} indicateurs={indicateurs} comptes={comptes} />
            <Provenance source={SOURCE_INDICATEURS} heure={heureIndicateurs} />
          </PanneauRepliable>
        ))}

        <PanneauRepliable titre="À surveiller" action={voitAlertes && <Lien vers={routeListe('alerts')}>Centre des décisions <ArrowRight className="h-3 w-3" /></Lien>}>
          <ListeIndicateurs section="surveiller" indicateurs={indicateurs} comptes={comptes} />
          <Provenance source={SOURCE_INDICATEURS} heure={heureIndicateurs} />
        {voitAlertes && (
          <div className="mt-3 border-t border-bordure pt-3">
            {erreurAlertes && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreurAlertes}</p>}
            {alertes === null ? <p role="status">Chargement…</p> : alertes.length === 0 ? <SansDonnees message="Aucune alerte active" /> : (
              <ul className="divide-y divide-bordure text-sm">
                {alertes.map((a) => (
                  <li key={a.id} className="py-2">
                    <AlertTriangle className="mr-1 inline h-4 w-4 text-attention-texte" aria-hidden="true" /><b>{a.title}</b>
                    {a.severity && <> <Puce teinte={a.severity === 'critical' || a.severity === 'high' ? 'rouge' : 'orange'}>{a.severity}</Puce></>}
                    <span className="block text-xs text-texte-3">{a.message ? `${a.message} · ` : ''}{quand(a.created_at)}</span>
                  </li>
                ))}
              </ul>
            )}
            <Provenance source={`alerts (statuts active et prise en compte, ${PLAFOND} plus récentes), calculées par actualiser_alertes`} heure={heure} />
          </div>
        )}
        </PanneauRepliable>
      </div>

      {actions.length > 0 && (
        <PanneauRepliable titre="Actions rapides" action={canAccessModule('quick-actions') && <Lien vers={routeListe('quick-actions')}>Toutes les actions <ArrowRight className="h-3 w-3" /></Lien>}>
          <div className="flex flex-wrap gap-2">
            {actions.map((a) => (
              <a key={a.vue} href={routeNouveau(a.vue)} className="inline-flex min-h-11 items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium text-texte-2 shadow-sm hover:bg-surface-2">
                <Plus className="h-4 w-4" aria-hidden="true" />{a.libelle}
              </a>
            ))}
          </div>
        </PanneauRepliable>
      )}

      {canAccessModule('mon-poste') && (
        <section aria-label="Mon poste (contrats)" className="space-y-3">
          <h2 className="text-lg font-bold text-texte">Mon poste (contrats)</h2>
          <MonPosteView />
        </section>
      )}
    </div>
  );
};
