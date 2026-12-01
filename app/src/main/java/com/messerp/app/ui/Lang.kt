package com.messerp.app.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf

/** "bn" (default) or "en". Set once at the root in MainActivity from the user's saved preference. */
val LocalLanguage = staticCompositionLocalOf { "bn" }

/**
 * Returns [en] when the user has chosen English, else [bn] (the app's original Bengali text).
 * Screens are converted to this helper gradually; any screen not yet converted simply keeps
 * showing its Bengali text regardless of the language setting, which is safe and non-breaking.
 */
@Composable
fun tr(bn: String, en: String): String = if (LocalLanguage.current == "en") en else bn
