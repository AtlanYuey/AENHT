package com.atlanyuey.aenht.screens

import com.atlanyuey.aenht.ui.components.galleryHeaderTitle
import com.atlanyuey.aenht.ui.components.galleryHeaderCover
import com.atlanyuey.aenht.ui.components.FadeIn
import com.atlanyuey.aenht.ui.components.arrived
import com.atlanyuey.aenht.ui.components.readerThumb
import com.atlanyuey.aenht.core.privacyText
import android.content.ClipData
import android.content.ClipboardManager
import android.graphics.Bitmap
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.transformations
import coil3.size.Size
import coil3.transform.Transformation
import com.atlanyuey.aenht.core.*
import com.atlanyuey.aenht.shared.eh.EhComment
import com.atlanyuey.aenht.shared.eh.EhGalleryDetail
import com.atlanyuey.aenht.shared.eh.EhListSource
import com.atlanyuey.aenht.shared.eh.EhTag
import com.atlanyuey.aenht.shared.eh.EhThumbnail
import com.atlanyuey.aenht.shared.site.GallerySummary
import com.atlanyuey.aenht.ui.components.*
import com.atlanyuey.aenht.ui.theme.AppTheme
import com.atlanyuey.aenht.ui.theme.Icons
import com.atlanyuey.aenht.ui.theme.Type
import com.kyant.shapes.Capsule
import kotlinx.coroutines.launch

/** The card of a loaded E-Hentai gallery (history, reader, downloads). */
fun EhGalleryDetail.summary(preview: GallerySummary?) = GallerySummary(
    key = key,
    title = title,
    thumbnail = preview?.thumbnail ?: cover,
    thumbWidth = preview?.thumbWidth ?: 0,
    thumbHeight = preview?.thumbHeight ?: 0,
    pages = pages,
    languageBadge = GallerySummary.ehLanguageBadge(language?.substringBefore(' ')?.trim() ?: "japanese"),
    category = category,
    rating = rating,
    uploader = uploader,
    posted = posted,
    cardTags = tags.filterKeys { it != "language" }.values.flatten().map { it.name },
    favoriteFolder = favoriteFolder,
)

/** The user's favorite folder names, loaded once per session. */
object EhFolders {
    var names by mutableStateOf<List<String>>(List(10) { "Favorites $it" })
        private set
    private var loaded = false

    /** Another account: its folders are read again. */
    fun reset() {
        loaded = false
        names = List(10) { "Favorites $it" }
    }

    suspend fun load() {
        if (loaded || !EhSession.isLoggedIn) return
        runCatching { EhClient.favoriteFolderNames() }.getOrNull()?.let {
            names = it
            loaded = true
        }
    }

    /** E-Hentai's colors of the ten folders. */
    val colors = listOf(
        Color(0xFF000000), Color(0xFFFF0000), Color(0xFFFFAA00), Color(0xFFDDDD00), Color(0xFF008800),
        Color(0xFF99FF44), Color(0xFF44BBFF), Color(0xFF0000FF), Color(0xFF550088), Color(0xFFEE88EE),
    )
}

/** Cuts one tile out of a sprite sheet (E-Hentai's small thumbnails). */
class SpriteCrop(private val x: Int, private val width: Int, private val height: Int) : Transformation() {
    override val cacheKey = "sprite($x,$width,$height)"

    override suspend fun transform(input: Bitmap, size: Size): Bitmap {
        val left = x.coerceIn(0, maxOf(0, input.width - 1))
        val w = width.coerceAtMost(input.width - left).coerceAtLeast(1)
        val h = height.coerceAtMost(input.height).coerceAtLeast(1)
        return Bitmap.createBitmap(input, left, 0, w, h)
    }
}

/** A preview tile: a cut-out of a sprite sheet, or a whole image. */
@Composable
fun EhThumbnailImage(thumb: EhThumbnail, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val request = remember(thumb) {
        ImageRequest.Builder(context).data(thumb.imageUrl).apply {
            if (thumb.isSprite && thumb.width > 0) {
                size(Size.ORIGINAL)
                transformations(SpriteCrop(thumb.offsetX, thumb.width, thumb.height))
            }
        }.build()
    }
    AsyncImage(
        model = request,
        contentDescription = null,
        contentScale = ContentScale.Fit,
        modifier = modifier.background(AppTheme.colors.quaternaryFill),
    )
}

class EhGalleryScreen(private val gid: Long, private val token: String, private val preview: GallerySummary?) : Screen() {
    /** The card's cover flies to this page's cover and back (when it was opened from a card on screen). */
    override fun sharedCover(): com.atlanyuey.aenht.ui.components.SharedCover? {
        val item = preview ?: return null
        val key = com.atlanyuey.aenht.shared.site.GalleryKey(com.atlanyuey.aenht.shared.site.Site.EHENTAI, gid, token)
        val from = com.atlanyuey.aenht.ui.components.GalleryCovers.rect(key) ?: return null
        return com.atlanyuey.aenht.ui.components.SharedCover(
            com.atlanyuey.aenht.ui.components.GalleryCovers.key(key), item, from,
            com.atlanyuey.aenht.ui.components.GalleryCovers.headerRect(key),
            com.atlanyuey.aenht.ui.components.GalleryCovers.cardTitle(key),
            com.atlanyuey.aenht.ui.components.GalleryCovers.headerTitle(key),
        )
    }

    private var detail by mutableStateOf<EhGalleryDetail?>(null)
    private var error by mutableStateOf<String?>(null)
    private var folder by mutableStateOf<Int?>(null)
    private var rating by mutableStateOf(0.0)
    private var busy by mutableStateOf(false)
    private var pulling by mutableStateOf(false)
    private var titleExpanded by mutableStateOf(false)
    private val list = LazyListState()

    private val summary: GallerySummary?
        get() = detail?.summary(preview) ?: preview

    /** Other versions of the gallery (translations, the original), found by its title. */
    private var versions by mutableStateOf(emptyList<GallerySummary>())
    /** Galleries like it (E-Hentai has no list of its own): same artist, parody, tags. */
    private var similar by mutableStateOf(emptyList<GallerySummary>())

    private suspend fun search(query: String): List<GallerySummary> =
        runCatching { EhClient.list(com.atlanyuey.aenht.shared.eh.EhListSource.Search(query)).galleries.map(GallerySummary::from) }.getOrDefault(emptyList())

    /** Its other versions (same title once the bracketed parts are taken away), then galleries like it. */
    private suspend fun loadRelated(d: EhGalleryDetail) {
        if (versions.isNotEmpty() || similar.isNotEmpty()) return
        val v = com.atlanyuey.aenht.shared.site.GalleryVersions
        val titles = listOfNotNull(d.title, d.japaneseTitle)
        val found = mutableListOf<GallerySummary>()
        fun add(items: List<GallerySummary>, check: Boolean) {
            for (item in items) {
                if (item.key.id == gid || found.any { it.key.id == item.key.id }) continue
                if (!check || v.isVersion(titles, item.title)) found += item
            }
        }
        val text = v.searchText(d.title)
        if (text.length >= 3) add(search("\"$text\""), check = true)
        // The Japanese title, as a phrase: translations usually keep it.
        d.japaneseTitle?.let { japanese ->
            val jp = v.searchText(japanese)
            if (jp.length >= 4 && jp != text) add(search("\"$jp\""), check = false)
        }
        versions = found.take(20)
        val like = mutableListOf<GallerySummary>()
        for (query in com.atlanyuey.aenht.shared.site.EhSimilar.queries(d)) {
            if (like.size >= 12) break
            for (item in search(query)) {
                if (item.key.id != gid && versions.none { it.key.id == item.key.id } && like.none { it.key.id == item.key.id }) like += item
            }
        }
        similar = like.take(20)
    }

    private suspend fun load() {
        error = null
        try {
            val loaded = EhClient.gallery(gid, token)
            val first = detail == null
            detail = loaded
            folder = loaded.favoriteFolder
            rating = loaded.rating
            EhPages.remember(gid, loaded.thumbnails)
            if (first) HistoryStore.record(loaded.summary(preview))
        } catch (e: Exception) {
            val offline = if (detail == null) Downloads.offlineEhDetail(com.atlanyuey.aenht.shared.site.GalleryKey(com.atlanyuey.aenht.shared.site.Site.EHENTAI, gid, token)) else null
            if (offline != null) {
                detail = offline
                folder = offline.favoriteFolder
                rating = offline.rating
                HistoryStore.record(offline.summary(preview))
            } else if (detail == null) {
                error = com.atlanyuey.aenht.core.errorText(e)
            }
        }
        pulling = false
        detail?.let { scope.launch { loadRelated(it) } }
        EhFolders.load()
    }

    private fun setFolder(target: Int?, onError: (String) -> Unit) {
        if (busy) return
        val before = folder
        busy = true
        folder = target
        scope.launch {
            try {
                // Moving between folders keeps the note: when it can't be read the move
                // stops here (sending an empty note would erase it on the site).
                val note = if (target != null && before != null) EhClient.favoriteNote(gid, token) else ""
                EhClient.setFavorite(gid, token, target, note)
                val card = summary
                if (target != null) card?.let { FavoritesStore.added(it, target) } else FavoritesStore.removed(com.atlanyuey.aenht.shared.site.GalleryKey(com.atlanyuey.aenht.shared.site.Site.EHENTAI, gid, token))
            } catch (e: Exception) {
                folder = before
                onError(com.atlanyuey.aenht.core.errorText(e))
            }
            busy = false
        }
    }

    /** Shows the favorite's note to edit (E-Hentai saves it with the folder). */
    private fun editNote(overlays: com.atlanyuey.aenht.ui.components.OverlayController, labels: List<String>) {
        val current = folder ?: return
        scope.launch {
            // Without the note as it is, saving would erase it: the editor doesn't open.
            val note = try {
                EhClient.favoriteNote(gid, token)
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                overlays.alert(labels[5], com.atlanyuey.aenht.core.errorText(e))
                return@launch
            }
            overlays.prompt(labels[2], initial = note, confirm = labels[3], cancel = labels[4], singleLine = false) { text ->
                scope.launch {
                    try {
                        EhClient.setFavorite(gid, token, current, text.take(200))
                        FavoritesStore.noted(com.atlanyuey.aenht.shared.site.GalleryKey(com.atlanyuey.aenht.shared.site.Site.EHENTAI, gid, token), text.take(200))
                    } catch (e: Exception) {
                        overlays.alert(labels[5], com.atlanyuey.aenht.core.errorText(e))
                    }
                }
            }
        }
    }

    private fun rate(stars: Double, onError: (String) -> Unit) {
        val d = detail ?: return
        scope.launch {
            try {
                rating = EhClient.rate(d, stars)
            } catch (e: Exception) {
                onError(com.atlanyuey.aenht.core.errorText(e))
            }
        }
    }

    @Composable
    override fun Content() {
        val context = LocalContext.current
        LaunchedEffect(Unit) { if (detail == null) load() }
        // While the page comes in: the header only (the card's); then the rest fades in.
        val arrived = arrived()
        ScreenScaffold(
            title = detail?.title ?: preview?.title,
            showTitle = { list.firstVisibleItemIndex > 1 },
            trailing = {
                val navigator = LocalNavigator.current
                val overlays = LocalOverlays.current
                val labels = listOf(tr("Open in Browser"), tr("Torrents"), tr("Favorite Note"), tr("Save"), tr("Cancel"), tr("Couldn't Update"))
                val archiveLabel = tr("Download Archive")
                val tagsLabel = tr("Vote on Tags")
                MenuButton(Icons.Ellipsis, tr("More"), {
                    listOf(buildList {
                        add(MenuItem(labels[0], Icons.Safari) {
                            com.atlanyuey.aenht.core.startSafely(context, android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(EhClient.api.galleryUrl(gid, token))))
                        })
                        val d = detail
                        if (d != null && d.archiverKey != null && EhSession.isLoggedIn) {
                            add(MenuItem(archiveLabel, Icons.Albums) { navigator.push(EhArchiveScreen(d)) })
                        }
                        if (d != null && EhSession.isLoggedIn) {
                            add(MenuItem(tagsLabel, Icons.Tag) { navigator.push(EhTagVoteScreen(d)) })
                        }
                        if ((detail?.torrentCount ?: 0) > 0) {
                            add(MenuItem(labels[1], Icons.ArrowDown) { navigator.push(EhTorrentsScreen(gid, token)) })
                        }
                        if (folder != null && EhSession.isLoggedIn) {
                            add(MenuItem(labels[2], Icons.Document) { editNote(overlays, labels) })
                        }
                    })
                })
                summary?.let { s -> GlassCircleButton(Icons.Share, tr("Share"), onClick = { context.shareLink(galleryLink(s), s.title) }) }
            },
        ) { padding ->
            // A tablet held sideways (Me › Tablet Layout): the details on the left,
            // the pages or the related galleries and comments on the right.
            val tablet = com.atlanyuey.aenht.ui.components.tabletDetailContent()
            val wide = tablet != null
            PullToRefresh(pulling, { pulling = true; scope.launch { load() } }, topInset = padding.calculateTopPadding()) {
              Row(Modifier.fillMaxSize()) {
                LazyColumn(
                    Modifier.weight(1f).fillMaxHeight(),
                    state = list,
                    // Room under the comments, clear of the tab bar.
                    contentPadding = PaddingValues(bottom = padding.calculateBottomPadding() + 110.dp),
                ) {
                    item("header") { Header() }
                    val d = detail?.takeIf { arrived }
                    if (d != null) {
                        item("actions") { FadeIn { Actions(d) } }
                        d.newestVersion?.let { newest -> item("newer") { FadeIn { NewerVersion(d, newest) } } }
                        item("info") { FadeIn { Info(d) } }
                        item("tags") { FadeIn { Tags(d) } }
                        // The pages, unless they have the right half to themselves.
                        if (tablet != TabletDetailContent.Pages) item("pages") { FadeIn { Previews(d) } }
                        // The rest, unless it is the right half.
                        if (tablet != TabletDetailContent.Related) related(d, cutStart = false, cutEnd = wide)
                    } else if (error != null) {
                        item("error") {
                            EmptyState(Icons.Offline, tr("Couldn't Load"), error, action = tr("Try Again") to { scope.launch { load() } })
                            com.atlanyuey.aenht.core.RetryWhenOnline { scope.launch { load() } }
                        }
                    } else {
                        item("loading") {
                            Box(Modifier.fillMaxWidth().padding(top = 60.dp), contentAlignment = Alignment.Center) { ActivityIndicator(size = 30.dp) }
                        }
                    }
                }
                val d = detail?.takeIf { arrived }
                val card = summary
                if (tablet == TabletDetailContent.Pages && d != null && card != null) {
                    val pages = remember(d) { EhPagesState(d, scope) }
                    // The pages run the full height, under the bars' soft edges like the details.
                    EhPagesGrid(
                        pages, card,
                        PaddingValues(start = 12.dp, end = 16.dp, top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 16.dp),
                        Modifier.pagesPaneWidth(this).fillMaxHeight(),
                        titled = true,
                        columns = if (AppSettings.tabletNarrowPages) 3 else null,
                    )
                } else if (tablet == TabletDetailContent.Related && d != null) {
                    LazyColumn(
                        Modifier.weight(1f).fillMaxHeight(),
                        contentPadding = PaddingValues(top = padding.calculateTopPadding() + 8.dp, bottom = padding.calculateBottomPadding() + 110.dp),
                    ) { related(d, cutStart = true, cutEnd = false) }
                }
              }
            }
        }
    }

    @OptIn(ExperimentalFoundationApi::class)
    @Composable
    private fun Header() {
        val navigator = LocalNavigator.current
        val context = LocalContext.current
        val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + NAV_BAR_HEIGHT.dp
        val card = summary
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val wide = maxWidth > 600.dp
            Box(Modifier.matchParentSize()) {
                RemoteImage(card?.thumbnail, Modifier.fillMaxSize().blur(30.dp), contentScale = ContentScale.Crop, targetWidth = 12.dp)
                Box(
                    Modifier.fillMaxSize().background(
                        Brush.verticalGradient(
                            0f to Color.Black.copy(alpha = 0.1f),
                            0.55f to AppTheme.colors.background.copy(alpha = 0.35f),
                            1f to AppTheme.colors.background,
                        ),
                    ),
                )
            }
            Row(
                Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = top + 12.dp),
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.spacedBy(18.dp),
            ) {
                // Where the card's cover flies to (hidden, its shadow too, while it flies).
                Box(Modifier.width(if (wide) 200.dp else 132.dp).galleryHeaderCover(com.atlanyuey.aenht.shared.site.GalleryKey(com.atlanyuey.aenht.shared.site.Site.EHENTAI, gid, token)).shadow(14.dp, RoundedCornerShape(14.dp))) {
                    if (card != null) {
                        // The card's picture (the same size: it's in memory already), where the card's cover flies to.
                        CoverView(card, cornerRadius = 14.dp)
                    } else {
                        Box(Modifier.fillMaxWidth().height(180.dp).clip(RoundedCornerShape(14.dp)).background(AppTheme.colors.quaternaryFill))
                    }
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    // Translated, the translation takes the title's place; a tap
                    // switches between it and the original.
                    var titleTranslation by remember(detail?.gid) { mutableStateOf<com.atlanyuey.aenht.shared.translate.Translation?>(null) }
                    var showsOriginal by remember(detail?.gid) { mutableStateOf(false) }
                    val title = titleTranslation?.takeIf { !showsOriginal }?.text ?: detail?.title ?: preview?.title ?: ""
                    val titleStyle = if (wide) Type.title2.copy(fontWeight = FontWeight.SemiBold) else Type.title3
                    Txt(
                        title,
                        Modifier.galleryHeaderTitle(com.atlanyuey.aenht.shared.site.GalleryKey(com.atlanyuey.aenht.shared.site.Site.EHENTAI, gid, token), title, titleStyle, if (titleExpanded) Int.MAX_VALUE else 5).privacyText().combinedClickable(
                            interactionSource = null, indication = null,
                            onClick = { if (titleTranslation != null) showsOriginal = !showsOriginal else titleExpanded = !titleExpanded },
                            onLongClick = {
                                val text = listOfNotNull(detail?.title, detail?.japaneseTitle).joinToString("\n")
                                context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("title", text))
                            },
                        ),
                        style = titleStyle,
                        maxLines = if (titleExpanded) Int.MAX_VALUE else 5,
                    )
                    detail?.japaneseTitle?.let {
                        Txt(it, Modifier.privacyText(), style = Type.subheadline, color = AppTheme.colors.secondaryLabel, maxLines = if (titleExpanded) Int.MAX_VALUE else 2)
                    }
                    detail?.let { d ->
                        Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Box(Modifier.weight(1f)) {
                                TranslateLine(d.japaneseTitle ?: d.title, com.atlanyuey.aenht.shared.translate.TranslationKind.TITLE,
                                    onResult = { t -> titleTranslation = t; showsOriginal = false })
                            }
                            RatingButton(d)
                        }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        (detail?.category ?: preview?.category)?.let { c ->
                            Txt(
                                c.label,
                                Modifier.clip(Capsule()).background(Color(c.color)).padding(horizontal = 8.dp, vertical = 3.dp),
                                style = Type.caption1.copy(fontWeight = FontWeight.SemiBold), color = Color.White,
                            )
                        }
                        (detail?.uploader ?: preview?.uploader)?.let { uploader ->
                            Txt(
                                uploader,
                                Modifier.clickable { navigator.push(SearchResultsScreen("uploader:\"$uploader\"", uploader, com.atlanyuey.aenht.shared.site.Site.EHENTAI)) },
                                style = Type.subheadline.copy(fontWeight = FontWeight.SemiBold),
                                color = AppTheme.tint, maxLines = 1,
                            )
                        }
                    }
                }
            }
        }
    }

    @Composable
    private fun Actions(d: EhGalleryDetail) {
        val navigator = LocalNavigator.current
        val overlays = LocalOverlays.current
        val card = d.summary(preview)
        val lastPage = HistoryStore.lastReadPage(d.key) ?: 0
        val errorTitle = tr("Couldn't Update")
        val deleteTitle = tr("Delete the downloaded pages?")
        val deleteLabel = tr("Delete Download")
        val removeLabel = tr("Remove from Favorites")
        val folderTitle = tr("Favorites")
        val anchor = rememberAnchor()
        val record = Downloads.record(d.key)
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 22.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ProminentButton(
                text = if (lastPage > 0) tr("Resume · %lld", lastPage + 1) else tr("Read"),
                icon = if (lastPage > 0) Icons.Play else Icons.Book,
                onClick = { navigator.push(ReaderScreen(ReaderSource.from(d, card), lastPage)) },
                modifier = Modifier.weight(1f),
            )
            val current = folder
            GlassCircleButton(
                icon = if (current != null) Icons.HeartFill else Icons.Heart,
                contentDescription = if (current != null) tr("Unfavorite") else tr("Favorite"),
                onClick = {
                    if (!EhSession.isLoggedIn) {
                        navigator.push(EhLoginScreen())
                        return@GlassCircleButton
                    }
                    // Picking a folder adds or moves; picking the current one removes it.
                    val items = EhFolders.names.mapIndexed { i, name ->
                        MenuItem(name, Icons.Folder, checked = i == current) {
                            setFolder(if (i == current) null else i) { overlays.alert(errorTitle, it) }
                        }
                    }
                    val remove = if (current != null) listOf(listOf(MenuItem(removeLabel, Icons.Trash, destructive = true) {
                        setFolder(null) { overlays.alert(errorTitle, it) }
                    })) else emptyList()
                    overlays.menu(anchor.bounds, listOf(items) + remove, folderTitle)
                },
                modifier = Modifier.anchor(anchor),
                size = 46.dp,
                iconColor = current?.let { EhFolders.colors[it] }?.takeIf { it != Color.Black } ?: if (current != null) AppTheme.colors.pink else AppTheme.tint,
                enabled = !busy,
            )
            when (record?.state) {
                DownloadRecord.FINISHED -> {
                    val anchor = rememberAnchor()
                    GlassCircleButton(
                        Icons.CheckCircle, tr("Downloaded"),
                        onClick = { overlays.confirm(anchor.bounds, deleteTitle, deleteLabel) { Downloads.delete(d.key) } },
                        modifier = Modifier.anchor(anchor),
                        size = 46.dp, iconColor = AppTheme.colors.green,
                    )
                }
                DownloadRecord.DOWNLOADING, DownloadRecord.QUEUED ->
                    GlassCircleButton(Icons.Pause, tr("Pause Download"), onClick = { Downloads.pause(d.key) }, size = 46.dp, iconColor = AppTheme.tint, iconSize = 18.dp)
                DownloadRecord.PAUSED, DownloadRecord.FAILED ->
                    GlassCircleButton(Icons.Refresh, tr("Resume Download"), onClick = { Downloads.resume(d.key) }, size = 46.dp, iconColor = AppTheme.tint, iconSize = 18.dp)
                else -> GlassCircleButton(Icons.ArrowDown, tr("Download"), onClick = { Downloads.start(d, card) }, size = 46.dp, iconColor = AppTheme.tint)
            }
        }
    }

    /** This gallery was replaced: its newest version opens from here; a download of this one can be updated to it. */
    @Composable
    private fun NewerVersion(d: EhGalleryDetail, newest: com.atlanyuey.aenht.shared.site.GalleryKey) {
        val navigator = LocalNavigator.current
        val overlays = LocalOverlays.current
        val errorTitle = tr("Couldn't Update")
        var busy by remember { mutableStateOf(false) }
        val downloaded = Downloads.record(d.key)
        Column(
            Modifier
                .fillMaxWidth()
                .padding(start = 16.dp, end = 16.dp, top = 16.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(AppTheme.colors.quaternaryFill)
                .clickable { navigator.push(EhGalleryScreen(newest.id, newest.token.orEmpty(), null)) }
                .padding(horizontal = 14.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Txt(tr("Newer Version Available"), Modifier.weight(1f), style = Type.subheadline.copy(fontWeight = FontWeight.SemiBold))
                AppIcon(Icons.ChevronForward, null, tint = AppTheme.colors.tertiaryLabel, size = 14.dp)
            }
            if (downloaded != null && Downloads.record(newest)?.replaces != d.key.storageKey) {
                if (busy) ActivityIndicator(size = 18.dp)
                else com.atlanyuey.aenht.ui.components.TextButton(tr("Update Download"), {
                    busy = true
                    scope.launch {
                        try {
                            Downloads.updateToNewest(d.key, newest)
                        } catch (e: kotlinx.coroutines.CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            overlays.alert(errorTitle, com.atlanyuey.aenht.core.errorText(e))
                        } finally {
                            busy = false
                        }
                    }
                })
            }
        }
    }

    /** The rating under the title; tap to rate. */
    @Composable
    private fun RatingButton(d: EhGalleryDetail) {
        val overlays = LocalOverlays.current
        val anchor = rememberAnchor()
        val rateTitle = tr("Rate")
        val errorTitle = tr("Couldn't Update")
        val loginNeeded = tr("Log in to your E-Hentai account first.")
        val countTitle = tr("%lld ratings", d.ratingCount)
        Row(
                Modifier
                    .anchor(anchor)
                    .clip(Capsule())
                    .clickable {
                        if (!EhSession.isLoggedIn) {
                            overlays.alert(rateTitle, loginNeeded)
                            return@clickable
                        }
                        val stars = (1..10).map { it / 2.0 }.reversed()
                        overlays.menu(anchor.bounds, listOf(stars.map { v ->
                            MenuItem(if (v % 1.0 == 0.0) "★ ${v.toInt()}" else "★ $v") { rate(v) { overlays.alert(errorTitle, it) } }
                        }), "$rateTitle · $countTitle")
                    }
                    .padding(horizontal = 4.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                RatingStars(rating, size = 11.dp)
                Txt(
                    String.format(java.util.Locale.ROOT, "%.2f", rating),
                    style = Type.footnote.copy(fontWeight = FontWeight.SemiBold),
                    color = if (d.ratedByUser) AppTheme.tint else Color.Unspecified,
                    maxLines = 1,
                )
            }
    }

    @Composable
    private fun Info(d: EhGalleryDetail) {
        val colors = AppTheme.colors
        // The same strip as nhentai's gallery page.
        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 22.dp)) {
            Box(Modifier.fillMaxWidth().height(0.5.dp).background(colors.separator))
            Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                GalleryInfoItem(tr("Pages"), "${d.pages}")
                GalleryInfoDivider()
                GalleryInfoItem(tr("Favorites"), compactCount(d.favoritedCount), Icons.HeartFill)
                GalleryInfoDivider()
                GalleryInfoItem(tr("Posted"), d.posted.substringBefore(' '))
                GalleryInfoDivider()
                GalleryInfoItem(tr("Size"), d.fileSize ?: "-")
            }
            Box(Modifier.fillMaxWidth().height(0.5.dp).background(colors.separator))
        }
    }

    @Composable
    private fun Tags(d: EhGalleryDetail) {
        val navigator = LocalNavigator.current
        if (d.tags.isEmpty()) return
        Column(Modifier.fillMaxWidth().padding(top = 18.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            d.tags.forEach { (namespace, tags) ->
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Txt(
                        ehNamespaceTitle(namespace),
                        Modifier.padding(horizontal = 16.dp),
                        style = Type.subheadline.copy(fontWeight = FontWeight.SemiBold),
                        color = AppTheme.colors.secondaryLabel,
                    )
                    TagRow(
                        tags.map { it to TagStore.displayName(it.name, it.namespace) },
                        favorite = { com.atlanyuey.aenht.core.ArtistStore.key(it.namespace, it.name) },
                        site = com.atlanyuey.aenht.shared.site.Site.EHENTAI,
                    ) { tag: EhTag ->
                        // The same results page as nhentai's tag searches, on E-Hentai first.
                        navigator.push(SearchResultsScreen(tag.query, TagStore.displayName(tag.name, tag.namespace), com.atlanyuey.aenht.shared.site.Site.EHENTAI))
                    }
                }
            }
        }
    }

    /** Its translations and other versions, galleries like it, the comments. */
    private fun androidx.compose.foundation.lazy.LazyListScope.related(d: EhGalleryDetail, cutStart: Boolean, cutEnd: Boolean) {
        if (versions.isNotEmpty()) {
            item("versionsTitle") { VersionsTitle() }
            item("versions") { Box(Modifier.padding(horizontal = 16.dp)) { PopularRow(versions, cutStart = cutStart, cutEnd = cutEnd) } }
        }
        if (similar.isNotEmpty()) {
            item("similarTitle") { SectionTitle(tr("More Like This")) }
            item("similar") { Box(Modifier.padding(horizontal = 16.dp)) { PopularRow(similar, cutStart = cutStart, cutEnd = cutEnd) } }
        }
        item("comments") { Comments(d) }
    }

    @Composable
    private fun Previews(d: EhGalleryDetail) {
        val navigator = LocalNavigator.current
        val card = d.summary(preview)
        Column {
            val rowState = androidx.compose.foundation.lazy.rememberLazyListState()
            // Tapped: the row goes to the first page; again: back to where it was.
            val jump = com.atlanyuey.aenht.ui.components.rememberRowJump(rowState)
            SectionTitle(tr("Pages"), Modifier.clickable(interactionSource = null, indication = null, onClick = jump)) {
                if (d.pages > 1) TextButton(tr("See All"), { navigator.push(EhPagesScreen(d, card)) })
            }
            com.atlanyuey.aenht.ui.components.FollowReader("eh:${d.gid}", rowState, d.thumbnails.size)
            LazyRow(state = rowState, contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                items(d.thumbnails.distinctBy { it.page }, key = { it.page }) { thumb ->
                    Column(
                        Modifier.clickable { navigator.push(ReaderScreen(ReaderSource.from(d, card), thumb.page - 1)) },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        val ratio = if (thumb.width > 0 && thumb.height > 0) thumb.width.toFloat() / thumb.height else 0.7f
                        EhThumbnailImage(thumb, Modifier.size(width = 160.dp * ratio.coerceIn(0.5f, 1.5f), height = 160.dp)
                            .readerThumb("eh:${d.gid}", thumb.page - 1).clip(RoundedCornerShape(8.dp)))
                        Txt("${thumb.page}", style = Type.caption1, color = AppTheme.colors.secondaryLabel)
                    }
                }
            }
        }
    }

    @Composable
    private fun Comments(d: EhGalleryDetail) {
        val navigator = LocalNavigator.current
        Column {
            SectionTitle(tr("Comments")) {
                if (d.comments.isNotEmpty()) {
                    TextButton(tr("See All (%lld)", d.comments.size), { navigator.push(EhCommentsScreen(d)) })
                } else if (EhSession.isLoggedIn) {
                    TextButton(tr("Add a comment…"), { navigator.push(EhCommentsScreen(d)) })
                }
            }
            val shown = d.comments.filter { it.author !in AppSettings.blockedCommenterSet && !Filters.hidesComment(it.author, it.text) }
            if (shown.isEmpty()) {
                Txt(tr("No comments yet"), Modifier.padding(horizontal = 20.dp), style = Type.subheadline, color = AppTheme.colors.secondaryLabel)
            } else {
                LazyRow(
                    contentPadding = PaddingValues(horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    items(shown.distinctBy { it.id }.take(10), key = { it.id }) { comment ->
                        Box(
                            Modifier.width(300.dp).clip(RoundedCornerShape(18.dp)).background(AppTheme.colors.quaternaryFill).padding(14.dp),
                        ) { EhCommentBubble(comment, maxLines = 5) }
                    }
                }
            }
        }
    }
}

@Composable
fun EhCommentBubble(comment: EhComment, maxLines: Int = Int.MAX_VALUE) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Txt(comment.author, Modifier.weight(1f, fill = false), style = Type.subheadline.copy(fontWeight = FontWeight.SemiBold), maxLines = 1)
            if (comment.isUploader) {
                Txt(tr("Uploader"), Modifier.clip(Capsule()).background(AppTheme.colors.tertiaryFill).padding(horizontal = 6.dp, vertical = 1.dp),
                    style = Type.caption2, color = AppTheme.colors.secondaryLabel)
            }
            Spacer(Modifier.weight(1f))
            comment.score?.let { score ->
                Txt(if (score > 0) "+$score" else "$score", style = Type.caption1.copy(fontWeight = FontWeight.SemiBold),
                    color = if (score >= 0) AppTheme.colors.green else AppTheme.colors.red)
            }
        }
        Txt(comment.posted, style = Type.caption1, color = AppTheme.colors.secondaryLabel, maxLines = 1)
        Txt(comment.text, Modifier.privacyText(), style = Type.subheadline, maxLines = maxLines)
        if (maxLines == Int.MAX_VALUE) TranslateLine(comment.text, com.atlanyuey.aenht.shared.translate.TranslationKind.COMMENT)
    }
}

/** All comments of an E-Hentai gallery. */
class EhCommentsScreen(private val detail: EhGalleryDetail) : Screen() {
    private val gid = detail.gid
    private val token = detail.token
    private val comments = mutableStateListOf<EhComment>().apply { addAll(detail.comments) }
    private var draft by mutableStateOf("")
    private var posting by mutableStateOf(false)
    private var pulling by mutableStateOf(false)

    private suspend fun load() {
        runCatching { EhClient.gallery(gid, token).comments }.getOrNull()?.let {
            comments.clear()
            comments.addAll(it)
        }
        pulling = false
    }

    private class Labels(
        val up: String, val down: String, val copy: String, val block: String, val blockTitle: String,
        val blockMessage: String, val cancel: String, val voteError: String, val copyText: (String) -> Unit,
    )

    private fun commentMenu(comment: EhComment, l: Labels, overlays: com.atlanyuey.aenht.ui.components.OverlayController): List<List<MenuItem>> = buildList {
        val vote = { up: Boolean ->
            scope.launch {
                try {
                    val score = EhClient.voteComment(detail, comment.id, up)
                    val i = comments.indexOfFirst { it.id == comment.id }
                    if (i >= 0 && score != null) comments[i] = comments[i].copy(score = score)
                } catch (e: Exception) {
                    overlays.alert(l.voteError, com.atlanyuey.aenht.core.errorText(e))
                }
            }
            Unit
        }
        if (EhSession.isLoggedIn && !comment.isUploader) {
            add(listOf(MenuItem(l.up, Icons.ArrowUp) { vote(true) }, MenuItem(l.down, Icons.ArrowDown) { vote(false) }))
        }
        add(listOf(MenuItem(l.copy, Icons.Copy) { l.copyText(comment.text) }))
        if (!comment.isUploader) {
            add(listOf(MenuItem(l.block + " " + comment.author, Icons.EyeOff, destructive = true) {
                overlays.alert(l.blockTitle, l.blockMessage, listOf(
                    DialogButton(l.cancel, ButtonRole.Cancel) {},
                    DialogButton(l.block, ButtonRole.Destructive) { AppSettings.blockCommenter(comment.author) },
                ))
            }))
        }
    }

    @Composable
    override fun Content() {
        val overlays = LocalOverlays.current
        val errorTitle = tr("Couldn't Post")
        val context = androidx.compose.ui.platform.LocalContext.current
        val labels = Labels(
            tr("Vote Up"), tr("Vote Down"), tr("Copy"), tr("Block"), tr("Block Commenter?"),
            tr("Comments by this user are hidden on every gallery. Unblock in Settings › Filters."), tr("Cancel"), tr("Couldn't Vote"),
        ) { text ->
            context.getSystemService(android.content.ClipboardManager::class.java)
                ?.setPrimaryClip(android.content.ClipData.newPlainText("comment", text))
        }
        ScreenScaffold(
            title = tr("Comments"),
            overlay = {
                if (EhSession.isLoggedIn) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.BottomCenter) {
                        CommentComposer(draft, { draft = it }, posting) { text ->
                            posting = true
                            scope.launch {
                                try {
                                    val updated = EhClient.postComment(gid, token, text)
                                    comments.clear()
                                    comments.addAll(updated)
                                    draft = ""
                                } catch (e: Exception) {
                                    overlays.alert(errorTitle, com.atlanyuey.aenht.core.errorText(e))
                                }
                                posting = false
                            }
                        }
                    }
                }
            },
        ) { padding ->
            PullToRefresh(pulling, { pulling = true; scope.launch { load() } }, topInset = padding.calculateTopPadding()) {
                LazyColumn(
                    Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = padding.calculateTopPadding() + 8.dp, bottom = padding.calculateBottomPadding() + 80.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    val blocked = AppSettings.blockedCommenterSet
                    val shown = comments.filter { it.author !in blocked && !Filters.hidesComment(it.author, it.text) }
                    if (shown.isEmpty()) item { EmptyState(Icons.Comment, tr("No Comments")) }
                    items(shown.distinctBy { it.id }, key = { it.id }) { comment ->
                        val anchor = rememberAnchor()
                        Box(
                            Modifier
                                .fillMaxWidth()
                                .anchor(anchor)
                                .clip(RoundedCornerShape(18.dp))
                                .background(AppTheme.colors.quaternaryFill)
                                .combinedClickable(onClick = {}, onLongClick = { overlays.menu(anchor.bounds, commentMenu(comment, labels, overlays)) })
                                .padding(14.dp),
                        ) {
                            EhCommentBubble(comment)
                        }
                    }
                }
            }
        }
    }
}

/** Archive download: the original or resampled zip (costs GP), saved or shared when done. */
class EhArchiveScreen(private val detail: EhGalleryDetail) : Screen() {
    private var info by mutableStateOf<com.atlanyuey.aenht.shared.eh.EhArchiveInfo?>(null)
    private var error by mutableStateOf<String?>(null)
    private var progress by mutableStateOf<Float?>(null)
    private var file by mutableStateOf<java.io.File?>(null)

    private suspend fun download(context: android.content.Context, url: String) {
        progress = 0f
        file = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            val dir = java.io.File(context.cacheDir, "shared").apply { mkdirs() }
            val name = detail.title.replace(Regex("""[\\/:*?"<>|]"""), "_").take(120).ifBlank { "${detail.gid}" }
            val out = java.io.File(dir, "$name.zip")
            Net.client.newCall(okhttp3.Request.Builder().url(url).build()).execute().use { response ->
                if (!response.isSuccessful) throw NHException("HTTP ${response.code}")
                val body = response.body
                val total = body.contentLength()
                body.byteStream().use { input ->
                    out.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var done = 0L
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            output.write(buffer, 0, n)
                            done += n
                            if (total > 0) progress = done.toFloat() / total
                        }
                    }
                }
            }
            out
        }
        progress = null
    }

    @Composable
    override fun Content() {
        val context = LocalContext.current
        val overlays = LocalOverlays.current
        val confirmTitle = tr("Download Archive?")
        val confirm = tr("Download")
        val cancel = tr("Cancel")
        val failed = tr("Couldn't Download")
        val saved = tr("Saved to Downloads › AENHT.")
        LaunchedEffect(Unit) {
            try { info = EhClient.archiveInfo(detail) } catch (e: Exception) { error = com.atlanyuey.aenht.core.errorText(e) }
        }
        GroupedListScreen(tr("Download Archive")) {
            val i = info
            when {
                error != null -> item { EmptyState(Icons.Warning, error ?: "") }
                i == null -> item { Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { ActivityIndicator() } }
                else -> {
                    section(footer = { FooterText(tr("The archive is a zip of the whole gallery from E-Hentai's servers. Its cost is taken from your account's GP.") + (i.funds?.let { "\n" + tr("Funds: %@", it) } ?: "")) }) {
                        i.options.forEachIndexed { index, option ->
                            ListRow(
                                option.label,
                                subtitle = listOf(option.cost, option.size).filter { it.isNotBlank() }.joinToString(" · "),
                                last = index == i.options.lastIndex,
                                onClick = {
                                    if (progress != null) return@ListRow
                                    overlays.alert(confirmTitle, listOf(option.cost, option.size).filter { it.isNotBlank() }.joinToString(" · "), listOf(
                                        DialogButton(cancel, ButtonRole.Cancel) {},
                                        DialogButton(confirm, ButtonRole.Preferred) {
                                            scope.launch {
                                                try {
                                                    download(context, EhClient.requestArchive(detail, option))
                                                } catch (e: Exception) {
                                                    progress = null
                                                    overlays.alert(failed, com.atlanyuey.aenht.core.errorText(e))
                                                }
                                            }
                                        },
                                    ))
                                },
                            )
                        }
                    }
                    progress?.let { p ->
                        section { Column(Modifier.fillMaxWidth().padding(16.dp)) { ProgressBar(p) } }
                    }
                    file?.let { f ->
                        section {
                            ButtonRow(tr("Share"), {
                                val uri = androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".files", f)
                                val send = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                                    type = "application/zip"
                                    putExtra(android.content.Intent.EXTRA_STREAM, uri)
                                    addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                com.atlanyuey.aenht.core.startSafely(context, android.content.Intent.createChooser(send, null))
                            }, last = android.os.Build.VERSION.SDK_INT < 29)
                            if (android.os.Build.VERSION.SDK_INT >= 29) {
                                ButtonRow(tr("Save to Downloads"), {
                                    scope.launch {
                                        val ok = runCatching { Downloads.saveToDownloads(context, f) }.getOrDefault(false)
                                        overlays.alert(if (ok) tr0(saved) else failed, null)
                                    }
                                }, last = true)
                            }
                        }
                    }
                }
            }
        }
    }

    private fun tr0(s: String) = s
}

/** Votes on a gallery's tags, and adds tags (E-Hentai tag voting). */
class EhTagVoteScreen(private val detail: EhGalleryDetail) : Screen() {
    private var adding by mutableStateOf("")
    private val voted = mutableStateMapOf<String, Boolean>()

    @Composable
    override fun Content() {
        val overlays = LocalOverlays.current
        val failed = tr("Couldn't Vote")
        fun vote(tags: String, up: Boolean, mark: String?) {
            scope.launch {
                try {
                    EhClient.voteTags(detail, tags, up)?.let { overlays.alert(failed, it) } ?: mark?.let { voted[it] = up }
                } catch (e: Exception) {
                    overlays.alert(failed, com.atlanyuey.aenht.core.errorText(e))
                }
            }
        }
        GroupedListScreen(tr("Vote on Tags")) {
            section("Add Tags", footer = { FooterText(tr("Separate tags with commas, with a namespace: female:glasses, artist:name. Adding votes for them.")) }) {
                FieldRow(tr("Tags"), adding) { adding = it }
                ButtonRow(tr("Add"), { vote(adding.trim(), true, null); adding = "" }, enabled = adding.isNotBlank(), last = true)
            }
            detail.tags.forEach { (namespace, tags) ->
                section(namespace) {
                    tags.forEachIndexed { i, tag ->
                        val full = "$namespace:${tag.name}"
                        ListRow(TagStore.displayName(tag.name, namespace), subtitle = tag.name.takeIf { TagStore.displayName(it, namespace) != it }, last = i == tags.lastIndex, trailing = {
                            Box(Modifier.size(34.dp).clickable { vote(full, true, full) }, contentAlignment = Alignment.Center) {
                                AppIcon(Icons.ArrowUp, tr("Vote Up"), tint = if (voted[full] == true) AppTheme.colors.green else AppTheme.colors.secondaryLabel, size = 17.dp)
                            }
                            Box(Modifier.size(34.dp).clickable { vote(full, false, full) }, contentAlignment = Alignment.Center) {
                                AppIcon(Icons.ArrowDown, tr("Vote Down"), tint = if (voted[full] == false) AppTheme.colors.red else AppTheme.colors.secondaryLabel, size = 17.dp)
                            }
                        })
                    }
                }
            }
        }
    }
}

/** A gallery's torrents (tap: download the .torrent; the account's link). */
class EhTorrentsScreen(private val gid: Long, private val token: String) : Screen() {
    private var torrents by mutableStateOf<List<com.atlanyuey.aenht.shared.eh.EhTorrent>?>(null)
    private var error by mutableStateOf<String?>(null)

    @Composable
    override fun Content() {
        val context = LocalContext.current
        LaunchedEffect(Unit) {
            try { torrents = EhClient.torrents(gid, token) } catch (e: Exception) { error = com.atlanyuey.aenht.core.errorText(e) }
        }
        GroupedListScreen(tr("Torrents")) {
            val list = torrents
            when {
                error != null -> item { EmptyState(Icons.Warning, error ?: "") }
                list == null -> item { Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { ActivityIndicator() } }
                list.isEmpty() -> item { EmptyState(Icons.ArrowDown, tr("No Torrents")) }
                else -> section(footer = { FooterText(tr("Torrent links are made for your account; don't share them.")) }) {
                    list.forEachIndexed { i, t ->
                        ListRow(
                            t.name,
                            subtitle = "${t.size} · ${tr("Seeds")} ${t.seeds} · ${tr("Peers")} ${t.peers} · ${t.posted}",
                            last = i == list.lastIndex,
                            onClick = { com.atlanyuey.aenht.core.startSafely(context, android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(t.url))) },
                        )
                    }
                }
            }
        }
    }
}

/** A gallery's page thumbnails; more thumbnail pages load while scrolling. */
class EhPagesState(val detail: EhGalleryDetail, private val scope: kotlinx.coroutines.CoroutineScope) {
    val thumbs = mutableStateListOf<EhThumbnail>().apply { addAll(detail.thumbnails.distinctBy { it.page }) }
    private var nextPage = 1
    private var loading = false

    fun loadMore() {
        if (loading || thumbs.size >= detail.pages || nextPage >= detail.thumbnailPageCount) return
        loading = true
        scope.launch {
            runCatching { EhClient.thumbnails(detail.gid, detail.token, nextPage) }.getOrNull()?.let { more ->
                val known = thumbs.map { it.page }.toSet()
                thumbs.addAll(more.filter { it.page !in known })
                EhPages.remember(detail.gid, more)
                nextPage++
            }
            loading = false
        }
    }
}

/** Every page's thumbnail. */
class EhPagesScreen(detail: EhGalleryDetail, private val card: GallerySummary) : Screen() {
    private val state = EhPagesState(detail, scope)

    @Composable
    override fun Content() {
        ScreenScaffold(title = tr("Pages")) { padding ->
            EhPagesGrid(
                state, card,
                PaddingValues(start = 16.dp, end = 16.dp, top = padding.calculateTopPadding() + 8.dp, bottom = padding.calculateBottomPadding()),
            )
        }
    }
}

/** Every page of a gallery in a grid ([titled]: under a "Pages" heading, as half of a wide gallery page). */
@Composable
fun EhPagesGrid(state: EhPagesState, card: GallerySummary, contentPadding: PaddingValues, modifier: Modifier = Modifier, titled: Boolean = false, columns: Int? = null) {
    val navigator = LocalNavigator.current
    val detail = state.detail
    val thumbs = state.thumbs
    val grid = androidx.compose.foundation.lazy.grid.rememberLazyGridState()
    // On the page the reader is on (the title is the first item), loading
    // thumbnails up to it.
    val gallery = "eh:${detail.gid}"
    LaunchedEffect(gallery) {
        androidx.compose.runtime.snapshotFlow { com.atlanyuey.aenht.ui.components.ReaderThumbs.page(gallery) to thumbs.size }
            .collect { (page, count) -> if (page != null && page >= count) state.loadMore() }
    }
    com.atlanyuey.aenht.ui.components.FollowReader(gallery, grid, thumbs.size) { page ->
        thumbs.indexOfFirst { it.page - 1 == page }.takeIf { it >= 0 }?.plus(if (titled) 1 else 0)
    }
    LazyVerticalGrid(
        columns = columns?.let { GridCells.Fixed(it) } ?: GridCells.Adaptive(96.dp),
        modifier = modifier,
        state = grid,
        contentPadding = contentPadding,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        if (titled) {
            item(key = "title", span = { androidx.compose.foundation.lazy.grid.GridItemSpan(maxLineSpan) }) {
                // The heading has the page margin of its own: the grid's is taken off.
                Box(Modifier.offset(x = (-16).dp)) { SectionTitle(tr("Pages")) }
            }
        }
        itemsIndexed(thumbs, key = { _, t -> t.page }) { index, thumb ->
            LaunchedEffect(thumb.page) { if (index >= thumbs.size - 6) state.loadMore() }
            Column(
                Modifier.clickable { navigator.push(ReaderScreen(ReaderSource.from(detail, card), thumb.page - 1)) },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                EhThumbnailImage(thumb, Modifier.fillMaxWidth().height(130.dp).readerThumb("eh:${detail.gid}", thumb.page - 1).clip(RoundedCornerShape(8.dp)))
                Txt("${thumb.page}", style = Type.caption2, color = AppTheme.colors.secondaryLabel)
            }
        }
    }
}

/** A list of E-Hentai galleries (tag, uploader or text search) opened from a gallery page. */
class EhSearchScreen(private val source: EhListSource, private val title: String) : Screen() {
    private val feed = GalleryFeed(scope, ehFeed { source })
    private val grid = androidx.compose.foundation.lazy.staggeredgrid.LazyStaggeredGridState()

    @Composable
    override fun Content() {
        LaunchedEffect(Unit) { if (!feed.hasLoaded) feed.reload() }
        ScreenScaffold(title = title) { padding ->
            GalleryGrid(
                feed.items, grid, padding,
                onItemShown = { feed.loadMoreIfNeeded(it) },
                footer = { feedFooter(feed, com.atlanyuey.aenht.core.L10n.string("No Galleries") to Icons.Photo) },
            )
        }
    }
}
