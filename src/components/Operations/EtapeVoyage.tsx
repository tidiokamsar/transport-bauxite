import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { PageAction } from '../ui/PageAction';
import { ChampPage } from '../ui/PageFormulaire';
import { lire, trouver } from '../ui/lecture';
import { formatNombre } from '../Dashboard/indicateurs';
import { AVEC_MOTIF, AVEC_PESEE, ETATS, actionsPossibles, estEtat, type Etat } from '../Trips/cycle';
import { chargerTonnages, type TonnageVoyage } from '../../lib/tonnage';
import { COLONNES_VOYAGE, type Voyage } from '../Trips/types';
import { VUE_VOYAGES } from './DetailVoyage';

// Saisie d'une etape du voyage en pleine page (D-088 suite, remplace la
// fenetre FicheVoyage) : l'heure saisie est l'heure reelle de l'evenement ;
// pesee (brut, tare) aux etats de pesee ; la pesee a l'arrivee est le ticket
// CBG saisi dans le meme geste (rattacher_ticket_cbg, D-078) ; les autres
// etapes passent par avancer_voyage. Le serveur controle ordre et coherence.

const versLocal = (d: Date) => new Date(d.getTime() - d.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
const nombre = (s: string) => Number(s.replace(',', '.'));
const poidsValide = (s: string) => s.trim() !== '' && Number.isFinite(nombre(s)) && nombre(s) >= 0;

// Tonnage lu a la source unique v_tonnage_voyages (D-192, T1-03) : jamais les
// colonnes de poids du voyage (heritees, non sources : T1-04). Un voyage non
// livre n'a pas de ligne dans la vue : « non pesé ». Erreur de lecture :
// null, affiche « indisponible », jamais un repli sur une autre source.
const useVoyage = (id: string) => {
  const [voyage, setVoyage] = useState<Voyage | null>(null);
  const [tonnage, setTonnage] = useState<TonnageVoyage | null>(null);
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(true);
  useEffect(() => {
    lire<Voyage>(supabase.from('trips').select(COLONNES_VOYAGE).eq('id', id), 'voyage').then((r) => {
      const v = trouver(r.lignes, id);
      setVoyage(v);
      setErreur(r.erreur || (v ? '' : 'Voyage introuvable ou hors de vos sites autorisés.'));
      setChargement(false);
    });
    chargerTonnages([id])
      .then((m) => setTonnage(m.get(id) ?? { valeur: null, niveau: 'sans_poids', source: 'sans poids' }))
      .catch(() => setTonnage(null));
  }, [id]);
  return { voyage, tonnage, erreur, chargement };
};

const libelleTonnage = (t: TonnageVoyage | null) =>
  t === null ? 'indisponible (lecture impossible)'
    : t.valeur === null ? (t.niveau === 'exclu' ? 'exclu de la facturation' : 'non pesé')
      : `${formatNombre(t.valeur, 1)} t (${t.niveau}${t.source ? `, ${t.source}` : ''})`;

export const EtapeVoyage = ({ id, vers }: { id: string; vers: string }) => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const { voyage, tonnage, erreur, chargement } = useVoyage(id);
  const [quand, setQuand] = useState(() => versLocal(new Date()));
  const [brut, setBrut] = useState('');
  const [tare, setTare] = useState('');
  const [ticket, setTicket] = useState('');
  const [documentRef, setDocumentRef] = useState('');

  const etat: Etat = voyage && estEtat(voyage.etat) ? voyage.etat : 'PLANNED';
  const cible = estEtat(vers) ? vers : null;
  const { normales, exceptions } = actionsPossibles(etat);
  const permise = !!cible && [...normales, ...exceptions].includes(cible);
  const pesee = !!cible && AVEC_PESEE.includes(cible);
  const reception = cible === 'WEIGHED_IN';
  const interdit = !peutEcrire ? 'Droit d\'écriture sur les voyages requis.'
    : !cible ? `« ${vers} » n'est pas un état du voyage.`
      // D-138 : KOGON ne pese pas ; le ticket se note sur la FR, le poids vient du releve CBG.
      : pesee ? 'Aucune pesée KOGON : le numéro du ticket se note sur la fiche de rotation (FR), le poids officiel vient du relevé CBG.'
      // D-148 : l'acceptation des tonnes est la decision « facturable » de la reconciliation.
      : cible === 'ACCEPTED' ? 'Le tonnage est accepté par la décision « facturable » de la réconciliation mensuelle (Facturation), pas depuis le voyage.'
      : voyage && !permise ? `Passage à « ${ETATS[cible].libelle} » impossible depuis « ${ETATS[etat].libelle} ».` : null;
  const pret = !!quand && !Number.isNaN(Date.parse(quand)) && (!pesee || (poidsValide(brut) && poidsValide(tare))) && (!reception || ticket.trim() !== '');

  return (
    <PageAction
      vue={VUE_VOYAGES} module="Voyages & Rotations" reference={voyage?.reference ?? 'Voyage'} id={id}
      titre={cible ? `${ETATS[cible].action} : ${voyage?.reference ?? ''}`.trim() : 'Étape du voyage'}
      description={voyage && cible ? <>De « {ETATS[etat].libelle} » vers « {ETATS[cible].libelle} ». Tonnage connu : {libelleTonnage(tonnage)}.</> : undefined}
      motif={cible && AVEC_MOTIF.includes(cible) ? 'obligatoire' : 'facultatif'}
      libelleConfirmer={cible ? `Enregistrer : ${ETATS[cible].libelle}` : 'Enregistrer'}
      danger={!!cible && AVEC_MOTIF.includes(cible)}
      interdit={interdit} chargement={chargement} erreurChargement={erreur} pret={pret}
      messageSucces={cible ? `Étape enregistrée : ${ETATS[cible].libelle}.` : 'Étape enregistrée.'}
      onExecuter={async (motif) => {
        if (!cible) return 'État inconnu';
        const survenu = new Date(quand).toISOString();
        if (reception) {
          const { error } = await supabase.rpc('rattacher_ticket_cbg', {
            p_trip_id: id, p_ticket: ticket.trim(), p_brut: nombre(brut), p_tare: nombre(tare), p_mesure_le: survenu,
            p_document_ref: documentRef.trim() || null, p_motif: motif || null,
          });
          return error ? error.message : null;
        }
        const donnees: Record<string, number> = {};
        if (pesee) { donnees.brut = nombre(brut); donnees.tare = nombre(tare); }
        const { error } = await supabase.rpc('avancer_voyage', { p_trip_id: id, p_etat: cible, p_survenu_le: survenu, p_note: motif || null, p_donnees: donnees });
        return error ? error.message : null;
      }}
    >
      <ChampPage libelle="Heure réelle de l'événement *">
        <input type="datetime-local" value={quand} onChange={(e) => setQuand(e.target.value)} className={CHAMP_FENETRE} />
      </ChampPage>
      {pesee && (
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <ChampPage libelle="Poids brut (t)" erreur={brut && !poidsValide(brut) ? 'Poids invalide' : null}>
            <input inputMode="decimal" value={brut} onChange={(e) => setBrut(e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
          <ChampPage libelle="Tare (t)" erreur={tare && !poidsValide(tare) ? 'Poids invalide' : null}>
            <input inputMode="decimal" value={tare} onChange={(e) => setTare(e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
        </div>
      )}
      {reception && (
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <ChampPage libelle="Numéro du ticket CBG *">
            <input value={ticket} onChange={(e) => setTicket(e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
          <ChampPage libelle="Référence du document">
            <input value={documentRef} onChange={(e) => setDocumentRef(e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
        </div>
      )}
      {cible === 'DELIVERED' && etat === 'UNLOADING' && (
        <p role="note" className="rounded-lg bg-attention-doux p-2 text-sm text-attention-texte">
          Le numéro du ticket CBG se note sur la fiche de rotation (FR) ; le voyage compte pour la facture quand la fiche est validée et que le relevé CBG porte ce ticket.
        </p>
      )}
    </PageAction>
  );
};

// Rattachement direct du ticket avec pesee KOGON retire (D-138) : le ticket
// entre par la fiche FR (numero) ou par le releve CBG officiel (poids).
