package com.messerp.app.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.googlefonts.Font
import androidx.compose.ui.text.googlefonts.GoogleFont
import com.messerp.app.R

private val Light = lightColorScheme(
    primary = Color(0xFF1F7A4D),
    onPrimary = Color.White,
    background = Color(0xFFF4F7F3),
    surface = Color.White
)

private val Dark = darkColorScheme(
    primary = Color(0xFF4CC38A),
    onPrimary = Color(0xFF00210F),
    background = Color(0xFF0F1A14),
    surface = Color(0xFF17261D),
    onBackground = Color(0xFFE3EDE6),
    onSurface = Color(0xFFE3EDE6),
    primaryContainer = Color(0xFF1F4D36),
    onPrimaryContainer = Color(0xFFBFF0D5),
    surfaceVariant = Color(0xFF22352A),
    onSurfaceVariant = Color(0xFFB6C9BD),
    error = Color(0xFFFFB4AB),
    errorContainer = Color(0xFF5A1F1F),
    onErrorContainer = Color(0xFFFFDAD6)
)

// Hind Siliguri is Google's dedicated Bengali-script font, fetched through Android's standard
// "downloadable fonts" system (needs Google Play Services and, the first time, internet). If a
// phone cannot fetch it — no Play Services, or fully offline on first run — text quietly falls
// back to the phone's own default font; nothing breaks.
private val fontProvider = GoogleFont.Provider(
    providerAuthority = "com.google.android.gms.fonts",
    providerPackage = "com.google.android.gms",
    certificates = R.array.com_google_android_gms_fonts_certs
)
private val hindSiliguri = GoogleFont("Hind Siliguri")
private val AppFontFamily = FontFamily(
    Font(googleFont = hindSiliguri, fontProvider = fontProvider, weight = FontWeight.Normal),
    Font(googleFont = hindSiliguri, fontProvider = fontProvider, weight = FontWeight.Medium),
    Font(googleFont = hindSiliguri, fontProvider = fontProvider, weight = FontWeight.SemiBold),
    Font(googleFont = hindSiliguri, fontProvider = fontProvider, weight = FontWeight.Bold)
)

private val BaseTypography = Typography()
private val AppTypography = Typography(
    displayLarge = BaseTypography.displayLarge.copy(fontFamily = AppFontFamily),
    displayMedium = BaseTypography.displayMedium.copy(fontFamily = AppFontFamily),
    displaySmall = BaseTypography.displaySmall.copy(fontFamily = AppFontFamily),
    headlineLarge = BaseTypography.headlineLarge.copy(fontFamily = AppFontFamily),
    headlineMedium = BaseTypography.headlineMedium.copy(fontFamily = AppFontFamily),
    headlineSmall = BaseTypography.headlineSmall.copy(fontFamily = AppFontFamily),
    titleLarge = BaseTypography.titleLarge.copy(fontFamily = AppFontFamily, fontWeight = FontWeight.SemiBold),
    titleMedium = BaseTypography.titleMedium.copy(fontFamily = AppFontFamily, fontWeight = FontWeight.SemiBold),
    titleSmall = BaseTypography.titleSmall.copy(fontFamily = AppFontFamily, fontWeight = FontWeight.SemiBold),
    bodyLarge = BaseTypography.bodyLarge.copy(fontFamily = AppFontFamily),
    bodyMedium = BaseTypography.bodyMedium.copy(fontFamily = AppFontFamily),
    bodySmall = BaseTypography.bodySmall.copy(fontFamily = AppFontFamily),
    labelLarge = BaseTypography.labelLarge.copy(fontFamily = AppFontFamily),
    labelMedium = BaseTypography.labelMedium.copy(fontFamily = AppFontFamily),
    labelSmall = BaseTypography.labelSmall.copy(fontFamily = AppFontFamily)
)

/** mode: "SYSTEM" follows the phone, "LIGHT" and "DARK" force one look. */
@Composable
fun MessTheme(mode: String = "SYSTEM", content: @Composable () -> Unit) {
    val dark = when (mode) {
        "DARK" -> true
        "LIGHT" -> false
        else -> isSystemInDarkTheme()
    }
    MaterialTheme(colorScheme = if (dark) Dark else Light, typography = AppTypography, content = content)
}
