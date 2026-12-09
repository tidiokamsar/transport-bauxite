import { SansDonnees } from '../ui/Panneau';
import { useRoute } from '../ui/routeur';
import { useOperationsPermises } from './useOperationsPermises';
import { BoutonsSaisieRapide } from './BoutonsSaisieRapide';
import { SaisieEtapesVoyage } from './SaisieEtapesVoyage';
import { ReleveKmRapide } from './ReleveKmRapide';
import { PanneRapide } from './PanneRapide';
import { FicheDuPoste } from './FicheDuPoste';
import { FichesKit } from './FichesKit';
import { TitreModule } from '../ui/TitreModule';

// Saisies rapides (lot S3, D-262 proposee) : page d'entree (menu de niveau 1
// des roles de terrain) et aiguillage des six ecrans, chacun sur sa route
// (droit de lecture verifie par le routeur, ecriture par le serveur).

const Accueil = () => {
  const ops = useOperationsPermises();
  return (
    <div className="space-y-6">
      <TitreModule titre="Saisies rapides" sousTitre="Les fiches et opérations du terrain, chacune sur un écran court, préremplie avec ce que le système sait déjà." />
      <FichesKit />
      <section aria-label="Autres saisies" className="space-y-3">
        <h2 className="text-lg font-bold text-texte">Autres saisies du terrain</h2>
        {ops.length === 0 ? <SansDonnees message="Aucune saisie rapide pour votre profil" detail="Ces saisies demandent un droit d'écriture sur les voyages, le carburant ou la maintenance, ou la lecture de la flotte." />
          : <BoutonsSaisieRapide titre="" />}
      </section>
    </div>
  );
};

export const SaisiesRapidesView = () => {
  const route = useRoute();
  switch (route.vue) {
    case 'saisie-chargement': return <SaisieEtapesVoyage key="chargement" op="chargement" />;
    case 'saisie-dechargement': return <SaisieEtapesVoyage key="dechargement" op="dechargement" />;
    case 'saisie-releve-km': return <ReleveKmRapide />;
    case 'saisie-panne': return <PanneRapide />;
    case 'saisie-plein': return <FicheDuPoste key="plein" genre="plein" />;
    case 'saisie-pointage': return <FicheDuPoste key="pointage" genre="pointage" />;
    default: return <Accueil />;
  }
};
