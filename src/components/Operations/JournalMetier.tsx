import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Relation } from '../ui/PageDetail';
import { Provenance } from '../ui/Panneau';
import { identifiantSur, lire } from '../ui/lecture';
import { routeDetail } from '../ui/routeur';

// Onglet « Journal » de la page du voyage (D-142, I8) : evenements du voyage,
// de son camion, de sa chargeuse et de son chauffeur, lus dans la vue
// v_journal_metier (journaux existants nommes dans le vocabulaire du metier ;
// droits et perimetre du lecteur). Lecture seule, du plus recent au plus ancien.

export interface LigneMetier {
  id: string;
  quand: string;
  objet: 'voyage' | 'camion' | 'chauffeur' | 'fiche' | 'document';
  objet_id: string | null;
  reference: string | null;
  evenement: string;
  code: string;
  detail: string | null;
  auteur: string | null;
  lien_type: string | null;
  lien_id: string | null;
}

const OBJETS: Record<string, string> = { voyage: 'Voyage', camion: 'Camion', chauffeur: 'Chauffeur', fiche: 'Fiche', document: 'Document' };

// Ecrans existants seulement ; un document du moteur s'ouvre depuis le dossier du voyage.
const ROUTES: Record<string, (id: string) => string> = {
  voyage: (id) => routeDetail('trips', id),
  camion: (id) => routeDetail('vehicles', id),
  chauffeur: (id) => routeDetail('drivers', id),
  fiche: (id) => routeDetail('fiches', id),
  immobilisation: (id) => routeDetail('immobilisations', id),
  reconciliation: (id) => routeDetail('reconciliation', id),
};

const lienMetier = (l: Pick<LigneMetier, 'lien_type' | 'lien_id'>, tripId?: string): string | null => {
  if (l.lien_type === 'document') return tripId ? routeDetail('trips', tripId, 'dossier') : null;
  const r = l.lien_type ? ROUTES[l.lien_type] : undefined;
  return r && l.lien_id ? r(l.lien_id) : null;
};

const dt = (v: string) => new Date(v).toLocaleString('fr-FR');

export const JournalMetier = ({ tripId, vehiculeIds, chauffeurId }: { tripId: string; vehiculeIds: (string | null | undefined)[]; chauffeurId?: string | null }) => {
  const [lignes, setLignes] = useState<LigneMetier[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [noms, setNoms] = useState<Record<string, string>>({});
  const [heure, setHeure] = useState<Date | null>(null);
  const engins = vehiculeIds.filter((v): v is string => typeof v === 'string' && identifiantSur(v));
  const cleEngins = engins.join(',');

  useEffect(() => {
    if (!identifiantSur(tripId)) return;
    const filtres = [`trip_id.eq.${tripId}`];
    for (const v of cleEngins ? cleEngins.split(',') : []) filtres.push(`and(objet.eq.camion,vehicle_id.eq.${v})`);
    if (chauffeurId && identifiantSur(chauffeurId)) filtres.push(`and(objet.eq.chauffeur,driver_id.eq.${chauffeurId})`);
    let actif = true;
    lire<LigneMetier>(
      supabase.from('v_journal_metier')
        .select('id, quand, objet, objet_id, reference, evenement, code, detail, auteur, lien_type, lien_id')
        .or(filtres.join(','))
        .order('quand', { ascending: false })
        .limit(300),
      'journal metier',
    ).then(async (r) => {
      if (!actif) return;
      setLignes(r.lignes);
      setErreur(r.erreur);
      setHeure(new Date());
      const ids = [...new Set((r.lignes ?? []).map((l) => l.auteur).filter((a): a is string => Boolean(a)))];
      if (ids.length) {
        const { data } = await supabase.from('profiles').select('id, full_name').in('id', ids);
        if (actif) setNoms(Object.fromEntries(((data ?? []) as { id: string; full_name: string }[]).map((p) => [p.id, p.full_name])));
      }
    });
    return () => { actif = false; };
  }, [tripId, cleEngins, chauffeurId]);

  return (
    <div className="space-y-2">
      <Relation<LigneMetier>
        limite={300}
        titre="Journal du voyage, du camion et du chauffeur"
        lignes={lignes}
        erreur={erreur}
        vide="Aucun événement enregistré."
        cle={(l) => l.id}
        colonnes={[
          { libelle: 'Quand', valeur: (l) => dt(l.quand) },
          { libelle: 'Objet', valeur: (l) => OBJETS[l.objet] ?? l.objet },
          { libelle: 'Référence', valeur: (l) => l.reference ?? '—' },
          { libelle: 'Événement', valeur: (l) => { const v = lienMetier(l, tripId); return v ? <a href={v} className="font-semibold text-action-doux-texte hover:underline">{l.evenement}</a> : l.evenement; } },
          { libelle: 'Détail', valeur: (l) => l.detail ?? '—' },
          { libelle: 'Auteur', valeur: (l) => (l.auteur ? noms[l.auteur] ?? `compte ${l.auteur.slice(0, 8)}` : 'Système') },
        ]}
        note="Chaque ligne vient d'un journal existant (cycle du voyage, Dispatch, tickets et relevés, réconciliation, fiches, immobilisations, flotte, habilitations, documents), sans recopie. 300 événements au plus."
      />
      <Provenance source="v_journal_metier (droits et périmètre du lecteur)" heure={heure} />
    </div>
  );
};
