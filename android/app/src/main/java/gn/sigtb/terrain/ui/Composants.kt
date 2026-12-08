package gn.sigtb.terrain.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import gn.sigtb.terrain.coeur.MiseAJour
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// Composants communs des ecrans (repris des ecrans du mode camion, retires par R6, D-283).

// Contrastes sur fond blanc (texte normal, WCAG AA 4,5:1) : vert 5,6:1, orange 5,9:1, rouge 6,5:1, gris 6,0:1.
internal val VERT = Color(0xFF1B7F3B)
internal val ORANGE = Color(0xFF8A5100)
internal val ROUGE = Color(0xFFB3261E)
internal val GRIS = Color(0xFF5F6368)

@Composable
fun GrosBouton(texte: String, actif: Boolean = true, couleur: Color? = null, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        enabled = actif,
        modifier = Modifier.fillMaxWidth().height(76.dp),
        colors = if (couleur != null) ButtonDefaults.buttonColors(containerColor = couleur) else ButtonDefaults.buttonColors(),
    ) { Text(texte, fontSize = 22.sp, fontWeight = FontWeight.SemiBold) }
}

@Composable
fun BoutonSecondaire(texte: String, onClick: () -> Unit) {
    OutlinedButton(onClick = onClick, modifier = Modifier.fillMaxWidth().height(60.dp)) { Text(texte, fontSize = 18.sp) }
}

/**
 * Etat « Mise a jour requise » (D-210) : motif du serveur, consigne de conservation. Bouton
 * principal : mise a jour integree par-dessus (D-221) ; le lien du navigateur reste en secours.
 */
@Composable
fun CarteMiseAJour(c: MiseAJour.Contenu, installer: () -> Unit, ouvrir: () -> Unit) {
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().background(ROUGE).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(c.titre, color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.semantics { heading() })
            Text(c.motif, color = Color.White, fontSize = 18.sp)
            Text(c.consigne, color = Color.White, fontSize = 16.sp)
            Button(
                onClick = installer, modifier = Modifier.fillMaxWidth().height(60.dp),
                colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = ROUGE),
            ) { Text("Installer la mise a jour", fontSize = 18.sp, fontWeight = FontWeight.Bold) }
            OutlinedButton(onClick = ouvrir, modifier = Modifier.fillMaxWidth()) {
                Text("${c.libelleLien} (navigateur)", fontSize = 16.sp, color = Color.White)
            }
            Text(c.lien, color = Color.White, fontSize = 14.sp)
        }
    }
}

@Composable
fun Bandeau(texte: String, couleur: Color) {
    Text(
        texte,
        Modifier.fillMaxWidth().background(couleur).padding(12.dp),
        color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
    )
}

@Composable
fun Ligne(libelle: String, valeur: String, couleur: Color = Color.Unspecified) {
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Text(libelle, Modifier.weight(0.45f), fontSize = 17.sp, color = GRIS)
        Text(valeur, Modifier.weight(0.55f), fontSize = 17.sp, color = couleur, fontWeight = FontWeight.Medium)
    }
}

private val formatHeure = SimpleDateFormat("dd/MM HH:mm:ss", Locale.FRANCE)

fun heure(ms: Long?): String = ms?.let { formatHeure.format(Date(it)) } ?: "jamais"

fun age(ms: Long?, maintenant: Long): String {
    if (ms == null) return "jamais"
    val s = (maintenant - ms) / 1000
    return when {
        s < 0 -> "dans le futur (horloge ?)"
        s < 60 -> "il y a $s s"
        s < 3600 -> "il y a ${s / 60} min"
        else -> "il y a ${s / 3600} h ${(s % 3600) / 60} min"
    }
}
