import { useMemo } from 'react';
import { useAuth } from '../../contexts/AuthContext';
import { operationsPermises, type DroitsSaisie } from './operationsRapides';

/** Saisies rapides proposees au compte connecte (droits du module, miroir de has_module_write). */
export const useOperationsPermises = () => {
  const { hasPermission, voitEcran } = useAuth();
  return useMemo(() => {
    const d: DroitsSaisie = {
      peutLire: voitEcran,
      peutEcrire: (m) => hasPermission(m, 'create') || hasPermission(m, 'edit'),
      peutLireModule: (m) => hasPermission(m, 'view'),
    };
    return operationsPermises(d);
  }, [hasPermission, voitEcran]);
};
