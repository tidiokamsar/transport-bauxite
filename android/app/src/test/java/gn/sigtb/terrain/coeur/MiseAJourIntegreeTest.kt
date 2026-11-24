package gn.sigtb.terrain.coeur

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

/** D-221 : mise a jour integree (fiche, versions, adresse, controle de l'APK). */
class MiseAJourIntegreeTest {

    private val serveur = "https://sigtb.infranetgn.com"
    private val octets = "contenu de l'apk de test".toByteArray()
    private val sha = MiseAJourIntegree.sha256(ByteArrayInputStream(octets))

    private fun fiche(version: String = "0.3.0", url: String? = null) = MiseAJourIntegree.Fiche(
        version = version, tailleOctets = octets.size.toLong(), sha256 = sha, publieLe = "2026-11-24T10:00:00Z", url = url,
    )

    // ---------------------------------------------------------------- versions

    @Test
    fun `versions comparees comme le serveur (version_application_rang)`() {
        assertTrue(MiseAJourIntegree.comparer("0.10.0", "0.9.0")!! > 0)
        assertTrue(MiseAJourIntegree.comparer("0.2.0", "0.1.0-debug")!! > 0)
        assertEquals(0, MiseAJourIntegree.comparer("1.2", "1.2.0.0"))
        assertTrue(MiseAJourIntegree.comparer("1.2.0", "1.10")!! < 0)
        assertNull(MiseAJourIntegree.comparer("debug", "0.1.0"))
        assertEquals(listOf(0, 1, 0, 0), MiseAJourIntegree.rang("0.1.0-debug"))
    }

    @Test
    fun `proposee seulement si plus recente`() {
        assertNotNull(MiseAJourIntegree.proposer(fiche("0.3.0"), "0.2.0", serveur))
        assertNull(MiseAJourIntegree.proposer(fiche("0.2.0"), "0.2.0", serveur))
        assertNull(MiseAJourIntegree.proposer(fiche("0.1.5"), "0.2.0", serveur))
        assertNull(MiseAJourIntegree.proposer(null, "0.2.0", serveur))
        assertEquals("$serveur/telechargements/sigtb-terrain.apk", MiseAJourIntegree.proposer(fiche(), "0.2.0", "$serveur/")!!.adresseApk)
    }

    // ---------------------------------------------------------------- fiche

    @Test
    fun `fiche lue au format de D-207, champs requis controles`() {
        val f = MiseAJourIntegree.lireFiche(
            """{"version":"0.3.0","taille_octets":30074672,"sha256":"${"A".repeat(64)}","publie_le":"2026-11-24","signature":"debug","version_code":3}""",
        )!!
        assertEquals("0.3.0", f.version)
        assertEquals(30074672L, f.tailleOctets)
        assertEquals("a".repeat(64), f.sha256)
        assertEquals(3L, f.versionCode)
        assertNull(MiseAJourIntegree.lireFiche("""{"version":"0.3.0","taille_octets":"30","sha256":"${"a".repeat(64)}","publie_le":"x"}"""))
        assertNull(MiseAJourIntegree.lireFiche("""{"version":"0.3.0","taille_octets":30,"sha256":"court","publie_le":"x"}"""))
        assertNull(MiseAJourIntegree.lireFiche("""{"taille_octets":30,"sha256":"${"a".repeat(64)}","publie_le":"x"}"""))
        assertNull(MiseAJourIntegree.lireFiche("""{"version":"beta","taille_octets":30,"sha256":"${"a".repeat(64)}","publie_le":"x"}"""))
        assertNull(MiseAJourIntegree.lireFiche("<html>"))
        assertNull(MiseAJourIntegree.lireFiche(null))
    }

    @Test
    fun `adresse de l'APK limitee au serveur SIGTB et a telechargements`() {
        assertEquals("$serveur/telechargements/sigtb-terrain-0.3.0.apk",
            MiseAJourIntegree.adresseApk(serveur, fiche(url = "/telechargements/sigtb-terrain-0.3.0.apk")))
        assertEquals("$serveur/telechargements/a.apk", MiseAJourIntegree.adresseApk(serveur, fiche(url = "$serveur/telechargements/a.apk")))
        assertNull(MiseAJourIntegree.adresseApk(serveur, fiche(url = "https://exemple.invalid/telechargements/a.apk")))
        assertNull(MiseAJourIntegree.adresseApk(serveur, fiche(url = "http://sigtb.infranetgn.com/telechargements/a.apk")))
        assertNull(MiseAJourIntegree.adresseApk(serveur, fiche(url = "/autre/a.apk")))
        assertNull(MiseAJourIntegree.adresseApk(serveur, fiche(url = "/telechargements/../rest/a.apk")))
        assertNull(MiseAJourIntegree.adresseApk(serveur, fiche(url = "//exemple.invalid/telechargements/a.apk")))
        assertNull(MiseAJourIntegree.proposer(fiche(url = "https://exemple.invalid/telechargements/a.apk"), "0.2.0", serveur))
    }

    // ---------------------------------------------------------------- controle de l'APK

    @Test
    fun `APK conforme acceptee`() {
        assertNull(MiseAJourIntegree.controler(fiche(), octets.size.toLong(), MiseAJourIntegree.sha256(ByteArrayInputStream(octets))))
    }

    @Test
    fun `SHA-256 faux refuse, rien n'est installe`() {
        val altere = octets.copyOf().also { it[0] = (it[0] + 1).toByte() }
        val motif = MiseAJourIntegree.controler(fiche(), altere.size.toLong(), MiseAJourIntegree.sha256(ByteArrayInputStream(altere)))
        assertNotNull(motif)
        assertTrue(motif!!.contains("SHA-256"))
    }

    @Test
    fun `taille differente refusee`() {
        assertTrue(MiseAJourIntegree.controler(fiche(), octets.size + 1L, sha)!!.contains("Taille"))
    }

    @Test
    fun `paquet - meme application, plus recent, meme signature`() {
        val sig = setOf("aa")
        assertNull(MiseAJourIntegree.controlerPaquet("gn.sigtb.terrain", "gn.sigtb.terrain", 2, 3, sig, sig))
        assertTrue(MiseAJourIntegree.controlerPaquet("gn.sigtb.terrain", "autre.app", 2, 3, sig, sig)!!.contains("autre application"))
        assertTrue(MiseAJourIntegree.controlerPaquet("gn.sigtb.terrain", "gn.sigtb.terrain", 2, 2, sig, sig)!!.contains("non plus recente"))
        assertTrue(MiseAJourIntegree.controlerPaquet("gn.sigtb.terrain", "gn.sigtb.terrain", 2, 3, sig, setOf("bb"))!!.contains("autre cle"))
        assertTrue(MiseAJourIntegree.controlerPaquet("gn.sigtb.terrain", null, 2, null, sig, sig)!!.contains("illisible"))
        assertTrue(MiseAJourIntegree.controlerPaquet("gn.sigtb.terrain", "gn.sigtb.terrain", 2, 3, sig, emptySet())!!.contains("Signature"))
    }

    @Test
    fun `empreinte calculee sur le flux`() {
        // SHA-256 de la chaine vide (valeur de reference NIST).
        assertEquals("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", MiseAJourIntegree.sha256(ByteArrayInputStream(ByteArray(0))))
    }
}
