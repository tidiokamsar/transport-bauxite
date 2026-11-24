package gn.sigtb.terrain.maj

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Build
import gn.sigtb.terrain.SigtbTerrainApp
import gn.sigtb.terrain.coeur.MiseAJourIntegree
import gn.sigtb.terrain.donnees.DepotEtat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * Mise a jour integree sans desinstaller (D-221) : telechargement de l'APK annoncee par la fiche
 * du serveur, controle de la taille et du SHA-256 (refus si different), controle du paquet (meme
 * application, version plus recente, meme certificat de signature), puis installation par-dessus
 * avec PackageInstaller. Android demande toujours la confirmation de la personne (application
 * installee hors magasin) ; l'autorisation « Installer des applications inconnues » est guidee.
 *
 * Une installation par-dessus garde les donnees de l'application (file Room des saisies et
 * positions, enregistrement de la tablette, jeton dans le coffre) : c'est la condition pour ne
 * rien perdre. Elle exige la MEME cle de signature que l'application installee.
 */
class Installateur(private val context: Context, private val etat: DepotEtat) {

    private val client = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        // Aucune redirection suivie (revue M-5) : l'APK ne vient que de l'adresse controlee.
        .followRedirects(false)
        .followSslRedirects(false)
        .build()

    private fun dossier(): File = File(context.filesDir, "maj").apply { mkdirs() }

    /** Android autorise-t-il cette application a installer des paquets (« sources inconnues ») ? */
    fun installationAutorisee(): Boolean = context.packageManager.canRequestPackageInstalls()

    private fun message(m: String) = etat.maj { it.copy(majMessage = m) }

    /**
     * Telecharge l'APK de la proposition dans le stockage prive, en calculant l'empreinte au fil
     * de l'eau ; s'arrete des que la taille annoncee est depassee. Renvoie le fichier controle, ou
     * null (motif dans `majMessage`). Une APK non conforme est effacee, jamais installee.
     */
    suspend fun telecharger(p: MiseAJourIntegree.Proposition, progression: (Long, Long) -> Unit): File? = withContext(Dispatchers.IO) {
        val f = p.fiche
        val partiel = File(dossier(), "sigtb-terrain-${f.version}.part")
        val final = File(dossier(), "sigtb-terrain-${f.version}.apk")
        partiel.delete()
        message("Telechargement de la version ${f.version}...")
        val md = MessageDigest.getInstance("SHA-256")
        var recu = 0L
        try {
            val req = Request.Builder().url(p.adresseApk).header("Cache-Control", "no-cache").get().build()
            client.newCall(req).execute().use { rep ->
                if (!rep.isSuccessful) {
                    message("Telechargement refuse par le serveur (HTTP ${rep.code})")
                    return@withContext null
                }
                val corps = rep.body ?: run { message("Reponse vide du serveur"); return@withContext null }
                corps.byteStream().use { entree ->
                    partiel.outputStream().use { sortie ->
                        val tampon = ByteArray(64 * 1024)
                        while (true) {
                            val n = entree.read(tampon)
                            if (n < 0) break
                            recu += n
                            if (recu > f.tailleOctets) {
                                message("Fichier plus grand que la taille annoncee (${f.tailleOctets} octets) : refuse")
                                partiel.delete()
                                return@withContext null
                            }
                            md.update(tampon, 0, n)
                            sortie.write(tampon, 0, n)
                            progression(recu, f.tailleOctets)
                        }
                    }
                }
            }
        } catch (e: IOException) {
            partiel.delete()
            message("Telechargement interrompu : ${e.message ?: "reseau"} (recommencer plus tard)")
            return@withContext null
        }
        val empreinte = md.digest().joinToString("") { "%02x".format(it) }
        MiseAJourIntegree.controler(f, recu, empreinte)?.let { refus ->
            partiel.delete()
            message(refus)
            return@withContext null
        }
        final.delete()
        if (!partiel.renameTo(final)) {
            partiel.delete()
            message("Ecriture du fichier impossible sur la tablette")
            return@withContext null
        }
        controlerPaquet(final)?.let { refus ->
            final.delete()
            message(refus)
            return@withContext null
        }
        message("Version ${f.version} telechargee et verifiee (SHA-256 conforme)")
        final
    }

    @Suppress("DEPRECATION")
    private fun signatures(info: PackageInfo?): Set<String> {
        val si = info?.signingInfo ?: return emptySet()
        val certs = if (si.hasMultipleSigners()) si.apkContentsSigners else si.signingCertificateHistory
        return certs.orEmpty().map { s ->
            MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }
        }.toSet()
    }

    /** Meme application, version plus recente, meme certificat : sinon refus motive. */
    @Suppress("DEPRECATION")
    fun controlerPaquet(apk: File): String? {
        val pm = context.packageManager
        val lu = pm.getPackageArchiveInfo(apk.absolutePath, PackageManager.GET_SIGNING_CERTIFICATES)
        val installe = pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        return MiseAJourIntegree.controlerPaquet(
            paquetAttendu = context.packageName,
            paquetLu = lu?.packageName,
            versionCodeInstallee = installe.longVersionCode,
            versionCodeLu = lu?.longVersionCode,
            signaturesInstallees = signatures(installe),
            signaturesLues = signatures(lu),
        )
    }

    /**
     * Installation par-dessus : session PackageInstaller, puis confirmation par la personne
     * (ecran systeme). Le resultat arrive dans [RecepteurInstallation]. Renvoie un motif d'echec ou null.
     */
    @SuppressLint("RequestInstallPackagesPolicy")
    suspend fun installer(apk: File): String? = withContext(Dispatchers.IO) {
        if (!installationAutorisee()) return@withContext "Autoriser d'abord SIGTB Terrain a installer des applications"
        // Controle refait juste avant l'installation : le fichier prive n'a pas pu changer, mais
        // une APK restee d'une version precedente de l'application est ainsi ecartee.
        controlerPaquet(apk)?.let { return@withContext it }
        val installateur = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // Sans effet tant que SIGTB Terrain n'est pas l'installateur d'origine : Android demande alors confirmation.
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        try {
            val id = installateur.createSession(params)
            installateur.openSession(id).use { session ->
                session.openWrite("sigtb-terrain.apk", 0, apk.length()).use { sortie ->
                    apk.inputStream().use { it.copyTo(sortie) }
                    session.fsync(sortie)
                }
                val intent = Intent(context, RecepteurInstallation::class.java).setAction(ACTION_RESULTAT)
                val drapeaux = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
                val retour = PendingIntent.getBroadcast(context, id, intent, drapeaux)
                session.commit(retour.intentSender)
            }
            message("Installation demandee : confirmer sur l'ecran d'Android")
            null
        } catch (e: Exception) {
            val m = "Installation impossible : ${e.message ?: e.javaClass.simpleName}"
            message(m)
            m
        }
    }

    /** Fichiers telecharges devenus inutiles (version installee egale ou superieure). */
    fun nettoyer(versionInstallee: String) {
        dossier().listFiles().orEmpty().forEach { f ->
            val v = f.name.removePrefix("sigtb-terrain-").removeSuffix(".apk").removeSuffix(".part")
            val c = MiseAJourIntegree.comparer(v, versionInstallee)
            if (f.name.endsWith(".part") || c == null || c <= 0) f.delete()
        }
    }

    companion object {
        const val ACTION_RESULTAT = "gn.sigtb.terrain.RESULTAT_INSTALLATION"
    }
}

/** Resultat de la session PackageInstaller : confirmation a afficher, succes ou motif d'echec. */
class RecepteurInstallation : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Installateur.ACTION_RESULTAT) return
        val etat = (context.applicationContext as SigtbTerrainApp).terrain.etat
        val statut = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val detail = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        when (statut) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirmation: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirmation != null) {
                    confirmation.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    try {
                        context.startActivity(confirmation)
                    } catch (e: Exception) {
                        etat.maj { it.copy(majMessage = "Ecran de confirmation d'Android non ouvert : relancer l'installation") }
                    }
                }
            }
            PackageInstaller.STATUS_SUCCESS -> etat.maj { it.copy(majMessage = "Mise a jour installee") }
            PackageInstaller.STATUS_FAILURE_ABORTED -> etat.maj { it.copy(majMessage = "Installation annulee : rien n'a change") }
            PackageInstaller.STATUS_FAILURE_CONFLICT, PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> etat.maj {
                it.copy(majMessage = "Installation refusee par Android (signature ou version incompatible) : ${detail ?: "sans detail"}")
            }
            else -> etat.maj { it.copy(majMessage = "Installation echouee : ${detail ?: "code $statut"}") }
        }
    }
}
