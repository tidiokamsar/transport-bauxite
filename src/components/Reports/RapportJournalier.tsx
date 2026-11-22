import { useAuth } from '../../contexts/AuthContext';
import { DocumentOfficielPeriode } from '../Documents/DocumentOfficielPeriode';

// Rapport journalier de production (D-175) : document officiel genere par le
// serveur depuis les donnees VALIDEES d'un site sur un jour (rotations et
// tonnes, engins pointes, immobilisations, evenements des postes clos).
// Visa du chef d'exploitation, puis signature du directeur general avec
// cachet physique ; page du document a #/reports/<id>.

export const RapportJournalier = () => {
  const { hasPermission } = useAuth();
  return (
    <DocumentOfficielPeriode modele="RAPPORT-JOUR" titre="Rapport journalier de production" unJour siteObligatoire
      peutGenerer={hasPermission('reports', 'create') || hasPermission('reports', 'edit')}
      description="Document officiel produit sans ressaisie depuis les données validées du jour : rotations acceptées ou clôturées et tonnes, engins pointés sur fiches validées, immobilisations, événements des postes clos. Visa du chef d'exploitation, puis signature du directeur général avec cachet physique ; un seul rapport par site et par jour." />
  );
};
