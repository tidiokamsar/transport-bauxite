import { useEffect, useState } from 'react';
import { Ban, KeyRound, Link2, PauseCircle, PlayCircle, Repeat, Unlink } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Historique } from '../ui/Historique';
import { Informations, OngletPieces, PageDetail, Relation } from '../ui/PageDetail';
import { Puce } from '../ui/Panneau';
import { fusionnerHistoriques, type EvenementHistorique } from '../ui/evenements';
import { lire, trouver, type Lecture } from '../ui/lecture';
import { routeAction, routeDetail } from '../ui/routeur';
import {
  ACTION_REENREGISTRER, COLONNES_APPAREIL, VUE_APPAREILS, actionPermise, dateHeure, etatCommunication, libelleType,
  refusReenregistrement, statutAppareil,
  type ActionAppareil, type Appareil,
} from './appareils';

// Fiche d'un appareil (D-152) : informations, historique des associations
// aux camions, journal append-only (appareils_evenements) et actions
// autorisees par le droit d'ecriture flotte et le statut.

interface Association { id: string; vehicle_id: string; debut: string; fin: string | null; motif: string; motif_fin: string | null; auteur: string | null }
interface Evenement { id: number; evenement: string; motif: string | null; details: Record<string, unknown>; auteur: string | null; le: string }
interface Camion { id: string; registration: string }

const EVENEMENTS: Record<string, string> = {
  invitation: 'Invitation créée', invitation_annulee: 'Invitation annulée', enregistrement: 'Enregistrement par l\'application',
  association: 'Association à un camion', dissociation: 'Dissociation du camion', suspension: 'Suspension', reactivation: 'Réactivation',
  revocation: 'Révocation', rotation: 'Rotation du jeton', remplacement: 'Remplacement', diagnostic: 'Diagnostic', reprise: 'Reprise de l\'existant',
};
const attente = <T,>(): Lecture<T> => ({ lignes: null, erreur: '' });

const detailEvenement = (e: Evenement): string | null => {
  const d = e.details ?? {};
  const morceaux: string[] = [];
  if (d.batterie != null) morceaux.push(`batterie ${String(d.batterie)} %`);
  if (d.version_application) morceaux.push(`application ${String(d.version_application)}`);
  if (d.erreur) morceaux.push(`erreur : ${String(d.erreur)}`);
  if (d.jeton_expire_le) morceaux.push(`jeton valable jusqu'au ${new Date(String(d.jeton_expire_le)).toLocaleDateString('fr-FR')}`);
  if (d.role === 'remplace') morceaux.push('appareil remplacé');
  if (d.role === 'remplacant') morceaux.push('appareil de remplacement');
  return morceaux.length ? morceaux.join(' · ') : null;
};

export const DetailAppareil = ({ id }: { id: string }) => {
  const { hasPermission } = useAuth();
  const [appareil, setAppareil] = useState<Lecture<Appareil>>(attente);
  const [associations, setAssociations] = useState<Lecture<Association>>(attente);
  const [journal, setJournal] = useState<Lecture<Evenement>>(attente);
  const [camions, setCamions] = useState<Record<string, string>>({});

  useEffect(() => {
    lire<Appareil>(supabase.from('v_appareils').select(COLONNES_APPAREIL).eq('id', id), 'appareil').then(setAppareil);
    lire<Association>(supabase.from('appareils_associations').select('id, vehicle_id, debut, fin, motif, motif_fin, auteur')
      .eq('appareil_id', id).order('debut', { ascending: false }), 'associations').then(async (r) => {
      setAssociations(r);
      const ids = [...new Set((r.lignes ?? []).map((a) => a.vehicle_id))];
      if (ids.length) {
        const { data } = await supabase.from('vehicles').select('id, registration').in('id', ids);
        const m: Record<string, string> = {};
        ((data ?? []) as Camion[]).forEach((c) => { m[c.id] = c.registration; });
        setCamions(m);
      }
    });
    lire<Evenement>(supabase.from('appareils_evenements').select('id, evenement, motif, details, auteur, le')
      .eq('appareil_id', id).order('le', { ascending: false }).limit(200), 'journal').then(setJournal);
  }, [id]);

  const a = trouver(appareil.lignes, id);
  const peutGerer = hasPermission('vehicles', 'edit');
  const visible = (act: ActionAppareil) => Boolean(a && peutGerer && actionPermise(act, a));
  const statut = a ? statutAppareil(a.statut) : null;
  const communication = a ? etatCommunication(a.derniere_communication) : null;
  // Reenregistrement (D-220) : invitation liee a l'appareil ; refuse par le serveur si suspendu ou remplace.
  const refusReenr = a ? refusReenregistrement(a.statut) : null;

  const historique: EvenementHistorique[] | null = journal.lignes && fusionnerHistoriques(journal.lignes.map((e) => ({
    id: `appareils_evenements-${e.id}`, le: e.le, libelle: EVENEMENTS[e.evenement] ?? e.evenement,
    detail: detailEvenement(e), motif: e.motif, auteur: e.auteur, source: 'appareils_evenements',
  })));

  return (
    <PageDetail
      vue={VUE_APPAREILS}
      module="Appareils"
      reference={a?.identifiant_materiel ?? 'Appareil'}
      statut={statut}
      resume={a && <>{libelleType(a.type_appareil)}{a.immatriculation ? ` · camion ${a.immatriculation}` : ' · sans camion'}{a.site_nom ? ` · ${a.site_nom}` : ''}</>}
      chargement={appareil.lignes === null && !appareil.erreur}
      erreur={appareil.erreur}
      introuvable={appareil.lignes !== null && !a}
      actions={[
        { id: 'associer', libelle: a?.vehicle_id ? 'Transférer' : 'Associer à un camion', icone: <Link2 className="h-4 w-4" />, visible: visible('associer'), ton: 'principal', vers: routeAction(VUE_APPAREILS, id, 'associer') },
        { id: 'remplacer', libelle: 'Remplacer', icone: <Repeat className="h-4 w-4" />, visible: visible('remplacer'), vers: routeAction(VUE_APPAREILS, id, 'remplacer') },
        { id: 'dissocier', libelle: 'Dissocier', icone: <Unlink className="h-4 w-4" />, visible: visible('dissocier'), vers: routeAction(VUE_APPAREILS, id, 'dissocier') },
        { id: 'suspendre', libelle: 'Suspendre', icone: <PauseCircle className="h-4 w-4" />, visible: visible('suspendre'), vers: routeAction(VUE_APPAREILS, id, 'suspendre') },
        { id: 'reactiver', libelle: 'Réactiver', icone: <PlayCircle className="h-4 w-4" />, visible: visible('reactiver'), vers: routeAction(VUE_APPAREILS, id, 'reactiver') },
        { id: ACTION_REENREGISTRER, libelle: 'Réenregistrer (nouveau code)', icone: <KeyRound className="h-4 w-4" />, visible: Boolean(a && peutGerer && refusReenr === null), vers: routeAction(VUE_APPAREILS, id, ACTION_REENREGISTRER) },
        { id: 'revoquer', libelle: 'Révoquer', icone: <Ban className="h-4 w-4" />, visible: visible('revoquer'), ton: 'danger', vers: routeAction(VUE_APPAREILS, id, 'revoquer') },
      ]}
      onglets={!a ? [] : [
        { id: 'informations', libelle: 'Informations', contenu: (
          <Informations groupes={[
            { titre: 'Identification', champs: [['Identifiant matériel', a.identifiant_materiel], ['Type', libelleType(a.type_appareil)],
              ['Modèle', a.model], ['Fabricant', a.manufacturer], ['Numéro de série', a.numero_serie]] },
            { titre: 'État', champs: [['Statut', statut && <Puce teinte={statut.teinte}>{statut.libelle}</Puce>], ['Motif du dernier changement', a.motif_statut],
              ['Révoqué le', dateHeure(a.revoque_le)], ['Camion', a.immatriculation], ['Associé depuis', dateHeure(a.associe_depuis)], ['Site', a.site_nom],
              ['Réenregistrement', refusReenr ?? "Possible : action « Réenregistrer (nouveau code) », puis bouton « Reenregistrer avec un nouveau code » de l'application"]] },
            { titre: 'Communication', champs: [['Dernière communication', a.derniere_communication
                ? <>{dateHeure(a.derniere_communication)} {communication && <Puce teinte={communication.teinte}>{communication.libelle}</Puce>}</> : null],
              ['Batterie', a.niveau_batterie == null ? null : `${Number(a.niveau_batterie).toLocaleString('fr-FR')} %`],
              ['Dernière erreur', a.derniere_erreur ? `${a.derniere_erreur} (${dateHeure(a.derniere_erreur_le) ?? 'date inconnue'})` : null]] },
            { titre: 'Logiciel et jeton', champs: [['Version Android', a.version_android], ['Version de l\'application', a.version_application],
              ['Jeton émis le', dateHeure(a.jeton_emis_le)], ['Jeton valable jusqu\'au', dateHeure(a.jeton_expire_le)],
              ['Jeton', 'Jamais affiché : seul son hachage est conservé (D-152)']] },
          ]} />
        ) },
        { id: 'relations', libelle: 'Associations', compte: associations.lignes?.length ?? null, contenu: (
          <Relation titre="Historique des associations aux camions" lignes={associations.lignes} erreur={associations.erreur} cle={(x) => x.id}
            vide="Jamais associé à un camion" lien={(x) => routeDetail('vehicles', x.vehicle_id)}
            note="Un appareil n'est associé qu'à un camion à la fois ; un camion n'a qu'une tablette et un boîtier GPS actifs (contrainte serveur)."
            colonnes={[
              { libelle: 'Camion', valeur: (x) => camions[x.vehicle_id] ?? x.vehicle_id.slice(0, 8) },
              { libelle: 'Du', valeur: (x) => dateHeure(x.debut) },
              { libelle: 'Au', valeur: (x) => (x.fin ? dateHeure(x.fin) : <Puce teinte="vert">en cours</Puce>) },
              { libelle: 'Motif', valeur: (x) => x.motif },
              { libelle: 'Motif de fin', valeur: (x) => x.motif_fin ?? '—' },
            ]} />
        ) },
        { id: 'historique', libelle: 'Journal', contenu: (
          <Historique evenements={historique} erreur={journal.erreur} source="appareils_evenements (journal append-only, 200 derniers événements)" />
        ) },
        { id: 'pieces', libelle: 'Pièces jointes', contenu: <OngletPieces objetType={null} objetId={id} peutDeposer={false} libelleObjet="un appareil" /> },
      ]}
    />
  );
};
