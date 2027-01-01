package com.atlanyuey.aenht.shared

import androidx.room3.Room
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import androidx.sqlite.execSQL
import com.atlanyuey.aenht.shared.db.AenhtDatabase
import com.atlanyuey.aenht.shared.db.FavoriteArtists
import com.atlanyuey.aenht.shared.db.buildAenht
import com.atlanyuey.aenht.shared.site.Site
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals

/** Updating the app keeps what is in the database, from every version there was. */
class MigrationTest {
    private val schemas = File("schemas/com.atlanyuey.aenht.shared.db.AenhtDatabase")

    @Test fun everyOlderDatabaseOpensWithItsHistory() = runTest {
        for (version in 1..5) {
            val file = File.createTempFile("aenht", ".db").also { it.delete() }
            val database = Json.parseToJsonElement(File(schemas, "$version.json").readText()).jsonObject.getValue("database").jsonObject
            val old = BundledSQLiteDriver().open(file.path)
            for (entity in database.getValue("entities").jsonArray.map { it.jsonObject }) {
                val table = entity.getValue("tableName").jsonPrimitive.content
                fun run(sql: String) = old.execSQL(sql.replace("\${TABLE_NAME}", table))
                run(entity.getValue("createSql").jsonPrimitive.content)
                entity["indices"]?.jsonArray?.forEach { run(it.jsonObject.getValue("createSql").jsonPrimitive.content) }
            }
            database.getValue("setupQueries").jsonArray.forEach { old.execSQL(it.jsonPrimitive.content) }
            old.execSQL("INSERT INTO history (`key`, site, galleryId, mediaId, title, thumbWidth, thumbHeight, numPages, lastPage, readAt, tagIds) VALUES ('nh:7', 'nh', 7, 'm', 'kept', 1, 1, 30, 12, 99, '')")
            old.execSQL("PRAGMA user_version = $version")
            old.close()

            val db = Room.databaseBuilder<AenhtDatabase>(file.path).buildAenht(BundledSQLiteDriver())
            assertEquals(listOf("kept" to 12), db.history().all().map { it.title to it.lastPage }, "from version $version")
            FavoriteArtists(db).run { add("artist:x", Site.NHENTAI); assertEquals(1, all().size) }
            db.close()
            file.delete()
        }
    }
}
