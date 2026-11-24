import { Printer, ScanLine } from 'lucide-react';
import { ImpressionFiche } from '../Fiches/socle/ImpressionFiche';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { VUE_PNEUS, routeImpressionFichePneu } from './socle';

// Fiches du module Pneus (D-172, socle D-138, moteur D-170) : FPN
// (inspection pneumatique, une feuille par engin, positions de sa
// configuration preremplies) et FPM (mouvements de pneu). Imprimer, saisir
// au gabarit, valider par une autre personne : rien ne touche le cycle de vie
// d'un pneu avant la validation (inspecter_pneu_detail, monter_pneu,
// demonter_pneu, permuter_pneu, envoyer_pneu_intervention, reformer_pneu).

const FICHES = {
  fpn: {
    type: 'intervention_pneumatique', titre: 'Imprimer une fiche d\'inspection pneumatique (FPN)', engin: 'obligatoire' as const,
    description: 'Une feuille par engin : une ligne par position, préremplie si la configuration des positions du modèle de l\'engin existe.',
    libelleAgent: 'Inspecteur',
  },
  fpm: {
    type: 'mouvement_pneu', titre: 'Imprimer une fiche de mouvement de pneu (FPM)', engin: 'facultatif' as const,
    description: 'Une ligne par mouvement : montage, démontage, permutation, envoi au rechapage ou rebut, avec engin, position et compteur relevés.',
    libelleAgent: 'Mécanicien',
  },
};

/** Pages « fiche/imprimer » et « fiche/saisir » du module Pneus. */
export const PageFichePneus = ({ action, requete }: { action: string; requete: Record<string, string> }) => {
  if (action === 'saisir') return <SaisieFiche vue={VUE_PNEUS} numeroInitial={requete.numero ?? ''} />;
  const f = FICHES[requete.fiche === 'fpm' ? 'fpm' : 'fpn'];
  return (
    <ImpressionFiche key={f.type} type={f.type} module="maintenance" vue={VUE_PNEUS} titre={f.titre} description={f.description}
      engin={f.engin} libelleAgent={f.libelleAgent} enginInitial={requete.engin ?? ''} />
  );
};

/** Boutons du module : imprimer une FPN ou une FPM, saisir une fiche. */
export const BoutonsFichesPneus = () => (
  <div className="flex flex-wrap gap-2">
    <a href={routeImpressionFichePneu('fpn')} className="flex items-center gap-2 rounded-xl bg-action-survol px-3 py-2 text-sm font-semibold text-action-texte">
      <Printer className="h-4 w-4" /> Imprimer une fiche d'inspection (FPN)
    </a>
    <a href={routeImpressionFichePneu('fpm')} className="flex items-center gap-2 rounded-xl border border-action/30 bg-action-doux px-3 py-2 text-sm font-semibold text-action-doux-texte">
      <Printer className="h-4 w-4" /> Imprimer une fiche de mouvement (FPM)
    </a>
    <a href={routeSaisieFiche(VUE_PNEUS)} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
      <ScanLine className="h-4 w-4" /> Saisir une fiche
    </a>
  </div>
);
