import { useAuth } from '../contexts/AuthContext';
import { perimetreBorne } from './perimetreFinance';

// Vrai pour un compte borne a un site (D-225) : sert aux etats vides.
export const usePerimetreBorne = (): boolean => {
  const { profile } = useAuth();
  return perimetreBorne(profile);
};
