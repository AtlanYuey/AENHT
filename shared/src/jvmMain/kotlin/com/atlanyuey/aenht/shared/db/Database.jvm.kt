package com.atlanyuey.aenht.shared.db

import androidx.room3.Room
import androidx.sqlite.driver.bundled.BundledSQLiteDriver

/** In memory (tests). */
fun openInMemoryDatabase(): AenhtDatabase = Room.inMemoryDatabaseBuilder<AenhtDatabase>().buildAenht(BundledSQLiteDriver())
