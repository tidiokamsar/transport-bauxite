package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import java.io.InputStream
import java.net.URI
import java.security.MessageDigest

/**
 * Mise a jour integree de l'application (D-221) : lecture de la fiche publiee par le serveur
 * (`/telechargements/sigtb-terrain.json`, D-207, format de `src/components/Auth/telechargement.ts`),
 * comparaison des versions, controle de l'APK telechargee (taille, SHA-256). Tout est ici sans
 * Android, teste sous JVM ; le telechargement et l'installation (PackageInstaller) sont dans
 * `maj/Installateur.kt`. Aucune valeur supposee : une fiche incomplete n'est pas proposee.
 */
object MiseAJourIntegree {

    const val ADRESSE_FICHE = "/telechargements/sigtb-terrain.json"
    const val ADRESSE_APK = "/telechargements/sigtb-terrain.apk"
    private const val PREFIXE_TELECHARGEMENTS = "/telechargements/"

    private val json = Json { ignoreUnknownKeys = true }
    private val TETE = Regex("^[0-9]{1,6}(?:\\.[0-9]{1,6}){0,3}")
    private val SHA256 = Regex("^[0-9a-f]{64}$")

    /** Fiche lue telle que publiee ; `url` et `versionCode` facultatifs. Copiee dans l'etat local. */
    @Serializable
    data class Fiche(
        val version: String,
        val tailleOctets: Long,
        val sha256: String,
        val publieLe: String,
        val url: String? = null,
        val versionCode: Long? = null,
        val androidMinimum: String? = null,
    )

    /** Mise a jour proposee : version publiee plus recente que l'installee, APK a cette adresse. */
    data class Proposition(val fiche: Fiche, val adresseApk: String)

    /**
     * Rang d'une version, meme regle que `version_application_rang` (D-210) : partie numerique de
     * tete, 1 a 4 nombres de 6 chiffres au plus, completee par des zeros ; « 0.1.0-debug » = 0.1.0.
     */
    fun rang(version: String?): List<Int>? {
        val tete = TETE.find(version?.trim().orEmpty())?.value ?: return null
        val n = tete.split('.').map { it.toInt() }
        return n + List(4 - n.size) { 0 }
    }

    /** Negatif si a < b, 0 si egales, positif si a > b ; null si l'une est illisible. */
    fun comparer(a: String?, b: String?): Int? {
        val ra = rang(a) ?: return null
        val rb = rang(b) ?: return null
        for (i in 0 until 4) if (ra[i] != rb[i]) return ra[i].compareTo(rb[i])
        return 0
    }

    /** Fiche JSON ; null si un champ requis manque ou est mal forme. */
    fun lireFiche(texte: String?): Fiche? {
        val o = try { json.parseToJsonElement(texte ?: return null) as? JsonObject } catch (e: Exception) { null } ?: return null
        fun chaine(cle: String) = (o[cle] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull?.trim()?.takeIf { it.isNotEmpty() }
        val version = chaine("version") ?: return null
        val taille = (o["taille_octets"] as? JsonPrimitive)?.takeIf { !it.isString }?.longOrNull ?: return null
        val sha = chaine("sha256")?.lowercase() ?: return null
        val publie = chaine("publie_le") ?: return null
        if (taille <= 0 || !SHA256.matches(sha) || rang(version) == null) return null
        return Fiche(
            version = version, tailleOctets = taille, sha256 = sha, publieLe = publie,
            url = chaine("url"),
            versionCode = (o["version_code"] as? JsonPrimitive)?.takeIf { !it.isString }?.longOrNull,
            androidMinimum = chaine("android_minimum"),
        )
    }

    /**
     * Adresse de l'APK : celle de la fiche si elle reste sur le serveur SIGTB, sous
     * `/telechargements/` ; sinon null (jamais un autre hote). Sans `url` : adresse de D-207.
     */
    fun adresseApk(urlServeur: String, fiche: Fiche): String? {
        val base = urlServeur.trimEnd('/')
        val brute = fiche.url ?: return base + ADRESSE_APK
        val serveur = try { URI(base) } catch (e: Exception) { return null }
        val u = try { URI(brute) } catch (e: Exception) { return null }
        val chemin = u.normalize().path ?: return null
        if (!chemin.startsWith(PREFIXE_TELECHARGEMENTS) || !chemin.endsWith(".apk") || chemin.contains("..")) return null
        if (u.isAbsolute) {
            // Meme origine que le serveur du build (schema, hote, port) : jamais un autre hote.
            if (!u.scheme.equals(serveur.scheme, true) || !u.host.equals(serveur.host, true) || u.port != serveur.port) return null
            return u.normalize().toString()
        }
        if (u.host != null || u.scheme != null) return null
        return base + chemin
    }

    /** Proposition si la fiche est lisible, plus recente que la version installee et a une adresse admise. */
    fun proposer(fiche: Fiche?, versionInstallee: String, urlServeur: String): Proposition? {
        if (fiche == null) return null
        val c = comparer(fiche.version, versionInstallee) ?: return null
        if (c <= 0) return null
        val adresse = adresseApk(urlServeur, fiche) ?: return null
        return Proposition(fiche, adresse)
    }

    /** SHA-256 hexadecimal en minuscules d'un flux (lu entierement). */
    fun sha256(flux: InputStream): String {
        val md = MessageDigest.getInstance("SHA-256")
        val tampon = ByteArray(64 * 1024)
        while (true) {
            val n = flux.read(tampon)
            if (n < 0) break
            md.update(tampon, 0, n)
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    /**
     * Controle de l'APK telechargee contre la fiche : null si conforme, sinon le motif du refus.
     * Une empreinte differente est toujours refusee (fichier altere ou fiche perimee) : rien n'est installe.
     */
    fun controler(fiche: Fiche, tailleRecue: Long, sha256Calcule: String): String? = when {
        tailleRecue != fiche.tailleOctets ->
            "Taille recue ($tailleRecue octets) differente de la fiche (${fiche.tailleOctets} octets) : fichier refuse"
        !sha256Calcule.equals(fiche.sha256, ignoreCase = true) ->
            "Empreinte SHA-256 differente de la fiche : fichier refuse, rien n'est installe"
        else -> null
    }

    /**
     * Controle du paquet lu dans l'APK (PackageManager) avant installation : meme application,
     * version plus recente, meme certificat de signature. Null si conforme.
     */
    fun controlerPaquet(
        paquetAttendu: String,
        paquetLu: String?,
        versionCodeInstallee: Long,
        versionCodeLu: Long?,
        signaturesInstallees: Set<String>,
        signaturesLues: Set<String>,
    ): String? = when {
        paquetLu == null || versionCodeLu == null -> "APK illisible : rien n'est installe"
        paquetLu != paquetAttendu -> "APK d'une autre application ($paquetLu) : refusee"
        versionCodeLu <= versionCodeInstallee -> "APK non plus recente que la version installee (code $versionCodeLu) : refusee"
        signaturesInstallees.isEmpty() || signaturesLues.isEmpty() -> "Signature illisible : rien n'est installe"
        signaturesLues != signaturesInstallees ->
            "APK signee par une autre cle : l'installer par-dessus est impossible sans desinstaller (voir le guide de diffusion)"
        else -> null
    }
}
