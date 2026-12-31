package com.atlanyuey.aenht.shared

import com.atlanyuey.aenht.shared.db.FavoriteArtists
import com.atlanyuey.aenht.shared.db.openInMemoryDatabase
import com.atlanyuey.aenht.shared.site.QueryConverter
import com.atlanyuey.aenht.shared.site.Site
import com.atlanyuey.aenht.shared.sync.FolderSync
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class FavoriteArtistsTest {
    private var clock = 1_000_000L
    private val folder = sortedMapOf<String, String>()

    private inner class Device(val name: String) {
        val db = openInMemoryDatabase()
        val artists = FavoriteArtists(db) { ++clock }
        val sync = FolderSync(db) { ++clock }
        suspend fun run(history: Boolean = true) {
            val others = folder.filterKeys { it != name }.values.toList()
            sync.sync(folder[name], others, name, history, null, 0).content?.let { folder[name] = it }
        }
        suspend fun keys() = artists.all().map { it.key }
    }

    @Test fun addingAndRemovingReachTheOtherDevice() = runTest {
        val a = Device("a"); val b = Device("b")
        a.artists.add("artist:some one", Site.EHENTAI); a.artists.add("group:circle", Site.NHENTAI)
        a.run(); b.run()
        assertEquals(listOf("group:circle", "artist:some one"), b.keys())
        assertEquals("ehentai", b.artists.all().last().let { Site.fromKey(it.site)!!.name.lowercase() })
        b.artists.remove("group:circle")
        b.run(); a.run(); b.run()
        assertEquals(listOf("artist:some one"), a.keys()); assertEquals(a.keys(), b.keys())
        // Added again after it was removed: it stays.
        a.artists.add("group:circle", Site.NHENTAI)
        a.run(); b.run(); a.run()
        assertEquals(listOf("group:circle", "artist:some one"), b.keys()); assertEquals(b.keys(), a.keys())
    }

    @Test fun notSyncedWithTheHistoryTurnedOff() = runTest {
        val a = Device("a"); val b = Device("b")
        a.artists.add("artist:x", Site.NHENTAI)
        a.run(history = false); b.run()
        assertEquals(emptyList(), b.keys())
    }

    @Test fun searches() = runTest {
        val a = Device("a")
        a.artists.add("artist:some one", Site.NHENTAI); a.artists.add("group:circle", Site.NHENTAI)
        val (group, artist) = a.artists.all()
        assertEquals("artist:\"some one\"", artist.query(Site.NHENTAI)); assertEquals("artist:\"some one$\"", artist.query(Site.EHENTAI))
        assertEquals("group:circle$", group.query(Site.EHENTAI))
        for (record in listOf(artist, group)) for (site in Site.entries) assertEquals(record.key, QueryConverter.favoriteKey(record.query(site)))
        assertEquals("artist:x", QueryConverter.favoriteKey("a:X$"))
        for (other in listOf("some one", "language:chinese", "-artist:x", "artist:x language:chinese", "")) assertNull(QueryConverter.favoriteKey(other))
    }

    @Test fun tags() = runTest {
        val a = Device("a"); val b = Device("b")
        a.artists.add(FavoriteArtists.key("female", "Big Eyes")!!, Site.EHENTAI); a.artists.add(FavoriteArtists.key("tag", "glasses")!!, Site.NHENTAI)
        a.artists.add(FavoriteArtists.key("parody", "some show")!!, Site.NHENTAI)
        a.run(); b.run()
        val (parody, tag, female) = b.artists.all()
        assertEquals(listOf(false, false, false), listOf(parody, tag, female).map { it.isArtist })
        assertEquals("female:\"big eyes$\"", female.query(Site.EHENTAI)); assertEquals("tag:\"big eyes\"", female.query(Site.NHENTAI))
        assertEquals("tag:\"glasses\"", tag.query(Site.NHENTAI)); assertEquals("glasses$", tag.query(Site.EHENTAI))
        assertEquals("parody:\"some show$\"", parody.query(Site.EHENTAI)); assertEquals("parody:\"some show\"", parody.query(Site.NHENTAI))
        assertEquals(female.key, QueryConverter.favoriteKey(female.query(Site.EHENTAI)))
        assertEquals(tag.key, QueryConverter.favoriteKey(tag.query(Site.NHENTAI)))
        assertEquals("female:x", QueryConverter.favoriteKey("f:x$"))
        for (other in listOf("language", "category", "reclass", "temp")) assertNull(FavoriteArtists.key(other, "x"))
    }
}
