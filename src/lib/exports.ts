import { informer } from '../components/ui/confirmation';
// Une colonne absente reste vide, y compris si son nom existe sur le prototype.
const lireCellule = (ligne: Record<string, unknown>, cle: string) =>
  Object.prototype.hasOwnProperty.call(ligne, cle) ? ligne[cle] : undefined;

/**
 * Construit le contenu CSV (sans BOM) a partir de lignes homogenes.
 * Les en-tetes sont les cles de la premiere ligne. Fonction pure, testee
 * dans exports.test.ts.
 */
export const buildCSV = (data: Record<string, unknown>[]): string => {
  if (data.length === 0) return '';

  const headers = Object.keys(data[0]);
  const cellule = (valeur: unknown) => {
    const texte = String(valeur ?? '');
    const contenu = typeof valeur !== 'number' && (/^\s*[=+@-]/.test(texte) || /^[\t\r\n]/.test(texte))
      ? "'" + texte : texte;
    return /[",\r\n]/.test(contenu) ? '"' + contenu.replace(/"/g, '""') + '"' : contenu;
  };
  return [
    headers.map(cellule).join(','),
    ...data.map(row => headers.map(header => cellule(lireCellule(row, header))).join(',')),
  ].join('\n');
};

export const exportToCSV = (data: object[], filename: string) => {
  if (!data || data.length === 0) {
    void informer('Aucune donnée à exporter');
    return;
  }

  const csvContent = buildCSV(data as Record<string, unknown>[]);

  const blob = new Blob(['\ufeff' + csvContent], { type: 'text/csv;charset=utf-8;' });
  const link = document.createElement('a');
  const url = URL.createObjectURL(blob);

  link.setAttribute('href', url);
  link.setAttribute('download', `${filename}_${new Date().toISOString().split('T')[0]}.csv`);
  link.style.visibility = 'hidden';
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  setTimeout(() => URL.revokeObjectURL(url), 0);
};

const echapper = (v: unknown) => String(v ?? '')
  .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

/**
 * Document HTML imprimable d'un tableau (D-068) : titre, mentions (periode,
 * source, heure de calcul) et lignes, valeurs echappees. Une valeur absente
 * reste vide, jamais remplacee. Fonction pure, testee dans exports.test.ts.
 */
export const documentImpression = (titre: string, mentions: string[], lignes: Record<string, unknown>[]): string => {
  const entetes = lignes.length > 0 ? Object.keys(lignes[0]) : [];
  return `<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>${echapper(titre)}</title>
<style>@page{size:A4;margin:12mm}body{font-family:Arial,sans-serif;padding:16px;color:#1c1917}h1{font-size:18px;margin:0 0 6px}p{margin:2px 0;font-size:11px;color:#57534e}
table{width:100%;border-collapse:collapse;margin-top:12px}th,td{border:1px solid #d6d3d1;padding:4px 6px;font-size:10px;text-align:left;vertical-align:top}
th{background:#f5f5f4}</style></head><body><h1>${echapper(titre)}</h1>
${mentions.map((m) => `<p>${echapper(m)}</p>`).join('')}
${lignes.length === 0 ? '<p>Sans données</p>' : `<table><thead><tr>${entetes.map((h) => `<th>${echapper(h)}</th>`).join('')}</tr></thead><tbody>
${lignes.map((l) => `<tr>${entetes.map((h) => `<td>${echapper(lireCellule(l, h))}</td>`).join('')}</tr>`).join('')}</tbody></table>`}
</body></html>`;
};

export const imprimerTableau = (titre: string, mentions: string[], lignes: Record<string, unknown>[]) => {
  const fenetre = window.open('', '_blank');
  if (!fenetre) return false;
  fenetre.document.write(documentImpression(titre, mentions, lignes));
  fenetre.document.close();
  fenetre.focus();
  fenetre.print();
  return true;
};

export const exportToPDF = (title: string, data: any[], _filename: string) => {
  const headers = data.length > 0 ? Object.keys(data[0]) : [];

  const htmlContent = `
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="utf-8">
      <title>${echapper(title)}</title>
      <style>
        body {
          font-family: Arial, sans-serif;
          padding: 20px;
          max-width: 1200px;
          margin: 0 auto;
        }
        h1 {
          color: #2563eb;
          border-bottom: 3px solid #2563eb;
          padding-bottom: 10px;
        }
        .info {
          margin: 20px 0;
          color: #666;
        }
        table {
          width: 100%;
          border-collapse: collapse;
          margin-top: 20px;
        }
        th, td {
          border: 1px solid #ddd;
          padding: 12px 8px;
          text-align: left;
          font-size: 12px;
        }
        th {
          background-color: #2563eb;
          color: white;
          font-weight: bold;
        }
        tr:nth-child(even) {
          background-color: #f9fafb;
        }
        tr:hover {
          background-color: #eff6ff;
        }
        .footer {
          margin-top: 30px;
          padding-top: 20px;
          border-top: 2px solid #e5e7eb;
          text-align: center;
          color: #666;
          font-size: 11px;
        }
      </style>
    </head>
    <body>
      <h1>${echapper(title)}</h1>
      <div class="info">
        <strong>Date d'export:</strong> ${new Date().toLocaleString('fr-FR')}<br>
        <strong>Nombre d'enregistrements:</strong> ${data.length}
      </div>
      <table>
        <thead>
          <tr>
            ${headers.map(h => `<th>${echapper(h)}</th>`).join('')}
          </tr>
        </thead>
        <tbody>
          ${data.map(row => `
            <tr>
              ${headers.map(h => `<td>${echapper(lireCellule(row, h) ?? '-')}</td>`).join('')}
            </tr>
          `).join('')}
        </tbody>
      </table>
      <div class="footer">
        <strong>SIGTB</strong><br>
        Système d'Information de Gestion du Transport et du Carburant<br>
        © ${new Date().getFullYear()} - Tous droits réservés
      </div>
    </body>
    </html>
  `;

  const printWindow = window.open('', '_blank');
  if (printWindow) {
    printWindow.document.write(htmlContent);
    printWindow.document.close();
    setTimeout(() => {
      printWindow.print();
    }, 250);
  }
};

export const formatDataForExport = (data: any[], type: 'vehicles' | 'drivers' | 'trips' | 'fuel' | 'maintenance' | 'invoices' | 'generic') => {
  switch (type) {
    case 'vehicles':
      return data.map(v => ({
        'Numéro': v.vehicle_number,
        'Type': v.vehicle_type,
        'Marque': v.make,
        'Modèle': v.model,
        'Année': v.year,
        'Statut': v.status,
        'Kilométrage': v.mileage,
        'Capacité': v.capacity_tonnes,
        'Immatriculation': v.registration_number
      }));

    case 'drivers':
      return data.map(d => ({
        'Prénom': d.first_name,
        'Nom': d.last_name,
        'Téléphone': d.phone,
        'Email': d.email,
        'Licence': d.license_number,
        'Type': d.license_type,
        'Expérience': d.years_experience,
        'Statut': d.status
      }));

    case 'trips':
      return data.map(t => ({
        'Numéro': t.trip_number,
        'Véhicule': t.vehicle_id,
        'Chauffeur': t.driver_id,
        'Origine': t.origin_site_id,
        'Destination': t.destination_site_id,
        'Date': t.start_date,
        'Distance': t.distance_km,
        'Carburant': t.fuel_consumed,
        'Statut': t.status
      }));

    case 'fuel':
      return data.map(f => ({
        'Date': f.transaction_date,
        'Véhicule': f.vehicle_id,
        'Station': f.fuel_station_id,
        'Quantité': f.quantity_liters,
        'Prix': f.unit_price_gnf,
        'Total': f.total_cost_gnf,
        'Type': f.fuel_type,
        'Méthode': f.entry_method
      }));

    case 'maintenance':
      return data.map(m => ({
        'Ordre': m.order_number,
        'Véhicule': m.vehicle_id,
        'Type': m.maintenance_type,
        'Description': m.description,
        'Date': m.scheduled_date,
        'Coût': m.total_cost,
        'Statut': m.status
      }));

    case 'invoices':
      return data.map(i => ({
        'Numéro': i.invoice_number,
        'Client': i.customer_id,
        'Date': i.invoice_date,
        'Échéance': i.due_date,
        'Montant HT': i.subtotal,
        'TVA': i.tax_amount,
        'Total TTC': i.total_amount,
        'Statut': i.status
      }));

    default:
      return data;
  }
};

export const printDocument = (elementId: string, title: string) => {
  const element = document.getElementById(elementId);
  if (!element) {
    void informer('Élément à imprimer non trouvé');
    return;
  }

  const printWindow = window.open('', '_blank');
  if (printWindow) {
    printWindow.document.write(`
      <!DOCTYPE html>
      <html>
      <head>
        <title>${echapper(title)}</title>
        <style>
          body { font-family: Arial, sans-serif; padding: 20px; }
          h1 { color: #2563eb; }
          @media print {
            body { margin: 0; }
          }
        </style>
      </head>
      <body>
        <h1>${echapper(title)}</h1>
      </body>
      </html>
    `);
    printWindow.document.body.appendChild(printWindow.document.importNode(element, true));
    printWindow.document.close();
    setTimeout(() => {
      printWindow.print();
    }, 250);
  }
};
