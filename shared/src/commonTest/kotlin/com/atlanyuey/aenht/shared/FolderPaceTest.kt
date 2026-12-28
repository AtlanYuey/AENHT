package com.atlanyuey.aenht.shared

import com.atlanyuey.aenht.shared.sync.FolderPace
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class FolderPaceTest {
    private val pace = FolderPace().apply { done("a") }
    private fun due(local: String, second: Int, others: Boolean = false) = pace.isDue(local, others, second * 1000L)

    @Test fun nothingNewIsNoSync() {
        assertFalse(due("a", 10)); assertFalse(due("a", 500))
    }

    @Test fun anotherDevicesChangeIsTakenAtOnce() { assertTrue(due("a", 10, others = true)) }

    @Test fun aPageReadHereIsSentWhenTheReadingPauses() {
        assertFalse(due("b", 10)); assertFalse(due("c", 20)); assertTrue(due("c", 30))
        pace.done("c")
        assertFalse(due("c", 40))
    }

    @Test fun readingOnIsSentEveryMinute() {
        for (i in 1..6) assertFalse(due("p$i", i * 10))
        assertTrue(due("p7", 70))
        pace.done("p7")
        assertFalse(due("p8", 80))
    }

    @Test fun whatWasReadDuringASyncIsSentAfterIt() {
        due("b", 10); assertTrue(due("b", 20))
        pace.done("b") // "c" was read meanwhile
        assertFalse(due("c", 30)); assertTrue(due("c", 40))
    }

    @Test fun aFailureWaitsAMinute() {
        due("b", 10); assertTrue(due("b", 20))
        pace.failed(20_000)
        assertFalse(due("b", 30, others = true)); assertTrue(due("b", 80))
    }
}
