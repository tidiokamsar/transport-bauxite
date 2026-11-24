import { useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { offlineManager, CORRECTION_PERMISE, peutCorriger, type OfflineTransaction } from '../../lib/offline';
import { copiesLecture, formaterDateCopie } from '../../lib/copiesLecture';
import {
  argsCorriges, champsDepuisArgs, correctionModifiee, valeursInitiales, type ChampCorrection, type ValeursCorrection,
} from '../../lib/correctionSaisie';
import { useAuth } from '../../contexts/AuthContext';
import { Bandeau, Chargement } from '../ui/Etats';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { SansDonnees } from '../ui/Panneau';
import { useSaisie } from '../ui/pages';
import { poserAnnonce, routeListe } from '../ui/routeur';
import { ChampsCarburant, ChampsPointage, type Engin } from '../Fiches/SaisiesFiche';
import {
  argsCarburant, argsPointage, carburantDepuisArgs, erreursCarburant, erreursPointage, pointageDepuisArgs,
  type SaisieCarburant, type SaisiePointage,
} from '../Fiches/cycleFiche';

// Correction d'une saisie refusee par le serveur (D-210, doc 22 section 11).
// La saisie refusee ou a arbitrer s'ouvre dans son formulaire d'origine
// pre-rempli (pointage FP, distribution FC) ou, pour une fonction sans
// formulaire dans la PWA, dans un formulaire construit depuis ses arguments.
// L'envoi cree une NOUVELLE saisie (nouvel identifiant client) liee a
// l'originale ; l'originale n'est ni effacee ni reecrite : elle reste tracee
// a l'etat « corrigee ». La correction part par la porte unique
// `synchroniser_saisies_mobile`, qui controle le lien.

const VUE = 'saisies-hors-ligne';
const MODULE = 'Saisies hors connexion';

/** Engins proposes : lecture en ligne, sinon copie de lecture datee ; l'engin de l'originale reste toujours choisissable. */
const useEnginsCorrection = (enginOriginal: string) => {
  const { profile } = useAuth();
  const [engins, setEngins] = useState<Engin[]>([]);
  const [copieLe, setCopieLe] = useState<number | null>(null);
  useEffect(() => {
    let actif = true;
    void (async () => {
      const { data, error } = await supabase.from('vehicles').select('id, registration, site_id').order('registration');
      if (!actif) return;
      if (!error && data) { setEngins(data as Engin[]); setCopieLe(null); return; }
      const perimetre = profile ? (profile.site_id ?? 'global') : null;
      const copie = perimetre
        ? await copiesLecture.lire<Record<string, unknown>>(offlineManager.diagnostic().compte, 'vehicles', { perimetre })
        : null;
      if (!actif || !copie) return;
      setEngins(copie.lignes.filter((l) => typeof l.id === 'string' && typeof l.registration === 'string')
        .map((l) => ({ id: l.id as string, registration: l.registration as string, site_id: typeof l.site_id === 'string' ? l.site_id : null })));
      setCopieLe(copie.copieLe);
    })();
    return () => { actif = false; };
  }, [profile]);
  const liste = useMemo(() => (enginOriginal && !engins.some((e) => e.id === enginOriginal)
    ? [{ id: enginOriginal, registration: `Engin de la saisie d'origine (${enginOriginal.slice(0, 8)})`, site_id: null }, ...engins]
    : engins), [engins, enginOriginal]);
  return { engins: liste, copieLe };
};

const Origine = ({ t }: { t: OfflineTransaction }) => (
  <Bandeau niveau="danger" role="note">
    Saisie du {formaterDateCopie(t.timestamp)} refusée par le serveur (identifiant client {t.clientId}) : {t.error ?? 'refus sans motif'}.
    {' '}L'envoi crée une nouvelle saisie liée à celle-ci ; la saisie d'origine reste tracée sur ce poste, à l'état « corrigée ».
  </Bandeau>
);

const apresCorrection = async (t: OfflineTransaction, args: Record<string, unknown>) => {
  const r = await offlineManager.corriger(t.id, args);
  if (!r.ok) return { erreur: r.motif };
  poserAnnonce(`Correction enregistrée sur ce poste (identifiant client ${r.correction.clientId}) : elle part au serveur, rien n'est validé avant son accusé.`);
  return { vers: routeListe(VUE) };
};

const CorrectionPointage = ({ t }: { t: OfflineTransaction }) => {
  const initiales = useMemo(() => pointageDepuisArgs(t.args), [t]);
  const { valeurs, poser, modifie } = useSaisie<SaisiePointage>(initiales);
  const { engins, copieLe } = useEnginsCorrection(initiales.vehicle_id);
  const erreurs = erreursPointage(valeurs);
  const ficheId = typeof t.args.p_fiche_id === 'string' ? t.args.p_fiche_id : '';
  return (
    <PageFormulaire vue={VUE} module={MODULE} titre="Corriger un pointage refusé" reference={t.clientId}
      description={<Origine t={t} />} modifie={modifie} erreurs={Object.values(erreurs)} libelleSoumettre="Envoyer la correction"
      fonctionHorsLigne={t.fonction} onSoumettre={() => apresCorrection(t, argsPointage(ficheId, valeurs))}>
      {copieLe && <Bandeau niveau="attention">Liste des engins : copie locale du {formaterDateCopie(copieLe)}, elle n'est pas actualisée.</Bandeau>}
      <SectionFormulaire titre="Pointage (formulaire d'origine)">
        <ChampsPointage valeurs={valeurs} poser={poser} erreurs={erreurs} engins={engins} enginFige={false} />
      </SectionFormulaire>
    </PageFormulaire>
  );
};

const CorrectionCarburant = ({ t }: { t: OfflineTransaction }) => {
  const depart = useMemo(() => carburantDepuisArgs(t.args), [t]);
  const { valeurs, poser, modifie } = useSaisie<SaisieCarburant>(depart.valeurs);
  const { engins, copieLe } = useEnginsCorrection(depart.valeurs.vehicle_id);
  const erreurs = erreursCarburant(valeurs, depart.correction);
  const ficheId = typeof t.args.p_fiche_id === 'string' ? t.args.p_fiche_id : '';
  return (
    <PageFormulaire vue={VUE} module={MODULE} titre="Corriger une distribution refusée" reference={t.clientId}
      description={<Origine t={t} />} modifie={modifie} erreurs={Object.values(erreurs)} libelleSoumettre="Envoyer la correction"
      fonctionHorsLigne={t.fonction} onSoumettre={() => apresCorrection(t, argsCarburant(ficheId, valeurs, depart.correction))}>
      {copieLe && <Bandeau niveau="attention">Liste des engins : copie locale du {formaterDateCopie(copieLe)}, elle n'est pas actualisée.</Bandeau>}
      <SectionFormulaire titre="Distribution (formulaire d'origine)">
        <ChampsCarburant valeurs={valeurs} poser={poser} erreurs={erreurs} engins={engins} correction={depart.correction} />
      </SectionFormulaire>
    </PageFormulaire>
  );
};

const ChampGenerique = ({ c, valeur, poser, erreur }: {
  c: ChampCorrection; valeur: string | boolean; poser: (v: string | boolean) => void; erreur?: string;
}) => {
  if (c.type === 'fige') {
    return (
      <ChampPage libelle={c.libelle} aide="Non modifiable : corriger l'objet visé serait une autre saisie.">
        <input value={String(valeur)} readOnly className={`${CHAMP_FENETRE} bg-surface-2`} />
      </ChampPage>
    );
  }
  if (c.type === 'booleen') {
    return (
      <ChampPage libelle={c.libelle}>
        <span className="flex items-center gap-2"><input type="checkbox" checked={valeur === true} onChange={(e) => poser(e.target.checked)} /> Oui</span>
      </ChampPage>
    );
  }
  return (
    <ChampPage libelle={c.libelle} erreur={erreur} aide={c.type === 'nombre' ? 'Nombre ; vide = sans valeur' : 'Vide = sans valeur'}>
      <input inputMode={c.type === 'nombre' ? 'decimal' : undefined} value={String(valeur)} onChange={(e) => poser(e.target.value)} className={CHAMP_FENETRE} />
    </ChampPage>
  );
};

const CorrectionGenerique = ({ t }: { t: OfflineTransaction }) => {
  const champs = useMemo(() => champsDepuisArgs(t.args), [t]);
  const { valeurs, poser, modifie } = useSaisie<ValeursCorrection>(valeursInitiales(champs));
  const { args, erreurs } = argsCorriges(t.args, champs, valeurs);
  return (
    <PageFormulaire vue={VUE} module={MODULE} titre={`Corriger « ${t.fonction.replace(/_/g, ' ')} »`} reference={t.clientId}
      description={<Origine t={t} />} modifie={modifie} erreurs={Object.values(erreurs)} libelleSoumettre="Envoyer la correction"
      fonctionHorsLigne={t.fonction} onSoumettre={() => apresCorrection(t, args)}>
      {!correctionModifiee(t.args, args) && (
        <Bandeau niveau="info">Aucune valeur modifiée : la saisie sera renvoyée telle quelle, comme nouvelle saisie liée à l'originale.</Bandeau>
      )}
      <SectionFormulaire titre="Valeurs de la saisie">
        {champs.length === 0
          ? <p className="text-sm text-texte-3">Cette saisie n'a aucune valeur à corriger.</p>
          : champs.map((c) => (
            <ChampGenerique key={c.cle} c={c} valeur={valeurs[c.cle] ?? ''} erreur={erreurs[c.cle]} poser={(v) => poser(c.cle, v)} />
          ))}
      </SectionFormulaire>
    </PageFormulaire>
  );
};

/** Page de correction d'une saisie de la file du compte connecte. */
export const CorrectionSaisieView = ({ id }: { id: string }) => {
  // La file et le compte se chargent de facon asynchrone (IndexedDB, session) ;
  // une fois trouvee, la saisie n'est plus relue, pour que la correction en
  // cours ne change pas l'ecran avant le retour a la liste.
  const [t, setT] = useState<OfflineTransaction | null | undefined>(undefined);
  useEffect(() => {
    let actif = true;
    void offlineManager.pret.then(() => { if (actif) setT((a) => a ?? offlineManager.trouver(id)); });
    const fin = offlineManager.onSyncUpdate(() => setT((a) => a ?? (offlineManager.trouver(id) ?? a)));
    return () => { actif = false; fin(); };
  }, [id]);
  if (t === undefined) return <Chargement />;
  if (t === null) {
    return <SansDonnees message="Saisie introuvable" detail="Cette saisie n'est pas dans la file de votre compte sur ce poste." />;
  }
  if (!peutCorriger(t)) {
    return (
      <SansDonnees message="Correction impossible"
        detail={t.status === 'remplacee'
          ? `Saisie déjà corrigée par la saisie ${t.remplaceePar ?? ''} : corriger celle-ci si elle est refusée à son tour.`
          : CORRECTION_PERMISE.includes(t.status)
            ? 'Saisie mal formée (identifiant client ou fonction absent) : elle ne se corrige pas, l\'abandonner depuis la liste.'
            : 'Seule une saisie refusée ou à arbitrer par le serveur se corrige.'} />
    );
  }
  if (t.fonction === 'saisir_pointage_fiche') return <CorrectionPointage t={t} />;
  if (t.fonction === 'saisir_ligne_carburant') return <CorrectionCarburant t={t} />;
  return <CorrectionGenerique t={t} />;
};
