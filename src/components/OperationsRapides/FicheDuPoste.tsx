import { useEffect, useState } from 'react';
import { FileText, Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { jourLocal } from '../../lib/contexteSaisie';
import { messageLisible } from '../../lib/erreurs';
import { libelleFiche } from '../../lib/vocabulaire';
import { MessageErreur } from '../ui/Etats';
import { AvisLimite } from '../ui/AvisLimite';
import { SansDonnees } from '../ui/Panneau';
import { useRoute } from '../ui/routeur';
import { ETATS_A_SAISIR } from '../MonTravail/espaces';
import { routeImpressionFicheCarburant, routeSaisieFiche } from '../Fiches/socle/socle';
import { routeImpressionFicheFlotte } from '../Vehicles/fichesFlotte';
import { Bloc, CadreRapide } from './CadreRapide';
import { BOUTON_RAPIDE } from './styles';

// Pleins et pointages par la fiche du poste (lot S3, D-262 proposee). Regle
// conservee : chaque plein (fiche de distribution, FC) et chaque pointage
// d'engin (fiche de pointage, FP) est note et signe sur la feuille, saisi,
// puis valide par une autre personne ; aucune saisie directe n'existe cote
// serveur (une seule porte pour distribuer ; aucun pointage hors fiche).
// L'ecran raccourcit ce qui peut l'etre sans toucher a la regle : il
// retrouve les feuilles imprimees du jour (et de la veille, poste de nuit)
// et ouvre leur saisie avec le numero deja rempli ; sans feuille, il ouvre
// l'impression preremplie (cuve unique, engin du contexte).

type Genre = 'plein' | 'pointage';

interface FicheTerrain { id: string; numero: string; etat: string; date_fiche: string; stockage_id: string | null; vehicle_id: string | null }

const DEF: Record<Genre, { type: string; code: 'FC' | 'FP'; vue: string; module: string; titre: string; sousTitre: string; regle: string }> = {
  plein: {
    type: 'carburant', code: 'FC', vue: 'fuel', module: 'fuel', titre: 'Enregistrer les pleins du poste',
    sousTitre: 'Les fiches de distribution du jour à saisir : touchez la vôtre, la saisie s\'ouvre avec son numéro.',
    regle: 'Chaque plein est noté et signé par le bénéficiaire sur la fiche de distribution, puis saisi et validé par une autre personne : la sortie de cuve n\'est écrite qu\'à la validation.',
  },
  pointage: {
    type: 'pointage_engins', code: 'FP', vue: 'vehicles', module: 'maintenance', titre: 'Pointer les heures des engins',
    sousTitre: 'Les fiches de pointage du jour à saisir : touchez celle de l\'engin, la saisie s\'ouvre avec son numéro.',
    regle: 'Les heures (horamètre, heures productives, arrêts) sont notées sur la fiche de pointage, puis saisies et validées par une autre personne : seules les fiches validées comptent pour le contrôle des factures Neemba.',
  },
};

const hier = () => { const d = new Date(); d.setDate(d.getDate() - 1); return jourLocal(d); };
const date = (j: string) => new Date(`${j}T00:00:00`).toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' });

export const FicheDuPoste = ({ genre }: { genre: Genre }) => {
  const d = DEF[genre];
  const route = useRoute();
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission(d.module, 'create') || hasPermission(d.module, 'edit');
  const engin = route.requete.camion ?? '';
  const [fiches, setFiches] = useState<FicheTerrain[] | null>(null);
  const [noms, setNoms] = useState<Map<string, string>>(new Map());
  const [cuves, setCuves] = useState<{ id: string }[]>([]);
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    let actif = true;
    let q = supabase.from('fiches_terrain').select('id, numero, etat, date_fiche, stockage_id, vehicle_id')
      .eq('type', d.type).in('etat', ETATS_A_SAISIR).gte('date_fiche', hier()).order('date_fiche', { ascending: false }).order('numero').limit(50);
    if (genre === 'pointage' && engin) q = q.eq('vehicle_id', engin);
    Promise.all([
      q,
      genre === 'plein' ? supabase.from('stockages_carburant').select('id, code').eq('actif', true) : supabase.from('vehicles').select('id, registration'),
    ]).then(([f, r]) => {
      if (!actif) return;
      setErreur(f.error ? `Fiches illisibles : ${messageLisible(f.error)}` : '');
      setFiches((f.data ?? []) as FicheTerrain[]);
      const lignes = (r.data ?? []) as { id: string; code?: string; registration?: string }[];
      setNoms(new Map(lignes.map((x) => [x.id, x.code ?? x.registration ?? ''])));
      if (genre === 'plein') setCuves(lignes);
    });
    return () => { actif = false; };
  }, [d.type, genre, engin]);

  const impression = genre === 'plein'
    ? routeImpressionFicheCarburant(cuves.length === 1 ? cuves[0].id : undefined)
    : routeImpressionFicheFlotte('FP', engin || undefined);

  return (
    <CadreRapide titre={d.titre} sousTitre={d.sousTitre}>
      {!peutEcrire && <MessageErreur>Droit d'écriture requis pour saisir ces fiches.</MessageErreur>}
      <Bloc titre={`Fiches à saisir : ${libelleFiche(d.code)}`}>
        {erreur && <MessageErreur>{erreur}</MessageErreur>}
        {fiches === null ? <p role="status" className="text-sm text-texte-3">Chargement des fiches…</p>
          : fiches.length === 0 ? <SansDonnees message="Aucune fiche imprimée à saisir aujourd'hui (ni hier soir)" detail="Imprimez la fiche du poste, faites-la remplir sur le terrain, puis revenez la saisir ici." />
            : (
              <ul className="space-y-2" aria-label="Fiches à saisir">
                {fiches.map((f) => (
                  <li key={f.id}>
                    <a href={routeSaisieFiche(d.vue, f.numero)} className="flex min-h-[56px] items-center gap-3 rounded-xl border border-bordure bg-surface px-3 py-2 hover:bg-surface-2">
                      <FileText className="h-5 w-5 shrink-0 text-texte-3" aria-hidden="true" />
                      <span className="min-w-0 flex-1">
                        <span className="block font-bold text-texte">{f.numero}</span>
                        <span className="block text-xs text-texte-3">
                          {date(f.date_fiche)}
                          {genre === 'plein' && f.stockage_id ? ` · cuve ${noms.get(f.stockage_id) || 'non visible'}` : ''}
                          {genre === 'pointage' && f.vehicle_id ? ` · ${noms.get(f.vehicle_id) || 'engin non visible'}` : ''}
                        </span>
                      </span>
                      <span className="text-sm font-semibold text-lien">Saisir</span>
                    </a>
                  </li>
                ))}
              </ul>
            )}
        <AvisLimite nombre={fiches?.length} limite={50} quoi="fiches" />
        <a href={impression} className={`${BOUTON_RAPIDE}`}><Printer className="h-5 w-5" aria-hidden="true" /> Imprimer la fiche du poste</a>
      </Bloc>
      <p className="text-sm text-texte-3">{d.regle}</p>
    </CadreRapide>
  );
};
