import { useMemo } from 'react';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { PlusDOptions } from '../ui/PlusDOptions';
import { routeDetail } from '../ui/routeur';
import { useSaisie } from '../ui/pages';
import { usePreremplir, useContexteSaisie } from '../ui/contexteSaisie';
import { LIBELLE_ORIGINE, type ValeurDeduite } from '../../lib/contexteSaisie';
import { supabase } from '../../lib/supabase';
import type { SiteResume } from '../../contexts/SiteContext';

// Creation d'un voyage par la fonction serveur creer_voyage : reference
// generee par le serveur, voyage « affecte » si camion et chauffeur sont
// choisis, sinon « planifie ». Aucun champ pre-rempli avec une valeur
// inventee (prime, carburant, position). Page /operations/voyages/nouveau
// (lot T4 restes : PageFormulaire, garde des changements non enregistres).
// Lot S3 (D-262 proposee) : origine reprise du site courant, destination
// quand il n'existe qu'un autre site, shift du poste ouvert (ou des
// horaires) ; chargeuse et note repliees sous « Plus d'options ».

export interface Option {
  id: string;
  libelle: string;
}

export const NouveauVoyage = ({
  date,
  sites,
  camions,
  chauffeurs,
  chargeuses,
  shifts,
}: {
  date: string;
  sites: SiteResume[];
  camions: Option[];
  chauffeurs: Option[];
  chargeuses: Option[];
  shifts: Option[];
}) => {
  const saisie = useSaisie({ date, origine: '', destination: '', camion: '', chauffeur: '', chargeuse: '', shift: '', note: '' });
  const { valeurs: form, poser, modifie } = saisie;
  const contexte = useContexteSaisie({ avecPoste: true });
  const autre = (origine: string): ValeurDeduite => {
    const reste = sites.filter((s) => s.id !== origine);
    return origine && reste.length === 1 ? { valeur: reste[0].id, origine: 'unique' } : { valeur: '', origine: null };
  };
  const deduites = contexte.pret ? {
    origine: contexte.site, destination: autre(contexte.site.valeur),
    shift: shifts.some((s) => s.id === contexte.shift.valeur) ? contexte.shift : { valeur: '', origine: null },
  } : null;
  usePreremplir(saisie, deduites);
  const aide = (champ: 'origine' | 'shift', d: ValeurDeduite | undefined) =>
    d?.origine && form[champ] === d.valeur ? LIBELLE_ORIGINE[d.origine] : undefined;

  const maj = (champ: keyof typeof form) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => {
    poser(champ, e.target.value);
    // Origine changee : destination proposee seulement si un seul autre site existe et qu'elle est vide ou egale a l'origine.
    if (champ === 'origine' && (!form.destination || form.destination === e.target.value)) poser('destination', autre(e.target.value).valeur);
  };

  const erreurs = useMemo(() => {
    const e: string[] = [];
    if (!form.date) e.push('Date prévue obligatoire.');
    if (!form.origine || !form.destination) e.push("Choisissez l'origine et la destination du voyage.");
    else if (form.origine === form.destination) e.push("L'origine et la destination doivent être différentes.");
    return e;
  }, [form]);

  const valider = async (): Promise<{ erreur: string } | { vers: string }> => {
    const { data, error } = await supabase.rpc('creer_voyage', {
      p_planned_date: form.date,
      p_departure_site_id: form.origine,
      p_arrival_site_id: form.destination,
      p_vehicle_id: form.camion || null,
      p_driver_id: form.chauffeur || null,
      p_loader_vehicle_id: form.chargeuse || null,
      p_trailer_id: null,
      p_shift_id: form.shift || null,
      p_note: form.note || null,
    });
    if (error) return { erreur: error.message };
    return { vers: routeDetail('trips', data as string) };
  };

  const liste = (valeur: string, onChange: ReturnType<typeof maj>, options: Option[], vide: string) => (
    <select value={valeur} onChange={onChange} className={CHAMP_FENETRE}>
      <option value="">{vide}</option>
      {options.map((o) => <option key={o.id} value={o.id}>{o.libelle}</option>)}
    </select>
  );
  const optionsSites = sites.map((s) => ({ id: s.id, libelle: s.name }));

  return (
    <PageFormulaire vue="trips" module="Voyages et rotations" titre="Nouveau voyage" modifie={modifie} erreurs={erreurs}
      onSoumettre={valider} libelleSoumettre="Créer le voyage"
      description="Référence attribuée par le système ; voyage affecté si camion et chauffeur sont choisis, sinon planifié.">
      {sites.length === 0 && (
        <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
          Aucun site enregistré : créez d'abord les sites de chargement et de déchargement (Administration → Sites).
        </p>
      )}
      <SectionFormulaire titre="Trajet">
        <ChampPage libelle="Origine *" aide={aide('origine', deduites?.origine)}>{liste(form.origine, maj('origine'), optionsSites, 'Choisir un site')}</ChampPage>
        <ChampPage libelle="Destination *">{liste(form.destination, maj('destination'), optionsSites, 'Choisir un site')}</ChampPage>
        <ChampPage libelle="Date prévue *"><input type="date" value={form.date} onChange={maj('date')} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Shift" aide={aide('shift', deduites?.shift)}>{liste(form.shift, maj('shift'), shifts, 'Non précisé')}</ChampPage>
      </SectionFormulaire>
      <SectionFormulaire titre="Ressources">
        <ChampPage libelle="Camion">{liste(form.camion, maj('camion'), camions, 'À affecter plus tard')}</ChampPage>
        <ChampPage libelle="Chauffeur">{liste(form.chauffeur, maj('chauffeur'), chauffeurs, 'À affecter plus tard')}</ChampPage>
        <PlusDOptions nombre={2}>
          <ChampPage libelle="Chargeuse ou pelle">{liste(form.chargeuse, maj('chargeuse'), chargeuses, 'Non précisée')}</ChampPage>
          <ChampPage libelle="Note"><textarea value={form.note} onChange={maj('note')} rows={2} className={CHAMP_FENETRE} /></ChampPage>
        </PlusDOptions>
      </SectionFormulaire>
    </PageFormulaire>
  );
};
