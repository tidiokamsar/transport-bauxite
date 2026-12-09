import { BandeauNonRepris } from '../ui/Panneau';
import { TitreModule } from '../ui/TitreModule';

// Paie : non reprise (D-191, T0-07). L'ancien ecran appelait une fonction
// retiree aux comptes et ecrivait payroll_records sans regle serveur ni
// journal. La paie n'appartient pas au metier du transport ; l'adresse reste
// joignable pour ne casser aucun lien, sans lecture ni ecriture.
export const PayrollView = () => (
  <div className="space-y-4">
    <TitreModule balise="h1" titre="Paie" />
    <BandeauNonRepris>
      La paie n'est pas reprise dans SIGTB. Aucune donnée de paie n'est lue ni écrite ici.
      Les présences du poste restent disponibles dans « Présences ».
    </BandeauNonRepris>
  </div>
);
