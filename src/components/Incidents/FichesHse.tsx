import { Printer, ScanLine } from 'lucide-react';
import { ImpressionFiche } from '../Fiches/socle/ImpressionFiche';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { VUE_INCIDENTS, routeImpressionFicheHse } from './routesHse';

// Fiches HSE du module Incidents (D-172, socle D-138, moteur D-170) : FEV
// (constat d'evenement, une ligne par evenement du poste) et FACC (rapport
// d'accident, un seul accident par fiche). Chaque ligne validee par une autre
// personne devient un incident par declarer_incident ; avant, rien ne compte.
// Gravite toujours cochee sur la feuille, jamais par defaut.

const FICHES = {
  fev: {
    type: 'evenement', titre: 'Imprimer une fiche de constat d\'événement (FEV)', engin: 'aucun' as const, poste: true,
    description: 'Une feuille par agent et par poste : une ligne par événement (sécurité, incident, environnement, observation).',
    libelleAgent: 'Agent',
  },
  facc: {
    type: 'accident', titre: 'Imprimer un rapport d\'accident (FACC)', engin: 'facultatif' as const, poste: false,
    description: 'Un rapport par accident : circonstances, lieu, heure, engin, chauffeur, tiers, blessés, dégâts, mesures immédiates, témoins.',
    libelleAgent: 'Rédacteur',
  },
};

/** Pages « fiche/imprimer » et « fiche/saisir » du module Incidents. */
export const PageFicheHse = ({ action, requete }: { action: string; requete: Record<string, string> }) => {
  if (action === 'saisir') return <SaisieFiche vue={VUE_INCIDENTS} numeroInitial={requete.numero ?? ''} />;
  const f = FICHES[requete.fiche === 'facc' ? 'facc' : 'fev'];
  return (
    <ImpressionFiche key={f.type} type={f.type} module="trips" vue={VUE_INCIDENTS} titre={f.titre} description={f.description}
      engin={f.engin} poste={f.poste} libelleAgent={f.libelleAgent} enginInitial={requete.engin ?? ''} />
  );
};

/** Boutons du module : imprimer une FEV ou une FACC, saisir une fiche. */
export const BoutonsFichesHse = () => (
  <div className="flex flex-wrap gap-2">
    <a href={routeImpressionFicheHse('fev')} className="flex items-center gap-2 rounded-lg bg-action-survol px-3 py-2 text-sm font-semibold text-action-texte">
      <Printer className="h-4 w-4" /> Imprimer une fiche de constat (FEV)
    </a>
    <a href={routeImpressionFicheHse('facc')} className="flex items-center gap-2 rounded-lg border border-action/30 bg-action-doux px-3 py-2 text-sm font-semibold text-action-doux-texte">
      <Printer className="h-4 w-4" /> Imprimer un rapport d'accident (FACC)
    </a>
    <a href={routeSaisieFiche(VUE_INCIDENTS)} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm font-semibold text-texte-2">
      <ScanLine className="h-4 w-4" /> Saisir une fiche
    </a>
  </div>
);
