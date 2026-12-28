package com.atlanyuey.aenht.shared

import com.atlanyuey.aenht.shared.sync.FolderPace
import kotlin.test.Test
import kotlin.test.assertEquals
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

    @Test fun readingOnIsSentEveryHalfMinute() {
        for (i in 1..6) assertFalse(due("p$i", i * 5))
        assertTrue(due("p7", 35))
        pace.done("p7")
        assertFalse(due("p8", 40))
    }

    @Test fun whatWasReadDuringASyncIsSentAfterIt() {
        due("b", 10); assertTrue(due("b", 20))
        pace.done("b") // "c" was read meanwhile
        assertFalse(due("c", 30)); assertTrue(due("c", 40))
    }

    @Test fun aFailureWaitsUnlessTheAppIsOpenedAgain() {
        due("b", 10); assertTrue(due("b", 20))
        pace.failed(20_000)
        assertFalse(due("b", 30, others = true)); assertTrue(due("b", 35))
        pace.failed(40_000)
        pace.opened()
        assertTrue(due("b", 45))
    }

    @Test fun theFirstMinuteLooksAgainAndAgain() {
        pace.opened()
        assertEquals(listOf(10, 20, 30, 40, 50, 60), (5..200 step 5).filter { due("a", it) })
    }

    @Test fun whatTheFolderDoesNotHaveYetIsKnown() {
        assertFalse(pace.isUnsaved("a")); assertTrue(pace.isUnsaved("b"))
        assertTrue(FolderPace().isUnsaved("a"))
    }
}
