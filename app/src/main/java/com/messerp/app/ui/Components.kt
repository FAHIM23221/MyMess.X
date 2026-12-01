package com.messerp.app.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import kotlin.math.roundToInt
import com.messerp.app.data.Money
import androidx.compose.foundation.Image
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.layout.ContentScale
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Icon
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountBalance
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.AdminPanelSettings
import androidx.compose.material.icons.filled.Assignment
import androidx.compose.material.icons.filled.AutoAwesomeMotion
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Campaign
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.FamilyRestroom
import androidx.compose.material.icons.filled.Fastfood
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Gavel
import androidx.compose.material.icons.filled.Grain
import androidx.compose.material.icons.filled.Payments
import androidx.compose.material.icons.filled.PersonAdd
import androidx.compose.material.icons.filled.Receipt
import androidx.compose.material.icons.filled.RestaurantMenu
import androidx.compose.material.icons.filled.ShoppingCart
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.WarningAmber
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
fun AppCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Card(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
            content = content
        )
    }
}

@Composable
fun LogoMark(size: Dp = 64.dp) {
    Box(
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(size / 3.5f))
            .background(MaterialTheme.colorScheme.primary),
        contentAlignment = Alignment.Center
    ) {
        Text("✓", color = MaterialTheme.colorScheme.onPrimary, fontSize = (size.value * 0.55f).sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
fun StatCard(label: String, value: String, modifier: Modifier = Modifier, note: String? = null, valueColor: Color = Color.Unspecified) {
    AppCard(modifier = modifier) {
        Text(label, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, fontSize = 22.sp, fontWeight = FontWeight.Bold, color = valueColor)
        if (note != null) Text(note, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun StatusChip(text: String, positive: Boolean = false) {
    val container = if (positive) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceVariant
    val content = if (positive) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant
    Surface(shape = RoundedCornerShape(20.dp), color = container) {
        Text(
            text,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            color = content
        )
    }
}

class Tile(val label: String, val icon: ImageVector = Icons.Filled.Assignment, val enabled: Boolean, val onClick: () -> Unit)

@Composable
fun ActionTile(tile: Tile, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(14.dp)
    val c = MaterialTheme.colorScheme
    Column(
        modifier = modifier
            .heightIn(min = 76.dp)
            .clip(shape)
            .background(c.surface)
            .border(BorderStroke(1.dp, c.outlineVariant), shape)
            .clickable(onClick = tile.onClick)
            .padding(10.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Icon(
            tile.icon,
            contentDescription = null,
            tint = if (tile.enabled) c.primary else c.onSurfaceVariant,
            modifier = Modifier.size(26.dp)
        )
        Spacer(Modifier.height(6.dp))
        Text(
            tile.label,
            fontWeight = FontWeight.SemiBold,
            fontSize = 14.sp,
            textAlign = TextAlign.Center,
            color = if (tile.enabled) c.onSurface else c.onSurfaceVariant
        )
        if (!tile.enabled) Text(tr("শীঘ্রই আসছে", "Coming soon"), fontSize = 11.sp, color = c.onSurfaceVariant)
    }
}

@Composable
fun TileGrid(tiles: List<Tile>) {
    tiles.chunked(2).forEach { pair ->
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ActionTile(pair[0], Modifier.weight(1f))
            val second = pair.getOrNull(1)
            if (second != null) ActionTile(second, Modifier.weight(1f)) else Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
fun KeyValue(key: String, value: String) {
    Row(modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(key, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun SectionTitle(text: String) {
    Text(text, fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.padding(top = 4.dp))
}

@Composable
fun BottomBar(
    active: Int, unread: Int, chatUnread: Int,
    onHome: () -> Unit, onMeal: () -> Unit, onNotices: () -> Unit, onChat: () -> Unit, onProfile: () -> Unit
) {
    val labels = listOf(
        tr("হোম", "Home"), tr("মিল", "Meals"), tr("নোটিশ", "Notices"), tr("বার্তা", "Chat"), tr("প্রোফাইল", "Profile")
    )
    val en = LocalLanguage.current == "en"
    val c = MaterialTheme.colorScheme
    Surface(color = c.surface, shadowElevation = 6.dp) {
        Row(modifier = Modifier.fillMaxWidth().padding(bottom = 4.dp)) {
            labels.forEachIndexed { i, label ->
                val action = when (i) {
                    0 -> onHome
                    1 -> onMeal
                    2 -> onNotices
                    3 -> onChat
                    else -> onProfile
                }
                val isActive = i == active
                Column(
                    modifier = Modifier.weight(1f).clickable(onClick = action),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(3.dp)
                            .background(if (isActive) c.primary else Color.Transparent)
                    )
                    Text(
                        when {
                            i == 2 && unread > 0 -> label + " (" + (if (en) unread.toString() else Money.bn(unread.toLong())) + ")"
                            i == 3 && chatUnread > 0 -> label + " (" + (if (en) chatUnread.toString() else Money.bn(chatUnread.toLong())) + ")"
                            else -> label
                        },
                        modifier = Modifier.padding(vertical = 14.dp),
                        fontSize = 13.sp,
                        fontWeight = if (isActive) FontWeight.Bold else FontWeight.Normal,
                        color = if (isActive) c.primary else c.onSurfaceVariant
                    )
                }
            }
        }
    }
}

@Composable
fun ChoiceChip(text: String, selected: Boolean, onClick: () -> Unit) {
    val c = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(20.dp)
    Surface(
        shape = shape,
        color = if (selected) c.primary else c.surfaceVariant,
        modifier = Modifier.clip(shape).clickable(onClick = onClick)
    ) {
        Text(
            text,
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (selected) c.onPrimary else c.onSurfaceVariant
        )
    }
}

@Composable
fun AvatarCircle(vm: AppViewModel, path: String?, name: String, size: Dp) {
    val bmp = if (path != null) vm.avatarCache[path] else null
    LaunchedEffect(path) { if (path != null) vm.loadAvatar(path) }
    Box(
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.primary),
        contentAlignment = Alignment.Center
    ) {
        if (bmp != null) {
            Image(
                bitmap = bmp,
                contentDescription = name,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Text(
                name.take(1).uppercase(),
                color = MaterialTheme.colorScheme.onPrimary,
                fontSize = (size.value * 0.4f).sp,
                fontWeight = FontWeight.Bold
            )
        }
    }
}

/** Admin-controlled headline that keeps moving from right to left. */
@Composable
fun ScrollingHeadline(text: String) {
    val c = MaterialTheme.colorScheme
    var boxW by remember { mutableIntStateOf(0) }
    var textW by remember { mutableIntStateOf(0) }
    val density = LocalDensity.current
    val transition = rememberInfiniteTransition(label = "headline")
    val distancePx = (boxW + textW).toFloat()
    val durationMs = if (boxW == 0 || textW == 0) 4000
    else ((distancePx / density.density) / 60f * 1000f).toInt().coerceAtLeast(3000)
    val x by transition.animateFloat(
        initialValue = boxW.toFloat(),
        targetValue = -textW.toFloat(),
        animationSpec = infiniteRepeatable(animation = tween(durationMillis = durationMs, easing = LinearEasing)),
        label = "headlineX"
    )
    Surface(color = c.primaryContainer, modifier = Modifier.fillMaxWidth()) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .clipToBounds()
                .onSizeChanged { boxW = it.width }
                .padding(vertical = 8.dp)
        ) {
            Text(
                text,
                maxLines = 1,
                softWrap = false,
                color = c.onPrimaryContainer,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .wrapContentWidth(align = Alignment.Start, unbounded = true)
                    .onSizeChanged { textW = it.width }
                    .offset { IntOffset(x.roundToInt(), 0) }
            )
        }
    }
}
