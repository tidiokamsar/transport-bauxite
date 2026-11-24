import { Component, ErrorInfo, ReactNode } from 'react';
import { AlertTriangle, RefreshCw, Home } from 'lucide-react';

interface Props {
  children: ReactNode;
}

interface State {
  hasError: boolean;
  error: Error | null;
  errorInfo: ErrorInfo | null;
}

export class ErrorBoundary extends Component<Props, State> {
  public state: State = {
    hasError: false,
    error: null,
    errorInfo: null,
  };

  public static getDerivedStateFromError(error: Error): State {
    return { hasError: true, error, errorInfo: null };
  }

  public componentDidCatch(error: Error, errorInfo: ErrorInfo) {
    console.error('ErrorBoundary caught an error:', error, errorInfo);
    this.setState({
      error,
      errorInfo,
    });
  }

  private handleReset = () => {
    this.setState({
      hasError: false,
      error: null,
      errorInfo: null,
    });
  };

  private handleReload = () => {
    window.location.reload();
  };

  public render() {
    if (this.state.hasError) {
      return (
        <div className="min-h-screen bg-surface-2 flex items-center justify-center p-4">
          <div className="max-w-2xl w-full bg-surface rounded-xl shadow-lg p-8">
            <div className="flex items-center justify-center w-16 h-16 bg-danger-doux rounded-full mx-auto mb-6">
              <AlertTriangle className="w-8 h-8 text-danger-texte" />
            </div>

            <h1 className="text-3xl font-bold text-center text-texte mb-4">
              Une erreur est survenue
            </h1>

            <p className="text-center text-texte-2 mb-6">
              Nous nous excusons pour ce désagrément. L'application a rencontré une erreur inattendue.
            </p>

            {this.state.error && (
              <div className="bg-surface-2 rounded-lg p-4 mb-6">
                <p className="text-sm font-mono text-danger-texte break-all">
                  {this.state.error.toString()}
                </p>
                {this.state.errorInfo && (
                  <details className="mt-2">
                    <summary className="text-sm text-texte-2 cursor-pointer hover:text-texte">
                      Détails techniques
                    </summary>
                    <pre className="mt-2 text-xs text-texte-2 overflow-auto max-h-64">
                      {this.state.errorInfo.componentStack}
                    </pre>
                  </details>
                )}
              </div>
            )}

            <div className="flex gap-4 justify-center">
              <button
                onClick={this.handleReset}
                className="flex items-center gap-2 px-6 py-3 bg-texte text-surface rounded-lg hover:bg-texte-2 transition-colors"
              >
                <Home className="w-5 h-5" />
                Retour à l'accueil
              </button>

              <button
                onClick={this.handleReload}
                className="flex items-center gap-2 px-6 py-3 bg-blue-600 text-white rounded-lg hover:bg-blue-700 transition-colors"
              >
                <RefreshCw className="w-5 h-5" />
                Recharger la page
              </button>
            </div>

            <div className="mt-8 pt-6 border-t border-bordure">
              <p className="text-sm text-center text-texte-3">
                Si le problème persiste, veuillez contacter l'équipe de support technique.
              </p>
            </div>
          </div>
        </div>
      );
    }

    return this.props.children;
  }
}

export default ErrorBoundary;
