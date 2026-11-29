import { useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { saisirHorsLigne } from '../../lib/offline';
import { formaterDateCopie } from '../../lib/copiesLecture';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { useCopieLecture } from '../ui/horsConnexion';
import { useSaisie } from '../ui/pages';
import { poserAnnonce, routeDetail, routeListe, useRoute } from '../ui/routeur';
import {
  DESCRIPTION_MAX, DESCRIPTION_REQUISE, FONCTION_DECLARATION, TYPES_DECLARABLES, argsDeclaration, erreursDeclaration, heureLocale,
  type SaisieDeclaration,
} from './declarations';

// « Declarer un probleme » (D-216) : un compte connecte (telephone, PWA)
// declare une panne, un probleme technique, un accident ou une anomalie sur un
// camion de son perimetre. La declaration est un evenement A QUALIFIER (D-159),
// routee par le centre de controle selon son type ; elle ne cree ni
// immobilisation, ni ordre de travail, ni incident. Hors connexion, elle part
// dans la file (declarer_evenement_compte, liste blanche) et n'est jamais
// presentee comme recue. Photos : depuis la fiche de l'evenement, une fois
// l'evenement recu par le serveur (pieces jointes D-083).

interface Camion { id: string; registration: string }

const MODULE = 'Exploitation';

export const DeclarerProbleme = ({ vue }: { vue: string }) => {
  // Identifiant de la declaration, fixe pour ce formulaire : un renvoi ne cree pas de doublon.
  const [clientId] = useState(() => crypto.randomUUID());
  // Lot S3 (D-262 proposee) : camion repris du contexte (fiche du camion, voyage : ?camion=).
  const camionContexte = useRoute().requete.camion ?? '';
  const initial = useMemo<SaisieDeclaration>(() => ({ type: '', vehicle_id: camionContexte, survenu_le: heureLocale(Date.now()), description: '' }), [camionContexte]);
  const { valeurs, poser, modifie } = useSaisie(initial);
  const [camions, setCamions] = useState<Camion[] | null>(null);
  const [erreurCamions, setErreurCamions] = useState('');
  // Hors connexion : derniere liste des camions copiee sur ce poste par l'ecran Vehicules (lecture
  // seule, avec son heure). Rien n'est ecrit ici : la copie complete de cet ecran n'est pas remplacee.
  const copie = useCopieLecture<Camion>('vehicles', null);

  useEffect(() => {
    let actif = true;
    supabase.from('vehicles').select('id, registration').order('registration').then(({ data, error }) => {
      if (!actif) return;
      if (error) setErreurCamions(`Liste des camions indisponible : ${error.message}`);
      else setCamions((data ?? []) as Camion[]);
    });
    return () => { actif = false; };
  }, []);

  const liste = camions ?? copie?.lignes ?? [];
  const erreurs = erreursDeclaration(valeurs);
  const groupes = ['Technique', 'Sécurité', 'Exploitation'] as const;

  return (
    <PageFormulaire
      vue={vue} module={MODULE} titre="Déclarer un problème"
      description="Panne, problème technique, accident ou anomalie sur un camion. La déclaration est transmise à l'exploitation et aux responsables concernés pour qualification ; elle ne déclare pas d'immobilisation et ne crée pas d'ordre de travail."
      modifie={modifie} erreurs={Object.values(erreurs)} libelleSoumettre="Envoyer la déclaration" fonctionHorsLigne={FONCTION_DECLARATION}
      onSoumettre={async () => {
        const { data, error, file, clientId: idFile } = await saisirHorsLigne(FONCTION_DECLARATION, argsDeclaration(valeurs, clientId));
        if (file) {
          poserAnnonce(`Déclaration enregistrée sur ce poste, en attente d'envoi : NON REÇUE par le serveur (identifiant client ${idFile ?? 'inconnu'}). Suivi : Saisies hors connexion.`);
          return { vers: routeListe(vue) };
        }
        if (error) return { erreur: error.message };
        poserAnnonce('Déclaration reçue par le serveur, à qualifier. Vous pouvez joindre des photos.');
        return { vers: typeof data === 'string' ? routeDetail(vue, data, 'photos') : routeListe(vue) };
      }}
    >
      <SectionFormulaire titre="Problème">
        <ChampPage libelle="Type de problème *" erreur={erreurs.type}>
          <select value={valeurs.type} onChange={(e) => poser('type', e.target.value)} className={CHAMP_FENETRE}>
            <option value="">Choisir</option>
            {groupes.map((g) => (
              <optgroup key={g} label={g}>
                {TYPES_DECLARABLES.filter((t) => t.groupe === g).map((t) => <option key={t.code} value={t.code}>{t.libelle}</option>)}
              </optgroup>
            ))}
          </select>
        </ChampPage>
        <ChampPage libelle="Camion *" erreur={erreurs.vehicle_id ?? (erreurCamions || null)}
          aide={!camions && copie ? `Liste copiée le ${formaterDateCopie(copie.copieLe)} (hors connexion).` : undefined}>
          <select value={valeurs.vehicle_id} onChange={(e) => poser('vehicle_id', e.target.value)} className={CHAMP_FENETRE}>
            <option value="">{camions === null && !copie ? 'Chargement des camions…' : 'Choisir'}</option>
            {liste.map((c) => <option key={c.id} value={c.id}>{c.registration}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Survenu le *" erreur={erreurs.survenu_le} aide="Heure du problème, pas celle de l'envoi.">
          <input type="datetime-local" value={valeurs.survenu_le} onChange={(e) => poser('survenu_le', e.target.value)} className={CHAMP_FENETRE} />
        </ChampPage>
        <ChampPage libelle={DESCRIPTION_REQUISE.includes(valeurs.type) ? 'Description *' : 'Description'} erreur={erreurs.description}
          aide={`${valeurs.description.trim().length} / ${DESCRIPTION_MAX} caractères. Photos : depuis la fiche de la déclaration, une fois reçue.`}>
          <textarea rows={4} value={valeurs.description} onChange={(e) => poser('description', e.target.value)} className={CHAMP_FENETRE} />
        </ChampPage>
      </SectionFormulaire>
    </PageFormulaire>
  );
};
