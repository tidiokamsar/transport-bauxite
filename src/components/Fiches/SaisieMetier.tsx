import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { useSaisie } from '../ui/pages';
import { poserAnnonce, routeDetail } from '../ui/routeur';
import { TYPES_FICHE, type TypeFiche } from './fiches';
import { VUE_FICHES } from './cycleFiche';

// Saisie generique d'une ligne de fiche metier (D-134). Chaque type envoie
// ses champs a `saisir_ligne_fiche`, qui appelle la fonction du module
// proprietaire (controle depart, livraison, ticket, poste, achat, inventaire,
// kilometrage, pneu, stock). Aucune ecriture directe.

type TypeChamp = 'text' | 'number' | 'date' | 'datetime' | 'textarea';
interface Champ { cle: string; libelle: string; type: TypeChamp; source?: 'vehicules' | 'chauffeurs' | 'voyages' | 'pneus' | 'cuves' | 'fournisseurs' | 'postes'; aide?: string; valeurs?: { valeur: string; libelle: string }[] }

const CHAMPS: Record<string, Champ[]> = {
  controle_avant_depart: [
    { cle: 'vehicle_id', libelle: 'Engin', type: 'text', source: 'vehicules' },
    { cle: 'driver_id', libelle: 'Chauffeur', type: 'text', source: 'chauffeurs' },
    { cle: 'date', libelle: 'Date et heure', type: 'datetime' },
    { cle: 'km', libelle: 'Compteur (km)', type: 'number' },
    { cle: 'note', libelle: 'Observation', type: 'textarea' },
  ],
  livraison_carburant: [
    { cle: 'reference', libelle: 'Reference du bon', type: 'text' },
    { cle: 'date', libelle: 'Date', type: 'date' },
    { cle: 'volume_litres', libelle: 'Volume (L)', type: 'number' },
    { cle: 'prix_litre', libelle: 'Prix au litre', type: 'number' },
    { cle: 'document_ref', libelle: 'Reference du document', type: 'text' },
    { cle: 'note', libelle: 'Observation', type: 'textarea' },
  ],
  collecte_tickets: [
    { cle: 'trip_id', libelle: 'Voyage', type: 'text', source: 'voyages' },
    { cle: 'ticket', libelle: 'Numero de ticket', type: 'text' },
    { cle: 'brut', libelle: 'Poids brut (t)', type: 'number' },
    { cle: 'tare', libelle: 'Tare (t)', type: 'number' },
    { cle: 'mesure_le', libelle: 'Mesure le', type: 'datetime' },
    { cle: 'document_ref', libelle: 'Reference du ticket', type: 'text' },
  ],
  cloture_poste: [
    { cle: 'poste_id', libelle: 'Poste', type: 'text', source: 'postes' },
    { cle: 'consignes_sortie', libelle: 'Consignes de sortie', type: 'textarea' },
    { cle: 'rapport', libelle: 'Rapport de poste', type: 'textarea' },
  ],
  demande_approvisionnement: [
    { cle: 'fournisseur_id', libelle: 'Fournisseur', type: 'text', source: 'fournisseurs' },
    { cle: 'depot_id', libelle: 'Depot (identifiant)', type: 'text' },
    { cle: 'livraison_prevue', libelle: 'Livraison prevue', type: 'date' },
    { cle: 'note', libelle: 'Objet', type: 'textarea' },
    { cle: 'lignes', libelle: 'Lignes (JSON)', type: 'textarea', aide: 'Exemple : [{"article_id":"...","quantite":2}]' },
  ],
  inventaire: [
    { cle: 'mode', libelle: 'Type d inventaire', type: 'text', valeurs: [{ valeur: 'carburant', libelle: 'Carburant (cuve)' }, { valeur: 'stock', libelle: 'Stock (magasin)' }] },
    { cle: 'stockage_id', libelle: 'Cuve', type: 'text', source: 'cuves' },
    { cle: 'volume_mesure', libelle: 'Volume mesure (L)', type: 'number' },
    { cle: 'date', libelle: 'Date', type: 'datetime' },
    { cle: 'methode', libelle: 'Méthode de mesure', type: 'text', valeurs: [{ valeur: 'jauge', libelle: 'Jauge' }, { valeur: 'compteur', libelle: 'Compteur' }, { valeur: 'physique', libelle: 'Comptage physique' }] },
    { cle: 'article_id', libelle: 'Article (stock)', type: 'text' },
    { cle: 'depot_id', libelle: 'Depot (stock)', type: 'text' },
    { cle: 'quantite_comptee', libelle: 'Quantite comptee (stock)', type: 'number' },
    { cle: 'motif', libelle: 'Motif', type: 'text' },
  ],
  releve_kilometrique: [
    { cle: 'vehicle_id', libelle: 'Camion', type: 'text', source: 'vehicules' },
    { cle: 'moment', libelle: 'Moment du relevé', type: 'text', valeurs: [{ valeur: 'depart_charge', libelle: 'Départ chargement' }, { valeur: 'arrivee_depot', libelle: 'Arrivée dépôt' }, { valeur: 'fin_rotation', libelle: 'Fin de rotation' }, { valeur: 'autre', libelle: 'Autre' }] },
 
    { cle: 'valeur', libelle: 'Compteur (km)', type: 'number' },
    { cle: 'quand', libelle: 'Date et heure', type: 'datetime' },
    { cle: 'trip_id', libelle: 'Voyage (obligatoire sauf moment « Autre »)', type: 'text', source: 'voyages' },
    { cle: 'reference', libelle: 'Reference', type: 'text' },
  ],
  intervention_pneumatique: [
    { cle: 'tire_id', libelle: 'Pneu', type: 'text', source: 'pneus' },
    { cle: 'nature', libelle: 'Nature (controle, usure, pression)', type: 'text' },
    { cle: 'pression_bar', libelle: 'Pression (bar)', type: 'number' },
    { cle: 'temperature_c', libelle: 'Temperature (C)', type: 'number' },
    { cle: 'km', libelle: 'Compteur (km)', type: 'number' },
    { cle: 'mesures', libelle: 'Mesures (JSON)', type: 'textarea', aide: 'Exemple : {"profondeur_mm":12}' },
    { cle: 'constats', libelle: 'Constats (JSON)', type: 'textarea', aide: 'Exemple : ["usure irreguliere"]' },
    { cle: 'note', libelle: 'Observation', type: 'textarea' },
  ],
  entree_magasin: [
    { cle: 'article_id', libelle: 'Article (identifiant)', type: 'text' },
    { cle: 'depot_id', libelle: 'Depot (identifiant)', type: 'text' },
    { cle: 'quantite', libelle: 'Quantite', type: 'number' },
    { cle: 'prix_unitaire', libelle: 'Prix unitaire', type: 'number' },
    { cle: 'reference', libelle: 'Reference', type: 'text' },
    { cle: 'note', libelle: 'Observation', type: 'textarea' },
  ],
  sortie_magasin: [
    { cle: 'article_id', libelle: 'Article (identifiant)', type: 'text' },
    { cle: 'depot_id', libelle: 'Depot (identifiant)', type: 'text' },
    { cle: 'quantite', libelle: 'Quantite', type: 'number' },
    { cle: 'vehicle_id', libelle: 'Engin', type: 'text', source: 'vehicules' },
    { cle: 'reference', libelle: 'Reference', type: 'text' },
    { cle: 'note', libelle: 'Observation', type: 'textarea' },
  ],
  transfert_magasin: [
    { cle: 'article_id', libelle: 'Article (identifiant)', type: 'text' },
    { cle: 'depot_source', libelle: 'Depot source', type: 'text' },
    { cle: 'depot_destination', libelle: 'Depot destination', type: 'text' },
    { cle: 'quantite', libelle: 'Quantite', type: 'number' },
    { cle: 'reference', libelle: 'Reference', type: 'text' },
    { cle: 'note', libelle: 'Observation', type: 'textarea' },
  ],
};

interface Option { id: string; libelle: string }

export const SaisieMetierPage = ({ fiche }: { fiche: { id: string; type: string; numero: string } }) => {
  const champs = CHAMPS[fiche.type] ?? [];
  const [options, setOptions] = useState<Record<string, Option[]>>({});
  const { valeurs, poser, modifie } = useSaisie<Record<string, string>>({});
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    Promise.all([
      supabase.from('vehicles').select('id, registration').order('registration'),
      supabase.from('drivers').select('id, name').order('name'),
      supabase.from('trips').select('id, reference, planned_date').order('planned_date', { ascending: false }).limit(200),
      supabase.from('tires').select('id, code_sigtb').order('code_sigtb').limit(500),
      supabase.from('stockages_carburant').select('id, code, libelle').order('code'),
      supabase.from('suppliers').select('id, company_name').order('company_name'),
      supabase.from('postes').select('id, date_poste, statut').in('statut', ['ouvert', 'en_cours']).order('date_poste', { ascending: false }).limit(50),
    ]).then(([v, d, t, p, s, f, po]) => {
      setOptions({
        vehicules: (v.data ?? []).map((x) => ({ id: x.id as string, libelle: x.registration as string })),
        chauffeurs: (d.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })),
        voyages: (t.data ?? []).map((x) => ({ id: x.id as string, libelle: `${x.reference} · ${x.planned_date}` })),
        pneus: (p.data ?? []).map((x) => ({ id: x.id as string, libelle: (x.code_sigtb as string) ?? (x.id as string) })),
        cuves: (s.data ?? []).map((x) => ({ id: x.id as string, libelle: `${x.code} · ${x.libelle}` })),
        fournisseurs: (f.data ?? []).map((x) => ({ id: x.id as string, libelle: x.company_name as string })),
        postes: (po.data ?? []).map((x) => ({ id: x.id as string, libelle: `${x.date_poste} · ${x.statut}` })),
      });
    });
  }, []);

  const ligne = () => {
    const l: Record<string, unknown> = {};
    for (const c of champs) {
      const brut = (valeurs[c.cle] ?? '').trim();
      if (!brut) continue;
      if (c.cle === 'lignes' || c.cle === 'mesures' || c.cle === 'constats') {
        try { l[c.cle] = JSON.parse(brut); } catch { throw new Error(`Champ « ${c.libelle} » : JSON invalide.`); }
      } else if (c.type === 'number') {
        const n = Number(brut.replace(',', '.'));
        if (!Number.isFinite(n)) throw new Error(`Champ « ${c.libelle} » : nombre attendu.`);
        l[c.cle] = n;
      } else {
        l[c.cle] = brut;
      }
    }
    if (l.mode === 'stock') { delete l.stockage_id; delete l.volume_mesure; delete l.methode; }
    else if (l.mode === 'carburant') { delete l.article_id; delete l.depot_id; delete l.quantite_comptee; }
    delete l.mode;
    return l;
  };

  return (
    <PageFormulaire
      vue={VUE_FICHES}
      module="Fiches terrain"
      titre={`Saisir une ligne · ${TYPES_FICHE[fiche.type as TypeFiche]?.libelle ?? fiche.type}`}
      reference={fiche.numero}
      description="La ligne est enregistree par la fonction du module proprietaire ; elle n'ecrase aucune donnee et reste tracee au journal de la fiche."
      modifie={modifie}
      erreurs={erreur ? [erreur] : []}
      libelleSoumettre="Enregistrer la ligne"
      onSoumettre={async () => {
        setErreur('');
        let l: Record<string, unknown>;
        try { l = ligne(); } catch (e) { setErreur((e as Error).message); return { erreur: (e as Error).message }; }
        const { error } = await supabase.rpc('saisir_ligne_fiche', { p_fiche_id: fiche.id, p_rang: 1, p_ligne: l, p_motif_correction: null });
        if (error) { setErreur(error.message); return { erreur: error.message }; }
        poserAnnonce('Ligne enregistree.');
        return { vers: routeDetail(VUE_FICHES, fiche.id) };
      }}
    >
      <SectionFormulaire titre="Ligne metier">
        {champs.map((c) => {
          const opts = c.source ? options[c.source] ?? [] : [];
          return (
            <ChampPage key={c.cle} libelle={c.libelle} aide={c.aide}>
              {c.source ? (
                <select value={valeurs[c.cle] ?? ''} onChange={(e) => poser(c.cle, e.target.value)} className={CHAMP_FENETRE}>
                  <option value="">Choisir</option>
                  {opts.map((o) => <option key={o.id} value={o.id}>{o.libelle}</option>)}
                </select>
              ) : c.valeurs ? (
                <select value={valeurs[c.cle] ?? ''} onChange={(e) => poser(c.cle, e.target.value)} className={CHAMP_FENETRE}>
                  <option value="">Choisir</option>
                  {c.valeurs.map((v) => <option key={v.valeur} value={v.valeur}>{v.libelle}</option>)}
                </select>
              ) : c.type === 'textarea' ? (
                <textarea value={valeurs[c.cle] ?? ''} onChange={(e) => poser(c.cle, e.target.value)} rows={2} className={CHAMP_FENETRE} />
              ) : (
                <input type={c.type === 'datetime' ? 'datetime-local' : c.type} value={valeurs[c.cle] ?? ''} onChange={(e) => poser(c.cle, e.target.value)} className={CHAMP_FENETRE} />
              )}
            </ChampPage>
          );
        })}
      </SectionFormulaire>
    </PageFormulaire>
  );
};
