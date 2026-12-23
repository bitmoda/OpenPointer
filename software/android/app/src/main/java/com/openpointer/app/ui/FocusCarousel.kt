package com.openpointer.app.ui

import android.graphics.BitmapFactory
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.horizontalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.openpointer.app.protocol.FocusTarget
import com.openpointer.app.settings.SavedFocusFavorite

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun FocusCarousel(
    targets: List<FocusTarget>,
    favorites: List<SavedFocusFavorite>,
    vertical: Boolean,
    onSelect: (FocusTarget) -> Unit,
    onToggleFavorite: (FocusTarget) -> Unit,
    onClose: () -> Unit,
) {
    var pinnedCurrent by remember { mutableStateOf<String?>(null) }
    val favoriteItems = favorites.mapNotNull { saved -> targets.firstOrNull { it.identity == saved.key } }
    val recentItems = targets.filter { target -> favorites.none { it.key == target.identity } }
    val chips: @Composable () -> Unit = {
        favoriteItems.forEach { target ->
            Chip(
                target = target,
                favorite = true,
                highlighted = isHighlighted(target, pinnedCurrent),
                onClick = {
                    pinnedCurrent = target.identity
                    onSelect(target)
                },
                onLong = { onToggleFavorite(target) },
            )
        }
        if (favoriteItems.isNotEmpty() && recentItems.isNotEmpty()) {
            Box(
                Modifier
                    .then(if (vertical) Modifier.fillMaxWidth().height(1.dp).padding(horizontal = 8.dp) else Modifier.width(1.dp).height(24.dp))
                    .background(Theme.hairline()),
            )
        }
        recentItems.forEach { target ->
            Chip(
                target = target,
                favorite = false,
                highlighted = isHighlighted(target, pinnedCurrent),
                onClick = {
                    pinnedCurrent = target.identity
                    onSelect(target)
                },
                onLong = { onToggleFavorite(target) },
            )
        }
    }
    if (vertical) {
        Column(
            Modifier.fillMaxSize().padding(4.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            CloseButton(onClose)
            if (favoriteItems.isEmpty() && recentItems.isEmpty()) {
                EmptyApps(vertical = true)
            } else {
                Column(Modifier.verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    chips()
                }
            }
        }
    } else {
        Row(
            Modifier.fillMaxSize().padding(horizontal = 4.dp, vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            CloseButton(onClose)
            if (favoriteItems.isEmpty() && recentItems.isEmpty()) {
                EmptyApps(vertical = false)
            } else {
                Row(Modifier.horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    chips()
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CloseButton(onClose: () -> Unit) {
    Box(
        Modifier
            .size(40.dp)
            .clip(CircleShape)
            .background(Theme.surfaceRaised())
            .border(0.8.dp, Theme.hairline(), CircleShape)
            .combinedClickable(onClick = onClose),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.Filled.Close, contentDescription = "Close Recent Apps", tint = Theme.text(), modifier = Modifier.size(14.dp))
    }
}

@Composable
private fun EmptyApps(vertical: Boolean) {
    Text(
        if (vertical) "No open apps" else "No recent apps",
        style = ThemeFont.body(13),
        color = Theme.secondary(),
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().then(if (vertical) Modifier.fillMaxHeight() else Modifier),
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Chip(
    target: FocusTarget,
    favorite: Boolean,
    highlighted: Boolean,
    onClick: () -> Unit,
    onLong: () -> Unit,
) {
    Column(
        modifier = Modifier
            .size(width = 40.dp, height = 44.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(Theme.wash())
            .then(if (highlighted) Modifier.background(Theme.row()) else Modifier)
            .combinedClickable(onClick = onClick, onLongClick = onLong)
            .padding(top = 2.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box {
            val bitmap = target.icon?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
            if (bitmap != null) {
                Image(
                    bitmap.asImageBitmap(),
                    contentDescription = target.app,
                    modifier = Modifier.size(20.dp).clip(RoundedCornerShape(4.dp)),
                    contentScale = ContentScale.Crop,
                )
            } else {
                Box(
                    Modifier.size(20.dp).clip(RoundedCornerShape(4.dp)).background(Theme.surfaceRaised()),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(target.app.take(1).uppercase(), style = ThemeFont.body(10), color = Theme.text())
                }
            }
            if (favorite) {
                Icon(
                    Icons.Filled.Star,
                    contentDescription = null,
                    tint = Theme.warning,
                    modifier = Modifier.size(8.dp).align(Alignment.TopEnd),
                )
            }
        }
        Text(
            target.app,
            style = ThemeFont.body(8),
            color = Theme.text(),
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

private fun isHighlighted(target: FocusTarget, pinned: String?): Boolean {
    return if (pinned != null) target.identity == pinned else target.isCurrent
}
