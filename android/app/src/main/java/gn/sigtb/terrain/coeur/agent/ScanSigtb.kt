package gn.sigtb.terrain.coeur.agent

import java.net.URI

/** Objet designe par une etiquette SIGTB (meme liste que `ObjetScan` de la PWA). */
enum class ObjetScanne { ENGIN, PNEU, ARTICLE }

sealed class CodeLu {
    data object Vide : CodeLu()
    data class Fiche(val objet: ObjetScanne, val id: String) : CodeLu()
    data class CodePneu(val code: String) : CodeLu()
    data class Texte(val texte: String) : CodeLu()
    data class Refuse(val raison: String) : CodeLu()
}

/**
 * Lecture d'un code QR SIGTB (R6, meme regle que `analyserCode` de la PWA,
 * `src/components/Scan/codesScan.ts`) : une adresse n'est jamais suivie ; seul son chemin est
 * lu, et seulement s'il designe la fiche d'un engin, d'un pneu ou d'un article. Aucune cuve n'a
 * d'etiquette SIGTB : aucun code de cuve n'est invente.
 */
object ScanSigtb {
    private val MOTIF_UUID = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
    private val MOTIF_CODE_PNEU = Regex("^PN-\\d{6}$")
    private const val REFUS = "Ce code n'est pas une etiquette SIGTB de pneu, d'article ou d'engin."

    fun analyser(brut: String?): CodeLu {
        val texte = brut?.trim().orEmpty()
        if (texte.isEmpty()) return CodeLu.Vide
        if (texte.startsWith("http://", ignoreCase = true) || texte.startsWith("https://", ignoreCase = true)) {
            val chemin = try { URI(texte).rawPath } catch (e: Exception) { return CodeLu.Refuse("Adresse illisible.") }
            val seg = chemin.orEmpty().trim('/').split('/').filter { it.isNotEmpty() }
            if (seg.size == 3) {
                val id = seg[2]
                when {
                    seg[0] == "flotte" && seg[1] == "engins" && MOTIF_UUID.matches(id) -> return CodeLu.Fiche(ObjetScanne.ENGIN, id.lowercase())
                    seg[0] == "flotte" && seg[1] == "pneus" && MOTIF_UUID.matches(id) -> return CodeLu.Fiche(ObjetScanne.PNEU, id.lowercase())
                    seg[0] == "achats" && seg[1] == "stocks" && id.startsWith("article-") && MOTIF_UUID.matches(id.removePrefix("article-")) ->
                        return CodeLu.Fiche(ObjetScanne.ARTICLE, id.removePrefix("article-").lowercase())
                }
            }
            return CodeLu.Refuse(REFUS)
        }
        val code = texte.uppercase()
        if (MOTIF_CODE_PNEU.matches(code)) return CodeLu.CodePneu(code)
        return CodeLu.Texte(texte)
    }
}
