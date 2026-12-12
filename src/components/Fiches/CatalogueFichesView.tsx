import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Puce } from '../ui/Panneau';
import { CachetsAdmin } from '../Documents/CachetsAdmin';
import { DocumentImprimable, type Payload } from '../Documents/DocumentImprimable';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';
import { ConstructeurFiche } from './ConstructeurFiche';
import { routeListe } from '../ui/routeur';
import { routeOperation } from '../OperationsRapides/operationsRapides';

// Catalogue versionne des fiches (D-104, T2 ; catalogue de reference D-144) :
// source documentaire unique, lisible par le web et le mobile. Les fonctions
// serveur du cycle (D-089) font autorite ; ce catalogue decrit, il n'execute
// pas. L'etat affiche est l'etat d'integration REEL constate dans le code.

interface FicheCatalogue {
  code: string;
  version: number;
  nom: string;
  objectif: string;
  module_proprietaire: string;
  modules_consommateurs: string[];
  profils: string[];
  pieces: string[];
  champs: { champ: string; obligatoire: boolean; regle?: string }[];
  regles_validation: string[];
  niveau: 'T' | 'D' | null;
  domaine: string | null;
  etat_integration: EtatIntegration;
  note: string | null;
  remplace_par: string | null;
}

type EtatIntegration = 'configuration_seule' | 'formulaire_non_connecte' | 'connecte_incomplet' | 'operationnel';

const ETATS: Record<EtatIntegration, { l: string; t: 'vert' | 'orange' | 'gris' | 'rouge' }> = {
  operationnel: { l: 'Opérationnelle', t: 'vert' },
  connecte_incomplet: { l: 'Connectée, incomplète', t: 'orange' },
  formulaire_non_connecte: { l: 'Formulaire non connecté', t: 'rouge' },
  configuration_seule: { l: 'Configuration seule', t: 'gris' },
};

const NIVEAUX: Record<'T' | 'D', string> = { T: 'Terrain', D: 'Double contrôle' };

const COLONNES = 'code, version, nom, objectif, module_proprietaire, modules_consommateurs, profils, pieces, champs, regles_validation, niveau, domaine, etat_integration, note, remplace_par';

export const CatalogueFichesView = () => {
  const { profile, canAccessModule } = useAuth();
  const [recherche, setRecherche] = useState('');
  const [etat, setEtat] = useState('');
  const [module, setModule] = useState('');
  const [configuration, setConfiguration] = useState(false);
  const [fiches, setFiches] = useState<FicheCatalogue[] | null>(null);
  const [choisie, setChoisie] = useState<string | null>(null);
  const [erreur, setErreur] = useState('');
  const [historique, setHistorique] = useState<FicheCatalogue[]>([]);
  const [modelesDoc, setModelesDoc] = useState<{ code: string; nom: string; famille: string; module: string }[]>([]);
  const [docVierge, setDocVierge] = useState<Payload | null>(null);
  const [erreurDoc, setErreurDoc] = useState('');

  useEffect(() => {
    supabase.from('v_documents_modeles_courants').select('code, nom, famille, module').order('code')
      .then(({ data }) => setModelesDoc((data ?? []) as { code: string; nom: string; famille: string; module: string }[]));
  }, []);

  const genererVierge = async (code: string) => {
    setErreurDoc('');
    const { data, error } = await supabase.rpc('tracer_impression_vierge', { p_modele: code, p_site: profile?.site_id ?? null, p_nombre: 1 });
    if (error) { setErreurDoc(error.message); return; }
    setDocVierge((data ?? null) as Payload | null);
  };

  const charger = useCallback(async () => {
    const [actives, inactives] = await Promise.all([
      supabase.from('v_fiches_catalogue_actives').select(COLONNES).order('code'),
      supabase.from('fiches_catalogue').select(COLONNES).eq('active', false).order('code').order('version', { ascending: false }),
    ]);
    if (actives.error) { setErreur(actives.error.message); setFiches([]); return; }
    const liste = (actives.data as FicheCatalogue[] | null) ?? [];
    setFiches(liste);
    if (inactives.error) setErreur(inactives.error.message);
    // Historique : codes sans aucune version active (derniere version connue).
    const codesActifs = new Set(liste.map((f) => f.code));
    const vus = new Set<string>();
    setHistorique(((inactives.data as FicheCatalogue[] | null) ?? []).filter((f) => {
      if (codesActifs.has(f.code) || vus.has(f.code)) return false;
      vus.add(f.code);
      return true;
    }));
    setChoisie((c) => c ?? liste[0]?.code ?? null);
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const modules = [...new Set((fiches ?? []).map((f) => f.module_proprietaire))].sort();
  const resultats = fiches?.filter((f) =>
    (!etat || f.etat_integration === etat) && (!module || f.module_proprietaire === module) &&
    [f.code, f.nom, f.objectif].join(' ').toLocaleLowerCase('fr').includes(recherche.trim().toLocaleLowerCase('fr')));
  const fiche = resultats?.find((f) => f.code === choisie) ?? resultats?.[0] ?? null;

  return (
    <div className="space-y-4">
      <div>
        <TitreModule titre="Catalogue des fiches" sousTitre={<>Catalogue de référence : champs, règles, profils et rattachements aux modules. L’état affiché est l’intégration réelle dans l’application ; les fonctions serveur font autorité.</>} />
      </div>
      <nav aria-label="Parcours des fiches terrain" className="flex flex-wrap gap-3 text-sm">
        {canAccessModule('saisies-rapides') && <a className="text-lien underline" href={routeListe('saisies-rapides')}>Saisies terrain</a>}
        {canAccessModule('mes-validations') && <a className="text-lien underline" href={routeListe('mes-validations')}>À traiter et valider</a>}
        <a className="text-lien underline" href={routeListe('saisies-hors-ligne')}>Synchronisation terrain</a>
      </nav>
      {fiches && <section aria-label="État du catalogue" className="grid grid-cols-2 gap-2 lg:grid-cols-5">
        <Panneau titre="Fiches au catalogue"><strong>{fiches.length}</strong></Panneau>
        {Object.entries(ETATS).map(([cle, presentation]) => <Panneau key={cle} titre={presentation.l}>
          <strong>{fiches.filter((f) => f.etat_integration === cle).length}</strong>
        </Panneau>)}
      </section>}
      <div className="flex flex-wrap gap-3 text-sm">
        <label>Rechercher une fiche <input className="rounded border border-bordure bg-surface p-2" value={recherche} onChange={(e) => setRecherche(e.target.value)} /></label>
        <label>État d’intégration <select className="rounded border border-bordure bg-surface p-2" value={etat} onChange={(e) => setEtat(e.target.value)}>
          <option value="">Tous les états</option>
          {Object.entries(ETATS).map(([cle, presentation]) => <option key={cle} value={cle}>{presentation.l}</option>)}
        </select></label>
        <label>Module propriétaire <select className="rounded border border-bordure bg-surface p-2" value={module} onChange={(e) => setModule(e.target.value)}>
          <option value="">Tous les modules</option>
          {modules.map((cle) => <option key={cle}>{cle}</option>)}
        </select></label>
      </div>
      {profile?.role === 'admin' && <button type="button" aria-expanded={configuration}
        className="rounded-lg border border-bordure bg-surface px-3 py-2 text-sm font-semibold"
        onClick={() => setConfiguration(!configuration)}>
        {configuration ? 'Masquer la configuration' : 'Configurer une fiche'}
      </button>}
      {profile?.role === 'admin' && <div hidden={!configuration}><ConstructeurFiche /></div>}
      {configuration && profile?.role === 'admin' && <a className="inline-block text-sm text-lien underline"
        href={routeOperation('releve-km', { fiche: 'FKM-VOYAGE' })}>Ouvrir le pilote kilométrique après publication</a>}
      {erreur && <p className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
      {!resultats ? <div className="h-16" /> : resultats.length === 0 ? (
        <p className="rounded-lg bg-surface-2 p-3 text-sm text-texte-2">{fiches?.length ? 'Aucune fiche ne correspond aux filtres.' : 'Aucune fiche au catalogue.'}</p>
      ) : (
        <div className="grid grid-cols-1 gap-4 xl:grid-cols-12">
          <nav className="space-y-2 xl:col-span-4" aria-label="Familles de fiches">
            {resultats.map((f) => (
              <button key={f.code} onClick={() => setChoisie(f.code)}
                className={`w-full rounded-2xl border p-3 text-left shadow-carte ${fiche?.code === f.code ? 'border-orange-400 bg-action-doux' : 'border-bordure bg-surface'}`}>
                <div className="flex items-center justify-between gap-2">
                  <span className="font-mono font-bold">{f.code}</span>
                  <Puce teinte={ETATS[f.etat_integration]?.t ?? 'gris'}>{ETATS[f.etat_integration]?.l ?? f.etat_integration}</Puce>
                </div>
                <p className="text-sm text-texte-2">{f.nom}</p>
                <p className="text-xs text-texte-3">v{f.version} · {f.module_proprietaire}{f.niveau ? ` · ${NIVEAUX[f.niveau]}` : ''}{f.domaine ? ` · ${f.domaine}` : ''}</p>
              </button>
            ))}
          </nav>
          {fiche && (
            <div className="space-y-4 xl:col-span-8">
              <Panneau titre={`${fiche.code} · ${fiche.nom} (v${fiche.version})`}>
                <p className="text-sm text-texte-2">{fiche.objectif}</p>
                <dl className="mt-4 grid grid-cols-1 gap-3 text-sm sm:grid-cols-2">
                  <div><dt className="text-texte-3">Module propriétaire</dt><dd className="font-semibold">{fiche.module_proprietaire}</dd></div>
                  <div><dt className="text-texte-3">Modules consommateurs</dt><dd className="font-semibold">{fiche.modules_consommateurs.join(', ') || '—'}</dd></div>
                  <div><dt className="text-texte-3">Profils autorisés</dt><dd>{fiche.profils.join(', ') || '—'}</dd></div>
                  <div><dt className="text-texte-3">Pièces justificatives</dt><dd>{fiche.pieces.join(' ; ') || '—'}</dd></div>
                  <div><dt className="text-texte-3">Niveau</dt><dd>{fiche.niveau ? NIVEAUX[fiche.niveau] : '—'}</dd></div>
                  <div><dt className="text-texte-3">État d’intégration réel</dt><dd className="font-semibold">{ETATS[fiche.etat_integration]?.l ?? fiche.etat_integration}</dd></div>
                </dl>
                {fiche.note && <p className="mt-3 rounded-lg bg-surface-2 p-2 text-sm text-texte-2">{fiche.note}</p>}
                {fiche.champs?.length > 0 && (
                  <div className="mt-4 overflow-x-auto">
                    <table className={TABLEAU}>
                      <thead><tr className="border-b border-bordure text-left text-texte-3">
                        <th className={ENTETE_COLONNE}>Champ</th><th className={ENTETE_COLONNE}>Obligatoire</th><th className={ENTETE_COLONNE}>Règle</th>
                      </tr></thead>
                      <tbody>{fiche.champs.map((c) => (
                        <tr key={c.champ} className={LIGNE_TABLEAU}>
                          <td className={CELLULE}>{c.champ}</td>
                          <td className={CELLULE}>{c.obligatoire ? 'Oui' : 'Facultatif'}</td>
                          <td className={`${CELLULE} text-texte-2`}>{c.regle ?? '—'}</td>
                        </tr>
                      ))}</tbody>
                    </table>
                  </div>
                )}
                {fiche.regles_validation?.length > 0 && (
                  <div className="mt-4">
                    <p className="text-sm font-semibold text-texte-2">Règles de validation</p>
                    <ul className="mt-1 list-inside list-disc text-sm text-texte-2">
                      {fiche.regles_validation.map((r) => <li key={r}>{r}</li>)}
                    </ul>
                  </div>
                )}
                <p className="mt-4 border-t border-dashed border-bordure pt-2 text-xs text-texte-3">
                  Sans réseau : chaque saisie n'est enregistrée qu'une fois au retour du réseau · Historique du cycle conservé, sans effacement
                </p>
              </Panneau>
            </div>
          )}
        </div>
      )}
      {historique.length > 0 && (
        <details className="rounded-2xl border border-bordure bg-surface p-3 shadow-carte">
          <summary className="cursor-pointer text-sm font-semibold text-texte-2">Historique : fiches désactivées ({historique.length})</summary>
          <p className="mt-2 text-xs text-texte-3">Jamais supprimées : leurs fiches déjà créées restent consultables ; aucune nouvelle création.</p>
          <ul className="mt-2 space-y-2 text-sm">
            {historique.map((f) => (
              <li key={f.code} className="border-b border-bordure pb-2">
                <span className="font-mono font-bold">{f.code}</span> · {f.nom} (v{f.version})
                {f.remplace_par && <span className="text-texte-3"> · remplacée par <span className="font-mono">{f.remplace_par}</span></span>}
                {f.note && <p className="text-xs text-texte-3">{f.note}</p>}
              </li>
            ))}
          </ul>
        </details>
      )}
      <Panneau titre="Modèles documentaires (toutes les fiches)">
        <p className="mb-2 text-xs text-texte-3">La fiche vierge remise à l’agent est la fiche numérotée du cycle, imprimée depuis son module. Le gabarit ci-dessous est un secours sans numéro, journalisé, non signable. Les documents renseignés se génèrent depuis la fiche, l’objet du module ou la période.</p>
        {erreurDoc && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurDoc}</TexteErreur></p>}
        <div className="overflow-x-auto">
          <table className={TABLEAU} aria-label="Modèles documentaires">
            <thead><tr className="border-b border-bordure text-left text-texte-3">
              <th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Document</th><th className={ENTETE_COLONNE}>Famille</th><th className={ENTETE_COLONNE}>Module</th><th className={ENTETE_COLONNE}>Action</th>
            </tr></thead>
            <tbody>{modelesDoc.map((m) => (
              <tr key={m.code} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} font-mono font-bold`}>{m.code}</td>
                <td className={CELLULE}>{m.nom}</td>
                <td className={CELLULE}>{m.famille === 'officiel' ? 'Document officiel' : m.famille === 'controle' ? 'Contrôle' : 'Collecte terrain'}</td>
                <td className={CELLULE}>{m.module}</td>
                <td className={CELLULE}><button onClick={() => genererVierge(m.code)} className="rounded border border-bordure-forte px-2 py-1 text-xs font-semibold text-action-doux-texte">Gabarit vierge</button></td>
              </tr>
            ))}</tbody>
          </table>
        </div>
      </Panneau>
      {docVierge && <DocumentImprimable vierge={docVierge} onFermer={() => setDocVierge(null)} />}
      {profile?.role === 'admin' && <CachetsAdmin />}
    </div>
  );
};
