import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { useSaisie } from '../ui/pages';
import { SectionMotif } from '../ui/SectionMotif';
import { PlusDOptions } from '../ui/PlusDOptions';
import { LIBELLE_ORIGINE } from '../../lib/contexteSaisie';
import { erreurMotif } from '../ui/motifModification';
import { lire, trouver } from '../ui/lecture';
import { routeDetail, routeListe } from '../ui/routeur';
import type { Vehicle, VehiculeDescriptif } from '../../types/vehicle';
import { COLONNES_VEHICULE, TYPES_VEHICULE, VUE_VEHICULES } from './flotte';
import { corpsVehicule, erreursVehicule, saisieDepuisVehicule } from './saisieVehicule';

// Creation et modification des champs descriptifs d'un engin en pleine page
// (D-062, D-090 ; remplace VehicleModal). Le statut, la propriete et le
// contrat passent par les actions de la fiche (fonctions serveur, journal) ;
// le kilometrage par les releves de compteur (D-043). Creation et
// modification par la fonction serveur definir_vehicule (perimetre de site,
// journal_flotte ; lot T2, D-195 proposee).

export const FormulaireVehicule = ({ id }: { id?: string }) => {
  const { sites } = useSite();
  const { profile } = useAuth();
  // Profil borne : l'engin est enregistre sur son site ; « engin global »
  // n'est propose qu'a un profil global (D-038, D-078).
  const siteProfil = profile?.site_id ?? null;
  const [vehicule, setVehicule] = useState<Vehicle | null>(null);
  const [chargement, setChargement] = useState(Boolean(id));
  const [erreurChargement, setErreurChargement] = useState('');
  const [motif, setMotif] = useState('');
  // Lot S3 (D-262 proposee) : a la creation, site choisi dans la barre du haut (choix explicite ; « engin global » reste possible).
  const { siteId: siteBarre } = useSite();
  const { valeurs: f, poser, modifie, initialiser } = useSaisie({ ...saisieDepuisVehicule(null, siteProfil), ...(!id && !siteProfil && siteBarre ? { site_id: siteBarre } : {}) });

  useEffect(() => {
    if (!id) return;
    void lire<Vehicle>(supabase.from('v_vehicules').select(COLONNES_VEHICULE).eq('id', id), 'engin').then(async (r) => {
      const trouve = trouver(r.lignes, id);
      if (!trouve) {
        setErreurChargement(r.erreur || 'Engin introuvable ou hors de vos sites autorisés.');
        setChargement(false);
        return;
      }
      const { data, error } = await supabase.rpc('vehicule_champs_confidentiels', { p_vehicle: id });
      const confidentiel = Array.isArray(data) ? data[0] : data;
      const v = { ...trouve, chassis_number: confidentiel?.chassis_number ?? null };
      setErreurChargement(r.erreur || error?.message || '');
      setVehicule(v);
      initialiser(saisieDepuisVehicule(v, siteProfil));
      setChargement(false);
    });
  }, [id, initialiser, siteProfil]);

  const erreurs = erreursVehicule(f);
  const soumettre = async (): Promise<{ erreur: string } | { vers: string }> => {
    const corps: VehiculeDescriptif = corpsVehicule(f, siteProfil);
    const { data, error } = await supabase.rpc('definir_vehicule', { p_id: vehicule?.id ?? null, p_donnees: corps, p_motif: vehicule ? motif.trim() : null });
    if (error) return { erreur: error.message };
    if (vehicule) return { vers: routeDetail(VUE_VEHICULES, vehicule.id) };
    const nouveau = typeof data === 'string' ? data : null;
    return { vers: nouveau ? routeDetail(VUE_VEHICULES, nouveau) : routeListe(VUE_VEHICULES) };
  };

  const texte = (cle: keyof typeof f, libelle: string, options: { type?: string; inputMode?: 'decimal' | 'numeric'; erreur?: string } = {}) => (
    <ChampPage libelle={libelle} erreur={options.erreur}>
      <input type={options.type ?? 'text'} inputMode={options.inputMode} value={f[cle]}
        onChange={(e) => poser(cle, cle === 'year' ? e.target.value.replace(/\D/g, '') : e.target.value)} className={CHAMP_FENETRE} />
    </ChampPage>
  );

  return (
    <PageFormulaire
      vue={VUE_VEHICULES}
      module="Véhicules et engins"
      titre={id ? `Modifier ${vehicule?.registration ?? 'l\'engin'}` : 'Nouvel engin'}
      reference={vehicule?.registration}
      id={id}
      description="Propriété, contrat et statut se renseignent depuis la fiche de l'engin (actions journalisées) ; le kilométrage par les relevés de compteur."
      modifie={modifie}
      erreurs={[...erreurs, ...erreurMotif(Boolean(vehicule), motif)]}
      onSoumettre={soumettre}
      libelleSoumettre="Enregistrer"
      chargement={chargement}
      erreurChargement={erreurChargement}
    >
      <SectionFormulaire titre="Identification">
        {texte('registration', 'Immatriculation *')}
        {texte('brand_model', 'Marque et modèle *')}
        <ChampPage libelle="Type *">
          <select value={f.vehicle_type} onChange={(e) => poser('vehicle_type', e.target.value)} className={CHAMP_FENETRE}>
            <option value="">Choisir</option>
            {Object.entries(TYPES_VEHICULE).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
        </ChampPage>
        {texte('capacity_tonnes', 'Capacité (t) *', { inputMode: 'decimal', erreur: erreurs.find((m) => m.startsWith('Capacité en tonnes')) })}
      </SectionFormulaire>
      <SectionFormulaire titre="Affectation et échéances">
        <ChampPage libelle="Site d'affectation" aide={siteProfil ? 'Votre profil est rattaché à ce site : l\'engin y est enregistré.' : !id && siteBarre && f.site_id === siteBarre ? LIBELLE_ORIGINE.barre : undefined}>
          <select value={siteProfil ?? f.site_id} onChange={(e) => poser('site_id', e.target.value)} disabled={Boolean(siteProfil)} className={CHAMP_FENETRE}>
            {!siteProfil && <option value="">Aucun (engin global)</option>}
            {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
        </ChampPage>
        {/* Lot S3 (D-262 proposee) : champs facultatifs replies a la creation, deplies en modification. */}
        <PlusDOptions nombre={4} ouvert={Boolean(id)}>
          {texte('year', 'Année', { inputMode: 'numeric' })}
          {texte('chassis_number', 'Numéro de châssis')}
          {texte('insurance_expiry', 'Expiration assurance', { type: 'date' })}
          {texte('technical_inspection_expiry', 'Expiration visite technique', { type: 'date' })}
        </PlusDOptions>
      </SectionFormulaire>
      {id && (
        <p className="rounded-lg bg-action-doux p-3 text-sm text-action-doux-texte">
          La tare de référence ne se saisit pas dans ce formulaire : elle se propose, se valide (administrateur KOGON) et se retire dans la fiche, onglet « Tare de référence ».
          <a href={routeDetail(VUE_VEHICULES, id, 'tare')} className="ml-1 font-semibold underline">Ouvrir la tare de référence</a>
        </p>
      )}
      {vehicule && <SectionMotif valeur={motif} onChange={setMotif} />}
    </PageFormulaire>
  );
};
