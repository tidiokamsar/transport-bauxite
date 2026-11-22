import { createClient } from 'npm:@supabase/supabase-js@2';

// Reception des boitiers IoT (GPS, jauge carburant, telemetrie brute).
// Ordre des controles : route, identifiant et cle du boitier (en-tetes),
// boitier actif connu, puis seulement lecture et validation du corps.
// Reponses : 401 sans identifiant ou cle, 403 boitier inconnu ou inactif,
// 400 corps absent ou invalide, 404 route inconnue, 500 erreur serveur.
// GPS (D-156) : l'heure de capture fournie par le boitier (`capture_le`,
// ISO 8601) est conservee comme heure de capture ; l'heure du serveur n'est
// que l'heure de reception. Sans `capture_le`, la position est enregistree
// `non_qualifiee`, jamais datee de la reception comme une capture. La
// politique D-151 (camion associe, service ou poste ouvert) s'applique dans
// `gps_recevoir` ; la reponse est l'accuse par position.

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-Client-Info, Apikey, X-Device-Id, X-Api-Key',
};

const reponse = (status: number, corps: unknown) =>
  new Response(JSON.stringify(corps), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

const nombre = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);
const instant = (v: unknown): string | null => (typeof v === 'string' && !Number.isNaN(Date.parse(v)) ? v : null);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 200, headers: corsHeaders });
  if (req.method !== 'POST') return reponse(405, { erreur: 'Méthode non autorisée : POST attendu' });

  const chemin = new URL(req.url).pathname;
  const route = chemin.endsWith('/gps') ? 'gps' : chemin.endsWith('/fuel') ? 'fuel' : chemin.endsWith('/telemetry') ? 'telemetry' : null;
  if (!route) return reponse(404, { erreur: 'Route inconnue : /gps, /fuel ou /telemetry' });

  const boitier = req.headers.get('X-Device-Id')?.trim();
  const cle = req.headers.get('X-Api-Key')?.trim();
  if (!boitier || !cle) return reponse(401, { erreur: 'En-têtes X-Device-Id et X-Api-Key requis' });

  try {
    const supabase = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

    // D-152 : la cle n'est plus stockee en clair ; `appareil_authentifier`
    // compare son hachage, refuse un jeton revoque, expire ou suspendu (28000)
    // et met a jour la derniere communication. Le boitier doit etre actif et
    // l'identifiant annonce doit etre celui du jeton.
    const { data: lignes, error: erreurAppareil } = await supabase.rpc('appareil_authentifier', { p_jeton: cle });
    if (erreurAppareil) {
      if (erreurAppareil.code === '28000') return reponse(403, { erreur: 'Boîtier inconnu, clé invalide, expirée ou révoquée' });
      throw erreurAppareil;
    }
    const appareil = (Array.isArray(lignes) ? lignes[0] : lignes) as { identifiant_materiel?: string; statut?: string } | null;
    if (!appareil || appareil.identifiant_materiel !== boitier || appareil.statut !== 'actif') {
      return reponse(403, { erreur: 'Boîtier inconnu, clé invalide ou boîtier inactif' });
    }

    let corps: Record<string, unknown>;
    try {
      const lu = await req.json();
      if (!lu || typeof lu !== 'object' || Array.isArray(lu)) return reponse(400, { erreur: 'Corps JSON objet attendu' });
      corps = lu as Record<string, unknown>;
    } catch {
      return reponse(400, { erreur: 'Corps absent ou JSON invalide' });
    }

    if (route === 'gps') {
      const latitude = nombre(corps.latitude);
      const longitude = nombre(corps.longitude);
      if (latitude === null || longitude === null || Math.abs(latitude) > 90 || Math.abs(longitude) > 180) {
        return reponse(400, { erreur: 'latitude et longitude numériques et valides requises' });
      }
      if (corps.capture_le !== undefined && instant(corps.capture_le) === null) {
        return reponse(400, { erreur: 'capture_le : date ISO 8601 attendue' });
      }
      const { data, error } = await supabase.rpc('ingest_gps_data', {
        p_device_id: boitier, p_latitude: latitude, p_longitude: longitude,
        p_speed: nombre(corps.speed), p_heading: nombre(corps.heading), p_odometer: nombre(corps.odometer),
        p_capture_le: instant(corps.capture_le), p_precision: nombre(corps.precision_m),
        p_client_id: typeof corps.client_id === 'string' && UUID.test(corps.client_id) ? corps.client_id : null,
      });
      if (error) throw error;
      return reponse(200, { ok: true, accuse: data });
    }

    if (route === 'fuel') {
      const niveau = nombre(corps.fuel_level);
      if (niveau === null || niveau < 0) return reponse(400, { erreur: 'fuel_level (litres) numérique et positif requis' });
      const { data, error } = await supabase.rpc('ingest_fuel_data', {
        p_device_id: boitier, p_fuel_level: niveau, p_tank_capacity: nombre(corps.tank_capacity),
        p_latitude: nombre(corps.latitude), p_longitude: nombre(corps.longitude),
      });
      if (error) throw error;
      return reponse(200, { ok: true, lecture: data });
    }

    const { error } = await supabase.from('iot_telemetry_raw').insert({
      device_id: boitier,
      message_type: typeof corps.type === 'string' ? corps.type : 'inconnu',
      payload: corps,
      protocol: 'http',
    });
    if (error) throw error;
    return reponse(200, { ok: true });
  } catch (erreur) {
    console.error('iot-ingestion :', erreur instanceof Error ? erreur.message : erreur);
    return reponse(500, { erreur: 'Erreur serveur' });
  }
});
