import { useMemo, useState } from 'react';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { routeDetail } from '../ui/routeur';
import { supabase } from '../../lib/supabase';
import type { SiteResume } from '../../contexts/SiteContext';

// Creation d'un voyage par la fonction serveur creer_voyage : reference
// generee par le serveur, voyage « affecte » si camion et chauffeur sont
// choisis, sinon « planifie ». Aucun champ pre-rempli avec une valeur
// inventee (prime, carburant, position). Page /operations/voyages/nouveau
// (lot T4 restes : PageFormulaire, garde des changements non enregistres).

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
  const initial = { date, origine: '', destination: '', camion: '', chauffeur: '', chargeuse: '', shift: '', note: '' };
  const [form, setForm] = useState(initial);
  const modifie = (Object.keys(initial) as (keyof typeof initial)[]).some((k) => form[k] !== initial[k]);

  const maj = (champ: keyof typeof form) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) =>
    setForm({ ...form, [champ]: e.target.value });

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
      description="Référence attribuée par le serveur ; voyage affecté si camion et chauffeur sont choisis, sinon planifié.">
      {sites.length === 0 && (
        <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
          Aucun site enregistré : créez d'abord les sites de chargement et de déchargement (Administration → Sites).
        </p>
      )}
      <SectionFormulaire titre="Trajet">
        <ChampPage libelle="Date prévue *"><input type="date" value={form.date} onChange={maj('date')} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Shift">{liste(form.shift, maj('shift'), shifts, 'Non précisé')}</ChampPage>
        <ChampPage libelle="Origine *">{liste(form.origine, maj('origine'), optionsSites, 'Choisir un site')}</ChampPage>
        <ChampPage libelle="Destination *">{liste(form.destination, maj('destination'), optionsSites, 'Choisir un site')}</ChampPage>
      </SectionFormulaire>
      <SectionFormulaire titre="Ressources">
        <ChampPage libelle="Camion">{liste(form.camion, maj('camion'), camions, 'À affecter plus tard')}</ChampPage>
        <ChampPage libelle="Chauffeur">{liste(form.chauffeur, maj('chauffeur'), chauffeurs, 'À affecter plus tard')}</ChampPage>
        <ChampPage libelle="Chargeuse ou pelle" className="sm:col-span-2">{liste(form.chargeuse, maj('chargeuse'), chargeuses, 'Non précisée')}</ChampPage>
        <ChampPage libelle="Note" className="sm:col-span-2"><textarea value={form.note} onChange={maj('note')} rows={2} className={CHAMP_FENETRE} /></ChampPage>
      </SectionFormulaire>
    </PageFormulaire>
  );
};
