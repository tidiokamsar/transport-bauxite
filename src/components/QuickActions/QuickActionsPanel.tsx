import { useState, type ReactNode } from 'react';
import { Zap, Plus, FileText, Calendar, AlertTriangle, DollarSign, Users } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { EnTetePage } from '../ui/EnTetePage';
import { Bandeau } from '../ui/Etats';
import { naviguer, type CibleRoute } from '../ui/routeur';

/*
 * Actions rapides (Vague D, decision D-004 ; audit des actions D-252).
 * Les anciennes actions ecrivaient des donnees inventees ; elles sont des
 * raccourcis vers l'ecran ou la saisie reste faite par l'utilisateur
 * (CDC 11.5). D-252 : « Nouveau voyage », « Planifier une maintenance » et
 * « Saisir un coût » ouvrent le formulaire de creation (et non plus la liste),
 * et ne sont proposes qu'avec le droit de creation du module.
 */

interface QuickAction {
  id: string;
  icon: ReactNode;
  label: string;
  description: string;
  action: () => void | Promise<void>;
}

interface QuickActionsPanelProps {
  onNavigate?: (view: string) => void;
}

export default function QuickActionsPanel({ onNavigate }: QuickActionsPanelProps) {
  const { hasPermission } = useAuth();
  const [loading, setLoading] = useState<string | null>(null);
  const [message, setMessage] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  const showMessage = (type: 'success' | 'error', text: string) => {
    setMessage({ type, text });
    setTimeout(() => setMessage(null), 3000);
  };

  const ouvrir = (id: string, icon: ReactNode, label: string, description: string, view: string): QuickAction =>
    ({ id, icon, label, description, action: () => onNavigate?.(view) });
  const creer = (id: string, icon: ReactNode, label: string, description: string, cible: CibleRoute): QuickAction =>
    ({ id, icon, label, description, action: () => naviguer(cible) });

  const quickActions: QuickAction[] = [
    ...(hasPermission('trips', 'create') ? [creer('add-trip', <Plus className="h-6 w-6" />, 'Nouveau voyage',
      'Ouvrir le formulaire de création d\'un voyage', { vue: 'trips', mode: 'nouveau' })] : []),
    ouvrir('reports', <FileText className="h-6 w-6" />, 'Rapports', 'Ouvrir le module Rapports', 'reports'),
    ...(hasPermission('maintenance', 'create') ? [creer('schedule-maintenance', <Calendar className="h-6 w-6" />, 'Planifier une maintenance',
      'Ouvrir le formulaire d\'un ordre de travail', { vue: 'maintenance', mode: 'nouveau' })] : []),
    ouvrir('alerts', <AlertTriangle className="h-6 w-6" />, 'Centre des décisions',
      'Ouvrir le centre des décisions (alertes et validations)', 'alerts'),
    ...(hasPermission('costs', 'create') ? [creer('add-expense', <DollarSign className="h-6 w-6" />, 'Saisir un coût',
      'Ouvrir le formulaire de saisie d\'un coût', { vue: 'costs', mode: 'nouveau' })] : []),
    {
      id: 'driver-status',
      icon: <Users className="h-6 w-6" />,
      label: 'Chauffeurs actifs',
      description: 'Compter les chauffeurs au statut actif',
      action: async () => {
        setLoading('driver-status');
        const { count, error } = await supabase
          .from('drivers')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'active');

        if (error) {
          showMessage('error', 'Impossible de lire le statut des chauffeurs');
        } else {
          showMessage('success', `${count ?? 0} chauffeur(s) au statut actif`);
        }
        setLoading(null);
      }
    }
  ];

  return (
    <div className="space-y-6">
      <EnTetePage titre="Actions rapides" sousTitre="Raccourcis vers les modules les plus utilisés" icone={<Zap className="h-5 w-5" />} />

      {message && (
        <Bandeau niveau={message.type === 'success' ? 'succes' : 'danger'} role="status">{message.text}</Bandeau>
      )}

      <div className="grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">
        {quickActions.map((action) => (
          <button
            key={action.id}
            type="button"
            onClick={action.action}
            disabled={loading === action.id}
            className="rounded-lg border border-bordure bg-surface p-6 text-left shadow-carte transition-colors hover:border-action/50 hover:bg-action-doux disabled:cursor-not-allowed disabled:opacity-60"
          >
            <span className="mb-3 flex h-11 w-11 items-center justify-center rounded-lg bg-action-doux text-action" aria-hidden="true">
              {loading === action.id ? (
                <span className="h-5 w-5 animate-spin rounded-full border-2 border-action border-t-transparent" />
              ) : action.icon}
            </span>
            <span className="block text-base font-semibold text-texte">{action.label}</span>
            <span className="mt-1 block text-sm text-texte-3">{action.description}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
